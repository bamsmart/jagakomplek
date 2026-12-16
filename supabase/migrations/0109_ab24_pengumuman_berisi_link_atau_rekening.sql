-- 0109_ab24_pengumuman_berisi_link_atau_rekening.sql
-- AB-24: pengumuman berisi link atau nomor panjang (rekening/telepon).
--
--   1. app.has_sensitive_content(teks): TRUE bila ada link (https://, www.,
--      nama situs seperti bit.ly/xxx.com) atau nomor minimal 8 angka (boleh
--      dipisah spasi/tanda hubung per kelompok 3+ angka, mis. 123-456-7890).
--      Nominal bertitik (1.500.000) dan tanggal (15-12-2026) tidak dihitung.
--   2. Pengumuman bertanda disimpan dengan has_sensitive_content = TRUE.
--      Bila ada pengurus pengelola lain, pengumuman ditahan (is_held) dan
--      tidak tampil/dikirim ke warga sampai pengurus lain menyetujui lewat
--      kartu "Perlu persetujuan pengurus" (kind 'announcement'). Ditolak =
--      dihapus. Komplek dengan satu pengurus: langsung terbit (tetap bertanda).
--   3. Aplikasi menampilkan peringatan di bawah pengumuman bertanda.
--   4. Info Komplek: setiap link/nomor baru atau yang diubah diberitahukan ke
--      pengurus lain, supaya link palsu cepat ketahuan.

-- ---------------------------------------------------------------------------
-- 1. Deteksi
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.has_sensitive_content(p_text TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT COALESCE(p_text, '') ~* '(https?://|www\.|wa\.me/|\m[a-z0-9-]+\.(com|id|net|org|co|ly|me|io|xyz|site|online|info|link|app|biz|top|click|shop|store|cc|gl|to|tk|ml|ga|cf|gq)(/|\M))'
    OR EXISTS (
      -- Kelompok angka minimal 3 digit, boleh dipisah spasi atau tanda hubung
      -- (1234567890, 123-456-7890, 0812 3456 7890). Tanggal 15-12-2026 dan
      -- nominal 1.500.000 tidak terbaca sebagai nomor panjang.
      SELECT 1
      FROM regexp_matches(COALESCE(p_text, ''), '[0-9]{3,}(?:[ -][0-9]{3,})*', 'g') AS m(g)
      WHERE length(regexp_replace(m.g[1], '[^0-9]', '', 'g')) >= 8
    );
$$;
REVOKE ALL ON FUNCTION app.has_sensitive_content(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.has_sensitive_content(TEXT) TO authenticated, service_role;

ALTER TABLE public.announcements
  ADD COLUMN IF NOT EXISTS has_sensitive_content BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS is_held BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE app.finance_approvals DROP CONSTRAINT IF EXISTS finance_approvals_kind_check;
ALTER TABLE app.finance_approvals ADD CONSTRAINT finance_approvals_kind_check
  CHECK (kind IN ('merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee',
                  'overpayment_credit', 'revision_reset', 'owner_registration',
                  'announcement'));

-- Warga hanya melihat pengumuman yang sudah terbit; pengurus melihat semua
-- (termasuk yang menunggu persetujuan).
DROP POLICY IF EXISTS rls_announcements_read ON public.announcements;
CREATE POLICY rls_announcements_read ON public.announcements
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    is_held = FALSE
    OR (SELECT app.is_executive_committee(public.current_user_complex_id()))
  )
);

-- ---------------------------------------------------------------------------
-- 2. Kirim notifikasi pengumuman (dipakai trigger dan saat disetujui)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.enqueue_announcement_push(p_announcement_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_a public.announcements%ROWTYPE;
BEGIN
  SELECT * INTO v_a FROM public.announcements WHERE id = p_announcement_id;
  IF NOT FOUND OR v_a.is_held THEN
    RETURN;
  END IF;
  -- AB-18: paling banyak 5 pengumuman per hari per komplek yang dikirim
  -- sebagai notifikasi. Selebihnya tetap terbit dan bisa dibaca di aplikasi.
  IF (
    SELECT count(*) FROM public.announcements a
    WHERE a.complex_id = v_a.complex_id
      AND a.id <> v_a.id
      AND NOT a.is_held
      AND a.published_at >= app.wib_day_start(v_a.published_at)
      AND a.published_at < app.wib_day_start(v_a.published_at) + INTERVAL '1 day'
  ) >= 5 THEN
    RETURN;
  END IF;

  INSERT INTO public.notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    v_a.title,
    left(v_a.body, 140),
    jsonb_build_object('type', 'announcement', 'announcement_id', v_a.id)
  FROM public.users u
  WHERE u.complex_id = v_a.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.id <> coalesce(v_a.published_by, '00000000-0000-0000-0000-000000000000'::uuid);
END;
$$;
REVOKE ALL ON FUNCTION app.enqueue_announcement_push(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.trg_outbox_on_announcement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  IF NOT NEW.is_held THEN
    PERFORM app.enqueue_announcement_push(NEW.id);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.trg_outbox_on_announcement() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trg_outbox_on_announcement() TO service_role;

-- Disetujui pengurus lain: terbit sekarang dan dikirim sebagai notifikasi.
CREATE OR REPLACE FUNCTION app.ab24_release_announcement(p_complex_id UUID, p_announcement_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || p_complex_id::text));
  UPDATE public.announcements
  SET is_held = FALSE, published_at = NOW()
  WHERE id = p_announcement_id AND complex_id = p_complex_id AND is_held;
  IF FOUND THEN
    PERFORM app.enqueue_announcement_push(p_announcement_id);
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.ab24_release_announcement(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Terbitkan pengumuman
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.publish_announcement(
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_title TEXT := left(trim(COALESCE(p_title, '')), 160);
  v_body TEXT := left(trim(COALESCE(p_body, '')), 2000);
  v_important BOOLEAN := COALESCE(p_is_important, FALSE);
  v_downgraded BOOLEAN := FALSE;
  v_sensitive BOOLEAN;
  v_held BOOLEAN;
  v_today_count INTEGER;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang dapat menerbitkan pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;

  -- AB-24: link atau nomor panjang perlu dilihat pengurus lain dulu.
  v_sensitive := app.has_sensitive_content(v_title || E'\n' || v_body);
  v_held := v_sensitive AND app.executive_committee_count(v_complex_id) > 1;

  -- Urutkan penerbitan per komplek supaya hitungan harian tepat.
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || v_complex_id::text));

  -- AB-18: pengumuman penting paling banyak 1 per hari.
  IF v_important AND EXISTS (
    SELECT 1 FROM announcements a
    WHERE a.complex_id = v_complex_id
      AND a.is_important
      AND NOT a.is_held
      AND a.published_at >= app.wib_day_start()
  ) THEN
    v_important := FALSE;
    v_downgraded := TRUE;
  END IF;
  SELECT count(*) INTO v_today_count
  FROM announcements a
  WHERE a.complex_id = v_complex_id
    AND NOT a.is_held
    AND a.published_at >= app.wib_day_start();

  INSERT INTO announcements (
    complex_id, title, body, is_important, published_by, has_sensitive_content, is_held
  ) VALUES (
    v_complex_id, v_title, v_body, v_important, v_user_id, v_sensitive, v_held
  )
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'announcements', 'announcements', v_id,
    CASE WHEN v_held THEN 'Ajukan pengumuman (perlu persetujuan)' ELSE 'Terbitkan pengumuman' END,
    jsonb_build_object('title', v_title, 'has_sensitive_content', v_sensitive)
  );

  IF v_held THEN
    PERFORM app.queue_finance_approval(
      v_complex_id, 'announcement', v_id::text,
      jsonb_build_object('announcement_id', v_id, 'title', v_title),
      format('Pengumuman "%s" berisi link atau nomor panjang. Pastikan bukan rekening atau link palsu sebelum dikirim ke warga. Isinya: %s',
             left(v_title, 60), left(regexp_replace(v_body, '\s+', ' ', 'g'), 300))
    );
  END IF;

  RETURN jsonb_build_object(
    'announcement_id', v_id,
    'push_sent', NOT v_held AND v_today_count < 5,
    'important_downgraded', v_downgraded,
    'has_sensitive_content', v_sensitive,
    'needs_approval', v_held
  );
END;
$$;
REVOKE ALL ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Persetujuan: tambah jenis 'announcement'
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.decide_finance_approval(p_approval_id uuid, p_approve boolean, p_writeoff_unpaid boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_req app.finance_approvals%ROWTYPE;
  v_p JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memberi persetujuan.';
  END IF;
  SELECT * INTO v_req FROM app.finance_approvals
  WHERE id = p_approval_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Permintaan ini sudah diproses atau tidak ada.';
  END IF;
  IF NOT app.finance_approval_is_live(v_req.requested_at) THEN
    UPDATE app.finance_approvals SET status = 'rejected', decided_at = NOW() WHERE id = v_req.id;
    RAISE EXCEPTION 'APPROVAL_EXPIRED' USING HINT = 'Permintaan ini sudah lewat 7 hari. Minta diajukan ulang.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengajukan.';
  END IF;
  v_p := v_req.payload;

  IF COALESCE(p_approve, FALSE) THEN
    IF v_req.kind = 'merge_houses' THEN
      IF app.is_own_house((v_p->>'child_house_id')::uuid) OR app.is_own_house((v_p->>'target_house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_merge_houses(v_complex_id, (v_p->>'child_house_id')::uuid,
                                         (v_p->>'target_house_id')::uuid, COALESCE(p_writeoff_unpaid, FALSE));
    ELSIF v_req.kind = 'house_vacant' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_house_status(v_complex_id, (v_p->>'house_id')::uuid, 'vacant',
                                         (v_p->>'heir_process')::boolean, v_p->>'agreement_note');
    ELSIF v_req.kind = 'fee_rate' THEN
      PERFORM app.ab26_exec_fee_rate((v_p->>'component_id')::uuid, (v_p->>'amount_idr')::bigint,
                                     (v_p->>'effective_month')::date);
    ELSIF v_req.kind = 'overpayment_credit' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab08_apply_overpayment_credit(v_complex_id, v_p);
    ELSIF v_req.kind = 'owner_registration' THEN
      PERFORM app.ab09_approve_registration_impl((v_p->>'request_id')::uuid, TRUE, NULL);
    ELSIF v_req.kind = 'revision_reset' THEN
      PERFORM app.ab08_exec_revision_reset(v_complex_id, (v_p->>'house_id')::uuid, (v_p->>'billing_month')::date);
    ELSIF v_req.kind = 'announcement' THEN
      PERFORM app.ab24_release_announcement(v_complex_id, (v_p->>'announcement_id')::uuid);
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
  END IF;

  -- AB-24: pengumuman yang ditolak tidak pernah tampil ke warga, jadi dihapus.
  IF NOT COALESCE(p_approve, FALSE) AND v_req.kind = 'announcement' THEN
    DELETE FROM public.announcements
    WHERE id = (v_p->>'announcement_id')::uuid
      AND complex_id = v_complex_id
      AND is_held;
  END IF;

  UPDATE app.finance_approvals
  SET status = CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END,
      decided_by = v_user_id, decided_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'approvals',
          CASE WHEN COALESCE(p_approve, FALSE) THEN 'Setujui: ' ELSE 'Tolak: ' END || v_req.summary,
          'finance_approvals', v_req.id,
          jsonb_build_object('hapus_tagihan_lama', COALESCE(p_writeoff_unpaid, FALSE)));

  PERFORM app.notify_user(
    v_complex_id, v_req.requested_by,
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Permintaan disetujui' ELSE 'Permintaan ditolak' END,
    v_req.summary || CASE WHEN COALESCE(p_approve, FALSE)
      THEN ' Sudah disetujui pengurus lain dan sudah berlaku.'
      ELSE ' Ditolak pengurus lain.' END,
    jsonb_build_object('type', 'finance_approval_decided', 'approval_id', v_req.id)
  );

  RETURN jsonb_build_object('approval_id', v_req.id, 'approved', COALESCE(p_approve, FALSE));
END;
$function$;
REVOKE ALL ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Info Komplek: link/nomor baru atau berubah diberitahukan ke pengurus lain
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_complex_link(
  p_link_id UUID,
  p_category TEXT,
  p_title TEXT,
  p_target_value TEXT,
  p_subtitle TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_target TEXT := trim(coalesce(p_target_value, ''));
  v_old_target TEXT;
  v_id UUID;
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_category NOT IN ('cctv', 'whatsapp', 'sosmed', 'emergency_number') THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Pilih jenis info: CCTV, grup WhatsApp, sosmed, atau nomor penting.';
  END IF;
  IF length(trim(coalesce(p_title, ''))) < 2 OR length(trim(p_title)) > 60 THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Isi judul, misalnya Grup WA Warga.';
  END IF;
  IF length(v_target) > 500 THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Link terlalu panjang.';
  END IF;
  IF p_category = 'emergency_number' THEN
    IF length(regexp_replace(v_target, '[^0-9]', '', 'g')) < 3 THEN
      RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Isi nomor telepon yang benar.';
    END IF;
  ELSIF v_target !~* '^https://' THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Link harus diawali https://';
  END IF;

  IF p_link_id IS NULL THEN
    INSERT INTO links (complex_id, category, title, subtitle, target_value, sort_order)
    VALUES (v_complex_id, p_category, trim(p_title), nullif(trim(coalesce(p_subtitle, '')), ''), v_target,
            coalesce((SELECT max(sort_order) + 1 FROM links WHERE complex_id = v_complex_id), 0))
    RETURNING id INTO v_id;
  ELSE
    SELECT target_value INTO v_old_target
    FROM links WHERE id = p_link_id AND complex_id = v_complex_id;
    UPDATE links
    SET category = p_category, title = trim(p_title),
        subtitle = nullif(trim(coalesce(p_subtitle, '')), ''), target_value = v_target
    WHERE id = p_link_id AND complex_id = v_complex_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND';
    END IF;
  END IF;

  -- AB-24: link/nomor yang tampil ke semua warga dilihat juga oleh pengurus lain.
  IF v_old_target IS DISTINCT FROM v_target THEN
    INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
    VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'links',
            'Ubah Info Komplek: ' || trim(p_title), 'links', v_id,
            to_jsonb(v_old_target), to_jsonb(v_target));
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id],
      'Info Komplek diubah',
      format('%s mengubah "%s" menjadi %s. Bila bukan link/nomor resmi komplek, segera perbaiki di menu Info Komplek.',
             app.session_actor_label(v_complex_id), trim(p_title), left(v_target, 120)),
      jsonb_build_object('type', 'complex_link_changed', 'link_id', v_id)
    );
  END IF;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.upsert_complex_link(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_complex_link(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0109', 'AB-24: pengumuman berisi link/nomor panjang perlu persetujuan pengurus lain; perubahan Info Komplek diberitahukan')
ON CONFLICT (version) DO NOTHING;
