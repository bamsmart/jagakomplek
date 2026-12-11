-- 0034: Guard photo, complaint assignment/resolution photos, and extra activity evidence persistence.

ALTER TABLE guards ADD COLUMN IF NOT EXISTS photo_url TEXT;

-- 1. Set guard official face photo URL
CREATE OR REPLACE FUNCTION set_guard_photo(
  p_guard_id UUID,
  p_photo_url TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_name TEXT;
  v_old_url TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Sesi login tidak ditemukan.';
  END IF;

  -- Authorization: committee (ketua/koordinator_keamanan) or the guard themselves
  IF NOT (has_committee_role(v_complex_id, 'ketua') OR has_committee_role(v_complex_id, 'koordinator_keamanan')) THEN
    IF NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
        AND (g.user_id = v_user_id OR app.is_guard_session(v_complex_id))
    ) THEN
      RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Hanya pengurus atau satpam bersangkutan yang dapat mengubah foto.';
    END IF;
  END IF;

  SELECT photo_url INTO v_old_url FROM guards WHERE id = p_guard_id AND complex_id = v_complex_id;

  UPDATE guards
  SET photo_url = NULLIF(trim(COALESCE(p_photo_url, '')), '')
  WHERE id = p_guard_id AND complex_id = v_complex_id
  RETURNING (SELECT full_name FROM users WHERE id = user_id) INTO v_guard_name;

  INSERT INTO audit_logs (complex_id, actor_name, action, module, details)
  VALUES (
    v_complex_id,
    COALESCE(v_guard_name, 'Satpam'),
    'set_guard_photo',
    'guards',
    jsonb_build_object(
      'guard_id', p_guard_id,
      'old_photo_url', v_old_url,
      'new_photo_url', p_photo_url
    )
  );

  RETURN jsonb_build_object('success', TRUE, 'guard_id', p_guard_id, 'photo_url', p_photo_url);
END;
$$;

REVOKE ALL ON FUNCTION set_guard_photo(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_guard_photo(UUID, TEXT) TO authenticated;

-- 2. Assign complaint to guard
CREATE OR REPLACE FUNCTION assign_complaint(
  p_complaint_id UUID,
  p_guard_id UUID,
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
  v_guard_user_id UUID;
  v_old_status TEXT;
  v_actor_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF NOT (has_committee_role(v_complex_id, 'ketua') OR has_committee_role(v_complex_id, 'koordinator_keamanan')) THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Hanya pengurus keamanan yang dapat menugaskan keluhan.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id AND is_active = TRUE;

  IF v_guard_user_id IS NULL THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Satpam tidak ditemukan.';
  END IF;

  SELECT status INTO v_old_status
  FROM complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF v_old_status IS NULL THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_FOUND' USING HINT = 'Keluhan tidak ditemukan.';
  END IF;

  UPDATE complaints
  SET status = 'in_progress',
      assigned_to = v_guard_user_id
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  SELECT full_name INTO v_actor_name FROM users WHERE id = v_user_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, p_complaint_id, v_old_status, 'in_progress',
    COALESCE(NULLIF(trim(p_note), ''), 'Ditugaskan ke satpam'), v_user_id
  );

  RETURN jsonb_build_object('success', TRUE, 'complaint_id', p_complaint_id, 'assigned_to', v_guard_user_id);
END;
$$;

REVOKE ALL ON FUNCTION assign_complaint(UUID, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION assign_complaint(UUID, UUID, TEXT) TO authenticated;

-- 3. Resolve complaint by guard (with required after photo)
CREATE OR REPLACE FUNCTION resolve_complaint(
  p_complaint_id UUID,
  p_after_photo_url TEXT,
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
  v_old_status TEXT;
  v_assigned_to UUID;
  v_photo TEXT := trim(COALESCE(p_after_photo_url, ''));
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_photo = '' THEN
    RAISE EXCEPTION 'PHOTO_REQUIRED' USING HINT = 'Foto setelah penanganan (after) wajib diunggah.';
  END IF;

  SELECT status, assigned_to INTO v_old_status, v_assigned_to
  FROM complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF v_old_status IS NULL THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_FOUND' USING HINT = 'Keluhan tidak ditemukan.';
  END IF;

  -- Allowed by assigned guard, any committee member, or guard session
  IF NOT (
    has_committee_role(v_complex_id, 'ketua') OR
    has_committee_role(v_complex_id, 'koordinator_keamanan') OR
    v_assigned_to = v_user_id OR
    app.is_guard_session(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Hanya satpam yang ditugaskan atau pengurus yang dapat menyelesaikan keluhan.';
  END IF;

  UPDATE complaints
  SET status = 'resolved',
      after_photo_url = v_photo
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, p_complaint_id, v_old_status, 'resolved',
    COALESCE(NULLIF(trim(p_note), ''), 'Keluhan selesai ditangani'),
    COALESCE(v_user_id, (SELECT id FROM users WHERE complex_id = v_complex_id AND primary_role = 'pengurus' LIMIT 1))
  );

  RETURN jsonb_build_object('success', TRUE, 'complaint_id', p_complaint_id, 'status', 'resolved');
END;
$$;

REVOKE ALL ON FUNCTION resolve_complaint(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION resolve_complaint(UUID, TEXT, TEXT) TO authenticated;

-- 4. Reopen complaint
CREATE OR REPLACE FUNCTION reopen_complaint(
  p_complaint_id UUID,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_reporter_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT status, reporter_user_id INTO v_old_status, v_reporter_id
  FROM complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  IF v_old_status IS NULL THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_FOUND';
  END IF;

  IF NOT (v_reporter_id = v_user_id OR has_committee_role(v_complex_id, 'ketua') OR has_committee_role(v_complex_id, 'koordinator_keamanan')) THEN
    RAISE EXCEPTION 'UNAUTHORIZED';
  END IF;

  UPDATE complaints
  SET status = 'received'
  WHERE id = p_complaint_id AND complex_id = v_complex_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, p_complaint_id, v_old_status, 'received',
    COALESCE(NULLIF(trim(p_reason), ''), 'Laporan dibuka kembali'), v_user_id
  );

  RETURN jsonb_build_object('success', TRUE, 'complaint_id', p_complaint_id, 'status', 'received');
END;
$$;

REVOKE ALL ON FUNCTION reopen_complaint(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION reopen_complaint(UUID, TEXT) TO authenticated;

-- 5. Submit extra activity with idempotency
CREATE OR REPLACE FUNCTION submit_extra_activity_idempotent(
  p_client_operation_id TEXT,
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
  v_op_id TEXT := trim(COALESCE(p_client_operation_id, ''));
  v_max_per_day INT;
  v_today_count INT;
  v_act_id UUID;
  v_points INT := 5; -- +5 points per valid extra activity
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_op_id = '' THEN
    RAISE EXCEPTION 'OPERATION_ID_REQUIRED';
  END IF;

  -- Check sync receipts for idempotency
  IF EXISTS (SELECT 1 FROM sync_queue_receipts WHERE complex_id = v_complex_id AND client_operation_id = v_op_id) THEN
    SELECT (result_json->>'activity_id')::uuid INTO v_act_id
    FROM sync_queue_receipts
    WHERE complex_id = v_complex_id AND client_operation_id = v_op_id;
    RETURN jsonb_build_object('success', TRUE, 'activity_id', v_act_id, 'idempotent', TRUE);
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

  INSERT INTO point_ledger (
    complex_id, guard_id, points, reason, source_type, source_id, created_at
  ) VALUES (
    v_complex_id, p_guard_id, v_points, 'Aktivitas tambahan: ' || COALESCE(p_activity_type, 'lainnya'),
    'extra_activity', v_act_id, NOW()
  );

  INSERT INTO sync_queue_receipts (complex_id, client_operation_id, result_json)
  VALUES (v_complex_id, v_op_id, jsonb_build_object('activity_id', v_act_id));

  RETURN jsonb_build_object('success', TRUE, 'activity_id', v_act_id, 'points', v_points);
END;
$$;

REVOKE ALL ON FUNCTION submit_extra_activity_idempotent(TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION submit_extra_activity_idempotent(TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

-- 6. Decide extra activity (approve/reject by coordinator)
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

  IF NOT p_approve THEN
    -- Reverse points if rejected
    INSERT INTO point_ledger (
      complex_id, guard_id, points, reason, source_type, source_id, created_at
    ) VALUES (
      v_complex_id, v_guard_id, -5, 'Aktivitas ditolak oleh koordinator: ' || COALESCE(p_note, ''),
      'extra_activity_rejection', p_id, NOW()
    );
  END IF;

  RETURN jsonb_build_object('success', TRUE, 'activity_id', p_id, 'approved', p_approve);
END;
$$;

REVOKE ALL ON FUNCTION decide_extra_activity(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION decide_extra_activity(UUID, BOOLEAN, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0034', 'Guard photo and complaint/activity evidence persistence')
ON CONFLICT (version) DO NOTHING;
