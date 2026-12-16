-- Migration 0038: Fix runtime SQL bugs in 0034–0037 RPCs, grants, overloads, and Storage RLS.
-- Fixes:
-- 1. GRANT SELECT (photo_url) ON public.guards TO authenticated (column-level grant from 0015).
-- 2. DROP legacy 15-arg submit_payment_idempotent overload to prevent PostgREST PGRST203 ambiguity.
-- 3. Replace nonexistent has_committee_role(UUID, TEXT) calls with has_committee_role(UUID, TEXT[]).
-- 4. Fix configurations key-value lookups (prevent missing column / cardinality_violation).
-- 5. Fix audit_logs, extra_activities, and point_ledger column mismatches.
-- 6. Support shared POS guard sessions (current_app_user_id() IS NULL) in Storage RLS,
--    resolve_complaint, and submit_extra_activity_idempotent.
-- 7. Fix guard_schedule_analytics to include substitute shifts, leave_requests ('izin'),
--    and proper 'bolos' cutoff (shift end + 30 minutes).

-- =============================================================================
-- 1. Column grants & schema additions
-- =============================================================================
GRANT SELECT (photo_url) ON public.guards TO authenticated;

ALTER TABLE public.extra_activities
  ADD COLUMN IF NOT EXISTS notes TEXT;

-- Drop legacy 15-argument overload from 0026 so PostgREST resolves uniquely to the 18-arg RPC.
DROP FUNCTION IF EXISTS public.submit_payment_idempotent(
  UUID, UUID, UUID, DATE[], BIGINT, INTEGER, BIGINT,
  TEXT, TEXT, TEXT, TEXT, BIGINT, DATE, TEXT, TIMESTAMPTZ
);

-- =============================================================================
-- 2. Storage RLS: allow POS guard sessions to upload to complaints & avatars
-- =============================================================================
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (app.is_guard_session(current_user_complex_id()) OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''koordinator_keamanan''])))
          OR (bucket_id = ''payment-proofs'' AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          OR (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
    ';
  END IF;
END $$;

-- =============================================================================
-- 3. set_guard_photo (fixed has_committee_role & audit_logs columns)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.set_guard_photo(
  p_guard_id UUID,
  p_photo_url TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_guard_name TEXT;
  v_old_photo_url TEXT;
  v_actor_label TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Pengguna tidak memiliki komplek aktif.';
  END IF;

  v_user_id := current_app_user_id();

  SELECT g.user_id, u.full_name, g.photo_url
  INTO v_guard_user_id, v_guard_name, v_old_photo_url
  FROM public.guards g
  JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_guard_user_id = v_user_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus keamanan atau satpam bersangkutan yang dapat mengubah foto profil.';
  END IF;

  IF p_photo_url IS NOT NULL AND btrim(p_photo_url) <> '' THEN
    IF split_part(p_photo_url, '/', 1) <> v_complex_id::text THEN
      RAISE EXCEPTION 'INVALID_PATH: Path foto harus diawali dengan ID komplek.';
    END IF;
  END IF;

  UPDATE public.guards
  SET photo_url = NULLIF(btrim(p_photo_url), '')
  WHERE id = p_guard_id AND complex_id = v_complex_id;

  SELECT COALESCE(
    (SELECT full_name FROM public.users WHERE id = v_user_id),
    v_guard_name,
    'Sistem'
  ) INTO v_actor_label;

  INSERT INTO public.audit_logs (
    complex_id,
    actor_user_id,
    actor_label,
    module,
    action,
    target_table,
    target_id,
    old_value,
    new_value
  )
  VALUES (
    v_complex_id,
    v_user_id,
    v_actor_label,
    'guards',
    CASE WHEN NULLIF(btrim(p_photo_url), '') IS NULL
         THEN 'Hapus foto profil satpam ' || v_guard_name
         ELSE 'Ubah foto profil satpam ' || v_guard_name
    END,
    'guards',
    p_guard_id,
    jsonb_build_object('photo_url', v_old_photo_url),
    jsonb_build_object('photo_url', NULLIF(btrim(p_photo_url), ''))
  );

  RETURN jsonb_build_object(
    'guard_id', p_guard_id,
    'photo_url', NULLIF(btrim(p_photo_url), '')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_guard_photo(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_guard_photo(UUID, TEXT) TO authenticated;

-- =============================================================================
-- 4. assign_complaint (fixed has_committee_role)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.assign_complaint(
  p_complaint_id UUID,
  p_guard_id UUID,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_guard_name TEXT;
  v_old_status TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak valid.';
  END IF;

  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya Ketua atau Koordinator Keamanan yang dapat menugaskan keluhan.';
  END IF;

  SELECT g.user_id, u.full_name
  INTO v_guard_user_id, v_guard_name
  FROM public.guards g
  JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;

  SELECT status INTO v_old_status
  FROM public.complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;

  UPDATE public.complaints
  SET status = 'in_progress',
      assigned_to = v_guard_user_id
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  INSERT INTO public.complaint_history (
    complex_id,
    complaint_id,
    old_status,
    new_status,
    note,
    changed_by
  )
  VALUES (
    v_complex_id,
    p_complaint_id,
    v_old_status,
    'in_progress',
    COALESCE(NULLIF(btrim(p_note), ''), 'Ditugaskan ke satpam ' || v_guard_name),
    v_user_id
  );

  RETURN jsonb_build_object(
    'complaint_id', p_complaint_id,
    'assigned_guard_id', p_guard_id,
    'assigned_to', v_guard_user_id,
    'status', 'in_progress'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.assign_complaint(UUID, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_complaint(UUID, UUID, TEXT) TO authenticated;

-- =============================================================================
-- 5. resolve_complaint (fixed has_committee_role & POS changed_by fallback)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.resolve_complaint(
  p_complaint_id UUID,
  p_after_photo_url TEXT,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_old_status TEXT;
  v_assigned_to UUID;
  v_reporter_id UUID;
  v_changed_by UUID;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak aktif.';
  END IF;

  IF NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto bukti penyelesaian (after) wajib dilampirkan.';
  END IF;

  IF split_part(p_after_photo_url, '/', 1) <> v_complex_id::text THEN
    RAISE EXCEPTION 'INVALID_PATH: Path foto harus diawali dengan ID komplek.';
  END IF;

  SELECT status, assigned_to, reporter_user_id
  INTO v_old_status, v_assigned_to, v_reporter_id
  FROM public.complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_assigned_to = v_user_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak memiliki hak untuk menyelesaikan keluhan ini.';
  END IF;

  UPDATE public.complaints
  SET status = 'resolved',
      after_photo_url = btrim(p_after_photo_url)
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  v_changed_by := COALESCE(
    v_user_id,
    v_assigned_to,
    (
      SELECT ct.user_id
      FROM public.committee_terms ct
      WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE
      LIMIT 1
    ),
    v_reporter_id
  );

  INSERT INTO public.complaint_history (
    complex_id,
    complaint_id,
    old_status,
    new_status,
    note,
    changed_by
  )
  VALUES (
    v_complex_id,
    p_complaint_id,
    v_old_status,
    'resolved',
    COALESCE(NULLIF(btrim(p_note), ''), 'Selesai ditangani dengan bukti foto.'),
    v_changed_by
  );

  RETURN jsonb_build_object(
    'complaint_id', p_complaint_id,
    'status', 'resolved',
    'after_photo_url', btrim(p_after_photo_url)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) TO authenticated;

-- =============================================================================
-- 6. reopen_complaint (fixed has_committee_role)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.reopen_complaint(
  p_complaint_id UUID,
  p_reason TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_old_status TEXT;
  v_reporter_id UUID;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak valid.';
  END IF;

  SELECT status, reporter_user_id
  INTO v_old_status, v_reporter_id
  FROM public.complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;

  IF NOT (
    v_reporter_id = v_user_id
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pelapor atau pengurus yang dapat membuka ulang keluhan.';
  END IF;

  UPDATE public.complaints
  SET status = 'in_progress'
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  INSERT INTO public.complaint_history (
    complex_id,
    complaint_id,
    old_status,
    new_status,
    note,
    changed_by
  )
  VALUES (
    v_complex_id,
    p_complaint_id,
    v_old_status,
    'in_progress',
    COALESCE(NULLIF(btrim(p_reason), ''), 'Keluhan dibuka ulang oleh pelapor/pengurus.'),
    v_user_id
  );

  RETURN jsonb_build_object(
    'complaint_id', p_complaint_id,
    'status', 'in_progress'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reopen_complaint(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reopen_complaint(UUID, TEXT) TO authenticated;

-- =============================================================================
-- 7. submit_extra_activity_idempotent & decide_extra_activity
--    (fixed configurations key-value lookup, extra_activities.activity_date,
--     point_ledger columns, has_committee_role, and POS guard session)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.submit_extra_activity_idempotent(
  p_client_operation_id UUID,
  p_guard_id UUID,
  p_activity_type TEXT,
  p_notes TEXT,
  p_before_photo_url TEXT,
  p_after_photo_url TEXT,
  p_client_captured_at TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_existing_id UUID;
  v_max_per_day INT := 3;
  v_today_wib DATE;
  v_today_count INT;
  v_new_id UUID;
  v_guard_user_id UUID;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak ditemukan.';
  END IF;

  SELECT g.user_id INTO v_guard_user_id
  FROM public.guards g
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;

  IF NOT (
    app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_guard_user_id = v_user_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam bersangkutan atau pengurus keamanan yang dapat melaporkan aktivitas.';
  END IF;

  IF NULLIF(btrim(p_before_photo_url), '') IS NULL
     OR NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto before dan after wajib dilampirkan.';
  END IF;

  -- Idempotency check
  SELECT target_id INTO v_existing_id
  FROM public.sync_operation_log
  WHERE complex_id = v_complex_id
    AND client_operation_id = p_client_operation_id
    AND operation_type = 'extra_activity';

  IF FOUND THEN
    RETURN jsonb_build_object('activity_id', v_existing_id, 'idempotent_hit', TRUE);
  END IF;

  -- Safe key-value lookup on configurations
  SELECT COALESCE(
    (
      SELECT (config_value #>> '{}')::INT
      FROM public.configurations
      WHERE complex_id = v_complex_id
        AND config_key = 'max_extra_activities_per_day'
      LIMIT 1
    ),
    3
  ) INTO v_max_per_day;

  v_today_wib := (COALESCE(p_client_captured_at, NOW()) AT TIME ZONE 'Asia/Jakarta')::DATE;

  SELECT COUNT(*) INTO v_today_count
  FROM public.extra_activities
  WHERE complex_id = v_complex_id
    AND guard_id = p_guard_id
    AND activity_date = v_today_wib
    AND status <> 'rejected';

  IF v_today_count >= v_max_per_day THEN
    RAISE EXCEPTION 'DAILY_LIMIT_REACHED: Batas laporan aktivitas tambahan hari ini (% kali) telah tercapai.', v_max_per_day;
  END IF;

  INSERT INTO public.extra_activities (
    complex_id,
    guard_id,
    activity_type,
    notes,
    before_photo_url,
    after_photo_url,
    points_awarded,
    status,
    activity_date
  )
  VALUES (
    v_complex_id,
    p_guard_id,
    btrim(p_activity_type),
    COALESCE(btrim(p_notes), ''),
    btrim(p_before_photo_url),
    btrim(p_after_photo_url),
    5,
    'pending',
    v_today_wib
  )
  RETURNING id INTO v_new_id;

  INSERT INTO public.sync_operation_log (
    complex_id,
    client_operation_id,
    operation_type,
    user_id,
    target_id
  )
  VALUES (
    v_complex_id,
    p_client_operation_id,
    'extra_activity',
    COALESCE(v_user_id, v_guard_user_id),
    v_new_id
  )
  ON CONFLICT (complex_id, client_operation_id) DO NOTHING;

  RETURN jsonb_build_object(
    'activity_id', v_new_id,
    'status', 'pending',
    'points_awarded', 0
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_extra_activity(
  p_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_id UUID;
  v_activity_type TEXT;
  v_activity_date DATE;
  v_points INT;
  v_old_status TEXT;
  v_new_status TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak valid.';
  END IF;

  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya Koordinator Keamanan atau Ketua yang dapat memutuskan aktivitas.';
  END IF;

  SELECT guard_id, activity_type, activity_date, points_awarded, status
  INTO v_guard_id, v_activity_type, v_activity_date, v_points, v_old_status
  FROM public.extra_activities
  WHERE id = p_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Aktivitas tambahan tidak ditemukan.';
  END IF;

  v_new_status := CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END;

  UPDATE public.extra_activities
  SET status = v_new_status,
      approved_by = v_user_id,
      approved_at = NOW()
  WHERE id = p_id AND complex_id = v_complex_id;

  IF p_approve AND v_old_status <> 'approved' THEN
    INSERT INTO public.point_ledger (
      complex_id,
      guard_id,
      period_month,
      entry_type,
      points_delta,
      deduction_idr,
      reference_id,
      notes
    )
    VALUES (
      v_complex_id,
      v_guard_id,
      date_trunc('month', v_activity_date)::DATE,
      'extra_activity',
      COALESCE(v_points, 5),
      0,
      p_id,
      'Aktivitas tambahan disetujui: ' || v_activity_type || COALESCE(NULLIF(' — ' || btrim(p_note), ' — '), '')
    );
  ELSIF NOT p_approve AND v_old_status = 'approved' THEN
    INSERT INTO public.point_ledger (
      complex_id,
      guard_id,
      period_month,
      entry_type,
      points_delta,
      deduction_idr,
      reference_id,
      notes
    )
    VALUES (
      v_complex_id,
      v_guard_id,
      date_trunc('month', v_activity_date)::DATE,
      'adjustment',
      -COALESCE(v_points, 5),
      0,
      p_id,
      'Pembatalan aktivitas tambahan: ' || v_activity_type || COALESCE(NULLIF(' — ' || btrim(p_note), ' — '), '')
    );
  END IF;

  RETURN jsonb_build_object(
    'activity_id', p_id,
    'status', v_new_status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.decide_extra_activity(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_extra_activity(UUID, BOOLEAN, TEXT) TO authenticated;

-- =============================================================================
-- 8. guard_schedule_analytics
--    (fixed configurations cardinality_violation, substitute shifts included,
--     leave_requests joined for 'izin', proper 'bolos' cutoff)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.guard_schedule_analytics(
  p_month DATE
)
RETURNS TABLE (
  guard_id UUID,
  guard_name TEXT,
  guard_type TEXT,
  shift_date DATE,
  shift_code TEXT,
  shift_label TEXT,
  planned BOOLEAN,
  attended_fraction NUMERIC,
  is_substitute BOOLEAN,
  login_at TIMESTAMPTZ,
  logout_at TIMESTAMPTZ,
  late_minutes INT,
  status TEXT,
  rounds_expected INT,
  rounds_valid INT,
  rounds_missed INT,
  checkpoint_photos_expected INT,
  checkpoint_photos_done INT,
  tasks_assigned INT,
  tasks_done INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_is_committee BOOLEAN := FALSE;
  v_caller_guard_id UUID := NULL;
  v_month_start DATE;
  v_month_end DATE;
  v_late_tolerance INT := 15;
  v_active_checkpoints INT := 3;
  v_min_photos_per_cp INT := 1;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak ditemukan.';
  END IF;

  v_is_committee := has_committee_role(
    v_complex_id,
    ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'pemeriksa_kas']
  );

  IF NOT v_is_committee THEN
    IF v_user_id IS NOT NULL THEN
      SELECT g.id INTO v_caller_guard_id
      FROM public.guards g
      WHERE g.complex_id = v_complex_id AND g.user_id = v_user_id;
    END IF;
    IF v_caller_guard_id IS NULL AND NOT app.is_guard_session(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus atau satpam yang dapat mengakses analitik jadwal.';
    END IF;
  END IF;

  v_month_start := date_trunc('month', p_month)::DATE;
  v_month_end := (v_month_start + INTERVAL '1 month - 1 day')::DATE;

  SELECT COALESCE(
    (
      SELECT (config_value #>> '{}')::INT
      FROM public.configurations
      WHERE complex_id = v_complex_id
        AND config_key = 'late_tolerance_minutes'
      LIMIT 1
    ),
    15
  ) INTO v_late_tolerance;

  SELECT GREATEST(COUNT(*)::INT, 1)
  INTO v_active_checkpoints
  FROM public.checkpoints cp
  WHERE cp.complex_id = v_complex_id AND cp.is_active = TRUE;

  RETURN QUERY
  WITH planned_rows AS (
    SELECT
      sa.guard_id AS g_id,
      sa.id AS assignment_id,
      sa.shift_date AS s_date,
      s.code AS s_code,
      s.label AS s_label,
      s.start_hour,
      s.end_hour,
      TRUE AS is_planned,
      FALSE AS row_is_sub,
      att.id AS att_id,
      att.login_at AS att_login,
      att.logout_at AS att_logout,
      COALESCE(att.shift_fraction, 0)::NUMERIC AS att_fraction,
      EXISTS (
        SELECT 1
        FROM public.leave_requests lr
        WHERE lr.complex_id = v_complex_id
          AND lr.assignment_id = sa.id
          AND lr.guard_id = sa.guard_id
          AND lr.status = 'approved'
      ) AS has_approved_leave
    FROM public.shift_assignments sa
    JOIN public.shifts s ON s.id = sa.shift_id
    LEFT JOIN public.attendance att
      ON att.complex_id = v_complex_id
      AND att.assignment_id = sa.id
      AND att.guard_id = sa.guard_id
      AND att.hijack_reported_at IS NULL
    WHERE sa.complex_id = v_complex_id
      AND sa.is_published = TRUE
      AND sa.is_weekly_off_slot = FALSE
      AND sa.guard_id IS NOT NULL
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  substitute_rows AS (
    SELECT
      att.guard_id AS g_id,
      att.assignment_id AS assignment_id,
      sa.shift_date AS s_date,
      s.code AS s_code,
      s.label AS s_label,
      s.start_hour,
      s.end_hour,
      FALSE AS is_planned,
      TRUE AS row_is_sub,
      att.id AS att_id,
      att.login_at AS att_login,
      att.logout_at AS att_logout,
      COALESCE(att.shift_fraction, 1.0)::NUMERIC AS att_fraction,
      FALSE AS has_approved_leave
    FROM public.attendance att
    JOIN public.shift_assignments sa ON sa.id = att.assignment_id
    JOIN public.shifts s ON s.id = sa.shift_id
    WHERE att.complex_id = v_complex_id
      AND att.hijack_reported_at IS NULL
      AND (att.is_substitute = TRUE OR sa.guard_id IS DISTINCT FROM att.guard_id)
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  combined AS (
    SELECT * FROM planned_rows
    UNION ALL
    SELECT * FROM substitute_rows
  ),
  enriched AS (
    SELECT
      c.*,
      u.full_name AS g_name,
      g.guard_type AS g_type,
      g.user_id AS g_user_id,
      ((c.s_date + make_interval(hours => c.start_hour)) AT TIME ZONE 'Asia/Jakarta') AS shift_start_ts,
      (
        (
          (CASE WHEN c.end_hour <= c.start_hour THEN c.s_date + 1 ELSE c.s_date END)
          + make_interval(hours => c.end_hour)
        ) AT TIME ZONE 'Asia/Jakarta'
      ) AS shift_end_ts,
      COALESCE((
        SELECT COUNT(*)::INT
        FROM public.patrol_rounds pr
        WHERE pr.attendance_id = c.att_id
          AND pr.status IN ('valid', 'excused_emergency', 'excused_rain')
      ), 0) AS r_valid,
      COALESCE((
        SELECT COUNT(*)::INT
        FROM public.patrol_rounds pr
        WHERE pr.attendance_id = c.att_id
          AND pr.status = 'missed'
      ), 0) AS r_missed,
      COALESCE((
        SELECT COUNT(*)::INT
        FROM public.patrol_photos pp
        JOIN public.patrol_rounds pr ON pr.id = pp.round_id
        WHERE pr.attendance_id = c.att_id
      ), 0) AS p_done,
      COALESCE((
        SELECT COUNT(*)::INT
        FROM public.complaints cmp
        WHERE cmp.complex_id = v_complex_id
          AND cmp.assigned_to = g.user_id
          AND (cmp.created_at AT TIME ZONE 'Asia/Jakarta')::DATE = c.s_date
      ), 0) + COALESCE((
        SELECT COUNT(*)::INT
        FROM public.extra_activities ea
        WHERE ea.complex_id = v_complex_id
          AND ea.guard_id = c.g_id
          AND ea.activity_date = c.s_date
      ), 0) AS t_assigned,
      COALESCE((
        SELECT COUNT(*)::INT
        FROM public.complaints cmp
        WHERE cmp.complex_id = v_complex_id
          AND cmp.assigned_to = g.user_id
          AND cmp.status = 'resolved'
          AND (cmp.created_at AT TIME ZONE 'Asia/Jakarta')::DATE = c.s_date
      ), 0) + COALESCE((
        SELECT COUNT(*)::INT
        FROM public.extra_activities ea
        WHERE ea.complex_id = v_complex_id
          AND ea.guard_id = c.g_id
          AND ea.status = 'approved'
          AND ea.activity_date = c.s_date
      ), 0) AS t_done
    FROM combined c
    JOIN public.guards g ON g.id = c.g_id AND g.complex_id = v_complex_id
    JOIN public.users u ON u.id = g.user_id
    WHERE (v_is_committee OR v_caller_guard_id IS NULL OR g.id = v_caller_guard_id)
  )
  SELECT
    e.g_id AS guard_id,
    e.g_name AS guard_name,
    e.g_type AS guard_type,
    e.s_date AS shift_date,
    e.s_code AS shift_code,
    e.s_label AS shift_label,
    e.is_planned AS planned,
    e.att_fraction AS attended_fraction,
    e.row_is_sub AS is_substitute,
    e.att_login AS login_at,
    e.att_logout AS logout_at,
    CASE
      WHEN e.att_login IS NOT NULL THEN
        GREATEST(0, EXTRACT(EPOCH FROM (e.att_login - e.shift_start_ts))::INT / 60)
      ELSE 0
    END AS late_minutes,
    CASE
      WHEN e.row_is_sub THEN 'pengganti'
      WHEN e.att_id IS NOT NULL THEN
        CASE
          WHEN EXTRACT(EPOCH FROM (e.att_login - e.shift_start_ts)) / 60.0 > v_late_tolerance
          THEN 'telat'
          ELSE 'hadir'
        END
      WHEN e.has_approved_leave THEN 'izin'
      WHEN (e.shift_end_ts + INTERVAL '30 minutes') < NOW() THEN 'bolos'
      ELSE 'akan_datang'
    END AS status,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(4, e.r_valid + e.r_missed) ELSE 0 END AS rounds_expected,
    e.r_valid AS rounds_valid,
    e.r_missed AS rounds_missed,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(4, e.r_valid + e.r_missed) * v_active_checkpoints * v_min_photos_per_cp ELSE 0 END AS checkpoint_photos_expected,
    e.p_done AS checkpoint_photos_done,
    e.t_assigned AS tasks_assigned,
    e.t_done AS tasks_done
  FROM enriched e
  ORDER BY e.s_date ASC, e.g_name ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.guard_schedule_analytics(DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.guard_schedule_analytics(DATE) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0038', 'Fix tasklist RPCs: has_committee_role array arg, configurations KV lookup, audit/extra/point columns, POS guard sessions, guards.photo_url grant, and payment overload cleanup')
ON CONFLICT (version) DO NOTHING;
