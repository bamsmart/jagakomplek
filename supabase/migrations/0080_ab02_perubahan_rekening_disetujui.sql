-- 0080_ab02_perubahan_rekening_disetujui.sql
-- AB-02: rekening tujuan iuran tidak bisa lagi diubah atau ditambah sendirian.
--   * Tambah atau ubah rekening menjadi permintaan (bank_account_changes).
--   * Permintaan disetujui pengurus pengelola lain (bukan pengusul). Komplek
--     yang hanya punya satu pengurus pengelola: disetujui otomatis.
--   * Perubahan baru berlaku 24 jam setelah disetujui. Saat disetujui, semua
--     pengurus diberi tahu dan pengumuman otomatis terkirim ke semua warga.
--   * Pengecualian: rekening transfer pertama di komplek dan perubahan label
--     pemegang saja berlaku langsung.
--   * Rekening yang belum berlaku tidak ada di bank_accounts, jadi tidak bisa
--     dipilih untuk pembayaran.

CREATE TABLE IF NOT EXISTS public.bank_account_changes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  bank_account_id UUID REFERENCES public.bank_accounts(id) ON DELETE CASCADE,
  old_bank_name TEXT,
  old_account_number TEXT,
  old_holder_name TEXT,
  new_bank_name TEXT NOT NULL,
  new_account_number TEXT NOT NULL,
  new_holder_name TEXT NOT NULL,
  new_holder_role_label TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'menunggu'
    CHECK (status IN ('menunggu', 'disetujui', 'ditolak', 'dibatalkan', 'berlaku')),
  requested_by UUID NOT NULL REFERENCES public.users(id),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  decided_by UUID REFERENCES public.users(id),
  decided_at TIMESTAMPTZ,
  decision_note TEXT,
  effective_at TIMESTAMPTZ,
  applied_at TIMESTAMPTZ,
  applied_account_id UUID REFERENCES public.bank_accounts(id) ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS bank_account_changes_complex_idx
  ON public.bank_account_changes (complex_id, requested_at DESC);
CREATE INDEX IF NOT EXISTS bank_account_changes_due_idx
  ON public.bank_account_changes (effective_at)
  WHERE status = 'disetujui';
-- Satu permintaan terbuka per rekening.
CREATE UNIQUE INDEX IF NOT EXISTS bank_account_changes_one_open_idx
  ON public.bank_account_changes (bank_account_id)
  WHERE bank_account_id IS NOT NULL AND status IN ('menunggu', 'disetujui');

ALTER TABLE public.bank_account_changes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.bank_account_changes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.bank_account_changes TO authenticated;
DROP POLICY IF EXISTS rls_bank_account_changes_read ON public.bank_account_changes;
CREATE POLICY rls_bank_account_changes_read ON public.bank_account_changes
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

CREATE OR REPLACE FUNCTION app.mask_account(p_number TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE WHEN p_number IS NULL THEN NULL ELSE '...' || right(p_number, 4) END;
$$;

CREATE OR REPLACE FUNCTION app.user_display_name(p_user_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT coalesce((SELECT full_name FROM public.users WHERE id = p_user_id), 'Pengurus');
$$;

-- Menerapkan satu perubahan yang sudah boleh berlaku.
CREATE OR REPLACE FUNCTION app.apply_bank_account_change(p_change_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_change public.bank_account_changes%ROWTYPE;
  v_id UUID;
BEGIN
  SELECT * INTO v_change FROM public.bank_account_changes WHERE id = p_change_id FOR UPDATE;
  IF NOT FOUND OR v_change.status <> 'disetujui' THEN
    RETURN NULL;
  END IF;
  IF v_change.bank_account_id IS NULL THEN
    INSERT INTO public.bank_accounts (
      complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label
    )
    VALUES (
      v_change.complex_id, v_change.requested_by, v_change.new_bank_name, v_change.new_account_number,
      v_change.new_holder_name, v_change.new_holder_role_label
    )
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.bank_accounts
    SET bank_name = v_change.new_bank_name,
        account_number_masked = v_change.new_account_number,
        holder_name = v_change.new_holder_name,
        holder_role_label = v_change.new_holder_role_label
    WHERE id = v_change.bank_account_id AND complex_id = v_change.complex_id
    RETURNING id INTO v_id;
  END IF;
  UPDATE public.bank_account_changes
  SET status = 'berlaku', applied_at = NOW(), applied_account_id = v_id
  WHERE id = p_change_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_change.complex_id, v_change.decided_by, app.user_display_name(v_change.decided_by), 'finance',
          'Perubahan rekening berlaku', 'bank_accounts', v_id,
          jsonb_build_object('bank', v_change.old_bank_name, 'akhiran', right(v_change.old_account_number, 4)),
          jsonb_build_object('bank', v_change.new_bank_name, 'akhiran', right(v_change.new_account_number, 4)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION app.apply_due_bank_account_changes()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  r RECORD;
  v_count INTEGER := 0;
BEGIN
  FOR r IN
    SELECT id FROM public.bank_account_changes
    WHERE status = 'disetujui' AND effective_at <= NOW()
    ORDER BY effective_at
    LIMIT 500
  LOOP
    IF app.apply_bank_account_change(r.id) IS NOT NULL THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;
  RETURN v_count;
END;
$$;

-- Persetujuan: dipanggil oleh RPC approve atau otomatis untuk komplek dengan
-- satu pengurus pengelola.
CREATE OR REPLACE FUNCTION app.approve_bank_account_change_internal(p_change_id UUID, p_approver UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_change public.bank_account_changes%ROWTYPE;
  v_effective TIMESTAMPTZ := NOW() + INTERVAL '24 hours';
  v_old TEXT;
  v_new TEXT;
  v_when TEXT;
BEGIN
  SELECT * INTO v_change FROM public.bank_account_changes WHERE id = p_change_id FOR UPDATE;
  UPDATE public.bank_account_changes
  SET status = 'disetujui', decided_by = p_approver, decided_at = NOW(), effective_at = v_effective
  WHERE id = p_change_id;

  v_new := v_change.new_bank_name || ' ' || app.mask_account(v_change.new_account_number)
           || ' a.n. ' || v_change.new_holder_name;
  v_old := CASE WHEN v_change.old_account_number IS NULL THEN NULL
                ELSE v_change.old_bank_name || ' ' || app.mask_account(v_change.old_account_number) END;
  v_when := to_char(v_effective AT TIME ZONE 'Asia/Jakarta', 'DD-MM-YYYY HH24:MI') || ' WIB';

  PERFORM app.notify_committee(
    v_change.complex_id, ARRAY[p_approver],
    'Perubahan rekening disetujui',
    CASE WHEN v_old IS NULL THEN 'Rekening baru ' || v_new
         ELSE 'Rekening ' || v_old || ' diganti menjadi ' || v_new END
      || '. Berlaku mulai ' || v_when || '. Diajukan ' || app.user_display_name(v_change.requested_by)
      || ', disetujui ' || app.user_display_name(p_approver) || '.',
    jsonb_build_object('type', 'bank_account_change', 'change_id', p_change_id, 'status', 'disetujui')
  );

  INSERT INTO public.announcements (complex_id, title, body, is_important, published_by)
  VALUES (
    v_change.complex_id,
    'Rekening iuran berubah',
    CASE WHEN v_old IS NULL THEN 'Pengurus menambah rekening tujuan iuran: ' || v_new || '.'
         ELSE 'Rekening tujuan iuran ' || v_old || ' diganti menjadi ' || v_new || '.' END
      || ' Berlaku mulai ' || v_when || '. Diajukan ' || app.user_display_name(v_change.requested_by)
      || ' dan disetujui ' || app.user_display_name(p_approver)
      || '. Kalau Anda ragu, tanyakan langsung ke pengurus sebelum mentransfer.',
    TRUE,
    p_approver
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.request_bank_account_change(
  p_bank_account_id UUID,
  p_bank_name TEXT,
  p_account_number TEXT,
  p_holder_name TEXT,
  p_holder_role_label TEXT DEFAULT 'Bendahara'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_account TEXT := regexp_replace(coalesce(p_account_number, ''), '[^0-9]', '', 'g');
  v_bank TEXT := upper(trim(coalesce(p_bank_name, '')));
  v_holder TEXT := trim(coalesce(p_holder_name, ''));
  v_label TEXT := nullif(trim(coalesce(p_holder_role_label, '')), '');
  v_existing public.bank_accounts%ROWTYPE;
  v_change_id UUID;
  v_id UUID;
  v_other_approvers INTEGER;
BEGIN
  PERFORM app.require_real_account();
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah rekening.';
  END IF;
  IF length(v_bank) < 2 OR length(v_holder) < 3 OR length(v_account) NOT BETWEEN 6 AND 20 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT'
      USING HINT = 'Periksa rekening: nama bank, nama pemilik, dan nomor 6 sampai 20 angka.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND account_number_masked = v_account
      AND (p_bank_account_id IS NULL OR id <> p_bank_account_id)
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_ACCOUNT' USING HINT = 'Nomor rekening ini sudah terdaftar.';
  END IF;
  PERFORM app.check_rate_limit('bank_change:' || v_complex_id::text, 5, INTERVAL '1 day');

  IF p_bank_account_id IS NOT NULL THEN
    SELECT * INTO v_existing FROM bank_accounts
    WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_cash_register = FALSE
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM bank_account_changes
      WHERE bank_account_id = p_bank_account_id AND status IN ('menunggu', 'disetujui')
    ) THEN
      RAISE EXCEPTION 'CHANGE_PENDING'
        USING HINT = 'Rekening ini sudah punya perubahan yang menunggu. Batalkan atau selesaikan dulu.';
    END IF;
    -- Hanya label pemegang yang berubah: langsung berlaku.
    IF v_existing.bank_name = v_bank AND v_existing.account_number_masked = v_account
       AND v_existing.holder_name = v_holder THEN
      UPDATE bank_accounts SET holder_role_label = coalesce(v_label, holder_role_label)
      WHERE id = p_bank_account_id;
      RETURN jsonb_build_object('status', 'berlaku', 'bank_account_id', p_bank_account_id);
    END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE
  ) THEN
    -- Rekening transfer pertama di komplek: belum ada yang bisa dialihkan.
    INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
    VALUES (v_complex_id, v_user_id, v_bank, v_account, v_holder, coalesce(v_label, 'Bendahara'))
    RETURNING id INTO v_id;
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, v_user_id, app.user_display_name(v_user_id), 'finance', 'Tambah rekening',
            'bank_accounts', v_id, jsonb_build_object('bank', v_bank, 'akhiran', right(v_account, 4)));
    RETURN jsonb_build_object('status', 'berlaku', 'bank_account_id', v_id);
  END IF;

  INSERT INTO bank_account_changes (
    complex_id, bank_account_id, old_bank_name, old_account_number, old_holder_name,
    new_bank_name, new_account_number, new_holder_name, new_holder_role_label, requested_by
  )
  VALUES (
    v_complex_id, p_bank_account_id, v_existing.bank_name, v_existing.account_number_masked, v_existing.holder_name,
    v_bank, v_account, v_holder,
    coalesce(v_label, v_existing.holder_role_label, 'Bendahara'), v_user_id
  )
  RETURNING id INTO v_change_id;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, app.user_display_name(v_user_id), 'finance',
          CASE WHEN p_bank_account_id IS NULL THEN 'Ajukan rekening baru' ELSE 'Ajukan ubah rekening' END,
          'bank_account_changes', v_change_id,
          CASE WHEN p_bank_account_id IS NULL THEN NULL
               ELSE jsonb_build_object('bank', v_existing.bank_name, 'akhiran', right(v_existing.account_number_masked, 4)) END,
          jsonb_build_object('bank', v_bank, 'akhiran', right(v_account, 4)));

  SELECT count(DISTINCT ct.user_id) INTO v_other_approvers
  FROM committee_terms ct
  JOIN committee_roles cr ON cr.id = ct.role_id
  JOIN users u ON u.id = ct.user_id AND u.is_active = TRUE
  WHERE ct.complex_id = v_complex_id
    AND ct.is_active = TRUE
    AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    AND cr.code = ANY(app.executive_role_codes(v_complex_id))
    AND ct.user_id <> v_user_id;

  IF v_other_approvers = 0 THEN
    -- Satu-satunya pengurus pengelola: tetap ada masa tunggu dan pengumuman.
    PERFORM app.approve_bank_account_change_internal(v_change_id, v_user_id);
    RETURN jsonb_build_object(
      'status', 'disetujui', 'change_id', v_change_id,
      'effective_at', (SELECT effective_at FROM bank_account_changes WHERE id = v_change_id));
  END IF;

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Perubahan rekening perlu persetujuan',
    app.user_display_name(v_user_id)
      || CASE WHEN p_bank_account_id IS NULL THEN ' mengajukan rekening baru '
              ELSE ' mengajukan ganti rekening ' || v_existing.bank_name || ' '
                   || app.mask_account(v_existing.account_number_masked) || ' menjadi ' END
      || v_bank || ' ' || app.mask_account(v_account) || ' a.n. ' || v_holder
      || '. Periksa dan setujui di menu rekening kalau benar.',
    jsonb_build_object('type', 'bank_account_change', 'change_id', v_change_id, 'status', 'menunggu')
  );
  RETURN jsonb_build_object('status', 'menunggu', 'change_id', v_change_id);
END;
$$;

-- upsert_bank_account tetap ada untuk aplikasi lama: sekarang mengajukan
-- perubahan. Mengembalikan id rekening bila langsung berlaku, NULL bila
-- menunggu persetujuan atau masa tunggu.
CREATE OR REPLACE FUNCTION public.upsert_bank_account(
  p_bank_account_id UUID,
  p_bank_name TEXT,
  p_account_number TEXT,
  p_holder_name TEXT,
  p_holder_role_label TEXT DEFAULT 'Bendahara'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_res JSONB;
BEGIN
  v_res := public.request_bank_account_change(
    p_bank_account_id, p_bank_name, p_account_number, p_holder_name, p_holder_role_label);
  RETURN nullif(v_res ->> 'bank_account_id', '')::uuid;
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_bank_account_change(
  p_change_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_change bank_account_changes%ROWTYPE;
BEGIN
  PERFORM app.require_real_account();
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa menyetujui rekening.';
  END IF;
  SELECT * INTO v_change FROM bank_account_changes
  WHERE id = p_change_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Permintaan tidak ditemukan.';
  END IF;
  IF v_change.status <> 'menunggu' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Permintaan ini sudah diputuskan.';
  END IF;
  IF v_change.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SAME_OFFICER'
      USING HINT = 'Perubahan rekening harus disetujui pengurus lain, bukan pengusulnya.';
  END IF;

  IF coalesce(p_approve, FALSE) THEN
    PERFORM app.approve_bank_account_change_internal(p_change_id, v_user_id);
  ELSE
    UPDATE bank_account_changes
    SET status = 'ditolak', decided_by = v_user_id, decided_at = NOW(),
        decision_note = nullif(trim(coalesce(p_note, '')), '')
    WHERE id = p_change_id;
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id],
      'Perubahan rekening ditolak',
      app.user_display_name(v_user_id) || ' menolak perubahan rekening ke '
        || v_change.new_bank_name || ' ' || app.mask_account(v_change.new_account_number) || '.',
      jsonb_build_object('type', 'bank_account_change', 'change_id', p_change_id, 'status', 'ditolak')
    );
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.user_display_name(v_user_id), 'finance',
          CASE WHEN coalesce(p_approve, FALSE) THEN 'Setujui perubahan rekening' ELSE 'Tolak perubahan rekening' END,
          'bank_account_changes', p_change_id,
          jsonb_build_object('bank', v_change.new_bank_name, 'akhiran', right(v_change.new_account_number, 4)));

  RETURN jsonb_build_object(
    'status', CASE WHEN coalesce(p_approve, FALSE) THEN 'disetujui' ELSE 'ditolak' END,
    'change_id', p_change_id,
    'effective_at', (SELECT effective_at FROM bank_account_changes WHERE id = p_change_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_bank_account_change(p_change_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_change bank_account_changes%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT * INTO v_change FROM bank_account_changes
  WHERE id = p_change_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Permintaan tidak ditemukan.';
  END IF;
  IF v_change.status NOT IN ('menunggu', 'disetujui') THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Permintaan ini sudah selesai.';
  END IF;
  -- Siapa pun pengurus pengelola boleh membatalkan perubahan yang belum berlaku.
  UPDATE bank_account_changes
  SET status = 'dibatalkan', decided_by = coalesce(decided_by, v_user_id), decided_at = NOW(),
      decision_note = 'Dibatalkan oleh ' || app.user_display_name(v_user_id)
  WHERE id = p_change_id;
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Perubahan rekening dibatalkan',
    app.user_display_name(v_user_id) || ' membatalkan perubahan rekening ke '
      || v_change.new_bank_name || ' ' || app.mask_account(v_change.new_account_number) || '.',
    jsonb_build_object('type', 'bank_account_change', 'change_id', p_change_id, 'status', 'dibatalkan')
  );
  IF v_change.status = 'disetujui' THEN
    INSERT INTO announcements (complex_id, title, body, is_important, published_by)
    VALUES (v_complex_id, 'Perubahan rekening iuran dibatalkan',
            'Perubahan rekening ke ' || v_change.new_bank_name || ' '
              || app.mask_account(v_change.new_account_number)
              || ' dibatalkan. Tetap transfer ke rekening yang lama.',
            TRUE, v_user_id);
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, v_user_id, app.user_display_name(v_user_id), 'finance',
          'Batalkan perubahan rekening', 'bank_account_changes', p_change_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.list_bank_account_changes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.requested_at DESC)
    FROM (
      SELECT c.id, c.bank_account_id, c.status,
             c.old_bank_name, app.mask_account(c.old_account_number) AS old_account_masked,
             c.old_holder_name,
             c.new_bank_name, c.new_account_number, c.new_holder_name, c.new_holder_role_label,
             app.user_display_name(c.requested_by) AS requested_by_name,
             c.requested_by = v_user_id AS requested_by_me,
             CASE WHEN c.decided_by IS NULL THEN NULL ELSE app.user_display_name(c.decided_by) END AS decided_by_name,
             c.requested_at, c.decided_at, c.effective_at, c.applied_at, c.decision_note
      FROM bank_account_changes c
      WHERE c.complex_id = v_complex_id
        AND (c.status IN ('menunggu', 'disetujui') OR c.requested_at > NOW() - INTERVAL '30 days')
      ORDER BY c.requested_at DESC
      LIMIT 30
    ) x
  ), '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION app.mask_account(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.user_display_name(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.apply_bank_account_change(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.apply_due_bank_account_changes() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.approve_bank_account_change_internal(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.apply_due_bank_account_changes() TO service_role;

REVOKE ALL ON FUNCTION public.request_bank_account_change(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.upsert_bank_account(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decide_bank_account_change(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_bank_account_change(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_bank_account_changes() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_bank_account_change(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_bank_account(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.decide_bank_account_change(UUID, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_bank_account_change(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_bank_account_changes() TO authenticated;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-apply-bank-account-changes',
      '*/10 * * * *',
      $cron$SELECT app.apply_due_bank_account_changes();$cron$
    );
  ELSE
    RAISE WARNING 'AB-02: pg_cron tidak ada; jadwalkan app.apply_due_bank_account_changes() tiap 10 menit.';
  END IF;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0080', 'AB-02: tambah/ubah rekening iuran lewat permintaan, persetujuan pengurus lain, masa tunggu 24 jam, notifikasi dan pengumuman otomatis')
ON CONFLICT (version) DO NOTHING;
