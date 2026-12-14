-- Migration 0054:
--   S-01: record_payroll_paid records a real expense transaction, validates
--         non-negative amounts, and reduces active cash_advances.remaining_idr.
--   S-04: Add service_role-only get_system_capacity_metrics_service() for quota-check.
--   S-07: Validate complex_id + is_active on bank accounts in record_other_income,
--         create_account_transfer (with balance check), and submit_reconciliation.

-- ---------------------------------------------------------------------------
-- 1. S-01: public.record_payroll_paid
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_payroll_paid(
  UUID, DATE, BIGINT, BIGINT, NUMERIC, NUMERIC, BIGINT, BIGINT, BIGINT
);

CREATE OR REPLACE FUNCTION public.record_payroll_paid(
  p_guard_id UUID,
  p_month DATE,
  p_net_pay_idr BIGINT DEFAULT 0,
  p_base_salary_idr BIGINT DEFAULT 0,
  p_scheduled_shifts NUMERIC DEFAULT 0,
  p_attended_shifts NUMERIC DEFAULT 0,
  p_bonus_idr BIGINT DEFAULT 0,
  p_patrol_deduction_idr BIGINT DEFAULT 0,
  p_cash_advance_deduction_idr BIGINT DEFAULT 0,
  p_bank_account_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_existing RECORD;
  v_payslip_id UUID;
  v_guard_name TEXT;
  v_account_id UUID;
  v_tx_id UUID;
  v_remaining_deduct BIGINT := GREATEST(COALESCE(p_cash_advance_deduction_idr, 0), 0);
  v_adv RECORD;
  v_apply BIGINT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat gaji dibayar.';
  END IF;

  IF COALESCE(p_net_pay_idr, -1) < 0
     OR COALESCE(p_base_salary_idr, -1) < 0
     OR COALESCE(p_bonus_idr, -1) < 0
     OR COALESCE(p_patrol_deduction_idr, -1) < 0
     OR COALESCE(p_cash_advance_deduction_idr, -1) < 0 THEN
    RAISE EXCEPTION 'INVALID_PAYROLL: Nominal slip gaji tidak boleh negatif.';
  END IF;

  SELECT u.full_name INTO v_guard_name
  FROM public.guards g
  JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  SELECT id, is_locked, paid_transaction_id INTO v_existing
  FROM public.payslips
  WHERE guard_id = p_guard_id AND period_month = v_month AND complex_id = v_complex_id;

  IF v_existing.id IS NOT NULL AND v_existing.paid_transaction_id IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;

  IF p_net_pay_idr > 0 THEN
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id INTO v_account_id
      FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE;
    ELSE
      SELECT id INTO v_account_id
      FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND is_active = TRUE
      ORDER BY is_cash_register ASC, created_at ASC
      LIMIT 1;
    END IF;
    IF v_account_id IS NULL THEN
      RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening kas aktif untuk pembayaran gaji tidak ditemukan.';
    END IF;

    INSERT INTO public.transactions (
      complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
    )
    VALUES (
      v_complex_id,
      v_account_id,
      'expense',
      'Gaji Satpam',
      p_net_pay_idr,
      (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
      format('Gaji %s (%s)', COALESCE(v_guard_name, 'Satpam'), to_char(v_month, 'YYYY-MM')),
      v_user_id
    )
    RETURNING id INTO v_tx_id;
  END IF;

  IF v_existing.id IS NOT NULL THEN
    UPDATE public.payslips
    SET is_locked = TRUE,
        paid_transaction_id = v_tx_id,
        net_pay_idr = p_net_pay_idr
    WHERE id = v_existing.id
    RETURNING id INTO v_payslip_id;
  ELSE
    INSERT INTO public.payslips (
      complex_id, guard_id, period_month, base_salary_idr,
      scheduled_shifts, attended_shifts, prorated_base_idr,
      bonus_idr, patrol_deduction_idr, cash_advance_deduction_idr,
      net_pay_idr, is_locked, paid_transaction_id
    )
    VALUES (
      v_complex_id, p_guard_id, v_month, p_base_salary_idr,
      p_scheduled_shifts, p_attended_shifts, p_base_salary_idr,
      p_bonus_idr, p_patrol_deduction_idr, p_cash_advance_deduction_idr,
      p_net_pay_idr, TRUE, v_tx_id
    )
    RETURNING id INTO v_payslip_id;
  END IF;

  -- S-01: Reduce active cash advances in FIFO order.
  IF v_remaining_deduct > 0 THEN
    FOR v_adv IN
      SELECT id, remaining_idr
      FROM public.cash_advances
      WHERE complex_id = v_complex_id
        AND guard_id = p_guard_id
        AND status = 'approved'
        AND remaining_idr > 0
      ORDER BY created_at ASC
      FOR UPDATE
    LOOP
      EXIT WHEN v_remaining_deduct <= 0;
      v_apply := LEAST(v_adv.remaining_idr, v_remaining_deduct);
      UPDATE public.cash_advances
      SET remaining_idr = remaining_idr - v_apply,
          status = CASE WHEN remaining_idr - v_apply <= 0 THEN 'repaid' ELSE 'approved' END
      WHERE id = v_adv.id;
      v_remaining_deduct := v_remaining_deduct - v_apply;
    END LOOP;
  END IF;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'payroll',
    'Catat gaji dibayar ' || COALESCE(v_guard_name, '') || ' (' || to_char(v_month, 'YYYY-MM') || ')',
    'payslips', v_payslip_id, to_jsonb('Dibayar Rp' || p_net_pay_idr)
  );

  RETURN v_payslip_id;
END;
$$;

REVOKE ALL ON FUNCTION public.record_payroll_paid(
  UUID, DATE, BIGINT, BIGINT, NUMERIC, NUMERIC, BIGINT, BIGINT, BIGINT, UUID
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_payroll_paid(
  UUID, DATE, BIGINT, BIGINT, NUMERIC, NUMERIC, BIGINT, BIGINT, BIGINT, UUID
) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. S-04: Service-role capacity metrics for quota-check Edge Function
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_system_capacity_metrics_service()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
BEGIN
  RETURN jsonb_build_object(
    'db_size_bytes', pg_database_size(current_database()),
    'db_free_limit_bytes', 524288000,
    'complex_count', (SELECT count(*) FROM complexes),
    'active_users_count', (SELECT count(*) FROM users WHERE is_active = TRUE),
    'pending_notifications', (
      SELECT count(*) FROM notification_outbox WHERE status = 'pending'
    ),
    'patrol_photos_unarchived', (
      SELECT count(*) FROM patrol_photos WHERE deleted_from_storage_at IS NULL
    ),
    'measured_at', NOW()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_system_capacity_metrics_service() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_system_capacity_metrics_service() TO service_role;

-- ---------------------------------------------------------------------------
-- 3. S-07: Bank account complex + active + balance checks
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_other_income(
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_tx_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat pemasukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal harus lebih dari 0.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts
    WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening tidak ditemukan atau nonaktif.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'record_other_income'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'transaction_id') THEN
    RETURN (v_existing->>'transaction_id')::UUID;
  END IF;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES (
    v_complex_id, p_bank_account_id, 'income',
    left(btrim(COALESCE(p_category, 'Pemasukan Lain')), 60),
    p_amount_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
    left(btrim(COALESCE(p_description, '')), 300), v_user_id
  )
  RETURNING id INTO v_tx_id;

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'record_other_income',
    jsonb_build_object('transaction_id', v_tx_id)
  )
  ON CONFLICT DO NOTHING;

  RETURN v_tx_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_account_transfer(
  p_from_account_id UUID,
  p_to_account_id UUID,
  p_amount_idr BIGINT,
  p_note TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_clean_note TEXT := left(btrim(COALESCE(p_note, 'Transfer antar rekening')), 300);
  v_from_balance BIGINT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat melakukan transfer.';
  END IF;
  IF p_from_account_id = p_to_account_id THEN
    RAISE EXCEPTION 'SAME_ACCOUNT: Pilih rekening asal dan tujuan yang berbeda.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal transfer harus lebih dari 0.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND operation_type = 'account_transfer'
      AND user_id = v_user_id
      AND client_operation_id = v_op_id
  ) THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts
    WHERE id = p_from_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) OR NOT EXISTS (
    SELECT 1 FROM public.bank_accounts
    WHERE id = p_to_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening asal atau tujuan tidak ditemukan atau nonaktif.';
  END IF;

  SELECT
    COALESCE(ob.amount_idr, 0) + COALESCE((
      SELECT SUM(
        CASE
          WHEN t.tx_type = 'expense' THEN -t.amount_idr
          ELSE t.amount_idr
        END
      )
      FROM public.transactions t
      WHERE t.bank_account_id = ba.id
        AND t.complex_id = v_complex_id
        AND (NOT t.requires_second_approval OR t.second_approved_by IS NOT NULL)
    ), 0)
  INTO v_from_balance
  FROM public.bank_accounts ba
  LEFT JOIN public.opening_balances ob
    ON ob.bank_account_id = ba.id
   AND ob.complex_id = v_complex_id
  WHERE ba.id = p_from_account_id AND ba.complex_id = v_complex_id;

  IF COALESCE(v_from_balance, 0) < p_amount_idr THEN
    RAISE EXCEPTION 'INSUFFICIENT_BALANCE: Saldo rekening asal tidak mencukupi untuk transfer.';
  END IF;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES
    (v_complex_id, p_from_account_id, 'expense', 'Transfer Keluar', p_amount_idr, v_today, v_clean_note, v_user_id),
    (v_complex_id, p_to_account_id, 'income', 'Transfer Masuk', p_amount_idr, v_today, v_clean_note, v_user_id);

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'account_transfer',
    jsonb_build_object('ok', TRUE)
  )
  ON CONFLICT DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_reconciliation(
  p_account_id UUID,
  p_bank_statement_balance_idr BIGINT,
  p_variance_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_rec_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mengirim rekonsiliasi.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts
    WHERE id = p_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening tidak ditemukan atau nonaktif.';
  END IF;

  INSERT INTO public.reconciliations (
    complex_id, bank_account_id, statement_balance_idr, variance_note, submitted_by
  )
  VALUES (
    v_complex_id, p_account_id, p_bank_statement_balance_idr,
    NULLIF(btrim(COALESCE(p_variance_note, '')), ''), v_user_id
  )
  RETURNING id INTO v_rec_id;
  RETURN v_rec_id;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0054', 'S-01/S-04/S-07: Payroll transaction & cash-advance deduction, service capacity metrics, and bank account complex/active/balance guards')
ON CONFLICT (version) DO NOTHING;
