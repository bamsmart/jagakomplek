-- 0017_onboarding_create_complex_v2.sql
-- Onboarding Tahap 1 (keputusan Bams, 10 Des 2026):
--   * Ketua wajib punya rumah di komplek: blok, nomor, dan status (dihuni / disewa)
--     disimpan saat komplek dibuat, beserta keanggotaan rumahnya.
--   * Rekening tujuan transfer wajib diisi saat komplek dibuat.
--   * Iuran berlaku mulai bulan berjalan; tagihan bulan ini untuk rumah ketua langsung terbit.
--   * Idempoten: kirim ulang dengan p_client_op_id yang sama mengembalikan komplek yang sama,
--     bukan membuat komplek kedua (mis. respons hilang karena sinyal putus).

ALTER TABLE complexes ADD COLUMN IF NOT EXISTS creation_op_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS complexes_creator_op_uidx
  ON complexes (created_by_auth_uid, creation_op_id)
  WHERE creation_op_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 1. Tagihan satu rumah untuk satu bulan (aturan sama dengan job_generate_monthly_bills,
--    aman dipanggil ulang dan tidak dobel dengan cron tanggal 1).
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION issue_house_bills_for_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_month DATE := date_trunc('month', p_month)::date;
  v_inserted INTEGER := 0;
BEGIN
  WITH house AS (
    SELECT h.id, h.complex_id
    FROM houses h
    WHERE h.id = p_house_id
      AND h.status IN ('occupied', 'rented')
      AND h.merged_into_house_id IS NULL
  ),
  active_rates AS (
    SELECT DISTINCT ON (fr.component_id)
      fr.component_id,
      fr.amount_idr,
      fc.name AS component_name
    FROM fee_rates fr
    JOIN fee_components fc ON fc.id = fr.component_id
    JOIN house ON house.complex_id = fr.complex_id
    WHERE fr.effective_month <= v_month
      AND fc.is_routine = TRUE
      AND fc.is_active = TRUE
    ORDER BY fr.component_id, fr.effective_month DESC
  ),
  inserted_rows AS (
    INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
    SELECT house.complex_id, house.id, v_month, ar.component_id, ar.component_name, ar.amount_idr, 'unpaid'
    FROM house
    CROSS JOIN active_rates ar
    WHERE ar.amount_idr > 0
      AND NOT EXISTS (
        SELECT 1 FROM bills b
        WHERE b.house_id = house.id
          AND b.component_id = ar.component_id
          AND b.billing_month = v_month
      )
    ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO v_inserted FROM inserted_rows;
  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION issue_house_bills_for_month(UUID, DATE) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. create_complex_v2: komplek + rumah ketua + rekening + tagihan bulan berjalan.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION create_complex_v2(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT,
  p_house_block TEXT,
  p_house_number TEXT,
  p_house_status TEXT,
  p_bank_name TEXT,
  p_bank_account_number TEXT,
  p_bank_account_holder TEXT,
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000,
  p_client_op_id TEXT DEFAULT NULL
)
RETURNS TABLE (complex_id UUID, join_code TEXT, founder_user_id UUID, house_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_sub TEXT := app.current_sub();
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_house_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT := regexp_replace(coalesce(p_founder_phone, ''), '[^0-9+]', '', 'g');
  v_account TEXT := regexp_replace(coalesce(p_bank_account_number, ''), '[^0-9]', '', 'g');
  v_op TEXT := nullif(trim(coalesce(p_client_op_id, '')), '');
  v_existing RECORD;
  v_complex_id UUID;
  v_code TEXT;
  v_user_id UUID;
  v_house_id UUID;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan Google dulu.';
  END IF;

  -- Kirim ulang dengan kunci yang sama: kembalikan komplek yang sudah dibuat.
  IF v_op IS NOT NULL THEN
    SELECT c.id, c.join_code INTO v_existing
    FROM complexes c
    WHERE c.created_by_auth_uid = v_sub AND c.creation_op_id = v_op;
    IF FOUND THEN
      RETURN QUERY
        SELECT v_existing.id, v_existing.join_code, u.id,
               (SELECT hm.house_id FROM house_members hm
                WHERE hm.user_id = u.id AND hm.is_active = TRUE
                ORDER BY hm.created_at LIMIT 1)
        FROM users u
        WHERE u.complex_id = v_existing.id AND u.auth_uid = v_sub
        LIMIT 1;
      RETURN;
    END IF;
  END IF;

  IF length(trim(coalesce(p_founder_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama lengkap Anda.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 9 THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_block = '' OR v_number = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah Anda.';
  END IF;
  IF p_house_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;
  IF length(trim(coalesce(p_bank_name, ''))) < 2 OR length(trim(coalesce(p_bank_account_holder, ''))) < 2 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT' USING HINT = 'Isi nama bank dan nama pemilik rekening.';
  END IF;
  IF length(v_account) NOT BETWEEN 6 AND 20 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT' USING HINT = 'Nomor rekening harus 6 sampai 20 angka.';
  END IF;

  -- Inti komplek (jabatan, konfigurasi, shift bawaan, komponen iuran, akun ketua) tetap
  -- dibuat oleh create_complex() supaya aturan validasi & batas harian tidak bercabang.
  SELECT c.complex_id, c.join_code, c.founder_user_id
  INTO v_complex_id, v_code, v_user_id
  FROM create_complex(p_complex_name, p_founder_name, v_phone, p_security_fee_idr, p_cleaning_fee_idr) c;

  UPDATE complexes SET creation_op_id = v_op WHERE id = v_complex_id;

  -- Keputusan 2: iuran berlaku mulai bulan berjalan.
  UPDATE fee_rates SET effective_month = v_this_month
  WHERE complex_id = v_complex_id AND effective_month > v_this_month;

  -- Keputusan 4: rumah ketua (kode unik transfer 1, karena rumah pertama).
  INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
  VALUES (v_complex_id, v_block, v_number, v_block, 1, p_house_status)
  RETURNING id INTO v_house_id;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_complex_id, v_house_id, v_user_id, 'owner', v_user_id, NOW());

  -- Keputusan 1: rekening tujuan wajib sejak awal (nomor lengkap, warga perlu untuk transfer).
  INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
  VALUES (v_complex_id, v_user_id, trim(p_bank_name), v_account, trim(p_bank_account_holder), 'Ketua');

  PERFORM issue_house_bills_for_month(v_house_id, v_this_month);

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, trim(p_founder_name), 'setup', 'Rumah ketua & rekening tujuan', 'houses', v_house_id,
          jsonb_build_object('house', v_block || '-' || v_number, 'status', p_house_status, 'bank', trim(p_bank_name)));

  RETURN QUERY SELECT v_complex_id, v_code, v_user_id, v_house_id;
END;
$$;

REVOKE ALL ON FUNCTION create_complex_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION create_complex_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0017', 'create_complex_v2: rumah ketua, rekening wajib, iuran mulai bulan berjalan, idempoten')
ON CONFLICT (version) DO NOTHING;
