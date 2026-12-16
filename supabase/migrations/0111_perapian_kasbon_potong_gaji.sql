-- 0111_perapian_kasbon_potong_gaji.sql
-- Perapian: potongan kasbon saat gaji dicatat dibayar.
--
-- Bug lama (sejak 0054/0058):
--   * approve_cash_advance menandai kasbon 'active', tetapi record_payroll_paid
--     hanya memotong kasbon berstatus 'approved'. Akibatnya kasbon tidak pernah
--     berkurang walau gaji sudah dipotong, dan satpam tidak bisa mengajukan
--     kasbon baru selamanya (ADVANCE_ALREADY_ACTIVE).
--   * Kasbon yang lunas ditandai 'repaid', status yang tidak diizinkan tabel
--     cash_advances, sehingga pencatatan gaji gagal total.
-- Perbaikan: potong kasbon 'approved' maupun 'active', dan tandai 'settled'
-- saat sisa kasbon nol.
--
-- Juga: dua ketukan cepat pada "Ajukan kasbon" tidak lagi bisa membuat dua
-- kasbon menunggu sekaligus (kunci per satpam selama transaksi).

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
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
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
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat gaji dibayar.';
  END IF;
  IF COALESCE(p_net_pay_idr, -1) < 0 OR COALESCE(p_base_salary_idr, -1) < 0
     OR COALESCE(p_bonus_idr, -1) < 0 OR COALESCE(p_patrol_deduction_idr, -1) < 0
     OR COALESCE(p_cash_advance_deduction_idr, -1) < 0 THEN
    RAISE EXCEPTION 'INVALID_PAYROLL: Nominal slip gaji tidak boleh negatif.';
  END IF;
  SELECT u.full_name INTO v_guard_name FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT id, is_locked, paid_transaction_id INTO v_existing FROM public.payslips
  WHERE guard_id = p_guard_id AND period_month = v_month AND complex_id = v_complex_id;
  IF v_existing.id IS NOT NULL AND v_existing.paid_transaction_id IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;
  IF p_net_pay_idr > 0 THEN
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE;
    ELSE
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND is_active = TRUE ORDER BY is_cash_register ASC, created_at ASC LIMIT 1;
    END IF;
    IF v_account_id IS NULL THEN
      RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening kas aktif untuk pembayaran gaji tidak ditemukan.';
    END IF;
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Gaji Satpam', p_net_pay_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Gaji %s (%s)', COALESCE(v_guard_name, 'Satpam'), to_char(v_month, 'YYYY-MM')), v_user_id)
    RETURNING id INTO v_tx_id;
  END IF;
  IF v_existing.id IS NOT NULL THEN
    UPDATE public.payslips SET is_locked = TRUE, paid_transaction_id = v_tx_id, net_pay_idr = p_net_pay_idr
    WHERE id = v_existing.id RETURNING id INTO v_payslip_id;
  ELSE
    INSERT INTO public.payslips (
      complex_id, guard_id, period_month, base_salary_idr, scheduled_shifts, attended_shifts,
      prorated_base_idr, bonus_idr, patrol_deduction_idr, cash_advance_deduction_idr,
      net_pay_idr, is_locked, paid_transaction_id
    ) VALUES (
      v_complex_id, p_guard_id, v_month, p_base_salary_idr, p_scheduled_shifts, p_attended_shifts,
      p_base_salary_idr, p_bonus_idr, p_patrol_deduction_idr, p_cash_advance_deduction_idr,
      p_net_pay_idr, TRUE, v_tx_id
    )
    RETURNING id INTO v_payslip_id;
  END IF;
  IF v_remaining_deduct > 0 THEN
    FOR v_adv IN
      SELECT id, remaining_idr FROM public.cash_advances
      WHERE complex_id = v_complex_id AND guard_id = p_guard_id
        AND status IN ('approved', 'active') AND remaining_idr > 0
      ORDER BY created_at ASC FOR UPDATE
    LOOP
      EXIT WHEN v_remaining_deduct <= 0;
      v_apply := LEAST(v_adv.remaining_idr, v_remaining_deduct);
      UPDATE public.cash_advances
      SET remaining_idr = remaining_idr - v_apply,
          status = CASE WHEN remaining_idr - v_apply <= 0 THEN 'settled' ELSE status END
      WHERE id = v_adv.id;
      v_remaining_deduct := v_remaining_deduct - v_apply;
    END LOOP;
  END IF;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll',
          'Catat gaji dibayar ' || COALESCE(v_guard_name, '') || ' (' || to_char(v_month, 'YYYY-MM') || ')',
          'payslips', v_payslip_id, to_jsonb('Dibayar Rp' || p_net_pay_idr));
  RETURN v_payslip_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- Kasbon: satu pengajuan per satpam pada saat yang sama
-- ---------------------------------------------------------------------------
ALTER FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID)
  RENAME TO perapian_request_cash_advance_impl;
ALTER FUNCTION public.perapian_request_cash_advance_impl(UUID, BIGINT, TEXT, UUID)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app.perapian_request_cash_advance_impl(UUID, BIGINT, TEXT, UUID)
  FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.request_cash_advance(
  p_guard_id UUID,
  p_amount_idr BIGINT,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  -- Pengajuan kedua untuk satpam yang sama menunggu yang pertama selesai,
  -- lalu ditolak oleh cek ADVANCE_ALREADY_ACTIVE.
  PERFORM pg_advisory_xact_lock(hashtextextended('cash_advance:' || COALESCE(p_guard_id::text, ''), 0));
  RETURN app.perapian_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
END;
$$;
REVOKE ALL ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) TO authenticated;

-- Data lama: kasbon yang sudah lunas tetapi masih 'approved'/'active'.
UPDATE public.cash_advances
SET status = 'settled'
WHERE status IN ('approved', 'active') AND remaining_idr <= 0;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0111', 'Perapian: potongan kasbon saat gaji dibayar, satu pengajuan kasbon per satpam')
ON CONFLICT (version) DO NOTHING;
