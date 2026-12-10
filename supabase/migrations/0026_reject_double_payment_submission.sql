-- 0026_reject_double_payment_submission.sql
-- Tolak bukti bayar ganda untuk bulan yang sama dari HP berbeda.
--
-- Sebelumnya `submit_payment_idempotent` hanya idempotent per
-- client_operation_id (HP yang sama mengirim ulang). Dua anggota rumah yang
-- mengirim bukti untuk bulan yang sama dari dua HP sama-sama tercatat sebagai
-- pembayaran `pending`, sehingga bendahara harus menolak salah satunya.
--
-- Sekarang baris tagihan bulan terpilih dikunci (FOR UPDATE) dan kiriman
-- ditolak dengan ALREADY_SUBMITTED bila semua bulan terpilih sudah
-- `pending_verification` atau `paid`. Kiriman ulang dengan
-- client_operation_id yang sama tetap mengembalikan hasil pertama.
-- Tanda tangan fungsi tidak berubah, jadi GRANT yang ada tetap berlaku.

CREATE OR REPLACE FUNCTION submit_payment_idempotent(
  p_client_operation_id UUID,
  p_house_id UUID,
  p_bank_account_id UUID,
  p_billing_months DATE[],
  p_base_amount_idr BIGINT,
  p_unique_code_idr INTEGER,
  p_total_transfer_idr BIGINT,
  p_proof_url TEXT DEFAULT NULL,
  p_proof_sha256 TEXT DEFAULT NULL,
  p_proof_dhash TEXT DEFAULT NULL,
  p_bank_reference TEXT DEFAULT NULL,
  p_ocr_amount_idr BIGINT DEFAULT NULL,
  p_ocr_date DATE DEFAULT NULL,
  p_ocr_status_keyword TEXT DEFAULT NULL,
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_house RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
  v_unpaid_count INTEGER := 0;
  v_blocked_count INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;

  IF p_total_transfer_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal transfer harus lebih dari Rp0.';
  END IF;

  SELECT id, block, number
  INTO v_house
  FROM houses
  WHERE id = p_house_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM house_members
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND user_id = v_user_id
      AND is_active = TRUE
  ) AND NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE id = p_bank_account_id
      AND complex_id = v_complex_id
      AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening tujuan tidak ditemukan atau tidak aktif.';
  END IF;

  -- Tolak kirim ganda (mis. pemilik & penyewa mengirim dari 2 HP hampir
  -- bersamaan). Baris tagihan bulan terpilih dikunci dulu, jadi kiriman kedua
  -- menunggu kiriman pertama selesai lalu melihat status terbarunya.
  PERFORM 1
  FROM bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months)
  FOR UPDATE;

  SELECT
    count(*) FILTER (WHERE status = 'unpaid'),
    count(*) FILTER (WHERE status IN ('pending_verification', 'paid'))
  INTO v_unpaid_count, v_blocked_count
  FROM bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months);

  -- Semua bulan terpilih sudah menunggu verifikasi / lunas. Bulan tanpa baris
  -- tagihan sama sekali tetap diterima seperti sebelumnya.
  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED'
      USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;

  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM payments
      WHERE complex_id = v_complex_id
        AND proof_sha256 = p_proof_sha256
        AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;

    IF v_is_duplicate_hash THEN
      v_suspicious_reason := 'Foto bukti transfer identik pernah dikirim sebelumnya';
    END IF;
  END IF;

  INSERT INTO payments (
    complex_id,
    house_id,
    submitted_by,
    bank_account_id,
    billing_months,
    base_amount_idr,
    unique_code_idr,
    total_transfer_idr,
    proof_url,
    proof_sha256,
    proof_dhash,
    bank_reference,
    ocr_amount_idr,
    ocr_date,
    ocr_status_keyword,
    is_flagged_suspicious,
    suspicious_reason,
    status
  ) VALUES (
    v_complex_id,
    p_house_id,
    v_user_id,
    p_bank_account_id,
    p_billing_months,
    GREATEST(p_base_amount_idr, 0),
    GREATEST(p_unique_code_idr, 0),
    p_total_transfer_idr,
    nullif(trim(coalesce(p_proof_url, '')), ''),
    nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''),
    nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr,
    p_ocr_date,
    nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_duplicate_hash,
    v_suspicious_reason,
    'pending'
  )
  RETURNING id INTO v_payment_id;

  UPDATE bills
  SET status = 'pending_verification'
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months)
    AND status = 'unpaid';

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload, client_op_id
  ) VALUES (
    v_complex_id,
    'bendahara',
    'iuran',
    'Bukti pembayaran iuran baru',
    format('Rumah %s-%s mengirim bukti transfer Rp%s untuk diverifikasi.', v_house.block, v_house.number, p_total_transfer_idr),
    jsonb_build_object(
      'type', 'payment_submitted',
      'payment_id', v_payment_id,
      'house_id', p_house_id
    ),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object(
    'payment_id', v_payment_id,
    'status', 'pending',
    'is_flagged_suspicious', v_is_duplicate_hash
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result
  );

  RETURN v_result;
END;
$$;
