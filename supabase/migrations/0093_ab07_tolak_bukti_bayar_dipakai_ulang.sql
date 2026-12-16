-- AB-07: bukti bayar yang sama tidak bisa dipakai ulang.
-- Tanda isi file diambil dari server penyimpanan, satu file bukti dan satu
-- nomor referensi bank hanya untuk satu pembayaran aktif, dan bukti yang mirip
-- bukti lama harus disetujui dengan alasan.

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS proof_etag TEXT,
  ADD COLUMN IF NOT EXISTS proof_size BIGINT,
  ADD COLUMN IF NOT EXISTS bank_reference_norm TEXT,
  ADD COLUMN IF NOT EXISTS duplicate_of_payment_id UUID REFERENCES public.payments(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS duplicate_review_note TEXT,
  ADD COLUMN IF NOT EXISTS duplicate_override_reason TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS payments_proof_etag_active_uidx
  ON public.payments (proof_etag)
  WHERE proof_etag IS NOT NULL AND status IN ('pending', 'approved', 'underpaid');

CREATE UNIQUE INDEX IF NOT EXISTS payments_bank_reference_active_uidx
  ON public.payments (bank_account_id, bank_reference_norm)
  WHERE bank_reference_norm IS NOT NULL AND status IN ('pending', 'approved', 'underpaid');

CREATE OR REPLACE FUNCTION app.normalize_bank_reference(p_ref TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN v IS NULL OR length(v) < 6 OR v !~ '[0-9]' THEN NULL
    ELSE v
  END
  FROM (SELECT nullif(upper(regexp_replace(coalesce(p_ref, ''), '[^A-Za-z0-9]', '', 'g')), '') AS v) s;
$$;

CREATE OR REPLACE FUNCTION app.hex_hamming(p_a TEXT, p_b TEXT)
RETURNS INTEGER
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_a !~* '^[0-9a-f]{16}$' OR p_b !~* '^[0-9a-f]{16}$' THEN 64
    ELSE length(replace(((('x' || p_a)::BIT(64)) # (('x' || p_b)::BIT(64)))::TEXT, '0', ''))
  END;
$$;

REVOKE ALL ON FUNCTION app.normalize_bank_reference(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app.hex_hamming(TEXT, TEXT) FROM PUBLIC;

-- AB-07: kiriman bukti memakai tanda file dari server dan menolak bukti ganda.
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
  v_etag TEXT;
  v_size BIGINT;
  v_ref_norm TEXT := app.normalize_bank_reference(p_bank_reference);
  v_dhash TEXT := lower(nullif(trim(coalesce(p_proof_dhash, '')), ''));
  v_similar RECORD;
  v_dup_of UUID;
  v_dup_note TEXT;
  v_constraint TEXT;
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
      SELECT o.id, o.owner_id, o.metadata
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

      -- AB-07: tanda isi file dihitung server penyimpanan, bukan aplikasi.
      v_etag := nullif(btrim(coalesce(v_storage_obj.metadata->>'eTag', ''), '"'), '');
      v_size := CASE WHEN coalesce(v_storage_obj.metadata->>'size', '') ~ '^[0-9]+$'
                     THEN (v_storage_obj.metadata->>'size')::BIGINT END;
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

  -- AB-07: satu file bukti hanya untuk satu pembayaran di seluruh server.
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.proof_etag = v_etag AND p.status IN ('pending', 'approved', 'underpaid')
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai. Kirim bukti transfer yang baru.';
  END IF;

  -- AB-07: nomor referensi bank hanya sekali per rekening tujuan.
  IF v_ref_norm IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.bank_account_id = p_bank_account_id AND p.bank_reference_norm = v_ref_norm
      AND p.status IN ('pending', 'approved', 'underpaid')
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
      USING HINT = 'Nomor referensi transfer ini sudah dipakai untuk pembayaran lain.';
  END IF;

  -- AB-07: bukti yang mirip bukti lama wajib dicek pemverifikasi.
  IF v_dhash ~ '^[0-9a-f]{16}$' AND v_dhash <> '0000000000000000' THEN
    SELECT p.id, h.block, h.number, p.billing_months INTO v_similar
    FROM (
      SELECT id, house_id, billing_months, proof_dhash
      FROM public.payments
      WHERE complex_id = v_complex_id AND status <> 'rejected'
        AND proof_dhash ~ '^[0-9a-f]{16}$'
      ORDER BY created_at DESC
      LIMIT 500
    ) p
    JOIN public.houses h ON h.id = p.house_id
    WHERE app.hex_hamming(p.proof_dhash, v_dhash) <= 6
    LIMIT 1;
    IF FOUND THEN
      v_dup_of := v_similar.id;
      v_dup_note := format('Mirip bukti lama Rumah %s-%s (%s)', v_similar.block, v_similar.number,
        coalesce(to_char(v_similar.billing_months[1], 'MM/YYYY'), '-'));
      v_reasons := array_append(v_reasons, v_dup_note);
    END IF;
  END IF;

  -- Server-side checks run independently and cannot be bypassed by client verdict.
  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments WHERE complex_id = v_complex_id AND proof_sha256 = p_proof_sha256 AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;
    IF v_is_duplicate_hash THEN
      v_reasons := array_append(v_reasons, 'Foto bukti transfer identik pernah dikirim sebelumnya');
      v_dup_note := coalesce(v_dup_note, 'Foto bukti identik pernah dikirim sebelumnya');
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

  BEGIN
  INSERT INTO public.payments (
    proof_etag, proof_size, bank_reference_norm, duplicate_of_payment_id, duplicate_review_note,
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    proof_url, proof_sha256, proof_dhash, bank_reference, ocr_amount_idr, ocr_date, ocr_status_keyword,
    is_flagged_suspicious, suspicious_reason, proof_check_score, proof_check_verdict, proof_check_reasons,
    client_hint, status
  ) VALUES (
    v_etag, v_size, v_ref_norm, v_dup_of, v_dup_note,
    v_complex_id, p_house_id, v_user_id, p_bank_account_id, p_billing_months,
    GREATEST(p_base_amount_idr, 0), GREATEST(p_unique_code_idr, 0), p_total_transfer_idr,
    v_clean_proof, nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''), nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr, p_ocr_date, nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_suspicious, v_suspicious_reason, p_proof_check_score, p_proof_check_verdict, p_proof_check_reasons,
    v_client_hint, 'pending'
  )
  RETURNING id INTO v_payment_id;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'payments_bank_reference_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
        USING HINT = 'Nomor referensi transfer ini sudah dipakai untuk pembayaran lain.';
    ELSIF v_constraint = 'payments_proof_etag_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = 'Foto bukti ini sudah pernah dipakai. Kirim bukti transfer yang baru.';
    END IF;
    RAISE;
  END;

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

-- AB-07: menyetujui bukti yang mirip bukti lama wajib menulis alasan.
DROP FUNCTION IF EXISTS public.verify_payment_idempotent(UUID, BOOLEAN, TEXT, UUID);
CREATE FUNCTION public.verify_payment_idempotent(
  p_payment_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid(),
  p_override_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_verifier_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_res RECORD;
  v_result JSONB;
  v_override TEXT := nullif(left(trim(coalesce(p_override_reason, '')), 300), '');
BEGIN
  IF v_verifier_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memverifikasi pembayaran.';
  END IF;

  SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'verify_payment'
    AND user_id = v_verifier_id AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;

  IF p_approve AND v_pay.status = 'pending' AND v_pay.duplicate_review_note IS NOT NULL
     AND coalesce(length(v_override), 0) < 5 THEN
    RAISE EXCEPTION 'DUPLICATE_REVIEW_REQUIRED'
      USING HINT = 'Bukti ini mirip bukti lama. Tulis alasan kenapa tetap disetujui.';
  END IF;

  SELECT * INTO v_res FROM app.verify_payment_atomic_impl(p_payment_id, v_verifier_id, p_approve, p_rejection_reason);

  IF v_res.success AND p_approve AND v_pay.duplicate_review_note IS NOT NULL THEN
    UPDATE public.payments SET duplicate_override_reason = v_override WHERE id = p_payment_id;
    INSERT INTO public.audit_logs (
      complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, reason
    ) VALUES (
      v_complex_id, v_verifier_id, app.session_actor_label(v_complex_id), 'payments',
      'Setujui bukti yang mirip bukti lama', 'payments', p_payment_id,
      jsonb_build_object('catatan', v_pay.duplicate_review_note), v_override
    );
  END IF;

  IF v_res.success THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_complex_id, v_pay.submitted_by, 'iuran',
      CASE WHEN p_approve THEN 'Pembayaran iuran diterima' ELSE 'Pembayaran iuran ditolak' END,
      CASE WHEN p_approve
        THEN 'Terima kasih! Bukti transfer Anda telah diverifikasi dan kuitansi digital tersedia.'
        ELSE format('Bukti transfer ditolak: %s. Anda dapat mengajukan sanggah atau unggah ulang.', coalesce(p_rejection_reason, 'Bukti tidak sesuai mutasi'))
      END,
      jsonb_build_object('type', 'payment_verified', 'payment_id', p_payment_id, 'approved', p_approve)
    );
  END IF;

  v_result := jsonb_build_object('success', v_res.success, 'message', v_res.message);

  -- Do not cache transient NOTHING_TO_PAY failure so committee can still choose
  -- `credit_overpayment_without_bill` or reject.
  IF v_res.success OR coalesce(v_res.message, '') NOT LIKE 'NOTHING_TO_PAY%' THEN
    INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
    VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'verify_payment', v_result)
    ON CONFLICT DO NOTHING;
  END IF;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.verify_payment_idempotent(UUID, BOOLEAN, TEXT, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_payment_idempotent(UUID, BOOLEAN, TEXT, UUID, TEXT) TO authenticated, service_role;
