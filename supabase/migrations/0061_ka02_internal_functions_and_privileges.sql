-- 0061_ka02_internal_functions_and_privileges.sql
-- KA-02 & SA-06: Move internal/atomic logic into private `app` schema with
-- defense-in-depth authorization checks, revoke default EXECUTE grants on future
-- functions in `public` and `app`, and lock every internal/trigger/cron
-- function to `service_role` / table owners only.

-- =============================================================================
-- 1. Private `app` implementations with defense-in-depth authorization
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

  -- Defense-in-depth: when called from an authenticated JWT session, verifier
  -- must match caller AND hold active executive committee role on that complex.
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

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at;

    v_dues_paid := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);

    IF v_expected_total > 0 AND v_dues_paid < v_expected_total THEN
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

    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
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
  v_row_count INTEGER := 0;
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
  LOOP
    FOR v_comp IN
      SELECT fc.id, fc.name, fc.is_routine, fc.billable_statuses, fc.start_month, fc.installment_months
      FROM public.fee_components fc
      WHERE fc.complex_id = p_complex_id
        AND fc.is_active = TRUE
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

      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      VALUES (p_complex_id, v_house.id, v_month, v_comp.id, v_comp.name, v_rate, 'unpaid')
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING;

      GET DIAGNOSTICS v_row_count = ROW_COUNT;
      v_inserted := v_inserted + v_row_count;
    END LOOP;
  END LOOP;

  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION app.claim_shift_offer_impl(
  p_offer_id UUID,
  p_guard_id UUID
)
RETURNS TABLE(claimed BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_offer RECORD;
  v_guard_ok BOOLEAN := FALSE;
BEGIN
  SELECT * INTO v_offer
  FROM public.shift_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Tawaran shift tidak ditemukan';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.guards g
    WHERE g.id = p_guard_id
      AND g.complex_id = v_offer.complex_id
      AND g.is_active = TRUE
  ) INTO v_guard_ok;

  IF NOT v_guard_ok THEN
    RETURN QUERY SELECT FALSE, 'Satpam tidak terdaftar aktif di komplek ini';
    RETURN;
  END IF;

  IF v_offer.status <> 'open' THEN
    RETURN QUERY SELECT FALSE, 'Shift sudah diambil';
    RETURN;
  END IF;

  UPDATE public.shift_offers
  SET status = 'claimed',
      claimed_by_guard_id = p_guard_id,
      claimed_at = NOW()
  WHERE id = p_offer_id;

  RETURN QUERY SELECT TRUE, 'Shift berhasil diambil, menunggu persetujuan koordinator';
END;
$$;

CREATE OR REPLACE FUNCTION app.execute_atomic_shift_swap_impl(
  p_swap_id UUID,
  p_approver_id UUID
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_swap RECORD;
  v_req_guard UUID;
  v_tgt_guard UUID;
  v_is_exec BOOLEAN := FALSE;
BEGIN
  IF p_approver_id IS NULL THEN
    RETURN QUERY SELECT FALSE, 'ID penyetuju tidak valid';
    RETURN;
  END IF;

  SELECT * INTO v_swap FROM public.shift_swaps WHERE id = p_swap_id FOR UPDATE;
  IF NOT FOUND OR v_swap.status <> 'pending_coordinator' THEN
    RETURN QUERY SELECT FALSE, 'Pengajuan tukar shift tidak dalam status menunggu';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id
    WHERE ct.complex_id = v_swap.complex_id
      AND ct.user_id = p_approver_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND u.complex_id = v_swap.complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND cr.code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris')
  ) INTO v_is_exec;

  IF NOT v_is_exec THEN
    RETURN QUERY SELECT FALSE, 'Hanya pengurus komplek yang dapat menyetujui tukar shift';
    RETURN;
  END IF;

  SELECT guard_id INTO v_req_guard FROM public.shift_assignments WHERE id = v_swap.requester_assignment_id FOR UPDATE;
  IF v_req_guard <> v_swap.requester_guard_id THEN
    RETURN QUERY SELECT FALSE, 'Jadwal pengaju sudah berubah';
    RETURN;
  END IF;

  IF v_swap.is_cross_swap AND v_swap.target_assignment_id IS NOT NULL THEN
    SELECT guard_id INTO v_tgt_guard FROM public.shift_assignments WHERE id = v_swap.target_assignment_id FOR UPDATE;
    IF v_tgt_guard <> v_swap.target_guard_id THEN
      RETURN QUERY SELECT FALSE, 'Jadwal pengganti sudah berubah';
      RETURN;
    END IF;

    UPDATE public.shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;

    UPDATE public.shift_assignments SET guard_id = v_swap.requester_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.target_assignment_id;
  ELSE
    UPDATE public.shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;
  END IF;

  UPDATE public.shift_swaps SET status = 'approved', approved_by = p_approver_id, approved_at = NOW()
  WHERE id = p_swap_id;

  RETURN QUERY SELECT TRUE, 'Tukar shift disetujui';
END;
$$;

REVOKE ALL ON FUNCTION app.verify_payment_atomic_impl(UUID, UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.generate_monthly_bills_impl(UUID, DATE) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.claim_shift_offer_impl(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.execute_atomic_shift_swap_impl(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.verify_payment_atomic_impl(UUID, UUID, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION app.generate_monthly_bills_impl(UUID, DATE) TO service_role;
GRANT EXECUTE ON FUNCTION app.claim_shift_offer_impl(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION app.execute_atomic_shift_swap_impl(UUID, UUID) TO service_role;

-- =============================================================================
-- 2. Thin `public.*` internal wrappers (revoked from PUBLIC/anon/authenticated)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.verify_payment_atomic(
  p_payment_id UUID,
  p_verifier_user_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT * FROM app.verify_payment_atomic_impl(p_payment_id, p_verifier_user_id, p_approve, p_rejection_reason);
$$;

CREATE OR REPLACE FUNCTION public.generate_monthly_bills(
  p_complex_id UUID,
  p_billing_month DATE
)
RETURNS INTEGER
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT app.generate_monthly_bills_impl(p_complex_id, p_billing_month);
$$;

CREATE OR REPLACE FUNCTION public.claim_shift_offer(
  p_offer_id UUID,
  p_guard_id UUID
)
RETURNS TABLE(claimed BOOLEAN, message TEXT)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT * FROM app.claim_shift_offer_impl(p_offer_id, p_guard_id);
$$;

CREATE OR REPLACE FUNCTION public.execute_atomic_shift_swap(
  p_swap_id UUID,
  p_approver_id UUID
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT * FROM app.execute_atomic_shift_swap_impl(p_swap_id, p_approver_id);
$$;

-- =============================================================================
-- 3. Update `verify_payment_idempotent` to derive verifier exclusively from JWT
--    session (`current_app_user_id()`) and call `app.verify_payment_atomic_impl`
-- =============================================================================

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
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'verify_payment', v_result)
  ON CONFLICT DO NOTHING;
  RETURN v_result;
END;
$$;

-- =============================================================================
-- 4. Lock all internal/trigger/cron functions & enforce explicit privilege sweep
-- =============================================================================

DO $$
DECLARE
  v_sig TEXT;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.verify_payment_atomic(uuid, uuid, boolean, text)',
    'public.generate_monthly_bills(uuid, date)',
    'public.claim_shift_offer(uuid, uuid)',
    'public.execute_atomic_shift_swap(uuid, uuid)',
    'public.issue_house_bills_single_month(uuid, date)',
    'public.issue_house_bills_for_month(uuid, date)',
    'public.fix_future_first_fee_rates()',
    'public.ensure_realtime_complex_tables()',
    'public.generate_join_code(integer)',
    'public.has_other_phone_reviewer(uuid, uuid)',
    'public.job_generate_monthly_bills(date)',
    'public.job_check_patrol_and_late_guards()',
    'public.job_daily_maintenance()',
    'public.job_monthly_rating_reminder()',
    'public.job_daily_unpaid_noon_reminder(date)',
    'public.job_health_report(interval)',
    'public.get_storage_usage_bytes()',
    'public.get_system_capacity_metrics_service()',
    'public.claim_pending_notifications(integer)',
    'public.log_audit_event()',
    'public.prevent_audit_log_mutation()',
    'public.prevent_transaction_delete()',
    'public.trg_outbox_on_payment_submitted()',
    'public.trg_outbox_on_emergency_alert()',
    'public.trg_outbox_on_announcement()',
    'public.trg_outbox_on_guard_shift_started()'
  ]
  LOOP
    IF to_regprocedure(v_sig) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', v_sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', v_sig);
    END IF;
  END LOOP;
END;
$$;

-- Sweep every non-extension function in `public`:
-- 1) Strip PUBLIC and anon from everything outside the explicit anon allowlist.
-- 2) Ensure `authenticated` has EXECUTE on all non-internal public RPCs & RLS helpers.
DO $$
DECLARE
  r RECORD;
  v_anon_allowlist TEXT[] := ARRAY[
    'lookup_complex_server',
    'current_app_user_id',
    'current_user_complex_id',
    'has_committee_role'
  ];
  v_internal_denylist TEXT[] := ARRAY[
    'verify_payment_atomic',
    'generate_monthly_bills',
    'claim_shift_offer',
    'execute_atomic_shift_swap',
    'issue_house_bills_single_month',
    'issue_house_bills_for_month',
    'fix_future_first_fee_rates',
    'ensure_realtime_complex_tables',
    'generate_join_code',
    'has_other_phone_reviewer',
    'job_generate_monthly_bills',
    'job_check_patrol_and_late_guards',
    'job_daily_maintenance',
    'job_monthly_rating_reminder',
    'job_daily_unpaid_noon_reminder',
    'job_health_report',
    'get_storage_usage_bytes',
    'get_system_capacity_metrics_service',
    'claim_pending_notifications',
    'log_audit_event',
    'prevent_audit_log_mutation',
    'prevent_transaction_delete',
    'trg_outbox_on_payment_submitted',
    'trg_outbox_on_emergency_alert',
    'trg_outbox_on_announcement',
    'trg_outbox_on_guard_shift_started'
  ];
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prokind IN ('f', 'p')
      AND NOT EXISTS (
        SELECT 1 FROM pg_depend d
        WHERE d.objid = p.oid AND d.deptype = 'e'
      )
  LOOP
    IF r.proname = ANY(v_internal_denylist) THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
    ELSIF r.proname = ANY(v_anon_allowlist) THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', r.sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated, service_role', r.sig);
    ELSE
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', r.sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', r.sig);
    END IF;
  END LOOP;
END;
$$;

-- Flip default privileges so future functions in `public` and `app` NEVER
-- inherit EXECUTE for PUBLIC, anon, or authenticated automatically.
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA app REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0061', 'KA-02 & SA-06: Move internal logic to app schema with role checks, lock internal public functions, and revoke default EXECUTE privileges')
ON CONFLICT (version) DO NOTHING;
