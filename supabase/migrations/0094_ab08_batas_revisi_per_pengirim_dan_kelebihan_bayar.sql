-- AB-08: batas perbaikan bukti bayar dihitung per pengirim, pengurus bisa
-- membuka batas, dan kelebihan transfer yang besar baru menjadi saldo rumah
-- setelah disetujui pengurus lain.

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS revision_limit_reset_at TIMESTAMPTZ;

ALTER TABLE app.finance_approvals DROP CONSTRAINT IF EXISTS finance_approvals_kind_check;
ALTER TABLE app.finance_approvals ADD CONSTRAINT finance_approvals_kind_check
  CHECK (kind IN ('merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee',
                  'overpayment_credit', 'revision_reset'));

-- Kelebihan di atas Rp1 juta, atau di atas 3x tagihan, perlu pengurus kedua
-- (kalau komplek punya lebih dari satu pengurus inti).
CREATE OR REPLACE FUNCTION app.overpayment_needs_second_approval(
  p_complex_id UUID,
  p_surplus BIGINT,
  p_expected BIGINT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.executive_committee_count(p_complex_id) > 1
     AND (p_surplus > 1000000 OR (p_expected IS NOT NULL AND p_surplus > 3 * p_expected));
$$;
REVOKE ALL ON FUNCTION app.overpayment_needs_second_approval(UUID, BIGINT, BIGINT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.queue_overpayment_credit(
  p_complex_id UUID,
  p_payment_id UUID,
  p_house_id UUID,
  p_amount BIGINT,
  p_requested_by UUID,
  p_mode TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_house RECORD;
  v_id UUID;
  v_summary TEXT;
  v_payload JSONB;
BEGIN
  SELECT block, number INTO v_house FROM public.houses WHERE id = p_house_id;
  v_summary := format('Simpan kelebihan transfer %s dari Rumah %s-%s sebagai saldo rumah.',
                      app.rupiah(p_amount), v_house.block, v_house.number);
  v_payload := jsonb_build_object('payment_id', p_payment_id, 'house_id', p_house_id,
                                  'amount_idr', p_amount, 'mode', p_mode);

  INSERT INTO app.finance_approvals (complex_id, kind, target_key, payload, summary, requested_by)
  VALUES (p_complex_id, 'overpayment_credit', p_payment_id::text, v_payload, v_summary, p_requested_by)
  ON CONFLICT (complex_id, kind, target_key) WHERE status = 'pending' DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (p_complex_id, p_requested_by, coalesce(app.user_display_name(p_requested_by), 'Pengurus'), 'approvals',
          'Ajukan persetujuan: ' || v_summary, 'finance_approvals', v_id, v_payload);

  PERFORM app.notify_committee(
    p_complex_id, ARRAY[p_requested_by],
    'Perlu persetujuan Anda',
    v_summary || ' Buka beranda pengurus untuk menyetujui atau menolak.',
    jsonb_build_object('type', 'finance_approval', 'approval_id', v_id)
  );
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION app.queue_overpayment_credit(UUID, UUID, UUID, BIGINT, UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- Simpan transfer tanpa tagihan aktif sebagai saldo: aturan yang sama.
ALTER FUNCTION public.credit_overpayment_without_bill(UUID, UUID) RENAME TO ab08_credit_without_bill_impl;
ALTER FUNCTION public.ab08_credit_without_bill_impl(UUID, UUID) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab08_credit_without_bill_impl(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.credit_overpayment_without_bill(
  p_payment_id UUID,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pay RECORD;
  v_amount BIGINT;
  v_id UUID;
BEGIN
  IF v_user_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RETURN app.ab08_credit_without_bill_impl(p_payment_id, p_client_operation_id);
  END IF;
  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND OR v_pay.status <> 'pending' OR v_pay.submitted_by = v_user_id
     OR app.is_own_house(v_pay.house_id) THEN
    RETURN app.ab08_credit_without_bill_impl(p_payment_id, p_client_operation_id);
  END IF;
  v_amount := GREATEST(v_pay.total_transfer_idr - coalesce(v_pay.unique_code_idr, 0), 0);
  IF NOT app.overpayment_needs_second_approval(v_complex_id, v_amount, NULL) THEN
    RETURN app.ab08_credit_without_bill_impl(p_payment_id, p_client_operation_id);
  END IF;

  v_id := app.queue_overpayment_credit(v_complex_id, p_payment_id, v_pay.house_id, v_amount, v_user_id, 'without_bill');
  RETURN jsonb_build_object(
    'success', TRUE,
    'pending_approval', TRUE,
    'approval_id', v_id,
    'payment_id', p_payment_id,
    'message', 'Sudah dikirim ke pengurus lain. Saldo rumah bertambah setelah disetujui.'
  );
END;
$$;
REVOKE ALL ON FUNCTION public.credit_overpayment_without_bill(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.credit_overpayment_without_bill(UUID, UUID) TO authenticated, service_role;

-- Dijalankan saat pengurus kedua menyetujui.
CREATE OR REPLACE FUNCTION app.ab08_apply_overpayment_credit(p_complex_id UUID, p_payload JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_pay RECORD;
  v_amount BIGINT := (p_payload->>'amount_idr')::BIGINT;
BEGIN
  SELECT * INTO v_pay FROM public.payments
  WHERE id = (p_payload->>'payment_id')::uuid AND complex_id = p_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;

  IF p_payload->>'mode' = 'without_bill' THEN
    PERFORM app.ab08_credit_without_bill_impl(v_pay.id, gen_random_uuid());
    RETURN;
  END IF;

  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Pembayaran ini sudah berubah. Muat ulang halaman.';
  END IF;
  INSERT INTO public.house_credits (
    complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
  ) VALUES (
    p_complex_id, v_pay.house_id, v_amount, v_amount, v_pay.id,
    'Kelebihan bayar dari kuitansi ' || coalesce(v_pay.receipt_number, '-') || ' (disetujui pengurus kedua)',
    current_app_user_id()
  )
  ON CONFLICT (source_payment_id) DO NOTHING;

  PERFORM app.notify_user(
    p_complex_id, v_pay.submitted_by,
    'Kelebihan transfer jadi saldo rumah',
    format('Kelebihan transfer %s sudah disimpan sebagai saldo rumah Anda.', app.rupiah(v_amount)),
    jsonb_build_object('type', 'house_credit_added', 'payment_id', v_pay.id, 'credit_idr', v_amount)
  );
END;
$$;
REVOKE ALL ON FUNCTION app.ab08_apply_overpayment_credit(UUID, JSONB) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Membuka batas perbaikan bukti
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.ab08_exec_revision_reset(p_complex_id UUID, p_house_id UUID, p_billing_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_count INTEGER;
  v_house RECORD;
  v_member RECORD;
BEGIN
  SELECT id, block, number INTO v_house FROM public.houses WHERE id = p_house_id AND complex_id = p_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  UPDATE public.payments
  SET revision_limit_reset_at = NOW()
  WHERE complex_id = p_complex_id AND house_id = p_house_id AND status = 'rejected'
    AND revision_limit_reset_at IS NULL AND p_billing_month = ANY(billing_months);
  GET DIAGNOSTICS v_count = ROW_COUNT;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'payments',
          format('Buka batas perbaikan bukti Rumah %s-%s bulan %s', v_house.block, v_house.number,
                 to_char(p_billing_month, 'MM/YYYY')),
          'houses', p_house_id, jsonb_build_object('bulan', p_billing_month, 'jumlah_bukti', v_count));

  FOR v_member IN
    SELECT DISTINCT user_id FROM public.house_members
    WHERE complex_id = p_complex_id AND house_id = p_house_id AND is_active = TRUE AND user_id IS NOT NULL
  LOOP
    PERFORM app.notify_user(
      p_complex_id, v_member.user_id,
      'Batas perbaikan bukti dibuka',
      format('Bukti bayar bulan %s bisa dikirim lagi.', to_char(p_billing_month, 'MM/YYYY')),
      jsonb_build_object('type', 'revision_limit_reset', 'house_id', p_house_id, 'billing_month', p_billing_month)
    );
  END LOOP;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION app.ab08_exec_revision_reset(UUID, UUID, DATE) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reset_payment_revision_limit(p_house_id UUID, p_billing_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR current_app_user_id() IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa membuka batas perbaikan bukti.';
  END IF;
  RETURN app.ab08_exec_revision_reset(v_complex_id, p_house_id, date_trunc('month', p_billing_month)::date);
END;
$$;
REVOKE ALL ON FUNCTION public.reset_payment_revision_limit(UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reset_payment_revision_limit(UUID, DATE) TO authenticated;

-- Warga meminta pengurus membuka batas; masuk daftar persetujuan pengurus.
CREATE OR REPLACE FUNCTION public.request_payment_revision_reset(p_house_id UUID, p_billing_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_billing_month)::date;
  v_house RECORD;
  v_id UUID;
  v_summary TEXT;
  v_payload JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.house_members
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND user_id = v_user_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;
  PERFORM app.check_rate_limit('revision_reset_request:' || v_user_id::text, 3, INTERVAL '1 day');

  SELECT block, number INTO v_house FROM public.houses WHERE id = p_house_id;
  v_summary := format('%s minta batas perbaikan bukti Rumah %s-%s bulan %s dibuka.',
                      coalesce(app.user_display_name(v_user_id), 'Warga'), v_house.block, v_house.number,
                      to_char(v_month, 'MM/YYYY'));
  v_payload := jsonb_build_object('house_id', p_house_id, 'billing_month', v_month);

  -- Permintaan lama yang sudah lewat 7 hari tidak dihitung lagi.
  UPDATE app.finance_approvals
  SET status = 'rejected', decided_at = NOW()
  WHERE complex_id = v_complex_id AND kind = 'revision_reset'
    AND target_key = p_house_id::text || ':' || v_month::text
    AND status = 'pending' AND NOT app.finance_approval_is_live(requested_at);

  INSERT INTO app.finance_approvals (complex_id, kind, target_key, payload, summary, requested_by)
  VALUES (v_complex_id, 'revision_reset', p_house_id::text || ':' || v_month::text, v_payload, v_summary, v_user_id)
  ON CONFLICT (complex_id, kind, target_key) WHERE status = 'pending' DO NOTHING
  RETURNING id INTO v_id;

  IF v_id IS NOT NULL THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (v_complex_id, 'bendahara', 'iuran', 'Minta buka batas bukti bayar', v_summary,
            jsonb_build_object('type', 'finance_approval', 'approval_id', v_id));
  END IF;
  RETURN jsonb_build_object('requested', TRUE, 'already_pending', v_id IS NULL);
END;
$$;
REVOKE ALL ON FUNCTION public.request_payment_revision_reset(UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_payment_revision_reset(UUID, DATE) TO authenticated;

-- Kiriman bukti: batas perbaikan per pengirim.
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

  -- AB-08: batas perbaikan dihitung per pengirim (3x) dan per rumah (6x);
  -- penolakan yang sudah dibuka pengurus tidak dihitung.
  SELECT m INTO v_exceeded_month FROM unnest(p_billing_months) AS m
  WHERE EXISTS (
    SELECT 1 FROM public.bills b WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m AND b.status = 'unpaid'
  ) AND (
    (SELECT count(*) FROM public.payments p
     WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected'
       AND p.submitted_by = v_user_id AND p.revision_limit_reset_at IS NULL
       AND m = ANY(p.billing_months)) >= 3
    OR
    (SELECT count(*) FROM public.payments p
     WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected'
       AND p.revision_limit_reset_at IS NULL
       AND m = ANY(p.billing_months)) >= 6
  ) LIMIT 1;
  IF v_exceeded_month IS NOT NULL THEN
    RAISE EXCEPTION 'REVISION_LIMIT_REACHED'
      USING HINT = format('Batas perbaikan bukti untuk bulan %s sudah tercapai. Minta bendahara membuka batas.', to_char(v_exceeded_month, 'YYYY-MM'));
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

-- Verifikasi: kelebihan besar menunggu pengurus kedua.
CREATE OR REPLACE FUNCTION app.verify_payment_atomic_impl(p_payment_id uuid, p_verifier_user_id uuid, p_approve boolean, p_rejection_reason text DEFAULT NULL::text)
 RETURNS TABLE(success boolean, message text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_pay RECORD;
  v_caller_uid UUID := public.current_app_user_id();
  v_is_exec_verifier BOOLEAN := FALSE;
  v_is_own_house BOOLEAN := FALSE;
  v_receipt TEXT;
  v_expected_total BIGINT := 0;
  v_dues_paid BIGINT := 0;
  v_remaining BIGINT := 0;
  v_surplus BIGINT := 0;
  v_bill RECORD;
  v_alloc BIGINT := 0;
  v_credit_held BOOLEAN := FALSE;
BEGIN
  IF p_verifier_user_id IS NULL THEN
    RETURN QUERY SELECT FALSE, 'ID verifikator tidak valid';
    RETURN;
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran tidak ditemukan';
    RETURN;
  END IF;

  IF v_caller_uid IS NOT NULL AND p_verifier_user_id <> v_caller_uid THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi atas nama akun lain';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id
    WHERE ct.complex_id = v_pay.complex_id
      AND ct.user_id = p_verifier_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND u.complex_id = v_pay.complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND cr.code = ANY(app.executive_role_codes(v_pay.complex_id))
  ) INTO v_is_exec_verifier;

  IF NOT v_is_exec_verifier THEN
    RETURN QUERY SELECT FALSE, 'Hanya pengurus komplek yang berwenang memverifikasi pembayaran';
    RETURN;
  END IF;

  IF v_pay.status <> 'pending' THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran sudah diproses sebelumnya';
    RETURN;
  END IF;

  IF v_pay.submitted_by = p_verifier_user_id THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran yang dikirim sendiri';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = p_verifier_user_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;

  IF v_is_own_house THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri';
    RETURN;
  END IF;

  IF p_approve THEN
    v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(p_payment_id::text, 1, 6));

    -- Lock matching pending_verification bills so concurrent actions cannot double-settle.
    PERFORM 1
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at
    FOR UPDATE;

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at;

    v_dues_paid := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);

    -- Case 1: Zero expected total (bills already paid/exempted/missing).
    -- Never record phantom income or double-settle; require explicit decision.
    IF v_expected_total <= 0 THEN
      RETURN QUERY SELECT FALSE, 'NOTHING_TO_PAY: Semua tagihan pada bulan tersebut sudah lunas atau dibatalkan. Tolak bukti ini atau simpan sebagai saldo kredit rumah.';
      RETURN;
    END IF;

    -- Case 2: Underpaid -> allocate oldest-first; partially paid bills remain 'unpaid'.
    IF v_dues_paid < v_expected_total THEN
      UPDATE public.payments
      SET status = 'underpaid',
          verified_by = p_verifier_user_id,
          verified_at = NOW(),
          receipt_number = v_receipt
      WHERE id = p_payment_id;

      v_remaining := v_dues_paid;
      FOR v_bill IN
        SELECT b.id, b.amount_idr, b.paid_amount_idr
        FROM public.bills b
        WHERE b.complex_id = v_pay.complex_id
          AND b.house_id = v_pay.house_id
          AND b.billing_month = ANY(v_pay.billing_months)
          AND b.status = 'pending_verification'
          AND b.created_at <= v_pay.created_at
        ORDER BY b.billing_month ASC, b.id ASC
        FOR UPDATE
      LOOP
        v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining);
        UPDATE public.bills
        SET paid_amount_idr = v_bill.paid_amount_idr + v_alloc,
            status = CASE
              WHEN v_bill.paid_amount_idr + v_alloc >= v_bill.amount_idr THEN 'paid'
              ELSE 'unpaid'
            END
        WHERE id = v_bill.id;
        v_remaining := v_remaining - v_alloc;
      END LOOP;

      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES (
        v_pay.complex_id,
        v_pay.bank_account_id,
        'income',
        'Iuran warga',
        v_pay.total_transfer_idr,
        (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
        'Pembayaran kurang bayar · kuitansi ' || v_receipt,
        p_verifier_user_id
      );

      RETURN QUERY SELECT TRUE, 'Pembayaran dicatat sebagai kurang bayar';
      RETURN;
    END IF;

    -- Case 3 & 4: Exact payment or overpayment.
    v_surplus := GREATEST(v_dues_paid - v_expected_total, 0);

    UPDATE public.payments
    SET status = 'approved',
        verified_by = p_verifier_user_id,
        verified_at = NOW(),
        receipt_number = v_receipt
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'paid',
        paid_amount_idr = amount_idr
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND created_at <= v_pay.created_at;

    -- AB-08: kelebihan besar menunggu persetujuan pengurus lain.
    IF v_surplus > 0 AND app.overpayment_needs_second_approval(v_pay.complex_id, v_surplus, v_expected_total) THEN
      v_credit_held := TRUE;
      PERFORM app.queue_overpayment_credit(v_pay.complex_id, p_payment_id, v_pay.house_id, v_surplus,
                                           p_verifier_user_id, 'with_bill');
    ELSIF v_surplus > 0 THEN
      INSERT INTO public.house_credits (
        complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
      ) VALUES (
        v_pay.complex_id,
        v_pay.house_id,
        v_surplus,
        v_surplus,
        p_payment_id,
        'Kelebihan bayar dari kuitansi ' || v_receipt,
        p_verifier_user_id
      )
      ON CONFLICT (source_payment_id) DO NOTHING;
    END IF;

    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (
      v_pay.complex_id,
      v_pay.bank_account_id,
      'income',
      'Iuran warga',
      v_pay.total_transfer_idr,
      (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
      CASE
        WHEN v_credit_held THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menunggu persetujuan pengurus lain)', v_receipt, v_surplus)
        WHEN v_surplus > 0 THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menjadi saldo kredit rumah)', v_receipt, v_surplus)
        ELSE
          'Pembayaran iuran rumah · kuitansi ' || v_receipt
      END,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, CASE
      WHEN v_credit_held THEN format('Pembayaran diterima; kelebihan Rp%s menunggu persetujuan pengurus lain sebelum jadi saldo rumah', v_surplus)
      WHEN v_surplus > 0 THEN format('Pembayaran diterima; kelebihan Rp%s disimpan ke saldo rumah', v_surplus)
      ELSE 'Pembayaran diterima'
    END;
  ELSE
    UPDATE public.payments
    SET status = 'rejected',
        rejection_reason = COALESCE(p_rejection_reason, 'Bukti tidak sesuai mutasi'),
        verified_by = p_verifier_user_id,
        verified_at = NOW()
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'unpaid'
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND NOT EXISTS (
        SELECT 1 FROM public.payments p2
        WHERE p2.id <> v_pay.id
          AND p2.house_id = v_pay.house_id
          AND p2.status = 'pending'
          AND billing_month = ANY(p2.billing_months)
      );

    RETURN QUERY SELECT TRUE, 'Pembayaran ditolak';
  END IF;
END;
$function$;

-- Persetujuan pengurus kedua: kelebihan bayar dan buka batas bukti.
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
    ELSIF v_req.kind = 'revision_reset' THEN
      PERFORM app.ab08_exec_revision_reset(v_complex_id, (v_p->>'house_id')::uuid, (v_p->>'billing_month')::date);
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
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
