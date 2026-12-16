-- 0062_ka03_house_credits_and_payment_verification.sql
-- KA-03: House credit ledger (`house_credits`, `house_credit_usages`), reject
-- zero-expected payment approval (`NOTHING_TO_PAY`) unless explicitly saved as
-- house credit (`credit_overpayment_without_bill`), persist payment overpayment
-- surplus into `house_credits`, and automatically consume `house_credits` FIFO
-- whenever monthly bills are generated.

-- =============================================================================
-- 1. House credits ledger tables + RLS (initPlan)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.house_credits (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES public.houses(id) ON DELETE CASCADE,
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  remaining_idr BIGINT NOT NULL CHECK (remaining_idr >= 0 AND remaining_idr <= amount_idr),
  source_payment_id UUID REFERENCES public.payments(id) ON DELETE SET NULL,
  note TEXT NOT NULL DEFAULT '',
  created_by UUID REFERENCES public.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (source_payment_id)
);

CREATE TABLE IF NOT EXISTS public.house_credit_usages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES public.houses(id) ON DELETE CASCADE,
  credit_id UUID NOT NULL REFERENCES public.house_credits(id) ON DELETE CASCADE,
  bill_id UUID NOT NULL REFERENCES public.bills(id) ON DELETE CASCADE,
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (credit_id, bill_id)
);

CREATE INDEX IF NOT EXISTS idx_house_credits_house_active
  ON public.house_credits (complex_id, house_id, created_at ASC, id ASC)
  WHERE remaining_idr > 0;

CREATE INDEX IF NOT EXISTS idx_house_credit_usages_bill
  ON public.house_credit_usages (bill_id);

ALTER TABLE public.house_credits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.house_credit_usages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.house_credits FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.house_credit_usages FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.house_credits TO authenticated;
GRANT SELECT ON public.house_credit_usages TO authenticated;

DROP POLICY IF EXISTS rls_house_credits_read ON public.house_credits;
CREATE POLICY rls_house_credits_read ON public.house_credits
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_credits.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_credit_usages_read ON public.house_credit_usages;
CREATE POLICY rls_house_credit_usages_read ON public.house_credit_usages
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_credit_usages.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

-- =============================================================================
-- 2. Private FIFO helper to apply house_credits onto a newly generated bill
-- =============================================================================

CREATE OR REPLACE FUNCTION app.apply_house_credits_to_bill_impl(p_bill_id UUID)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_bill RECORD;
  v_needed BIGINT;
  v_credit RECORD;
  v_apply BIGINT;
  v_total_applied BIGINT := 0;
BEGIN
  SELECT id, complex_id, house_id, amount_idr, paid_amount_idr, status
  INTO v_bill
  FROM public.bills
  WHERE id = p_bill_id
  FOR UPDATE;

  IF NOT FOUND OR v_bill.status <> 'unpaid' THEN
    RETURN 0;
  END IF;

  v_needed := GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0);
  IF v_needed <= 0 THEN
    RETURN 0;
  END IF;

  FOR v_credit IN
    SELECT id, remaining_idr
    FROM public.house_credits
    WHERE complex_id = v_bill.complex_id
      AND house_id = v_bill.house_id
      AND remaining_idr > 0
    ORDER BY created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_apply := LEAST(v_needed, v_credit.remaining_idr);
    IF v_apply <= 0 THEN
      CONTINUE;
    END IF;

    UPDATE public.house_credits
    SET remaining_idr = remaining_idr - v_apply
    WHERE id = v_credit.id;

    INSERT INTO public.house_credit_usages (
      complex_id, house_id, credit_id, bill_id, amount_idr
    ) VALUES (
      v_bill.complex_id, v_bill.house_id, v_credit.id, v_bill.id, v_apply
    )
    ON CONFLICT (credit_id, bill_id) DO NOTHING;

    v_needed := v_needed - v_apply;
    v_total_applied := v_total_applied + v_apply;
  END LOOP;

  IF v_total_applied > 0 THEN
    UPDATE public.bills
    SET paid_amount_idr = paid_amount_idr + v_total_applied,
        status = CASE
          WHEN paid_amount_idr + v_total_applied >= amount_idr THEN 'paid'
          ELSE 'unpaid'
        END
    WHERE id = v_bill.id;
  END IF;

  RETURN v_total_applied;
END;
$$;

REVOKE ALL ON FUNCTION app.apply_house_credits_to_bill_impl(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.apply_house_credits_to_bill_impl(UUID) TO service_role;

-- =============================================================================
-- 3. Update `app.verify_payment_atomic_impl` & `public.verify_payment_idempotent`
-- =============================================================================

CREATE OR REPLACE FUNCTION app.verify_payment_atomic_impl(
  p_payment_id UUID,
  p_verifier_user_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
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
      AND cr.code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris')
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

    IF v_surplus > 0 THEN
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
        WHEN v_surplus > 0 THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menjadi saldo kredit rumah)', v_receipt, v_surplus)
        ELSE
          'Pembayaran iuran rumah · kuitansi ' || v_receipt
      END,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, CASE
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
$$;

CREATE OR REPLACE FUNCTION public.verify_payment_idempotent(
  p_payment_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_verifier_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_res RECORD;
  v_result JSONB;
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

  SELECT * INTO v_res FROM app.verify_payment_atomic_impl(p_payment_id, v_verifier_id, p_approve, p_rejection_reason);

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
$$;

-- =============================================================================
-- 4. Explicit RPC for saving an unbilled transfer as house credit
-- =============================================================================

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
  v_complex_id UUID := public.current_user_complex_id();
  v_verifier_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_is_own_house BOOLEAN := FALSE;
  v_expected_total BIGINT := 0;
  v_credit_amount BIGINT := 0;
  v_receipt TEXT;
  v_credit_id UUID;
  v_result JSONB;
BEGIN
  IF v_verifier_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang dapat menyimpan kelebihan transfer sebagai saldo rumah.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND user_id = v_verifier_id
    AND operation_type = 'credit_overpayment_without_bill'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF v_pay.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_PROCESSED'
      USING HINT = 'Pembayaran ini sudah diproses sebelumnya.';
  END IF;
  IF v_pay.submitted_by = v_verifier_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL'
      USING HINT = 'Pengurus tidak dapat memverifikasi pembayaran yang dikirim sendiri.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = v_verifier_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;
  IF v_is_own_house THEN
    RAISE EXCEPTION 'SELF_APPROVAL'
      USING HINT = 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri.';
  END IF;

  SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
  INTO v_expected_total
  FROM public.bills b
  WHERE b.complex_id = v_pay.complex_id
    AND b.house_id = v_pay.house_id
    AND b.billing_month = ANY(v_pay.billing_months)
    AND b.status = 'pending_verification'
    AND b.created_at <= v_pay.created_at;

  IF v_expected_total > 0 THEN
    RAISE EXCEPTION 'HAS_PENDING_BILLS'
      USING HINT = 'Masih ada tagihan aktif pada bulan tersebut; gunakan verifikasi pembayaran normal.';
  END IF;

  v_credit_amount := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);
  IF v_credit_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal setelah kode unik harus lebih dari Rp0 untuk disimpan sebagai saldo.';
  END IF;

  v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(p_payment_id::text, 1, 6));

  UPDATE public.payments
  SET status = 'approved',
      verified_by = v_verifier_id,
      verified_at = NOW(),
      receipt_number = v_receipt
  WHERE id = p_payment_id;

  INSERT INTO public.house_credits (
    complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
  ) VALUES (
    v_complex_id,
    v_pay.house_id,
    v_credit_amount,
    v_credit_amount,
    p_payment_id,
    'Simpanan saldo rumah tanpa tagihan aktif · kuitansi ' || v_receipt,
    v_verifier_id
  )
  ON CONFLICT (source_payment_id) DO NOTHING
  RETURNING id INTO v_credit_id;

  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES (
    v_complex_id,
    v_pay.bank_account_id,
    'income',
    'Saldo kredit rumah',
    v_pay.total_transfer_idr,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
    format('Simpan saldo kredit rumah · kuitansi %s (Rp%s)', v_receipt, v_credit_amount),
    v_verifier_id
  );

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id,
    v_pay.submitted_by,
    'iuran',
    'Transfer disimpan ke saldo rumah',
    format('Transfer Rp%s telah diterima dan disimpan sebagai saldo kredit rumah Anda.', v_credit_amount),
    jsonb_build_object('type', 'house_credit_added', 'payment_id', p_payment_id, 'credit_idr', v_credit_amount)
  );

  v_result := jsonb_build_object(
    'success', TRUE,
    'payment_id', p_payment_id,
    'credit_id', v_credit_id,
    'credit_amount_idr', v_credit_amount,
    'receipt_number', v_receipt
  );

  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'credit_overpayment_without_bill', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.credit_overpayment_without_bill(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.credit_overpayment_without_bill(UUID, UUID) TO authenticated, service_role;

-- =============================================================================
-- 5. Consume `house_credits` FIFO when bills are generated
-- =============================================================================

CREATE OR REPLACE FUNCTION public.issue_house_bills_single_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_month DATE := date_trunc('month', p_month)::date;
  v_inserted INTEGER := 0;
  v_bill_rec RECORD;
BEGIN
  FOR v_bill_rec IN
    WITH house AS (
      SELECT h.id, h.complex_id
      FROM public.houses h
      WHERE h.id = p_house_id
        AND h.status IN ('occupied', 'rented')
        AND h.merged_into_house_id IS NULL
    ),
    active_rates AS (
      SELECT DISTINCT ON (fr.component_id)
        fr.component_id,
        fr.amount_idr,
        fc.name AS component_name
      FROM public.fee_rates fr
      JOIN public.fee_components fc ON fc.id = fr.component_id
      JOIN house ON house.complex_id = fr.complex_id
      WHERE fr.effective_month <= v_month
        AND fc.is_routine = TRUE
        AND fc.is_active = TRUE
      ORDER BY fr.component_id, fr.effective_month DESC
    ),
    inserted_rows AS (
      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      SELECT house.complex_id, house.id, v_month, ar.component_id, ar.component_name, ar.amount_idr, 'unpaid'
      FROM house
      CROSS JOIN active_rates ar
      WHERE ar.amount_idr > 0
        AND NOT EXISTS (
          SELECT 1 FROM public.bills b
          WHERE b.house_id = house.id
            AND b.component_id = ar.component_id
            AND b.billing_month = v_month
        )
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
      RETURNING id
    )
    SELECT id FROM inserted_rows ORDER BY id
  LOOP
    v_inserted := v_inserted + 1;
    PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
  END LOOP;

  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION app.generate_monthly_bills_impl(
  p_complex_id UUID,
  p_billing_month DATE
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_month DATE := date_trunc('month', p_billing_month)::DATE;
  v_inserted INTEGER := 0;
  v_bill_id UUID;
  v_house RECORD;
  v_comp RECORD;
  v_rate BIGINT;
BEGIN
  FOR v_house IN
    SELECT h.id, h.status, COALESCE(r.vacant_mode, 'security_only') AS vacant_mode
    FROM public.houses h
    LEFT JOIN public.house_fee_rules r ON r.house_id = h.id
    WHERE h.complex_id = p_complex_id
      AND h.merged_into_house_id IS NULL
    ORDER BY h.id
  LOOP
    FOR v_comp IN
      SELECT fc.id, fc.name, fc.is_routine, fc.billable_statuses, fc.start_month, fc.installment_months
      FROM public.fee_components fc
      WHERE fc.complex_id = p_complex_id
        AND fc.is_active = TRUE
      ORDER BY fc.id
    LOOP
      IF NOT v_comp.is_routine AND v_comp.start_month IS NOT NULL AND v_comp.installment_months IS NOT NULL THEN
        IF v_month < date_trunc('month', v_comp.start_month)::DATE
           OR v_month >= (date_trunc('month', v_comp.start_month)::DATE + (v_comp.installment_months || ' months')::INTERVAL) THEN
          CONTINUE;
        END IF;
      END IF;

      IF v_house.status = 'vacant' THEN
        IF v_house.vacant_mode = 'exempt' THEN
          CONTINUE;
        ELSIF v_house.vacant_mode = 'security_only' AND lower(v_comp.name) NOT LIKE '%keamanan%' THEN
          CONTINUE;
        END IF;
      ELSIF NOT (v_house.status = ANY(v_comp.billable_statuses)) THEN
        CONTINUE;
      END IF;

      SELECT fr.amount_idr INTO v_rate
      FROM public.fee_rates fr
      WHERE fr.component_id = v_comp.id
        AND fr.effective_month <= v_month
      ORDER BY fr.effective_month DESC
      LIMIT 1;

      IF v_rate IS NULL OR v_rate <= 0 THEN
        CONTINUE;
      END IF;

      v_bill_id := NULL;
      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      VALUES (p_complex_id, v_house.id, v_month, v_comp.id, v_comp.name, v_rate, 'unpaid')
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
      RETURNING id INTO v_bill_id;

      IF v_bill_id IS NOT NULL THEN
        v_inserted := v_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_id);
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION public.job_generate_monthly_bills(
  p_target_month DATE DEFAULT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
  v_complex RECORD;
  v_complex_inserted INTEGER := 0;
  v_bill_rec RECORD;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  FOR v_complex IN SELECT id FROM public.complexes LOOP
    BEGIN
      v_complex_inserted := 0;
      FOR v_bill_rec IN
        WITH active_rates AS (
          SELECT DISTINCT ON (fr.component_id)
            fr.component_id,
            fr.amount_idr,
            fc.name AS component_name
          FROM public.fee_rates fr
          JOIN public.fee_components fc ON fc.id = fr.component_id
          WHERE fr.complex_id = v_complex.id
            AND fc.complex_id = v_complex.id
            AND fr.effective_month <= p_target_month
            AND fc.is_routine = TRUE
            AND fc.is_active = TRUE
          ORDER BY fr.component_id, fr.effective_month DESC
        ),
        inserted_rows AS (
          INSERT INTO public.bills (
            complex_id, house_id, billing_month, component_id, item_label, amount_idr, status
          )
          SELECT
            h.complex_id,
            h.id,
            p_target_month,
            ar.component_id,
            ar.component_name,
            ar.amount_idr,
            'unpaid'
          FROM public.houses h
          JOIN active_rates ar ON TRUE
          WHERE h.complex_id = v_complex.id
            AND h.merged_into_house_id IS NULL
            AND h.status IN ('occupied', 'rented')
            AND ar.amount_idr > 0
            AND NOT EXISTS (
              SELECT 1 FROM public.bills b
              WHERE b.house_id = h.id
                AND b.component_id = ar.component_id
                AND b.billing_month = p_target_month
            )
          ON CONFLICT DO NOTHING
          RETURNING id, house_id
        )
        SELECT id FROM inserted_rows ORDER BY house_id, id
      LOOP
        v_complex_inserted := v_complex_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
      END LOOP;

      v_inserted := v_inserted + COALESCE(v_complex_inserted, 0);
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors || jsonb_build_object(
        'complex_id', v_complex.id,
        'error', SQLERRM
      );
    END;
  END LOOP;

  INSERT INTO public.job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'generate_monthly_bills',
    CASE WHEN jsonb_array_length(v_errors) > 0 THEN 'partial_error' ELSE 'success' END,
    jsonb_build_object(
      'billing_month', p_target_month,
      'bills_created', v_inserted,
      'errors', v_errors
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'billing_month', p_target_month,
    'bills_created', v_inserted,
    'errors', v_errors
  );
END;
$$;

REVOKE ALL ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) TO service_role;

REVOKE ALL ON FUNCTION public.job_generate_monthly_bills(DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.job_generate_monthly_bills(DATE) TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0062', 'KA-03: Add house_credits ledger, reject NOTHING_TO_PAY on zero bills, store overpayment surplus as house credit, and auto-apply credits on bill generation')
ON CONFLICT (version) DO NOTHING;
