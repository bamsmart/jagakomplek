-- Migration 0040: Fix runtime SQL bugs uncovered by pgTAP & review:
-- 1. submit_payment_idempotent: prevent three-valued NULL in v_is_suspicious
--    when p_proof_check_verdict is NULL (payments.is_flagged_suspicious is NOT NULL).
-- 2. submit_extra_activity_idempotent: use sync_queue_receipts instead of
--    nonexistent sync_operation_log.
-- 3. guard_schedule_analytics: query patrol_rounds via assignment_id + guard_id
--    instead of nonexistent patrol_rounds.attendance_id.

CREATE OR REPLACE FUNCTION public.submit_payment_idempotent(
  p_client_operation_id UUID,
  p_house_id UUID,
  p_bank_account_id UUID,
  p_billing_months DATE[],
  p_base_amount_idr BIGINT,
  p_unique_code_idr INTEGER,
  p_total_transfer_idr BIGINT,
  p_proof_url TEXT DEFAULT NULL,
  p_proof_sha256 TEXT DEFAULT NULL,
  p_proof_dhash TEXT DEFAULT NULL,
  p_bank_reference TEXT DEFAULT NULL,
  p_ocr_amount_idr BIGINT DEFAULT NULL,
  p_ocr_date DATE DEFAULT NULL,
  p_ocr_status_keyword TEXT DEFAULT NULL,
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW(),
  p_proof_check_score SMALLINT DEFAULT NULL,
  p_proof_check_verdict TEXT DEFAULT NULL,
  p_proof_check_reasons TEXT[] DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_house RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
  v_unpaid_count INTEGER := 0;
  v_blocked_count INTEGER := 0;
  v_is_suspicious BOOLEAN := FALSE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;

  IF p_proof_check_verdict = 'not_receipt' THEN
    RAISE EXCEPTION 'PROOF_NOT_RECEIPT'
      USING HINT = 'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND user_id = v_user_id
    AND operation_type = 'submit_payment'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;

  IF p_total_transfer_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal transfer harus lebih dari Rp0.';
  END IF;

  SELECT id, block, number
  INTO v_house
  FROM houses
  WHERE id = p_house_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM house_members
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND user_id = v_user_id
      AND is_active = TRUE
  ) AND NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE id = p_bank_account_id
      AND complex_id = v_complex_id
      AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening tujuan tidak ditemukan atau tidak aktif.';
  END IF;

  PERFORM 1
  FROM bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months)
  FOR UPDATE;

  SELECT
    count(*) FILTER (WHERE status = 'unpaid'),
    count(*) FILTER (WHERE status IN ('pending_verification', 'paid'))
  INTO v_unpaid_count, v_blocked_count
  FROM bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months);

  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED'
      USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;

  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM payments
      WHERE complex_id = v_complex_id
        AND proof_sha256 = p_proof_sha256
        AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;

    IF v_is_duplicate_hash THEN
      v_suspicious_reason := 'Foto bukti transfer identik pernah dikirim sebelumnya';
    END IF;
  END IF;

  v_is_suspicious := COALESCE(v_is_duplicate_hash, FALSE)
    OR (p_proof_check_verdict IS NOT DISTINCT FROM 'unknown');
  IF p_proof_check_verdict = 'unknown' AND v_suspicious_reason IS NULL THEN
    v_suspicious_reason := 'Bukti transfer perlu konfirmasi (skor: ' || COALESCE(p_proof_check_score, 0)::text || ')';
  END IF;

  INSERT INTO payments (
    complex_id,
    house_id,
    submitted_by,
    bank_account_id,
    billing_months,
    base_amount_idr,
    unique_code_idr,
    total_transfer_idr,
    proof_url,
    proof_sha256,
    proof_dhash,
    bank_reference,
    ocr_amount_idr,
    ocr_date,
    ocr_status_keyword,
    is_flagged_suspicious,
    suspicious_reason,
    proof_check_score,
    proof_check_verdict,
    proof_check_reasons,
    status
  ) VALUES (
    v_complex_id,
    p_house_id,
    v_user_id,
    p_bank_account_id,
    p_billing_months,
    GREATEST(p_base_amount_idr, 0),
    GREATEST(p_unique_code_idr, 0),
    p_total_transfer_idr,
    nullif(trim(coalesce(p_proof_url, '')), ''),
    nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''),
    nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr,
    p_ocr_date,
    nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_suspicious,
    v_suspicious_reason,
    p_proof_check_score,
    p_proof_check_verdict,
    p_proof_check_reasons,
    'pending'
  )
  RETURNING id INTO v_payment_id;

  UPDATE bills
  SET status = 'pending_verification'
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(p_billing_months)
    AND status = 'unpaid';

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload, client_op_id
  ) VALUES (
    v_complex_id,
    'bendahara',
    'iuran',
    'Bukti pembayaran iuran baru',
    format('Rumah %s-%s mengirim bukti transfer Rp%s untuk diverifikasi.', v_house.block, v_house.number, p_total_transfer_idr),
    jsonb_build_object(
      'type', 'payment_submitted',
      'payment_id', v_payment_id,
      'house_id', p_house_id
    ),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object(
    'payment_id', v_payment_id,
    'status', 'pending',
    'is_flagged_suspicious', v_is_suspicious
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result
  );

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_payment_idempotent(
  UUID, UUID, UUID, DATE[], BIGINT, INTEGER, BIGINT,
  TEXT, TEXT, TEXT, TEXT, BIGINT, DATE, TEXT, TIMESTAMPTZ,
  SMALLINT, TEXT, TEXT[]
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_payment_idempotent(
  UUID, UUID, UUID, DATE[], BIGINT, INTEGER, BIGINT,
  TEXT, TEXT, TEXT, TEXT, BIGINT, DATE, TEXT, TIMESTAMPTZ,
  SMALLINT, TEXT, TEXT[]
) TO authenticated;

-- Drop stale 0034 TEXT-first-arg overload so PostgREST & untyped SQL calls resolve uniquely.
DROP FUNCTION IF EXISTS public.submit_extra_activity_idempotent(
  TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ
);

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
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_receipt_user_id UUID;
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

  v_receipt_user_id := COALESCE(v_user_id, v_guard_user_id);

  SELECT (result_payload ->> 'activity_id')::UUID
  INTO v_existing_id
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'extra_activity'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::UUID) =
        COALESCE(v_receipt_user_id, '00000000-0000-0000-0000-000000000000'::UUID)
    AND client_operation_id = p_client_operation_id;

  IF FOUND THEN
    RETURN jsonb_build_object('activity_id', v_existing_id, 'idempotent_hit', TRUE);
  END IF;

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

  INSERT INTO public.sync_queue_receipts (
    client_operation_id,
    complex_id,
    user_id,
    operation_type,
    client_recorded_at,
    result_payload
  )
  VALUES (
    p_client_operation_id,
    v_complex_id,
    v_receipt_user_id,
    'extra_activity',
    p_client_captured_at,
    jsonb_build_object('activity_id', v_new_id, 'status', 'pending')
  );

  RETURN jsonb_build_object(
    'activity_id', v_new_id,
    'status', 'pending',
    'points_awarded', 0
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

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
SET search_path = public, app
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
      CASE
        WHEN c.att_id IS NULL THEN 0
        ELSE COALESCE((
          SELECT COUNT(*)::INT
          FROM public.patrol_rounds pr
          WHERE pr.complex_id = v_complex_id
            AND pr.assignment_id = c.assignment_id
            AND pr.guard_id = c.g_id
            AND pr.status IN ('valid', 'excused_incident', 'excused_weather')
        ), 0)
      END AS r_valid,
      CASE
        WHEN c.att_id IS NULL THEN 0
        ELSE COALESCE((
          SELECT COUNT(*)::INT
          FROM public.patrol_rounds pr
          WHERE pr.complex_id = v_complex_id
            AND pr.assignment_id = c.assignment_id
            AND pr.guard_id = c.g_id
            AND pr.status = 'missed'
        ), 0)
      END AS r_missed,
      CASE
        WHEN c.att_id IS NULL THEN 0
        ELSE COALESCE((
          SELECT COUNT(*)::INT
          FROM public.patrol_photos pp
          JOIN public.patrol_rounds pr ON pr.id = pp.round_id
          WHERE pr.complex_id = v_complex_id
            AND pr.assignment_id = c.assignment_id
            AND pr.guard_id = c.g_id
        ), 0)
      END AS p_done,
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
VALUES ('0040', 'Fix submit_payment_idempotent NULL verdict, submit_extra_activity_idempotent sync_queue_receipts, and guard_schedule_analytics patrol_rounds join')
ON CONFLICT (version) DO NOTHING;
