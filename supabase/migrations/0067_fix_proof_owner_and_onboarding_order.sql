-- Migration 0067: perbaikan baseline sebelum F-11.
--   1. submit_payment_idempotent: cek pemilik file bukti hanya lewat
--      storage.objects.owner_id (teks, = sub Firebase). Cabang lama memanggil
--      auth.uid(), yang memaksa sub menjadi UUID; sub Firebase bukan UUID
--      sehingga panggilan bisa gagal di server sungguhan. Kolom `owner`
--      (UUID, usang) juga tidak lagi dibaca.
--   2. get_my_onboarding_state: pengajuan `pending` selalu didahulukan,
--      supaya pengajuan ulang tidak tertutup pengajuan lama yang ditolak
--      ketika waktu pembuatannya sama.

CREATE OR REPLACE FUNCTION public.submit_payment_idempotent(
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
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW(),
  p_proof_check_score SMALLINT DEFAULT NULL,
  p_proof_check_verdict TEXT DEFAULT NULL,
  p_proof_check_reasons TEXT[] DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_sub TEXT := app.current_sub();
  v_existing JSONB;
  v_house RECORD;
  v_clean_proof TEXT := nullif(trim(coalesce(p_proof_url, '')), '');
  v_storage_obj RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_reasons TEXT[] := ARRAY[]::TEXT[];
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
  v_unpaid_count INTEGER := 0;
  v_blocked_count INTEGER := 0;
  v_is_suspicious BOOLEAN := FALSE;
  v_exceeded_month DATE;
  v_client_hint JSONB := NULL;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;

  IF p_proof_check_verdict = 'not_receipt' THEN
    RAISE EXCEPTION 'PROOF_NOT_RECEIPT'
      USING HINT = 'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.';
  END IF;

  SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND operation_type = 'submit_payment'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  IF p_total_transfer_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal transfer harus lebih dari Rp0.';
  END IF;

  SELECT id, block, number INTO v_house FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.house_members
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND user_id = v_user_id AND is_active = TRUE
  ) AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening tujuan tidak ditemukan atau tidak aktif.';
  END IF;

  -- Validate storage object path & ownership when a proof path is supplied.
  IF v_clean_proof IS NOT NULL THEN
    IF v_clean_proof ~* '^[a-z][a-z0-9+.-]*://'
       OR v_clean_proof LIKE '/%'
       OR v_clean_proof LIKE '%\\%'
       OR position('..' in v_clean_proof) > 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_URL'
        USING HINT = 'Path bukti transfer tidak valid.';
    END IF;

    IF split_part(v_clean_proof, '/', 1) <> v_complex_id::text
       OR (
         split_part(v_clean_proof, '/', 2) <> v_user_id::text
         AND split_part(v_clean_proof, '/', 2) <> p_house_id::text
       )
       OR length(split_part(v_clean_proof, '/', 3)) = 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_PATH'
        USING HINT = 'Path bukti transfer harus berada di folder komplek dan rumah/akun Anda.';
    END IF;

    IF to_regclass('storage.objects') IS NOT NULL THEN
      SELECT o.id, o.owner_id
      INTO v_storage_obj
      FROM storage.objects o
      WHERE o.bucket_id = 'payment-proofs'
        AND o.name = v_clean_proof
      LIMIT 1;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'PROOF_NOT_FOUND'
          USING HINT = 'File bukti transfer belum ditemukan di penyimpanan server.';
      END IF;

      IF v_storage_obj.owner_id IS NOT NULL
         AND v_sub IS NOT NULL
         AND v_storage_obj.owner_id <> v_sub THEN
        RAISE EXCEPTION 'PROOF_OWNER_MISMATCH'
          USING HINT = 'File bukti transfer bukan milik akun Anda.';
      END IF;
    END IF;
  END IF;

  PERFORM 1 FROM public.bills
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months)
  FOR UPDATE;

  SELECT count(*) FILTER (WHERE status = 'unpaid'),
         count(*) FILTER (WHERE status IN ('pending_verification', 'paid'))
  INTO v_unpaid_count, v_blocked_count
  FROM public.bills WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months);
  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED' USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;

  SELECT m INTO v_exceeded_month FROM unnest(p_billing_months) AS m
  WHERE EXISTS (
    SELECT 1 FROM public.bills b WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m AND b.status = 'unpaid'
  ) AND (
    SELECT count(*) FROM public.payments p
    WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected' AND m = ANY(p.billing_months)
  ) >= 3 LIMIT 1;
  IF v_exceeded_month IS NOT NULL THEN
    RAISE EXCEPTION 'REVISION_LIMIT_REACHED'
      USING HINT = format('Batas maksimal 3x perbaikan bukti untuk bulan %s telah tercapai. Hubungi bendahara atau ketua.', to_char(v_exceeded_month, 'YYYY-MM'));
  END IF;

  -- Server-side checks run independently and cannot be bypassed by client verdict.
  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments WHERE complex_id = v_complex_id AND proof_sha256 = p_proof_sha256 AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;
    IF v_is_duplicate_hash THEN
      v_reasons := array_append(v_reasons, 'Foto bukti transfer identik pernah dikirim sebelumnya');
    END IF;
  END IF;

  IF p_ocr_amount_idr IS NOT NULL AND p_ocr_amount_idr <> p_total_transfer_idr THEN
    v_reasons := array_append(
      v_reasons,
      format('Nominal terbaca (Rp%s) berbeda dengan jumlah transfer (Rp%s)', p_ocr_amount_idr, p_total_transfer_idr)
    );
  END IF;

  IF p_proof_check_verdict = 'unknown' THEN
    v_reasons := array_append(
      v_reasons,
      'Perkiraan aplikasi perlu konfirmasi (skor: ' || COALESCE(p_proof_check_score, 0)::text || ')'
    );
  END IF;

  v_is_suspicious := COALESCE(array_length(v_reasons, 1), 0) > 0;
  IF v_is_suspicious THEN
    v_suspicious_reason := array_to_string(v_reasons, '; ');
  END IF;

  IF p_proof_check_verdict IS NOT NULL OR p_proof_check_score IS NOT NULL OR p_proof_check_reasons IS NOT NULL THEN
    v_client_hint := jsonb_build_object(
      'verdict', p_proof_check_verdict,
      'score', p_proof_check_score,
      'reasons', COALESCE(to_jsonb(p_proof_check_reasons), '[]'::jsonb),
      'unverified_client_estimate', TRUE,
      'label', 'Perkiraan aplikasi (belum terverifikasi bank)'
    );
  END IF;

  INSERT INTO public.payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    proof_url, proof_sha256, proof_dhash, bank_reference, ocr_amount_idr, ocr_date, ocr_status_keyword,
    is_flagged_suspicious, suspicious_reason, proof_check_score, proof_check_verdict, proof_check_reasons,
    client_hint, status
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, p_bank_account_id, p_billing_months,
    GREATEST(p_base_amount_idr, 0), GREATEST(p_unique_code_idr, 0), p_total_transfer_idr,
    v_clean_proof, nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''), nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr, p_ocr_date, nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_suspicious, v_suspicious_reason, p_proof_check_score, p_proof_check_verdict, p_proof_check_reasons,
    v_client_hint, 'pending'
  )
  RETURNING id INTO v_payment_id;

  UPDATE public.bills SET status = 'pending_verification'
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months) AND status = 'unpaid';

  INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload, client_op_id)
  VALUES (
    v_complex_id, 'bendahara', 'iuran', 'Bukti pembayaran iuran baru',
    format('Rumah %s-%s mengirim bukti transfer Rp%s untuk diverifikasi.', v_house.block, v_house.number, p_total_transfer_idr),
    jsonb_build_object('type', 'payment_submitted', 'payment_id', v_payment_id, 'house_id', p_house_id),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object('payment_id', v_payment_id, 'status', 'pending', 'is_flagged_suspicious', v_is_suspicious);

  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result);

  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_my_onboarding_state()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_user public.users%ROWTYPE;
  v_req public.registration_requests%ROWTYPE;
  v_complex RECORD;
  v_has_house BOOLEAN := FALSE;
  v_missing JSONB := '[]'::jsonb;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_complex_id := COALESCE(public.current_user_complex_id(), app.current_registration_complex_id());
  v_user_id := COALESCE(public.current_app_user_id(), app.current_identity_user_id(v_complex_id));

  IF v_user_id IS NULL THEN
    RETURN jsonb_build_object('registration', NULL, 'profile_completed', FALSE, 'missing', '[]'::jsonb);
  END IF;

  SELECT * INTO v_user FROM public.users WHERE id = v_user_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('registration', NULL, 'profile_completed', FALSE, 'missing', '[]'::jsonb);
  END IF;

  SELECT * INTO v_req
  FROM public.registration_requests
  WHERE user_id = v_user.id
    AND complex_id = v_user.complex_id
    AND status IN ('pending', 'rejected', 'approved')
  ORDER BY CASE status WHEN 'pending' THEN 0 ELSE 1 END, created_at DESC
  LIMIT 1;

  IF v_req.id IS NOT NULL THEN
    SELECT id, name, join_code INTO v_complex
    FROM public.complexes
    WHERE id = v_req.complex_id;
  END IF;

  v_has_house := EXISTS (
    SELECT 1 FROM public.house_members hm WHERE hm.user_id = v_user.id AND hm.is_active = TRUE
  );

  IF length(trim(coalesce(v_user.full_name, ''))) < 3 THEN
    v_missing := v_missing || '["full_name"]'::jsonb;
  END IF;
  IF coalesce(v_user.phone, '') !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    v_missing := v_missing || '["phone"]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'registration', CASE WHEN v_req.id IS NULL THEN NULL ELSE jsonb_build_object(
      'request_id', v_req.id,
      'status', v_req.status,
      'complex_id', v_req.complex_id,
      'complex_name', v_complex.name,
      'join_code', v_complex.join_code,
      'block', v_req.proposed_block,
      'number', v_req.proposed_number,
      'member_type', v_req.member_type,
      'house_status', v_req.house_status,
      'rejection_note', v_req.rejection_note,
      'owner_conflict', v_req.owner_conflict,
      'submitted_at', v_req.created_at,
      'reviewed_at', v_req.reviewed_at
    ) END,
    'is_approved', v_user.is_approved,
    'has_house', v_has_house,
    'profile_completed', v_user.profile_completed_at IS NOT NULL,
    'missing', v_missing,
    'full_name', v_user.full_name,
    'phone', v_user.phone,
    'email', v_user.email,
    'emergency_contact_name', v_user.emergency_contact_name,
    'emergency_contact_phone', v_user.emergency_contact_phone,
    'pending_phone', v_user.pending_phone,
    'whatsapp_reminder_enabled', v_user.whatsapp_reminder_enabled
  );
END;
$$;
