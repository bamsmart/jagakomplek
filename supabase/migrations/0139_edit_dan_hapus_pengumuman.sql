-- 0139: pengurus bisa mengubah dan menghapus pengumuman yang sudah dibuat.
--
--   1. update_announcement(): ubah judul, isi, tanda penting, waktu acara, dan
--      penerima. Bawaannya diam-diam: status dibaca tetap dan HP warga tidak
--      berbunyi. Dengan p_notify, pengumuman kembali "Baru" dan notifikasi
--      dikirim lagi.
--   2. Teks baru yang berisi link atau nomor panjang tetap perlu persetujuan
--      pengurus lain (AB-24). Selama menunggu, warga melihat teks lama. Ditolak
--      = teks lama tetap; pengumumannya tidak hilang.
--   3. delete_announcement(): memakai removed_at (0134), jadi HP warga ikut
--      memuat ulang dan pengumumannya hilang dari beranda.

-- ---------------------------------------------------------------------------
-- 1. Bantuan
-- ---------------------------------------------------------------------------

-- Usulan lama untuk pengumuman yang sama tidak berlaku lagi setelah diubah atau
-- dihapus. Tanpa ini, pengurus lain bisa menyetujui teks yang sudah diganti.
CREATE OR REPLACE FUNCTION app.cancel_announcement_approvals(p_complex_id UUID, p_announcement_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  UPDATE app.finance_approvals
  SET status = 'rejected', decided_at = NOW()
  WHERE complex_id = p_complex_id AND kind = 'announcement'
    AND target_key = p_announcement_id::text AND status = 'pending';
$$;
REVOKE ALL ON FUNCTION app.cancel_announcement_approvals(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- Simpan perubahan ke pengumuman yang sudah terbit. p_edit: title, body,
-- is_important, event_at, target_blocks, notify.
CREATE OR REPLACE FUNCTION app.apply_announcement_edit(p_complex_id UUID, p_announcement_id UUID, p_edit JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_old public.announcements%ROWTYPE;
  v_important BOOLEAN := COALESCE((p_edit->>'is_important')::boolean, FALSE);
  v_notify BOOLEAN := COALESCE((p_edit->>'notify')::boolean, FALSE);
  v_event_at TIMESTAMPTZ := (p_edit->>'event_at')::timestamptz;
  v_blocks TEXT[];
  v_downgraded BOOLEAN := FALSE;
  v_push BOOLEAN := FALSE;
BEGIN
  SELECT * INTO v_old FROM public.announcements
  WHERE id = p_announcement_id AND complex_id = p_complex_id
    AND removed_at IS NULL AND NOT is_held
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_GONE' USING HINT = 'Pengumuman ini sudah tidak ada.';
  END IF;
  IF jsonb_typeof(p_edit->'target_blocks') = 'array' THEN
    SELECT array_agg(b ORDER BY b) INTO v_blocks
    FROM jsonb_array_elements_text(p_edit->'target_blocks') AS b;
  END IF;

  -- AB-18: pengumuman penting paling banyak 1 per hari.
  IF v_important AND (v_notify OR NOT v_old.is_important) AND EXISTS (
    SELECT 1 FROM public.announcements a
    WHERE a.complex_id = p_complex_id AND a.id <> p_announcement_id
      AND a.is_important AND NOT a.is_held
      AND a.published_at >= app.wib_day_start()
  ) THEN
    v_important := FALSE;
    v_downgraded := TRUE;
  END IF;

  -- Dikirim lagi = terbit lagi: naik ke atas, belum dibaca siapa pun, dan ikut
  -- hitungan 5 notifikasi per hari.
  UPDATE public.announcements
  SET title = p_edit->>'title',
      body = p_edit->>'body',
      is_important = v_important,
      event_at = v_event_at,
      target_blocks = v_blocks,
      has_sensitive_content = app.has_sensitive_content((p_edit->>'title') || E'\n' || (p_edit->>'body')),
      version = CASE WHEN v_notify THEN version + 1 ELSE version END,
      published_at = CASE WHEN v_notify THEN NOW() ELSE published_at END
  WHERE id = p_announcement_id;

  -- Notifikasi yang belum sempat terkirim memakai teks lama.
  DELETE FROM public.notification_outbox
  WHERE complex_id = p_complex_id AND status = 'pending' AND v_notify
    AND payload->>'announcement_id' = p_announcement_id::text;

  IF v_notify THEN
    PERFORM app.enqueue_announcement_push(p_announcement_id);
    v_push := (v_event_at IS NULL OR v_event_at > NOW()) AND (
      SELECT count(*) FROM public.announcements a
      WHERE a.complex_id = p_complex_id AND a.id <> p_announcement_id
        AND NOT a.is_held AND a.published_at >= app.wib_day_start()
    ) < 5;
  END IF;
  RETURN jsonb_build_object('push_sent', v_push, 'important_downgraded', v_downgraded);
END;
$$;
REVOKE ALL ON FUNCTION app.apply_announcement_edit(UUID, UUID, JSONB) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Persetujuan. decide_finance_approval memanggil fungsi ini untuk jenis
--    'announcement', baik pengumuman baru maupun perubahan. Perubahan dikenali
--    dari payload 'edit'. Ditolak: decide_finance_approval hanya menghapus
--    pengumuman yang masih ditahan, jadi yang sudah terbit tetap ada.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.ab24_release_announcement(p_complex_id UUID, p_announcement_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_edit JSONB;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || p_complex_id::text));
  SELECT payload->'edit' INTO v_edit
  FROM app.finance_approvals
  WHERE complex_id = p_complex_id AND kind = 'announcement'
    AND target_key = p_announcement_id::text AND status = 'pending'
    AND payload ? 'edit';
  IF FOUND THEN
    PERFORM app.apply_announcement_edit(p_complex_id, p_announcement_id, v_edit);
    RETURN;
  END IF;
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
-- 3. Ubah
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.update_announcement(
  p_announcement_id UUID,
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE,
  p_event_at TIMESTAMPTZ DEFAULT NULL,
  p_target_blocks TEXT[] DEFAULT NULL,
  p_notify BOOLEAN DEFAULT FALSE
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
  v_notify BOOLEAN := COALESCE(p_notify, FALSE);
  v_old public.announcements%ROWTYPE;
  v_blocks TEXT[];
  v_sensitive BOOLEAN;
  v_needs_approval BOOLEAN;
  v_edit JSONB;
  v_result JSONB := '{}'::jsonb;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus aktif yang dapat mengubah pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;

  -- Urutan kunci sama dengan decide_finance_approval: persetujuan dulu.
  PERFORM 1 FROM app.finance_approvals
  WHERE complex_id = v_complex_id AND kind = 'announcement'
    AND target_key = p_announcement_id::text AND status = 'pending'
  FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || v_complex_id::text));
  SELECT * INTO v_old FROM announcements
  WHERE id = p_announcement_id AND complex_id = v_complex_id AND removed_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_GONE' USING HINT = 'Pengumuman ini sudah tidak ada.';
  END IF;

  -- Memperbaiki teks acara yang sudah lewat boleh, memindah ke waktu lampau tidak.
  IF p_event_at IS NOT NULL AND p_event_at <= NOW() AND p_event_at IS DISTINCT FROM v_old.event_at THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_TIME_PAST'
      USING HINT = 'Waktu acara sudah lewat. Pilih waktu yang akan datang.';
  END IF;
  SELECT array_agg(DISTINCT b ORDER BY b) INTO v_blocks
  FROM unnest(p_target_blocks) AS b
  WHERE b IS NOT NULL;
  IF EXISTS (
    SELECT 1 FROM unnest(v_blocks) AS b
    WHERE NOT (b = ANY (COALESCE(v_old.target_blocks, ARRAY[]::TEXT[])))
      AND NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_complex_id AND h.block = b)
  ) THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_BLOCK_UNKNOWN'
      USING HINT = 'Blok yang dipilih tidak ada di komplek ini. Muat ulang lalu pilih lagi.';
  END IF;

  IF v_notify AND NOT v_old.is_held THEN
    BEGIN
      PERFORM app.check_rate_limit('announcement_renotify:' || v_complex_id::text, 5, INTERVAL '1 day');
    EXCEPTION WHEN raise_exception THEN
      RAISE EXCEPTION 'ANNOUNCEMENT_NOTIFY_LIMIT'
        USING HINT = 'Notifikasi ulang paling banyak 5 kali per hari. Simpan tanpa mengirim notifikasi lagi.';
    END;
  END IF;

  -- AB-24: teks yang sudah diperiksa dan tidak berubah tidak perlu diperiksa lagi.
  v_sensitive := app.has_sensitive_content(v_title || E'\n' || v_body);
  v_needs_approval := v_sensitive
    AND app.executive_committee_count(v_complex_id) > 1
    AND (v_old.is_held OR (v_title, v_body) IS DISTINCT FROM (v_old.title, v_old.body));
  v_edit := jsonb_build_object(
    'title', v_title, 'body', v_body, 'is_important', COALESCE(p_is_important, FALSE),
    'event_at', p_event_at, 'target_blocks', to_jsonb(v_blocks), 'notify', v_notify
  );
  PERFORM app.cancel_announcement_approvals(v_complex_id, p_announcement_id);

  IF v_old.is_held THEN
    -- Belum pernah dilihat warga: langsung diganti, lalu diajukan ulang atau
    -- terbit bila link/nomornya sudah dibuang.
    UPDATE announcements
    SET title = v_title, body = v_body,
        is_important = COALESCE(p_is_important, FALSE) AND NOT EXISTS (
          SELECT 1 FROM announcements a
          WHERE a.complex_id = v_complex_id AND a.id <> p_announcement_id
            AND a.is_important AND NOT a.is_held AND a.published_at >= app.wib_day_start()
        ),
        event_at = p_event_at, target_blocks = v_blocks, has_sensitive_content = v_sensitive
    WHERE id = p_announcement_id;
    IF NOT v_needs_approval THEN
      PERFORM app.ab24_release_announcement(v_complex_id, p_announcement_id);
    END IF;
  ELSIF NOT v_needs_approval THEN
    v_result := app.apply_announcement_edit(v_complex_id, p_announcement_id, v_edit);
  END IF;

  IF v_needs_approval THEN
    PERFORM app.queue_finance_approval(
      v_complex_id, 'announcement', p_announcement_id::text,
      jsonb_build_object('announcement_id', p_announcement_id, 'title', v_title)
        || CASE WHEN v_old.is_held THEN '{}'::jsonb ELSE jsonb_build_object('edit', v_edit) END,
      format('%s "%s" berisi link atau nomor panjang. Pastikan bukan rekening atau link palsu sebelum tampil ke warga. Isinya: %s',
             CASE WHEN v_old.is_held THEN 'Pengumuman' ELSE 'Perubahan pengumuman' END,
             left(v_title, 60), left(regexp_replace(v_body, '\s+', ' ', 'g'), 300))
    );
  END IF;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id),
    'announcements', 'announcements', p_announcement_id,
    CASE WHEN v_needs_approval THEN 'Ajukan perubahan pengumuman (perlu persetujuan)' ELSE 'Ubah pengumuman' END,
    jsonb_strip_nulls(jsonb_build_object(
      'title', v_old.title, 'body', v_old.body, 'event_at', v_old.event_at,
      'target_blocks', to_jsonb(v_old.target_blocks))),
    jsonb_strip_nulls(jsonb_build_object(
      'title', v_title, 'body', v_body, 'event_at', p_event_at,
      'target_blocks', to_jsonb(v_blocks)))
  );

  RETURN jsonb_build_object(
    'announcement_id', p_announcement_id,
    'needs_approval', v_needs_approval,
    'push_sent', FALSE,
    'important_downgraded', FALSE
  ) || v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.update_announcement(UUID, TEXT, TEXT, BOOLEAN, TIMESTAMPTZ, TEXT[], BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_announcement(UUID, TEXT, TEXT, BOOLEAN, TIMESTAMPTZ, TEXT[], BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Hapus
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.delete_announcement(p_announcement_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old public.announcements%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus aktif yang dapat menghapus pengumuman.';
  END IF;
  PERFORM 1 FROM app.finance_approvals
  WHERE complex_id = v_complex_id AND kind = 'announcement'
    AND target_key = p_announcement_id::text AND status = 'pending'
  FOR UPDATE;
  SELECT * INTO v_old FROM announcements
  WHERE id = p_announcement_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_GONE' USING HINT = 'Pengumuman ini sudah tidak ada.';
  END IF;
  -- Sudah dihapus pengurus lain atau ketukan kedua: hasilnya sama.
  IF v_old.removed_at IS NOT NULL THEN
    RETURN jsonb_build_object('announcement_id', p_announcement_id);
  END IF;

  UPDATE announcements SET removed_at = NOW() WHERE id = p_announcement_id;
  PERFORM app.cancel_announcement_approvals(v_complex_id, p_announcement_id);
  DELETE FROM notification_outbox
  WHERE complex_id = v_complex_id AND status = 'pending'
    AND payload->>'announcement_id' = p_announcement_id::text;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id),
    'announcements', 'announcements', p_announcement_id, 'Hapus pengumuman',
    jsonb_build_object('title', v_old.title, 'body', v_old.body)
  );
  RETURN jsonb_build_object('announcement_id', p_announcement_id);
END;
$$;
REVOKE ALL ON FUNCTION public.delete_announcement(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_announcement(UUID) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0139', 'Pengurus bisa mengubah dan menghapus pengumuman; perubahan berisi link/nomor perlu persetujuan')
ON CONFLICT (version) DO NOTHING;
