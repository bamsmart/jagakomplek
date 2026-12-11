-- Migration 0043: Guard payroll, cash advance, leave/shift offer, and rating RPCs
-- Closes T30.

ALTER TABLE public.payslips ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS rls_payslips_read ON public.payslips;
CREATE POLICY rls_payslips_read ON public.payslips
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
    OR EXISTS (
      SELECT 1 FROM public.guards g
      WHERE g.id = payslips.guard_id
        AND (g.user_id = current_app_user_id() OR app.is_guard_session(complex_id))
    )
  )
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
  p_cash_advance_deduction_idr BIGINT DEFAULT 0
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
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat gaji dibayar.';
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

  IF FOUND AND v_existing.paid_transaction_id IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;

  IF FOUND THEN
    UPDATE public.payslips
    SET is_locked = TRUE,
        paid_transaction_id = gen_random_uuid(),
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
      p_net_pay_idr, TRUE, gen_random_uuid()
    )
    RETURNING id INTO v_payslip_id;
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

REVOKE ALL ON FUNCTION public.record_payroll_paid(UUID, DATE, BIGINT, BIGINT, NUMERIC, NUMERIC, BIGINT, BIGINT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_payroll_paid(UUID, DATE, BIGINT, BIGINT, NUMERIC, NUMERIC, BIGINT, BIGINT, BIGINT) TO authenticated;

CREATE OR REPLACE FUNCTION public.request_cash_advance(
  p_guard_id UUID,
  p_amount_idr BIGINT,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_new_id UUID;
  v_clean_reason TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal kasbon harus lebih dari 0.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards
  WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  IF NOT (
    app.is_guard_session(v_complex_id)
    OR v_user_id = v_guard_user_id
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan kasbon untuk satpam ini.';
  END IF;

  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan kasbon wajib diisi.';
  END IF;

  INSERT INTO public.cash_advances (
    complex_id, guard_id, amount_idr, remaining_idr, reason, status
  )
  VALUES (
    v_complex_id, p_guard_id, p_amount_idr, p_amount_idr, v_clean_reason, 'pending'
  )
  RETURNING id INTO v_new_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'payroll',
    'Ajukan kasbon satpam', 'cash_advances', v_new_id, to_jsonb('Rp' || p_amount_idr)
  );

  RETURN v_new_id;
END;
$$;

REVOKE ALL ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_cash_advance(
  p_cash_advance_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_status TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat menyetujui kasbon.';
  END IF;

  SELECT status INTO v_status
  FROM public.cash_advances
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Data kasbon tidak ditemukan.';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Kasbon ini sudah diproses sebelumnya.';
  END IF;

  UPDATE public.cash_advances
  SET status = 'active',
      approved_by = v_user_id
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'payroll',
    'Setujui kasbon satpam', 'cash_advances', p_cash_advance_id, to_jsonb('pending'::TEXT), to_jsonb('active'::TEXT)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.approve_cash_advance(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_cash_advance(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.request_leave_or_swap(
  p_guard_id UUID,
  p_assignment_id UUID,
  p_request_type TEXT,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_offer_id UUID;
  v_leave_type TEXT;
  v_clean_reason TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  IF NOT (
    app.is_guard_session(v_complex_id)
    OR v_user_id = v_guard_user_id
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan izin/tukar shift.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.shift_assignments sa
    WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'ASSIGNMENT_NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;

  v_leave_type := CASE
    WHEN lower(COALESCE(p_request_type, '')) IN ('sakit') THEN 'sakit'
    WHEN lower(COALESCE(p_request_type, '')) IN ('darurat_hp') THEN 'darurat_hp'
    ELSE 'izin'
  END;
  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF v_clean_reason = '' THEN
    v_clean_reason := p_request_type;
  END IF;

  INSERT INTO public.leave_requests (
    complex_id, guard_id, assignment_id, leave_type, reason, status
  )
  VALUES (
    v_complex_id, p_guard_id, p_assignment_id, v_leave_type, v_clean_reason, 'pending'
  );

  INSERT INTO public.shift_offers (
    complex_id, assignment_id, reason, status
  )
  VALUES (
    v_complex_id, p_assignment_id, v_clean_reason, 'open'
  )
  RETURNING id INTO v_offer_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
    'Ajukan izin/tukar shift', 'shift_offers', v_offer_id, to_jsonb(v_clean_reason)
  );

  RETURN v_offer_id;
END;
$$;

REVOKE ALL ON FUNCTION public.request_leave_or_swap(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_leave_or_swap(UUID, UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.claim_shift_offer_v2(
  p_offer_id UUID,
  p_guard_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_offer RECORD;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Satpam tidak ditemukan.';
  END IF;

  IF NOT (
    app.is_guard_session(v_complex_id)
    OR v_user_id = v_guard_user_id
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengambil tawaran shift.';
  END IF;

  SELECT * INTO v_offer
  FROM public.shift_offers
  WHERE id = p_offer_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'open' THEN
    RAISE EXCEPTION 'ALREADY_CLAIMED: Tawaran shift sudah diambil satpam lain.';
  END IF;

  UPDATE public.shift_offers
  SET status = 'claimed',
      claimed_by_guard_id = p_guard_id,
      claimed_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
    'Ambil tawaran shift', 'shift_offers', p_offer_id, to_jsonb('claimed'::TEXT)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.claim_shift_offer_v2(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_shift_offer_v2(UUID, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_shift_offer(
  p_offer_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_offer RECORD;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya koordinator keamanan atau ketua yang dapat menyetujui pengganti.';
  END IF;

  SELECT * INTO v_offer
  FROM public.shift_offers
  WHERE id = p_offer_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'claimed' OR v_offer.claimed_by_guard_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_STATE: Tawaran shift belum diklaim atau sudah disetujui.';
  END IF;

  UPDATE public.shift_offers
  SET status = 'approved',
      approved_by = v_user_id,
      approved_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;

  UPDATE public.shift_assignments
  SET guard_id = v_offer.claimed_by_guard_id,
      updated_at = NOW()
  WHERE id = v_offer.assignment_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'schedule',
    'Setujui pengganti shift', 'shift_offers', p_offer_id, to_jsonb('approved'::TEXT)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.approve_shift_offer(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_shift_offer(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_guard_ratings(
  p_month DATE,
  p_ratings JSONB
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_house_id UUID;
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_item JSONB;
  v_guard_id UUID;
  v_stars NUMERIC;
  v_count INTEGER := 0;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id
      AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian satpam bulan ini sudah dikunci.';
  END IF;

  SELECT hm.house_id INTO v_house_id
  FROM public.house_members hm
  WHERE hm.complex_id = v_complex_id
    AND hm.user_id = v_user_id
    AND hm.is_active = TRUE
  ORDER BY hm.created_at ASC
  LIMIT 1;

  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah Anda belum terdaftar.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.ratings r
    WHERE r.complex_id = v_complex_id
      AND r.period_month = v_month
      AND r.house_id = v_house_id
      AND r.is_coordinator_rating = FALSE
  ) THEN
    RAISE EXCEPTION 'ALREADY_RATED: Rumah Anda sudah mengirim penilaian untuk bulan ini.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_ratings, '[]'::jsonb))
  LOOP
    v_guard_id := (v_item->>'guard_id')::UUID;
    v_stars := (v_item->>'stars')::NUMERIC;
    IF v_stars < 1 OR v_stars > 5 THEN
      RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
    END IF;
    INSERT INTO public.ratings (
      complex_id, period_month, guard_id, house_id, rater_user_id, is_coordinator_rating, stars
    )
    VALUES (
      v_complex_id, v_month, v_guard_id, v_house_id, v_user_id, FALSE, v_stars
    );
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_guard_ratings(DATE, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_guard_ratings(DATE, JSONB) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_coordinator_rating(
  p_guard_id UUID,
  p_month DATE,
  p_stars NUMERIC
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_month DATE := date_trunc('month', p_month)::DATE;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya koordinator keamanan atau ketua yang dapat memberi nilai koordinator.';
  END IF;
  IF p_stars < 1 OR p_stars > 5 THEN
    RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id
      AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian bulan ini sudah dikunci.';
  END IF;

  DELETE FROM public.ratings
  WHERE complex_id = v_complex_id
    AND period_month = v_month
    AND guard_id = p_guard_id
    AND is_coordinator_rating = TRUE;

  INSERT INTO public.ratings (
    complex_id, period_month, guard_id, rater_user_id, is_coordinator_rating, stars
  )
  VALUES (
    v_complex_id, v_month, p_guard_id, v_user_id, TRUE, p_stars
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_coordinator_rating(UUID, DATE, NUMERIC) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_coordinator_rating(UUID, DATE, NUMERIC) TO authenticated;

CREATE OR REPLACE FUNCTION public.lock_monthly_guard_ratings(
  p_month DATE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_month_key TEXT := to_char(date_trunc('month', p_month)::DATE, 'YYYY-MM');
  v_existing JSONB;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya koordinator keamanan atau ketua yang dapat mengunci penilaian.';
  END IF;

  SELECT config_value INTO v_existing
  FROM public.configurations
  WHERE complex_id = v_complex_id AND config_key = 'locked_rating_months';

  v_existing := COALESCE(v_existing, '{}'::jsonb) || jsonb_build_object(v_month_key, TRUE);

  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'locked_rating_months', v_existing, v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = v_existing, updated_by = v_user_id, updated_at = NOW();

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'ratings',
    'Kunci penilaian satpam ' || v_month_key, 'configurations', to_jsonb('locked'::TEXT)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.lock_monthly_guard_ratings(DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lock_monthly_guard_ratings(DATE) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0043', 'Add guard payroll, cash advance, leave/shift offer, and rating RPCs (T30)')
ON CONFLICT (version) DO NOTHING;
