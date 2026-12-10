-- 0020_onboarding_readiness.sql
-- Onboarding Tahap 4: kartu "Kesiapan komplek" (keputusan Bams, 10 Des 2026).
--   * Statusnya dihitung di server (get_complex_readiness), jadi semua HP pengurus
--     melihat hal yang sama.
--   * Penyimpanan setup yang sebelumnya hanya di HP: ubah/tambah rekening, saldo awal,
--     info komplek (CCTV, grup WA, nomor penting), dan item opsional yang dilewati.

ALTER TABLE complexes
  ADD COLUMN IF NOT EXISTS setup_dismissed TEXT[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS resident_link_shared_at TIMESTAMPTZ;

-- ---------------------------------------------------------------------------
-- 1. Rekening
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION upsert_bank_account(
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
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_account TEXT := regexp_replace(coalesce(p_account_number, ''), '[^0-9]', '', 'g');
  v_id UUID;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau bendahara yang bisa mengubah rekening.';
  END IF;
  IF length(trim(coalesce(p_bank_name, ''))) < 2 OR length(trim(coalesce(p_holder_name, ''))) < 3
     OR length(v_account) NOT BETWEEN 6 AND 20 THEN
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

  IF p_bank_account_id IS NULL THEN
    INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
    VALUES (v_complex_id, v_user_id, upper(trim(p_bank_name)), v_account, trim(p_holder_name),
            coalesce(nullif(trim(p_holder_role_label), ''), 'Bendahara'))
    RETURNING id INTO v_id;
  ELSE
    UPDATE bank_accounts
    SET bank_name = upper(trim(p_bank_name)), account_number_masked = v_account,
        holder_name = trim(p_holder_name),
        holder_role_label = coalesce(nullif(trim(p_holder_role_label), ''), holder_role_label)
    WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_cash_register = FALSE
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
    END IF;
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'finance',
          CASE WHEN p_bank_account_id IS NULL THEN 'Tambah rekening' ELSE 'Ubah rekening' END,
          'bank_accounts', v_id,
          jsonb_build_object('bank', upper(trim(p_bank_name)), 'akhiran', right(v_account, 4)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION deactivate_bank_account(p_bank_account_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE
      AND id <> p_bank_account_id
  ) THEN
    RAISE EXCEPTION 'LAST_ACCOUNT'
      USING HINT = 'Ini satu-satunya rekening tujuan transfer. Tambah rekening lain dulu.';
  END IF;
  UPDATE bank_accounts SET is_active = FALSE
  WHERE id = p_bank_account_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'finance', 'Nonaktifkan rekening',
          'bank_accounts', p_bank_account_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Saldo awal
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_opening_balance(
  p_bank_account_id UUID,
  p_amount_idr BIGINT,
  p_balance_date DATE DEFAULT NULL,
  p_is_estimated BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_date DATE := coalesce(p_balance_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_id UUID;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau bendahara yang bisa mengisi saldo awal.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 OR p_amount_idr > 100000000000 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi saldo 0 atau lebih.';
  END IF;
  IF v_date > (NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_DATE' USING HINT = 'Tanggal saldo tidak boleh di masa depan.';
  END IF;
  IF EXISTS (SELECT 1 FROM opening_balances WHERE bank_account_id = p_bank_account_id AND is_locked = TRUE) THEN
    RAISE EXCEPTION 'BALANCE_LOCKED' USING HINT = 'Saldo awal sudah dikunci dan tidak bisa diubah.';
  END IF;

  INSERT INTO opening_balances (complex_id, bank_account_id, balance_date, amount_idr, is_estimated, confirmed_by, confirmed_at)
  VALUES (v_complex_id, p_bank_account_id, v_date, p_amount_idr, coalesce(p_is_estimated, FALSE), v_user_id, NOW())
  ON CONFLICT (bank_account_id) DO UPDATE
  SET balance_date = EXCLUDED.balance_date, amount_idr = EXCLUDED.amount_idr,
      is_estimated = EXCLUDED.is_estimated, confirmed_by = EXCLUDED.confirmed_by, confirmed_at = NOW()
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'finance', 'Isi saldo awal', 'opening_balances', v_id,
          jsonb_build_object('rupiah', p_amount_idr, 'perkiraan', coalesce(p_is_estimated, FALSE)));
  RETURN v_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Info komplek (CCTV, grup WA, sosmed, nomor penting)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION upsert_complex_link(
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
  v_target TEXT := trim(coalesce(p_target_value, ''));
  v_id UUID;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_category NOT IN ('cctv', 'whatsapp', 'sosmed', 'emergency_number') THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Pilih jenis info: CCTV, grup WhatsApp, sosmed, atau nomor penting.';
  END IF;
  IF length(trim(coalesce(p_title, ''))) < 2 OR length(trim(p_title)) > 60 THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Isi judul, misalnya Grup WA Warga.';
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
    UPDATE links
    SET category = p_category, title = trim(p_title),
        subtitle = nullif(trim(coalesce(p_subtitle, '')), ''), target_value = v_target
    WHERE id = p_link_id AND complex_id = v_complex_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND';
    END IF;
  END IF;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delete_complex_link(p_link_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  DELETE FROM links WHERE id = p_link_id AND complex_id = v_complex_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Item opsional yang dilewati & link warga yang sudah dibagikan
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_setup_item_dismissed(p_item TEXT, p_dismissed BOOLEAN DEFAULT TRUE)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  -- Hanya item opsional yang boleh dilewati; item wajib selesai dari datanya.
  IF p_item NOT IN ('tunggakan_lama', 'info_komplek', 'aturan_poin', 'impor_excel') THEN
    RAISE EXCEPTION 'INVALID_SETUP_ITEM' USING HINT = 'Item ini wajib dan tidak bisa dilewati.';
  END IF;
  UPDATE complexes
  SET setup_dismissed = CASE
        WHEN coalesce(p_dismissed, TRUE) THEN
          (SELECT array_agg(DISTINCT x) FROM unnest(array_append(setup_dismissed, p_item)) x)
        ELSE array_remove(setup_dismissed, p_item)
      END
  WHERE id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION mark_resident_link_shared()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  UPDATE complexes SET resident_link_shared_at = coalesce(resident_link_shared_at, NOW())
  WHERE id = v_complex_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Status kesiapan, dihitung dari data server
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION get_complex_readiness()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_complex RECORD;
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(
    v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT setup_dismissed, resident_link_shared_at INTO v_complex FROM complexes WHERE id = v_complex_id;

  RETURN jsonb_build_object(
    'pengurus_bergabung', (
      SELECT count(DISTINCT ct.user_id) > 1 FROM committee_terms ct
      WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= v_today)),
    'hp_satpam_aktif', (
      EXISTS (SELECT 1 FROM pos_devices WHERE complex_id = v_complex_id AND is_active = TRUE)
      OR EXISTS (
        SELECT 1 FROM devices d JOIN guards g ON g.user_id = d.user_id AND g.complex_id = d.complex_id
        WHERE d.complex_id = v_complex_id AND d.is_active = TRUE AND d.is_post_shared = FALSE
          AND g.is_active = TRUE)),
    'satpam_terdaftar', EXISTS (SELECT 1 FROM guards WHERE complex_id = v_complex_id AND is_active = TRUE),
    'titik_patroli', EXISTS (SELECT 1 FROM checkpoints WHERE complex_id = v_complex_id AND is_active = TRUE),
    'jadwal_shift', EXISTS (
      SELECT 1 FROM shift_assignments
      WHERE complex_id = v_complex_id AND is_published = TRUE AND shift_date >= v_today AND guard_id IS NOT NULL),
    'masuk_shift_pertama', EXISTS (SELECT 1 FROM attendance WHERE complex_id = v_complex_id),
    'rekening', EXISTS (
      SELECT 1 FROM bank_accounts WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE),
    'saldo_awal', EXISTS (SELECT 1 FROM opening_balances WHERE complex_id = v_complex_id),
    'link_warga_dibagikan', v_complex.resident_link_shared_at IS NOT NULL
      OR EXISTS (SELECT 1 FROM registration_requests WHERE complex_id = v_complex_id),
    'warga_pertama_disetujui', EXISTS (
      SELECT 1 FROM registration_requests rr
      WHERE rr.complex_id = v_complex_id AND rr.status = 'approved'
        AND NOT EXISTS (
          SELECT 1 FROM committee_terms ct WHERE ct.user_id = rr.user_id AND ct.is_active = TRUE)),
    'info_komplek', EXISTS (SELECT 1 FROM links WHERE complex_id = v_complex_id),
    'dismissed', to_jsonb(coalesce(v_complex.setup_dismissed, '{}'::TEXT[]))
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Hak akses
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION upsert_bank_account(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION deactivate_bank_account(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION set_opening_balance(UUID, BIGINT, DATE, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION upsert_complex_link(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION delete_complex_link(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION set_setup_item_dismissed(TEXT, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION mark_resident_link_shared() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION get_complex_readiness() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION upsert_bank_account(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION deactivate_bank_account(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION set_opening_balance(UUID, BIGINT, DATE, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION upsert_complex_link(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION delete_complex_link(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION set_setup_item_dismissed(TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION mark_resident_link_shared() TO authenticated;
GRANT EXECUTE ON FUNCTION get_complex_readiness() TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0020', 'Kesiapan komplek: status dari server, rekening, saldo awal, info komplek, item opsional dilewati')
ON CONFLICT (version) DO NOTHING;
