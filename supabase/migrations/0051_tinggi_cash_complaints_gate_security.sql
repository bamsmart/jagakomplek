-- Migration 0051:
-- T-01: Prevent double-counting cash payment + pending transfer, and avoid same-second receipt collisions.
-- T-02: Protect anonymous complaint reporter identity in complaint_history & count quota per reporter.
-- T-03: Enforce role/house/guard/complex checks on gate, package, logbook, house-watch, dispute, and schedule ack RPCs.

-- ---------------------------------------------------------------------------
-- 1. T-01: record_cash_payment
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_total BIGINT;
  v_cash_acc UUID;
  v_pay_id UUID;
  v_receipt TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat bayar tunai.';
  END IF;

  -- Lock bills for this house & month first to serialize against concurrent transfer verification.
  PERFORM 1
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = v_month
  FOR UPDATE;

  SELECT COALESCE(SUM(amount_idr - paid_amount_idr), 0) INTO v_total
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = v_month
    AND status IN ('unpaid', 'pending_verification');

  IF v_total <= 0 THEN
    RAISE EXCEPTION 'NO_UNPAID_BILLS: Tidak ada tagihan belum lunas untuk bulan ini.';
  END IF;

  -- Supersede any pending transfer proofs for this house & month so they cannot be approved later.
  UPDATE public.payments
  SET status = 'rejected',
      rejection_reason = 'Digantikan pembayaran tunai oleh pengurus',
      verified_by = v_user_id,
      verified_at = NOW()
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND status = 'pending'
    AND v_month = ANY(billing_months);

  SELECT id INTO v_cash_acc
  FROM public.bank_accounts
  WHERE complex_id = v_complex_id AND is_active = TRUE
  ORDER BY is_cash_register DESC, created_at ASC
  LIMIT 1;
  IF v_cash_acc IS NULL THEN
    RAISE EXCEPTION 'NO_BANK_ACCOUNT: Rekening/kas tidak ditemukan.';
  END IF;

  v_receipt := 'TUNAI-' || to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYYMMDDHH24MISS') || '-' || upper(substring(gen_random_uuid()::text, 1, 4));

  INSERT INTO public.payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    status, verified_by, verified_at, receipt_number
  )
  VALUES (
    v_complex_id, p_house_id, v_user_id, v_cash_acc, ARRAY[v_month],
    v_total, 0, v_total,
    'approved', v_user_id, NOW(), v_receipt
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

-- ---------------------------------------------------------------------------
-- 2. T-02: Anonymous complaint protection & per-reporter quota
-- ---------------------------------------------------------------------------

ALTER TABLE public.complaint_history
  ALTER COLUMN changed_by DROP NOT NULL;

CREATE OR REPLACE FUNCTION public.submit_complaint(
  p_house_id UUID,
  p_category TEXT,
  p_description TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE,
  p_location_label TEXT DEFAULT NULL,
  p_before_photo_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := trim(COALESCE(p_category, 'umum'));
  v_anon_count INTEGER;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris'])
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF COALESCE(p_is_anonymous, FALSE) THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM complaints
    WHERE complex_id = v_complex_id
      AND reporter_user_id = v_user_id
      AND is_anonymous = TRUE
      AND date_trunc('month', created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  INSERT INTO complaints (
    complex_id,
    house_id,
    reporter_user_id,
    is_anonymous,
    category,
    description,
    location_label,
    before_photo_url,
    status
  ) VALUES (
    v_complex_id,
    p_house_id,
    v_user_id,
    COALESCE(p_is_anonymous, FALSE),
    left(v_cat, 60),
    left(v_desc, 2000),
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    NULLIF(trim(COALESCE(p_before_photo_url, '')), ''),
    'received'
  )
  RETURNING id INTO v_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id,
    v_id,
    NULL,
    'received',
    'Laporan diterima',
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE v_user_id END
  );

  RETURN jsonb_build_object('complaint_id', v_id);
END;
$$;

DROP POLICY IF EXISTS rls_complaint_history_read ON public.complaint_history;
CREATE POLICY rls_complaint_history_read ON public.complaint_history
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND EXISTS (
    SELECT 1 FROM public.complaints c
    WHERE c.id = complaint_history.complaint_id
      AND c.complex_id = current_user_complex_id()
  )
);

-- ---------------------------------------------------------------------------
-- 3. T-03: Role & complex scoping for gate/guard RPCs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.allow_guest_visit(p_visit_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT target_house_id INTO v_house_id
  FROM public.guest_visits
  WHERE id = p_visit_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Kunjungan tamu tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = v_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengizinkan tamu untuk rumah ini.';
  END IF;

  UPDATE public.guest_visits
  SET status = 'allowed'
  WHERE id = p_visit_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_package_picked_up(
  p_package_id UUID,
  p_picker_name TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pkg RECORD;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT id, house_id, status INTO v_pkg
  FROM public.packages
  WHERE id = p_package_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Paket tidak ditemukan.';
  END IF;
  IF v_pkg.status = 'picked_up' THEN
    RAISE EXCEPTION 'ALREADY_PICKED_UP: Paket sudah diambil sebelumnya.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = v_pkg.house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak menandai pengambilan paket untuk rumah ini.';
  END IF;

  UPDATE public.packages
  SET status = 'picked_up',
      picked_up_by_name = left(btrim(COALESCE(p_picker_name, '')), 60),
      picked_up_at = NOW()
  WHERE id = p_package_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_logbook_entry(
  p_guard_id UUID DEFAULT NULL,
  p_notes TEXT DEFAULT '',
  p_inventory_summary TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mengisi logbook pos.';
  END IF;
  IF p_guard_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.guards g
    WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;

  INSERT INTO public.guard_logbook (
    complex_id, guard_id, entry_type, notes, inventory_snapshot
  )
  VALUES (
    v_complex_id, p_guard_id, 'handover',
    left(btrim(COALESCE(p_notes, '')), 500),
    jsonb_build_object('inventory', left(btrim(COALESCE(p_inventory_summary, '')), 300))
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_entrusted_checked(
  p_house_id UUID,
  p_note TEXT DEFAULT '',
  p_photo_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mencatat cek rumah kosong.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;

  INSERT INTO public.house_watch_checks (
    complex_id, house_id, note, photo_url
  )
  VALUES (
    v_complex_id, p_house_id,
    left(btrim(COALESCE(p_note, '')), 300),
    NULLIF(btrim(COALESCE(p_photo_url, '')), '')
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_patrol_dispute(
  p_round_id UUID,
  p_guard_id UUID,
  p_reason_category TEXT,
  p_explanation TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_clean TEXT := left(btrim(COALESCE(p_explanation, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan sanggahan atas nama satpam ini.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.patrol_rounds pr
    WHERE pr.id = p_round_id AND pr.complex_id = v_complex_id AND pr.guard_id = p_guard_id
  ) THEN
    RAISE EXCEPTION 'ROUND_NOT_FOUND: Ronde patroli satpam tidak ditemukan.';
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

CREATE OR REPLACE FUNCTION public.acknowledge_schedule_change(p_assignment_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_guard_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT guard_id INTO v_guard_id
  FROM public.shift_assignments
  WHERE id = p_assignment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;
  IF NOT (
    v_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengonfirmasi jadwal satpam lain.';
  END IF;

  UPDATE public.shift_assignments
  SET acknowledged_at = NOW(),
      updated_at = NOW()
  WHERE id = p_assignment_id AND complex_id = v_complex_id;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0051', 'Harden cash payment, anonymous complaints, and gate/guard RPC authorization (T-01, T-02, T-03)')
ON CONFLICT (version) DO NOTHING;
