-- Migration 0066 (TA-02):
--   1. Add `updated_at` columns & BEFORE UPDATE triggers to live-synced tables
--      so delta synchronization can query only changed data after reconnect.
--   2. Add composite `(complex_id, updated_at DESC)` indexes on hot tables.
--   3. Add `public.get_changes_since(p_since TIMESTAMPTZ)` RPC returning the
--      changed slices/tables for the caller's complex & role.

CREATE OR REPLACE FUNCTION app.trg_set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, app, pg_temp
AS $$
BEGIN
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION app.trg_set_updated_at() FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
  v_table TEXT;
  v_tables TEXT[] := ARRAY[
    'houses',
    'house_members',
    'users',
    'registration_requests',
    'bank_accounts',
    'opening_balances',
    'fee_components',
    'fee_rates',
    'bills',
    'payments',
    'transactions',
    'announcements',
    'complaints',
    'guards',
    'shifts',
    'shift_assignments',
    'shift_offers',
    'attendance',
    'patrol_rounds',
    'patrol_photos',
    'checkpoints',
    'links',
    'configurations',
    'committee_terms',
    'complex_invites',
    'house_watches',
    'house_watch_checks',
    'emergency_alerts'
  ];
  v_trg_name TEXT;
BEGIN
  FOREACH v_table IN ARRAY v_tables LOOP
    EXECUTE format(
      'ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()',
      v_table
    );

    -- Skip UPDATE trigger on append-only transactions table.
    IF v_table <> 'transactions' THEN
      v_trg_name := 'trg_' || v_table || '_updated_at';
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', v_trg_name, v_table);
      EXECUTE format(
        'CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at()',
        v_trg_name,
        v_table
      );
    END IF;
  END LOOP;
END $$;

CREATE INDEX IF NOT EXISTS idx_bills_complex_updated
  ON public.bills (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_payments_complex_updated
  ON public.payments (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_attendance_complex_updated
  ON public.attendance (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_emergency_alerts_complex_updated
  ON public.emergency_alerts (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_shift_assignments_complex_updated
  ON public.shift_assignments (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_house_watches_complex_updated
  ON public.house_watches (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_houses_complex_updated
  ON public.houses (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_announcements_complex_updated
  ON public.announcements (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_complaints_complex_updated
  ON public.complaints (complex_id, updated_at DESC);

CREATE OR REPLACE FUNCTION public.get_changes_since(p_since TIMESTAMPTZ)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_is_committee BOOLEAN;
  v_is_guard BOOLEAN;
  v_since TIMESTAMPTZ := COALESCE(p_since, to_timestamp(0));
  v_tables TEXT[] := ARRAY[]::TEXT[];
  v_slices TEXT[] := ARRAY[]::TEXT[];
  v_has_row BOOLEAN;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_is_committee := app.is_any_committee(v_complex_id);
  v_is_guard := app.is_guard_session(v_complex_id);

  -- 1. attendance
  SELECT EXISTS (
    SELECT 1 FROM public.attendance
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'attendance');
    v_slices := array_append(v_slices, 'attendance');
  END IF;

  -- 2. emergency_alerts
  SELECT EXISTS (
    SELECT 1 FROM public.emergency_alerts
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'emergency_alerts');
    v_slices := array_append(v_slices, 'emergency');
  END IF;

  -- 3. payments & bills (hidden from pure guard/POS sessions)
  IF NOT v_is_guard OR v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.complex_id = v_complex_id
        AND p.updated_at > v_since
        AND (
          v_is_committee
          OR EXISTS (
            SELECT 1 FROM public.house_members hm
            WHERE hm.house_id = p.house_id
              AND hm.user_id = v_user_id
              AND hm.is_active = TRUE
          )
        )
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'payments');
      v_slices := array_append(v_slices, 'paymentsAndBills');
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.bills
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'bills');
      v_slices := array_append(v_slices, 'paymentsAndBills');
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.transactions
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'transactions');
      v_slices := array_append(v_slices, 'finance');
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'bank_accounts');
      v_slices := array_append(v_slices, 'finance');
    END IF;
  END IF;

  -- 4. residents & houses
  SELECT EXISTS (
    SELECT 1 FROM public.houses
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'houses');
    v_slices := array_append(v_slices, 'residents');
  END IF;

  IF v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.registration_requests
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'registration_requests');
      v_slices := array_append(v_slices, 'residents');
    END IF;
  END IF;

  -- 5. schedule
  SELECT EXISTS (
    SELECT 1 FROM public.shift_assignments
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'shift_assignments');
    v_slices := array_append(v_slices, 'schedule');
  END IF;

  -- 6. patrol (guards & committee)
  IF v_is_guard OR v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.patrol_rounds
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'patrol_rounds');
      v_slices := array_append(v_slices, 'patrol');
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.house_watches
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'house_watches');
      v_slices := array_append(v_slices, 'houseWatch');
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.house_watch_checks
      WHERE complex_id = v_complex_id AND updated_at > v_since
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'house_watch_checks');
      v_slices := array_append(v_slices, 'houseWatch');
    END IF;
  END IF;

  -- 7. community
  SELECT EXISTS (
    SELECT 1 FROM public.announcements
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'announcements');
    v_slices := array_append(v_slices, 'community');
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.complaints
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'complaints');
    v_slices := array_append(v_slices, 'community');
  END IF;

  -- 8. governance
  SELECT EXISTS (
    SELECT 1 FROM public.guards
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'guards');
    v_slices := array_append(v_slices, 'governance');
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.configurations
    WHERE complex_id = v_complex_id AND updated_at > v_since
  ) INTO v_has_row;
  IF v_has_row THEN
    v_tables := array_append(v_tables, 'configurations');
    v_slices := array_append(v_slices, 'governance');
  END IF;

  RETURN jsonb_build_object(
    'server_time', NOW(),
    'changed_tables', to_jsonb(v_tables),
    'changed_slices', (
      SELECT COALESCE(jsonb_agg(DISTINCT s ORDER BY s), '[]'::jsonb)
      FROM unnest(v_slices) AS s
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_changes_since(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_changes_since(TIMESTAMPTZ) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0066', 'TA-02: Add updated_at triggers/indexes on synced tables and get_changes_since delta-sync RPC')
ON CONFLICT (version) DO NOTHING;
