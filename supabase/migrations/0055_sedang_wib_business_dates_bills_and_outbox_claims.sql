-- Migration 0055:
--   S-02: Use Asia/Jakarta (WIB) business dates in has_committee_role &
--         job_daily_maintenance; respect guest_visits.is_overnight.
--   S-03: Exclude merged_into_house_id in job_generate_monthly_bills, isolate
--         per-complex failures, and validate create_ad_hoc_fee inputs.
--   S-05: Increment notification_outbox.attempts on claim in
--         claim_pending_notifications (max 3) and align end_date WIB check.

-- ---------------------------------------------------------------------------
-- 1. S-02: has_committee_role using Asia/Jakarta business date
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.has_committee_role(
  p_complex_id UUID,
  p_role_codes TEXT[]
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id = current_app_user_id()
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code = ANY(p_role_codes)
  );
$$;

-- ---------------------------------------------------------------------------
-- 2. S-02: job_daily_maintenance (WIB midnight TIMESTAMPTZ + is_overnight)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.job_daily_maintenance()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_wib_midnight TIMESTAMPTZ :=
    date_trunc('day', NOW() AT TIME ZONE 'Asia/Jakarta') AT TIME ZONE 'Asia/Jakarta';
  v_closed_guests INTEGER := 0;
  v_pruned_outbox INTEGER := 0;
  v_pruned_codes INTEGER := 0;
BEGIN
  -- Auto-close open non-overnight guest visits at end of day WIB (F7.4 / S-02).
  WITH closed AS (
    UPDATE guest_visits
    SET checked_out_at = NOW()
    WHERE checked_out_at IS NULL
      AND COALESCE(is_overnight, FALSE) = FALSE
      AND checked_in_at < v_wib_midnight
    RETURNING 1
  )
  SELECT count(*) INTO v_closed_guests FROM closed;

  -- Clean processed outbox entries older than 30 days (F7.5).
  WITH pruned AS (
    DELETE FROM notification_outbox
    WHERE status IN ('sent', 'failed')
      AND created_at < NOW() - INTERVAL '30 days'
    RETURNING 1
  )
  SELECT count(*) INTO v_pruned_outbox FROM pruned;

  -- Clean expired unused POS pairing codes > 1 day old (F7.4).
  WITH pruned_codes AS (
    DELETE FROM device_pairing_codes
    WHERE expires_at < NOW() - INTERVAL '1 day'
    RETURNING 1
  )
  SELECT count(*) INTO v_pruned_codes FROM pruned_codes;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'daily_maintenance',
    'success',
    jsonb_build_object(
      'closed_guests', v_closed_guests,
      'pruned_outbox', v_pruned_outbox,
      'pruned_pairing_codes', v_pruned_codes
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'closed_guests', v_closed_guests,
    'pruned_outbox', v_pruned_outbox,
    'pruned_pairing_codes', v_pruned_codes
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. S-03: job_generate_monthly_bills (exclude merged houses + per-complex isolation)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.job_generate_monthly_bills(
  p_target_month DATE DEFAULT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
  v_complex RECORD;
  v_complex_inserted INTEGER := 0;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  FOR v_complex IN SELECT id FROM complexes LOOP
    BEGIN
      WITH active_rates AS (
        SELECT DISTINCT ON (fr.component_id)
          fr.component_id,
          fr.amount_idr,
          fc.name AS component_name
        FROM fee_rates fr
        JOIN fee_components fc ON fc.id = fr.component_id
        WHERE fr.complex_id = v_complex.id
          AND fc.complex_id = v_complex.id
          AND fr.effective_month <= p_target_month
          AND fc.is_routine = TRUE
          AND fc.is_active = TRUE
        ORDER BY fr.component_id, fr.effective_month DESC
      ),
      inserted_rows AS (
        INSERT INTO bills (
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
        FROM houses h
        JOIN active_rates ar ON TRUE
        WHERE h.complex_id = v_complex.id
          AND h.merged_into_house_id IS NULL
          AND h.status IN ('occupied', 'rented')
          AND ar.amount_idr > 0
          AND NOT EXISTS (
            SELECT 1 FROM bills b
            WHERE b.house_id = h.id
              AND b.component_id = ar.component_id
              AND b.billing_month = p_target_month
          )
        ON CONFLICT DO NOTHING
        RETURNING 1
      )
      SELECT count(*) INTO v_complex_inserted FROM inserted_rows;
      v_inserted := v_inserted + COALESCE(v_complex_inserted, 0);
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors || jsonb_build_object(
        'complex_id', v_complex.id,
        'error', SQLERRM
      );
    END;
  END LOOP;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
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

-- ---------------------------------------------------------------------------
-- 4. S-03: create_ad_hoc_fee input & duplicate-name validation
-- ---------------------------------------------------------------------------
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
  v_clean_name TEXT := left(btrim(COALESCE(p_name, '')), 80);
  v_start DATE := date_trunc('month', p_start_month)::DATE;
  v_current_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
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
  IF length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_NAME: Nama iuran tambahan wajib diisi.';
  END IF;
  IF p_monthly_amount_idr IS NULL OR p_monthly_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal iuran harus lebih dari 0.';
  END IF;
  IF v_start < v_current_month THEN
    RAISE EXCEPTION 'BACKDATE_NOT_ALLOWED: Bulan mulai iuran tidak boleh di masa lalu.';
  END IF;
  IF p_installment_months < 1 OR p_installment_months > 24 THEN
    RAISE EXCEPTION 'INVALID_DURATION: Durasi cicilan harus 1 sampai 24 bulan.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.fee_components
    WHERE complex_id = v_complex_id
      AND lower(name) = lower(v_clean_name)
      AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_COMPONENT_NAME: Nama iuran "%" sudah ada di komplek ini.', v_clean_name;
  END IF;

  INSERT INTO public.fee_components (
    complex_id, name, is_routine, billable_statuses, start_month, installment_months
  )
  VALUES (
    v_complex_id, v_clean_name, FALSE, p_target_statuses, v_start, p_installment_months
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
        v_complex_id, v_house.id, v_comp_id, v_month, v_clean_name, p_monthly_amount_idr
      )
      ON CONFLICT DO NOTHING;
    END LOOP;
  END LOOP;

  RETURN v_comp_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. S-05: claim_pending_notifications increments attempts on claim
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_pending_notifications(p_limit INTEGER DEFAULT 50)
RETURNS SETOF notification_outbox
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT nox.id
    FROM notification_outbox nox
    WHERE nox.attempts < 3
      AND (
        nox.status = 'pending'
        OR (
          nox.status = 'processing'
          AND COALESCE(nox.claimed_at, nox.created_at) < NOW() - INTERVAL '3 minutes'
        )
      )
    ORDER BY
      CASE WHEN nox.channel = 'darurat' THEN 0 ELSE 1 END,
      nox.created_at ASC
    LIMIT v_limit
    FOR UPDATE SKIP LOCKED
  )
  UPDATE notification_outbox nox
  SET status = 'processing',
      claimed_at = NOW(),
      attempts = nox.attempts + 1
  FROM picked
  WHERE nox.id = picked.id
  RETURNING nox.*;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0055', 'S-02/S-03/S-05: WIB business dates, overnight guest preservation, resilient monthly billing, and outbox claim attempts')
ON CONFLICT (version) DO NOTHING;
