-- 0064_ka05_cash_payment_idempotent_and_reversal.sql
-- KA-05: Make `record_cash_payment` idempotent with `p_client_operation_id`,
-- support explicit nominal (`p_amount_idr`), payment date (`p_paid_at_date`),
-- receiver label, and notes (while remaining backward compatible with 2-arg
-- calls), track exact cash allocations, and provide `reverse_cash_payment`
-- within a 24-hour window with full accounting reversal and audit trail.

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS is_cash_payment BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS paid_at_date DATE,
  ADD COLUMN IF NOT EXISTS receiver_label TEXT,
  ADD COLUMN IF NOT EXISTS notes TEXT,
  ADD COLUMN IF NOT EXISTS reversed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS reversed_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS reversal_reason TEXT;

CREATE TABLE IF NOT EXISTS public.cash_payment_allocations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  payment_id UUID NOT NULL REFERENCES public.payments(id) ON DELETE CASCADE,
  bill_id UUID NOT NULL REFERENCES public.bills(id) ON DELETE CASCADE,
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (payment_id, bill_id)
);

CREATE INDEX IF NOT EXISTS idx_cash_payment_allocations_payment
  ON public.cash_payment_allocations (payment_id);

ALTER TABLE public.cash_payment_allocations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cash_payment_allocations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.cash_payment_allocations TO authenticated;

DROP POLICY IF EXISTS rls_cash_payment_allocations_read ON public.cash_payment_allocations;
CREATE POLICY rls_cash_payment_allocations_read ON public.cash_payment_allocations
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND app.is_any_committee(complex_id)
);

-- =============================================================================
-- 1. Idempotent `record_cash_payment` with explicit nominal & metadata
-- =============================================================================

DROP FUNCTION IF EXISTS public.record_cash_payment(UUID, DATE);

CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE,
  p_amount_idr BIGINT DEFAULT NULL,
  p_paid_at_date DATE DEFAULT NULL,
  p_receiver_label TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_today_wib DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_paid_date DATE := COALESCE(p_paid_at_date, v_today_wib);
  v_existing JSONB;
  v_remaining_bill BIGINT := 0;
  v_pay_amount BIGINT := 0;
  v_surplus BIGINT := 0;
  v_remaining_alloc BIGINT := 0;
  v_bill RECORD;
  v_alloc BIGINT := 0;
  v_cash_acc UUID;
  v_pay_id UUID;
  v_receipt TEXT;
  v_receiver TEXT := COALESCE(nullif(left(btrim(coalesce(p_receiver_label, '')), 120), ''), (SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus');
  v_notes TEXT := nullif(left(btrim(coalesce(p_notes, '')), 300), '');
  v_house RECORD;
  v_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat bayar tunai.';
  END IF;

  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'record_cash_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND AND (v_existing ? 'payment_id') THEN
      RETURN (v_existing->>'payment_id')::UUID;
    END IF;
  END IF;

  SELECT id, block, number INTO v_house
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF v_paid_date > v_today_wib THEN
    RAISE EXCEPTION 'INVALID_DATE: Tanggal terima bayar tunai tidak boleh di masa depan.';
  END IF;

  PERFORM 1 FROM public.bills
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = v_month
  FOR UPDATE;

  SELECT COALESCE(SUM(GREATEST(amount_idr - paid_amount_idr, 0)), 0)
  INTO v_remaining_bill
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = v_month
    AND status IN ('unpaid', 'pending_verification');

  IF v_remaining_bill <= 0 THEN
    RAISE EXCEPTION 'NO_UNPAID_BILLS: Tidak ada tagihan belum lunas untuk bulan ini.';
  END IF;

  v_pay_amount := COALESCE(p_amount_idr, v_remaining_bill);
  IF v_pay_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal pembayaran tunai harus lebih dari Rp0.';
  END IF;

  UPDATE public.payments
  SET status = 'rejected',
      rejection_reason = 'Digantikan pembayaran tunai oleh pengurus',
      verified_by = v_user_id,
      verified_at = NOW()
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND status = 'pending'
    AND v_month = ANY(billing_months);

  SELECT id INTO v_cash_acc FROM public.bank_accounts
  WHERE complex_id = v_complex_id AND is_active = TRUE
  ORDER BY is_cash_register DESC, created_at ASC
  LIMIT 1;
  IF v_cash_acc IS NULL THEN
    RAISE EXCEPTION 'NO_BANK_ACCOUNT: Rekening/kas tidak ditemukan.';
  END IF;

  v_status := CASE WHEN v_pay_amount < v_remaining_bill THEN 'underpaid' ELSE 'approved' END;
  v_receipt := 'TUNAI-' || to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYYMMDDHH24MISS') || '-' || upper(substring(gen_random_uuid()::text, 1, 4));

  INSERT INTO public.payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr, status,
    verified_by, verified_at, receipt_number,
    is_cash_payment, paid_at_date, receiver_label, notes
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, v_cash_acc, ARRAY[v_month],
    v_pay_amount, 0, v_pay_amount, v_status,
    v_user_id, NOW(), v_receipt,
    TRUE, v_paid_date, v_receiver, v_notes
  )
  RETURNING id INTO v_pay_id;

  v_remaining_alloc := LEAST(v_pay_amount, v_remaining_bill);
  FOR v_bill IN
    SELECT id, amount_idr, paid_amount_idr
    FROM public.bills
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND billing_month = v_month
      AND status IN ('unpaid', 'pending_verification')
    ORDER BY id ASC
    FOR UPDATE
  LOOP
    v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining_alloc);
    IF v_alloc > 0 THEN
      INSERT INTO public.cash_payment_allocations (complex_id, payment_id, bill_id, amount_idr)
      VALUES (v_complex_id, v_pay_id, v_bill.id, v_alloc);

      UPDATE public.bills
      SET paid_amount_idr = v_bill.paid_amount_idr + v_alloc,
          status = CASE
            WHEN v_bill.paid_amount_idr + v_alloc >= v_bill.amount_idr THEN 'paid'
            ELSE 'unpaid'
          END
      WHERE id = v_bill.id;

      v_remaining_alloc := v_remaining_alloc - v_alloc;
    ELSE
      -- Clear pending_verification back to unpaid if no allocation reached this item.
      UPDATE public.bills
      SET status = CASE WHEN status = 'pending_verification' THEN 'unpaid' ELSE status END
      WHERE id = v_bill.id;
    END IF;
  END LOOP;

  v_surplus := GREATEST(v_pay_amount - v_remaining_bill, 0);
  IF v_surplus > 0 THEN
    INSERT INTO public.house_credits (
      complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
    ) VALUES (
      v_complex_id, p_house_id, v_surplus, v_surplus, v_pay_id,
      'Kelebihan bayar tunai ' || v_receipt, v_user_id
    )
    ON CONFLICT (source_payment_id) DO NOTHING;
  END IF;

  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES (
    v_complex_id,
    v_cash_acc,
    'income',
    'Iuran Tunai',
    v_pay_amount,
    v_paid_date,
    format(
      'Pembayaran tunai Rumah %s-%s (%s) · penerima: %s%s · %s',
      v_house.block, v_house.number, to_char(v_month, 'YYYY-MM'), v_receiver,
      CASE WHEN v_notes IS NOT NULL THEN ' · ' || v_notes ELSE '' END,
      v_receipt
    ),
    v_user_id
  );

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    v_receiver,
    'payments',
    'Catat bayar tunai',
    'payments',
    v_pay_id,
    jsonb_build_object(
      'house_id', p_house_id,
      'month', to_char(v_month, 'YYYY-MM'),
      'amount_idr', v_pay_amount,
      'paid_at_date', v_paid_date,
      'receiver', v_receiver,
      'notes', v_notes,
      'receipt_number', v_receipt
    )
  );

  IF p_client_operation_id IS NOT NULL THEN
    INSERT INTO public.sync_queue_receipts (
      client_operation_id, complex_id, user_id, operation_type, result_payload
    ) VALUES (
      p_client_operation_id, v_complex_id, v_user_id, 'record_cash_payment',
      jsonb_build_object('payment_id', v_pay_id, 'amount_idr', v_pay_amount, 'receipt_number', v_receipt)
    )
    ON CONFLICT DO NOTHING;
  END IF;

  RETURN v_pay_id;
END;
$$;

REVOKE ALL ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) TO authenticated, service_role;

-- =============================================================================
-- 2. Reverse cash payment within 24 hours with full audit & accounting reversal
-- =============================================================================

CREATE OR REPLACE FUNCTION public.reverse_cash_payment(
  p_payment_id UUID,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_actor_name TEXT;
  v_reason TEXT := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
  v_existing JSONB;
  v_pay RECORD;
  v_credit RECORD;
  v_alloc RECORD;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat membatalkan pencatatan tunai.';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Isi alasan pembatalan minimal 3 huruf.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND user_id = v_user_id
    AND operation_type = 'reverse_cash_payment'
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
  IF NOT (v_pay.is_cash_payment OR coalesce(v_pay.receipt_number, '') LIKE 'TUNAI-%') THEN
    RAISE EXCEPTION 'NOT_CASH_PAYMENT: Hanya pencatatan bayar tunai yang dapat dibatalkan lewat menu ini.';
  END IF;
  IF v_pay.status = 'reversed' THEN
    RAISE EXCEPTION 'ALREADY_REVERSED: Pencatatan bayar tunai ini sudah dibatalkan sebelumnya.';
  END IF;
  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'INVALID_STATE: Status pembayaran tidak dapat dibatalkan.';
  END IF;
  IF NOW() > v_pay.created_at + INTERVAL '24 hours' THEN
    RAISE EXCEPTION 'REVERSAL_WINDOW_EXPIRED: Pembatalan pencatatan tunai hanya diperbolehkan dalam 24 jam setelah dicatat.';
  END IF;

  -- Check any credit created by this cash payment has not already been consumed.
  SELECT * INTO v_credit
  FROM public.house_credits
  WHERE source_payment_id = p_payment_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_credit.remaining_idr < v_credit.amount_idr THEN
      RAISE EXCEPTION 'CREDIT_ALREADY_USED: Sebagian saldo kredit dari pembayaran ini sudah terpakai tagihan lain.';
    END IF;
    UPDATE public.house_credits
    SET remaining_idr = 0,
        note = left(note || ' [Dibatalkan: ' || v_reason || ']', 300)
    WHERE id = v_credit.id;
  END IF;

  -- Restore bills using exact allocation rows when present.
  FOR v_alloc IN
    SELECT bill_id, amount_idr
    FROM public.cash_payment_allocations
    WHERE payment_id = p_payment_id
  LOOP
    UPDATE public.bills
    SET paid_amount_idr = GREATEST(paid_amount_idr - v_alloc.amount_idr, 0),
        status = CASE
          WHEN GREATEST(paid_amount_idr - v_alloc.amount_idr, 0) >= amount_idr THEN 'paid'
          ELSE 'unpaid'
        END
    WHERE id = v_alloc.bill_id;
  END LOOP;

  UPDATE public.payments
  SET status = 'reversed',
      reversed_at = NOW(),
      reversed_by = v_user_id,
      reversal_reason = v_reason
  WHERE id = p_payment_id;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    v_complex_id,
    v_pay.bank_account_id,
    'expense',
    'Pembatalan Iuran Tunai',
    v_pay.total_transfer_idr,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
    format('Pembatalan bayar tunai %s: %s', COALESCE(v_pay.receipt_number, p_payment_id::text), v_reason),
    v_user_id
  );

  SELECT full_name INTO v_actor_name FROM public.users WHERE id = v_user_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE(v_actor_name, 'Pengurus'),
    'payments',
    'Batalkan pencatatan bayar tunai',
    'payments',
    p_payment_id,
    jsonb_build_object('status', v_pay.status, 'amount_idr', v_pay.total_transfer_idr, 'receipt_number', v_pay.receipt_number),
    jsonb_build_object('status', 'reversed', 'reason', v_reason)
  );

  v_result := jsonb_build_object(
    'success', TRUE,
    'payment_id', p_payment_id,
    'status', 'reversed',
    'reversed_amount_idr', v_pay.total_transfer_idr
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'reverse_cash_payment', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) TO authenticated, service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0064', 'KA-05: Make record_cash_payment idempotent with explicit amount/date/receiver/notes and add 24h reverse_cash_payment with accounting reversal')
ON CONFLICT (version) DO NOTHING;
