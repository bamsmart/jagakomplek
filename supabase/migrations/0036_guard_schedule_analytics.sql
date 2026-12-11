-- 0036: Guard schedule analytics RPC and late tolerance configuration.

ALTER TABLE configurations ADD COLUMN IF NOT EXISTS late_tolerance_minutes INT NOT NULL DEFAULT 15;

CREATE OR REPLACE FUNCTION guard_schedule_analytics(p_month DATE)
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
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month_start DATE := date_trunc('month', COALESCE(p_month, (NOW() AT TIME ZONE 'Asia/Jakarta')::date))::date;
  v_month_end DATE := (v_month_start + INTERVAL '1 month' - INTERVAL '1 day')::date;
  v_is_committee BOOLEAN := FALSE;
  v_guard_filter_user_id UUID := NULL;
  v_late_tolerance INT := 15;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT COALESCE(late_tolerance_minutes, 15) INTO v_late_tolerance
  FROM configurations
  WHERE complex_id = v_complex_id;

  v_is_committee := has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'pemeriksa_kas']);

  IF NOT v_is_committee THEN
    -- Satpam calling RPC only sees their own rows
    v_guard_filter_user_id := v_user_id;
  END IF;

  RETURN QUERY
  WITH month_assignments AS (
    SELECT
      sa.id AS assignment_id,
      sa.shift_date,
      sa.guard_id AS planned_guard_id,
      s.code AS shift_code,
      s.label AS shift_label,
      s.start_hour,
      s.end_hour,
      (sa.shift_date + (s.start_hour || ' hours')::interval) AT TIME ZONE 'Asia/Jakarta' AS shift_start_tz
    FROM shift_assignments sa
    JOIN shifts s ON s.id = sa.shift_id
    WHERE sa.complex_id = v_complex_id
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
      AND sa.is_published = TRUE
      AND sa.is_weekly_off_slot = FALSE
  ),
  attendance_rows AS (
    SELECT
      att.id AS attendance_id,
      att.assignment_id,
      att.guard_id,
      att.login_at,
      att.logout_at,
      att.is_substitute,
      att.shift_fraction
    FROM attendance att
    WHERE att.complex_id = v_complex_id
      AND (att.login_at AT TIME ZONE 'Asia/Jakarta')::date BETWEEN v_month_start AND v_month_end
      AND att.hijack_reported_at IS NULL
  ),
  all_guards AS (
    SELECT g.id AS g_id, u.full_name AS g_name, g.guard_type AS g_type, g.user_id AS u_id
    FROM guards g
    JOIN users u ON u.id = g.user_id
    WHERE g.complex_id = v_complex_id
      AND g.is_active = TRUE
      AND (v_guard_filter_user_id IS NULL OR g.user_id = v_guard_filter_user_id)
  )
  SELECT
    g.g_id AS guard_id,
    g.g_name AS guard_name,
    g.g_type AS guard_type,
    COALESCE(ma.shift_date, (att.login_at AT TIME ZONE 'Asia/Jakarta')::date) AS shift_date,
    COALESCE(ma.shift_code::text, 'siang') AS shift_code,
    COALESCE(ma.shift_label, 'Shift') AS shift_label,
    (ma.planned_guard_id = g.g_id) AS planned,
    COALESCE(att.shift_fraction, 0.0)::numeric AS attended_fraction,
    COALESCE(att.is_substitute, FALSE) AS is_substitute,
    att.login_at,
    att.logout_at,
    CASE
      WHEN att.login_at IS NOT NULL AND ma.shift_start_tz IS NOT NULL THEN
        GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (att.login_at - ma.shift_start_tz)) / 60)::int)
      ELSE 0
    END AS late_minutes,
    CASE
      WHEN att.login_at IS NOT NULL THEN
        CASE
          WHEN ma.shift_start_tz IS NOT NULL AND att.login_at > (ma.shift_start_tz + (v_late_tolerance || ' minutes')::interval)
            THEN 'telat'
          WHEN att.is_substitute THEN 'pengganti'
          ELSE 'hadir'
        END
      WHEN ma.shift_date < (NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN 'bolos'
      ELSE 'akan_datang'
    END AS status,
    4 AS rounds_expected,
    COALESCE((
      SELECT COUNT(*)::int FROM patrol_rounds pr
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = ma.assignment_id AND pr.status = 'valid'
    ), 0) AS rounds_valid,
    COALESCE((
      SELECT COUNT(*)::int FROM patrol_rounds pr
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = ma.assignment_id AND pr.status = 'missed'
    ), 0) AS rounds_missed,
    12 AS checkpoint_photos_expected,
    COALESCE((
      SELECT COUNT(*)::int FROM patrol_photos pp
      JOIN patrol_rounds pr ON pr.id = pp.round_id
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = ma.assignment_id
    ), 0) AS checkpoint_photos_done,
    COALESCE((
      SELECT COUNT(*)::int FROM complaints c
      WHERE c.complex_id = v_complex_id AND c.assigned_to = g.u_id
        AND (c.created_at AT TIME ZONE 'Asia/Jakarta')::date = COALESCE(ma.shift_date, (att.login_at AT TIME ZONE 'Asia/Jakarta')::date)
    ), 0) AS tasks_assigned,
    COALESCE((
      SELECT COUNT(*)::int FROM complaints c
      WHERE c.complex_id = v_complex_id AND c.assigned_to = g.u_id AND c.status = 'resolved'
        AND (c.created_at AT TIME ZONE 'Asia/Jakarta')::date = COALESCE(ma.shift_date, (att.login_at AT TIME ZONE 'Asia/Jakarta')::date)
    ), 0) AS tasks_done
  FROM all_guards g
  LEFT JOIN month_assignments ma ON ma.planned_guard_id = g.g_id
  LEFT JOIN attendance_rows att ON att.guard_id = g.g_id AND (att.assignment_id = ma.assignment_id OR ma.assignment_id IS NULL)
  WHERE ma.shift_date IS NOT NULL OR att.login_at IS NOT NULL
  ORDER BY shift_date DESC, g.g_name;
END;
$$;

REVOKE ALL ON FUNCTION guard_schedule_analytics(DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION guard_schedule_analytics(DATE) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0036', 'Guard schedule analytics RPC and late tolerance configuration')
ON CONFLICT (version) DO NOTHING;
