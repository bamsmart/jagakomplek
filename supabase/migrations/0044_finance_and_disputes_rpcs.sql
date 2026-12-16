-- Migration 0044: Finance, reconciliation, monthly book close, ad-hoc fee, and dispute RPCs
-- Closes T31.

CREATE TABLE IF NOT EXISTS public.payment_disputes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  payment_id UUID NOT NULL REFERENCES public.payments(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.users(id),
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'rejected')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, payment_id)
);

CREATE TABLE IF NOT EXISTS public.patrol_disputes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  round_id UUID NOT NULL REFERENCES public.patrol_rounds(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES public.guards(id),
  reason_category TEXT NOT NULL,
  explanation TEXT NOT NULL,
  is_approved BOOLEAN,
  decided_by UUID REFERENCES public.users(id),
  decision_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, round_id)
);

CREATE TABLE IF NOT EXISTS public.reconciliations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  bank_account_id UUID NOT NULL REFERENCES public.bank_accounts(id),
  statement_balance_idr BIGINT NOT NULL,
  variance_note TEXT,
  submitted_by UUID NOT NULL REFERENCES public.users(id),
  audited_by UUID REFERENCES public.users(id),
  audited_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.published_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  period_month DATE NOT NULL,
  notes TEXT,
  published_by UUID NOT NULL REFERENCES public.users(id),
  audited_by UUID REFERENCES public.users(id),
  audited_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, period_month)
);

ALTER TABLE public.payment_disputes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patrol_disputes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reconciliations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.published_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_payment_disputes_read ON public.payment_disputes;
CREATE POLICY rls_payment_disputes_read ON public.payment_disputes
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    user_id = current_app_user_id()
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'pemeriksa_kas'])
  )
);

DROP POLICY IF EXISTS rls_patrol_disputes_read ON public.patrol_disputes;
CREATE POLICY rls_patrol_disputes_read ON public.patrol_disputes
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'pemeriksa_kas'])
    OR EXISTS (SELECT 1 FROM public.guards g WHERE g.id = patrol_disputes.guard_id AND g.user_id = current_app_user_id())
  )
);

DROP POLICY IF EXISTS rls_reconciliations_read ON public.reconciliations;
CREATE POLICY rls_reconciliations_read ON public.reconciliations
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_published_reports_read ON public.published_reports;
CREATE POLICY rls_published_reports_read ON public.published_reports
FOR SELECT USING (complex_id = current_user_complex_id());

-- 1. Cash payment recorded by committee
CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE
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
  v_total BIGINT;
  v_cash_acc UUID;
  v_pay_id UUID;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat bayar tunai.';
  END IF;

  SELECT COALESCE(SUM(amount_idr - paid_amount_idr), 0) INTO v_total
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = v_month
    AND status IN ('unpaid', 'pending_verification');

  IF v_total <= 0 THEN
    RAISE EXCEPTION 'NO_UNPAID_BILLS: Tidak ada tagihan belum lunas untuk bulan ini.';
  END IF;

  SELECT id INTO v_cash_acc
  FROM public.bank_accounts
  WHERE complex_id = v_complex_id AND is_active = TRUE
  ORDER BY is_cash_register DESC, created_at ASC
  LIMIT 1;
  IF v_cash_acc IS NULL THEN
    RAISE EXCEPTION 'NO_BANK_ACCOUNT: Rekening/kas tidak ditemukan.';
  END IF;

  INSERT INTO public.payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    status, verified_by, verified_at, receipt_number
  )
  VALUES (
    v_complex_id, p_house_id, v_user_id, v_cash_acc, ARRAY[v_month],
    v_total, 0, v_total,
    'approved', v_user_id, NOW(), 'TUNAI-' || to_char(NOW(), 'YYYYMMDDHH24MISS')
  )
  RETURNING id INTO v_pay_id;

  UPDATE public.bills
  SET status = 'paid',
      paid_amount_idr = amount_idr
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = v_month
    AND status IN ('unpaid', 'pending_verification');

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES (
    v_complex_id, v_cash_acc, 'income', 'Iuran Tunai', v_total,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
    'Pembayaran tunai iuran ' || to_char(v_month, 'YYYY-MM'), v_user_id
  );

  RETURN v_pay_id;
END;
$$;
REVOKE ALL ON FUNCTION public.record_cash_payment(UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_cash_payment(UUID, DATE) TO authenticated;

-- 2. Other income
CREATE OR REPLACE FUNCTION public.record_other_income(
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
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

  RETURN v_tx_id;
END;
$$;
REVOKE ALL ON FUNCTION public.record_other_income(UUID, TEXT, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_other_income(UUID, TEXT, BIGINT, TEXT) TO authenticated;

-- 3. Account transfer
CREATE OR REPLACE FUNCTION public.create_account_transfer(
  p_from_account_id UUID,
  p_to_account_id UUID,
  p_amount_idr BIGINT,
  p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_clean_note TEXT := left(btrim(COALESCE(p_note, 'Transfer antar rekening')), 300);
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

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES
    (v_complex_id, p_from_account_id, 'expense', 'Transfer Keluar', p_amount_idr, v_today, v_clean_note, v_user_id),
    (v_complex_id, p_to_account_id, 'income', 'Transfer Masuk', p_amount_idr, v_today, v_clean_note, v_user_id);
END;
$$;
REVOKE ALL ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT) TO authenticated;

-- 4. Second approval on large expense
CREATE OR REPLACE FUNCTION public.approve_second_expense(p_tx_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_tx RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus berwenang yang dapat menyetujui.';
  END IF;

  SELECT * INTO v_tx FROM public.transactions WHERE id = p_tx_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Transaksi tidak ditemukan.';
  END IF;
  IF v_tx.input_by = v_user_id THEN
    RAISE EXCEPTION 'SAME_OFFICER: Persetujuan kedua harus dilakukan oleh pengurus lain.';
  END IF;
  IF v_tx.second_approved_by IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_APPROVED: Pengeluaran ini sudah disetujui.';
  END IF;

  UPDATE public.transactions
  SET second_approved_by = v_user_id,
      second_approved_at = NOW()
  WHERE id = p_tx_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.approve_second_expense(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_second_expense(UUID) TO authenticated;

-- 5-6. Reconciliation submit & audit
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
REVOKE ALL ON FUNCTION public.submit_reconciliation(UUID, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_reconciliation(UUID, BIGINT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_reconciliation_audited(p_rec_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'pemeriksa_kas']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemeriksa kas atau ketua yang dapat mengaudit rekonsiliasi.';
  END IF;

  UPDATE public.reconciliations
  SET audited_by = v_user_id,
      audited_at = NOW()
  WHERE id = p_rec_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_reconciliation_audited(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_reconciliation_audited(UUID) TO authenticated;

-- 7-8. Close monthly book & audit report
CREATE OR REPLACE FUNCTION public.close_monthly_book(
  p_month DATE,
  p_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat menutup buku.';
  END IF;

  INSERT INTO public.published_reports (
    complex_id, period_month, notes, published_by
  )
  VALUES (
    v_complex_id, v_month, NULLIF(btrim(COALESCE(p_notes, '')), ''), v_user_id
  )
  ON CONFLICT (complex_id, period_month)
  DO UPDATE SET notes = EXCLUDED.notes, published_by = v_user_id
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.close_monthly_book(DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.close_monthly_book(DATE, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_report_audited(p_report_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'pemeriksa_kas']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemeriksa kas atau ketua yang dapat mengaudit laporan.';
  END IF;

  UPDATE public.published_reports
  SET audited_by = v_user_id,
      audited_at = NOW()
  WHERE id = p_report_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_report_audited(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_report_audited(UUID) TO authenticated;

-- 9-11. Payment & patrol disputes
CREATE OR REPLACE FUNCTION public.submit_payment_dispute(
  p_payment_id UUID,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pay RECORD;
  v_clean TEXT := left(btrim(COALESCE(p_reason, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF length(v_clean) < 10 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan sanggahan minimal 10 karakter.';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Pembayaran tidak ditemukan.';
  END IF;
  IF v_pay.status <> 'rejected' THEN
    RAISE EXCEPTION 'NOT_REJECTED: Hanya pembayaran yang ditolak yang dapat disanggah.';
  END IF;

  INSERT INTO public.payment_disputes (complex_id, payment_id, user_id, reason)
  VALUES (v_complex_id, p_payment_id, v_user_id, v_clean)
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_payment_dispute(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_payment_dispute(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_patrol_dispute(
  p_round_id UUID,
  p_guard_id UUID,
  p_reason_category TEXT,
  p_explanation TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_clean TEXT := left(btrim(COALESCE(p_explanation, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF length(v_clean) < 5 THEN
    RAISE EXCEPTION 'EMPTY_REASON: Penjelasan sanggahan minimal 5 karakter.';
  END IF;

  INSERT INTO public.patrol_disputes (
    complex_id, round_id, guard_id, reason_category, explanation
  )
  VALUES (
    v_complex_id, p_round_id, p_guard_id,
    left(btrim(COALESCE(p_reason_category, 'Lainnya')), 60), v_clean
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_patrol_dispute(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_patrol_dispute(UUID, UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_patrol_dispute(
  p_dispute_id UUID,
  p_accept BOOLEAN,
  p_decision_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_disp RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya koordinator keamanan atau ketua yang dapat memutus sanggahan.';
  END IF;

  SELECT * INTO v_disp FROM public.patrol_disputes WHERE id = p_dispute_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Sanggahan tidak ditemukan.';
  END IF;
  IF v_disp.is_approved IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Sanggahan ini sudah diputuskan.';
  END IF;

  UPDATE public.patrol_disputes
  SET is_approved = p_accept,
      decided_by = v_user_id,
      decision_note = NULLIF(btrim(COALESCE(p_decision_note, '')), '')
  WHERE id = p_dispute_id AND complex_id = v_complex_id;

  UPDATE public.patrol_rounds
  SET status = CASE WHEN p_accept THEN 'excused_incident' ELSE 'missed' END
  WHERE id = v_disp.round_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.decide_patrol_dispute(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_patrol_dispute(UUID, BOOLEAN, TEXT) TO authenticated;

-- 12. Ad-hoc fee
CREATE OR REPLACE FUNCTION public.create_ad_hoc_fee(
  p_name TEXT,
  p_monthly_amount_idr BIGINT,
  p_start_month DATE,
  p_installment_months INTEGER,
  p_target_statuses TEXT[]
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_comp_id UUID;
  v_start DATE := date_trunc('month', p_start_month)::DATE;
  v_idx INTEGER;
  v_month DATE;
  v_house RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat membuat iuran tambahan.';
  END IF;
  IF p_installment_months < 1 OR p_installment_months > 24 THEN
    RAISE EXCEPTION 'INVALID_DURATION: Durasi cicilan harus 1 sampai 24 bulan.';
  END IF;

  INSERT INTO public.fee_components (
    complex_id, name, is_routine, billable_statuses, start_month, installment_months
  )
  VALUES (
    v_complex_id, left(btrim(p_name), 80), FALSE, p_target_statuses, v_start, p_installment_months
  )
  RETURNING id INTO v_comp_id;

  INSERT INTO public.fee_rates (complex_id, component_id, amount_idr, effective_month, approved_by, approved_at)
  VALUES (v_complex_id, v_comp_id, p_monthly_amount_idr, v_start, v_user_id, NOW());

  FOR v_idx IN 0..(p_installment_months - 1) LOOP
    v_month := (v_start + (v_idx || ' months')::INTERVAL)::DATE;
    FOR v_house IN
      SELECT id FROM public.houses
      WHERE complex_id = v_complex_id
        AND merged_into_house_id IS NULL
        AND status = ANY(p_target_statuses)
    LOOP
      INSERT INTO public.bills (
        complex_id, house_id, component_id, billing_month, item_label, amount_idr
      )
      VALUES (
        v_complex_id, v_house.id, v_comp_id, v_month, left(btrim(p_name), 80), p_monthly_amount_idr
      )
      ON CONFLICT DO NOTHING;
    END LOOP;
  END LOOP;

  RETURN v_comp_id;
END;
$$;
REVOKE ALL ON FUNCTION public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0044', 'Add finance, reconciliation, monthly book close, ad-hoc fee, and dispute RPCs (T31)')
ON CONFLICT (version) DO NOTHING;
