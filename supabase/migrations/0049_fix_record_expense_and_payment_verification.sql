-- Migration 0049:
-- K-02: Fix record_expense_idempotent (remove nonexistent bank_accounts.balance_idr;
--       compute balance from opening_balances + SUM(transactions)).
-- K-03: Fix verify_payment_atomic rejection branch so rejected bills return to 'unpaid'
--       (unless another pending payment covers the same month).
-- K-04: Fix verify_payment_atomic approval branch:
--       - Prevent self-approval (submitted_by = p_verifier_user_id).
--       - Only update 'pending_verification' bills created <= payment.created_at (never exempt).
--       - Mark payment 'underpaid' if transfer minus unique code < expected owed.

CREATE OR REPLACE FUNCTION public.record_expense_idempotent(
  p_client_operation_id UUID,
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT,
  p_tx_date DATE,
  p_proof_url TEXT DEFAULT NULL,
  p_linked_component_id UUID DEFAULT NULL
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
  v_acc RECORD;
  v_tx_id UUID;
  v_current_balance BIGINT := 0;
  v_new_balance BIGINT := 0;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya Ketua atau Bendahara yang dapat mencatat pengeluaran kas.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 OR length(trim(COALESCE(p_description, ''))) = 0 THEN
    RAISE EXCEPTION 'INVALID_EXPENSE';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND user_id = v_user_id
    AND operation_type = 'record_expense'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT id
  INTO v_acc
  FROM bank_accounts
  WHERE id = p_bank_account_id
    AND complex_id = v_complex_id
    AND is_active = TRUE
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND';
  END IF;

  v_current_balance :=
    COALESCE(
      (SELECT ob.amount_idr FROM opening_balances ob WHERE ob.bank_account_id = v_acc.id),
      0
    )
    + COALESCE(
      (
        SELECT SUM(
          CASE
            WHEN t.tx_type = 'expense' THEN -t.amount_idr
            ELSE t.amount_idr
          END
        )
        FROM transactions t
        WHERE t.complex_id = v_complex_id
          AND t.bank_account_id = v_acc.id
      ),
      0
    );

  INSERT INTO transactions (
    complex_id,
    bank_account_id,
    tx_type,
    category,
    amount_idr,
    tx_date,
    description,
    proof_url,
    linked_component_id,
    requires_second_approval,
    input_by
  ) VALUES (
    v_complex_id,
    v_acc.id,
    'expense',
    left(trim(COALESCE(p_category, 'Operasional')), 80),
    p_amount_idr,
    COALESCE(p_tx_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date),
    left(trim(p_description), 500),
    NULLIF(trim(COALESCE(p_proof_url, '')), ''),
    p_linked_component_id,
    p_amount_idr >= 1000000,
    v_user_id
  )
  RETURNING id INTO v_tx_id;

  v_new_balance := v_current_balance - p_amount_idr;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'transactions',
    'transactions',
    v_tx_id,
    'Input pengeluaran kas',
    jsonb_build_object('balance_idr', v_current_balance),
    jsonb_build_object('balance_idr', v_new_balance, 'amount_idr', p_amount_idr, 'description', left(trim(p_description), 160))
  );

  v_result := jsonb_build_object(
    'transaction_id', v_tx_id,
    'new_balance_idr', v_new_balance
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'record_expense', v_result
  );

  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_payment_atomic(
  p_payment_id UUID,
  p_verifier_user_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_pay RECORD;
  v_is_own_house BOOLEAN;
  v_receipt TEXT;
  v_expected_total BIGINT := 0;
  v_dues_paid BIGINT := 0;
  v_remaining BIGINT := 0;
  v_bill RECORD;
  v_alloc BIGINT := 0;
BEGIN
  SELECT * INTO v_pay FROM payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran tidak ditemukan';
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
    SELECT 1 FROM house_members hm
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

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at;

    v_dues_paid := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);

    IF v_expected_total > 0 AND v_dues_paid < v_expected_total THEN
      UPDATE payments
      SET status = 'underpaid',
          verified_by = p_verifier_user_id,
          verified_at = NOW(),
          receipt_number = v_receipt
      WHERE id = p_payment_id;

      v_remaining := v_dues_paid;
      FOR v_bill IN
        SELECT b.id, b.amount_idr, b.paid_amount_idr
        FROM bills b
        WHERE b.complex_id = v_pay.complex_id
          AND b.house_id = v_pay.house_id
          AND b.billing_month = ANY(v_pay.billing_months)
          AND b.status = 'pending_verification'
          AND b.created_at <= v_pay.created_at
        ORDER BY b.billing_month ASC, b.id ASC
        FOR UPDATE
      LOOP
        v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining);
        UPDATE bills
        SET paid_amount_idr = v_bill.paid_amount_idr + v_alloc,
            status = CASE
              WHEN v_bill.paid_amount_idr + v_alloc >= v_bill.amount_idr THEN 'paid'
              ELSE 'unpaid'
            END
        WHERE id = v_bill.id;
        v_remaining := v_remaining - v_alloc;
      END LOOP;

      INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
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

    UPDATE payments
    SET status = 'approved',
        verified_by = p_verifier_user_id,
        verified_at = NOW(),
        receipt_number = v_receipt
    WHERE id = p_payment_id;

    UPDATE bills
    SET status = 'paid',
        paid_amount_idr = amount_idr
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND created_at <= v_pay.created_at;

    INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (
      v_pay.complex_id,
      v_pay.bank_account_id,
      'income',
      'Iuran warga',
      v_pay.total_transfer_idr,
      (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
      'Pembayaran iuran rumah · kuitansi ' || v_receipt,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, 'Pembayaran diterima';
  ELSE
    UPDATE payments
    SET status = 'rejected',
        rejection_reason = COALESCE(p_rejection_reason, 'Bukti tidak sesuai mutasi'),
        verified_by = p_verifier_user_id,
        verified_at = NOW()
    WHERE id = p_payment_id;

    UPDATE bills
    SET status = 'unpaid'
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND NOT EXISTS (
        SELECT 1 FROM payments p2
        WHERE p2.id <> v_pay.id
          AND p2.house_id = v_pay.house_id
          AND p2.status = 'pending'
          AND billing_month = ANY(p2.billing_months)
      );

    RETURN QUERY SELECT TRUE, 'Pembayaran ditolak';
  END IF;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0049', 'Fix record_expense_idempotent balance calculation and verify_payment_atomic reject/underpaid/self-approval')
ON CONFLICT (version) DO NOTHING;
