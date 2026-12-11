-- 0037: Harden payment and guard activity idempotency, reviews, and analytics.

-- Replace the earlier TEXT overload with the UUID operation ID used by receipts.
DROP FUNCTION IF EXISTS submit_extra_activity_idempotent(TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ);

-- Operation IDs are unique within their tenant, operation, and user.
ALTER TABLE sync_queue_receipts DROP CONSTRAINT IF EXISTS sync_queue_receipts_pkey;
CREATE UNIQUE INDEX IF NOT EXISTS sync_queue_receipts_scoped_operation_uidx
  ON sync_queue_receipts (complex_id, operation_type, COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid), client_operation_id);

CREATE OR REPLACE FUNCTION submit_payment_idempotent(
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

  v_is_suspicious := v_is_duplicate_hash OR p_proof_check_verdict = 'unknown';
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


CREATE OR REPLACE FUNCTION submit_extra_activity_idempotent(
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
  v_complex_id UUID := current_user_complex_id();
  v_op_id UUID := p_client_operation_id;
  v_max_per_day INT;
  v_today_count INT;
  v_act_id UUID;
  v_points INT := 5; -- +5 points per valid extra activity
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_op_id IS NULL THEN
    RAISE EXCEPTION 'OPERATION_ID_REQUIRED';
  END IF;

  -- Check sync receipts for idempotency
  IF EXISTS (SELECT 1 FROM sync_queue_receipts WHERE complex_id = v_complex_id AND user_id = current_app_user_id()
      AND operation_type = 'submit_extra_activity' AND client_operation_id = v_op_id) THEN
    SELECT (result_payload->>'activity_id')::uuid INTO v_act_id
    FROM sync_queue_receipts
    WHERE complex_id = v_complex_id AND user_id = current_app_user_id()
      AND operation_type = 'submit_extra_activity' AND client_operation_id = v_op_id;
    RETURN jsonb_build_object('success', TRUE, 'activity_id', v_act_id, 'idempotent', TRUE);
  END IF;

  IF NOT (has_committee_role(v_complex_id, 'ketua') OR has_committee_role(v_complex_id, 'koordinator_keamanan'))
    AND NOT EXISTS (SELECT 1 FROM guards g WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
      AND g.user_id = current_app_user_id() AND g.is_active = TRUE AND app.is_guard_session(v_complex_id)) THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Anda hanya dapat mengirim aktivitas untuk sesi satpam Anda sendiri.';
  END IF;

  SELECT COALESCE(max_extra_activities_per_day, 3) INTO v_max_per_day
  FROM configurations
  WHERE complex_id = v_complex_id;

  SELECT COUNT(*) INTO v_today_count
  FROM extra_activities
  WHERE complex_id = v_complex_id
    AND guard_id = p_guard_id
    AND date_trunc('day', created_at AT TIME ZONE 'Asia/Jakarta') = date_trunc('day', NOW() AT TIME ZONE 'Asia/Jakarta');

  IF v_today_count >= COALESCE(v_max_per_day, 3) THEN
    RAISE EXCEPTION 'DAILY_LIMIT_REACHED' USING HINT = 'Batas aktivitas tambahan harian sudah tercapai.';
  END IF;

  INSERT INTO extra_activities (
    complex_id, guard_id, activity_type, notes, before_photo_url, after_photo_url, created_at
  ) VALUES (
    v_complex_id, p_guard_id, COALESCE(NULLIF(trim(p_activity_type), ''), 'lainnya'),
    trim(COALESCE(p_notes, '')), trim(COALESCE(p_before_photo_url, '')), trim(COALESCE(p_after_photo_url, '')),
    COALESCE(p_client_captured_at, NOW())
  )
  RETURNING id INTO v_act_id;

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (v_op_id, v_complex_id, current_app_user_id(), 'submit_extra_activity', p_client_captured_at, jsonb_build_object('activity_id', v_act_id));

  RETURN jsonb_build_object('success', TRUE, 'activity_id', v_act_id, 'status', 'pending');
END;
$$;

REVOKE ALL ON FUNCTION submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

CREATE OR REPLACE FUNCTION decide_extra_activity(
  p_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF NOT (has_committee_role(v_complex_id, 'ketua') OR has_committee_role(v_complex_id, 'koordinator_keamanan')) THEN
    RAISE EXCEPTION 'UNAUTHORIZED';
  END IF;

  SELECT guard_id INTO v_guard_id
  FROM extra_activities
  WHERE id = p_id AND complex_id = v_complex_id;

  IF v_guard_id IS NULL THEN
    RAISE EXCEPTION 'ACTIVITY_NOT_FOUND';
  END IF;

  UPDATE extra_activities
  SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
      approved_by = v_user_id,
      approved_at = NOW()
  WHERE id = p_id AND complex_id = v_complex_id AND status = 'pending';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACTIVITY_ALREADY_DECIDED';
  END IF;

  IF p_approve THEN
    INSERT INTO point_ledger (
      complex_id, guard_id, points, reason, source_type, source_id, created_at
    ) VALUES (
      v_complex_id, v_guard_id, 5, 'Aktivitas tambahan disetujui: ' || COALESCE(p_note, ''),
      'extra_activity', p_id, NOW()
    );
  END IF;

  RETURN jsonb_build_object('success', TRUE, 'activity_id', p_id, 'approved', p_approve);
END;
$$;


REVOKE ALL ON FUNCTION decide_extra_activity(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION decide_extra_activity(UUID, BOOLEAN, TEXT) TO authenticated;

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
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = COALESCE(att.assignment_id, ma.assignment_id) AND pr.status = 'valid'
    ), 0) AS rounds_valid,
    COALESCE((
      SELECT COUNT(*)::int FROM patrol_rounds pr
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = COALESCE(att.assignment_id, ma.assignment_id) AND pr.status = 'missed'
    ), 0) AS rounds_missed,
    12 AS checkpoint_photos_expected,
    COALESCE((
      SELECT COUNT(*)::int FROM patrol_photos pp
      JOIN patrol_rounds pr ON pr.id = pp.round_id
      WHERE pr.complex_id = v_complex_id AND pr.assignment_id = COALESCE(att.assignment_id, ma.assignment_id)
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

INSERT INTO schema_migrations (version, description) VALUES ('0037', 'Harden payment and guard activity authorization, reviews, and analytics') ON CONFLICT (version) DO NOTHING;
