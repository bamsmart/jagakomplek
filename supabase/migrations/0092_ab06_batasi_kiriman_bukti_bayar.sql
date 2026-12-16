-- AB-06: kiriman bukti bayar hanya untuk bulan yang memang ditagih.
-- Bukti foto wajib, jumlah bulan dan nominal dibatasi, paling banyak 3 bukti
-- menunggu per rumah, kiriman per akun dibatasi, dan pemberitahuan ke
-- bendahara digabung per rumah.

CREATE OR REPLACE FUNCTION public.submit_payment_idempotent(p_client_operation_id uuid, p_house_id uuid, p_bank_account_id uuid, p_billing_months date[], p_base_amount_idr bigint, p_unique_code_idr integer, p_total_transfer_idr bigint, p_proof_url text DEFAULT NULL::text, p_proof_sha256 text DEFAULT NULL::text, p_proof_dhash text DEFAULT NULL::text, p_bank_reference text DEFAULT NULL::text, p_ocr_amount_idr bigint DEFAULT NULL::bigint, p_ocr_date date DEFAULT NULL::date, p_ocr_status_keyword text DEFAULT NULL::text, p_client_recorded_at timestamp with time zone DEFAULT now(), p_proof_check_score smallint DEFAULT NULL::smallint, p_proof_check_verdict text DEFAULT NULL::text, p_proof_check_reasons text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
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
  v_missing_month DATE;
  v_month_count INTEGER;
  v_open_total BIGINT := 0;
  v_pending_count INTEGER := 0;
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

  -- AB-06: batas kiriman per akun.
  PERFORM app.check_rate_limit('submit_payment:' || v_user_id::text, 10, interval '1 hour');

  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  SELECT count(DISTINCT m) INTO v_month_count FROM unnest(p_billing_months) AS m;
  IF v_month_count > 24 THEN
    RAISE EXCEPTION 'TOO_MANY_MONTHS' USING HINT = 'Maksimal 24 bulan dalam satu kiriman.';
  END IF;
  -- AB-06: bukti transfer wajib.
  IF v_clean_proof IS NULL THEN
    RAISE EXCEPTION 'PROOF_REQUIRED' USING HINT = 'Lampirkan foto bukti transfer dulu.';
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
  -- AB-06: setiap bulan yang dipilih harus punya tagihan rumah ini.
  SELECT m INTO v_missing_month FROM unnest(p_billing_months) AS m
  WHERE NOT EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m
  ) LIMIT 1;
  IF v_missing_month IS NOT NULL THEN
    RAISE EXCEPTION 'MONTH_NOT_BILLED'
      USING HINT = format('Belum ada tagihan untuk bulan %s.', to_char(v_missing_month, 'YYYY-MM'));
  END IF;

  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED' USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;

  -- AB-06: nominal wajar dibanding tagihan yang dipilih.
  SELECT coalesce(sum(GREATEST(b.amount_idr - coalesce(b.paid_amount_idr, 0), 0)), 0) INTO v_open_total
  FROM public.bills b
  WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id
    AND b.billing_month = ANY(p_billing_months) AND b.status = 'unpaid';
  IF p_total_transfer_idr > GREATEST(v_open_total, 1) * 50 THEN
    RAISE EXCEPTION 'AMOUNT_OUT_OF_RANGE'
      USING HINT = 'Nominal transfer jauh di atas tagihan yang dipilih. Periksa lagi nominalnya.';
  END IF;

  -- AB-06: paling banyak 3 bukti menunggu per rumah.
  SELECT count(*) INTO v_pending_count FROM public.payments
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending';
  IF v_pending_count >= 3 THEN
    RAISE EXCEPTION 'TOO_MANY_PENDING'
      USING HINT = 'Masih ada 3 bukti yang menunggu dicek bendahara. Tunggu salah satunya selesai dulu.';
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

  -- AB-06: satu pemberitahuan per rumah per 30 menit.
  IF NOT EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.complex_id = v_complex_id
      AND o.payload->>'type' = 'payment_submitted'
      AND o.payload->>'house_id' = p_house_id::text
      AND o.created_at > now() - interval '30 minutes'
  ) THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload, client_op_id)
    VALUES (
      v_complex_id, 'bendahara', 'iuran', 'Bukti pembayaran iuran baru',
      format('Rumah %s-%s mengirim bukti transfer %s untuk diverifikasi.', v_house.block, v_house.number, app.rupiah(p_total_transfer_idr)),
      jsonb_build_object('type', 'payment_submitted', 'payment_id', v_payment_id, 'house_id', p_house_id),
      p_client_operation_id
    )
    ON CONFLICT (client_op_id) DO NOTHING;
  END IF;

  v_result := jsonb_build_object('payment_id', v_payment_id, 'status', 'pending', 'is_flagged_suspicious', v_is_suspicious);

  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result);

  RETURN v_result;
END;
$function$;
