-- 0012_patrol_round_upsert_and_offline_sync.sql
-- Hardens offline patrol photo sync (#10) and offline gate/activity sync (#4):
--   1. `submit_patrol_photo_idempotent` now resolves or auto-materializes the
--      `patrol_rounds` row when a guard captured photos offline in a locally
--      opened round (using `p_assignment_id` + `p_round_number` or active
--      open attendance), eliminating foreign-key failures on offline flush.
--   2. Adds `submit_offline_gate_event_idempotent` for offline extra activity,
--      guest visit, and logbook items so all 5 SyncOperationType variants
--      persist cleanly to Supabase without silent drops.
--
-- Strictly uses `current_user_complex_id()` / `current_app_user_id()` (never `auth.uid()`).

DROP FUNCTION IF EXISTS submit_patrol_photo_idempotent(
  UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN
);

CREATE OR REPLACE FUNCTION submit_patrol_photo_idempotent(
  p_client_operation_id UUID,
  p_round_id UUID,
  p_checkpoint_id UUID,
  p_guard_id UUID,
  p_photo_url TEXT,
  p_photo_sha256 TEXT,
  p_photo_dhash TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_gps_accuracy_meters DOUBLE PRECISION,
  p_is_mock_location BOOLEAN,
  p_device_uptime_ms BIGINT,
  p_client_captured_at TIMESTAMPTZ,
  p_is_offline_queued BOOLEAN DEFAULT FALSE,
  p_assignment_id UUID DEFAULT NULL,
  p_round_number INTEGER DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_existing JSONB;
  v_resolved_round_id UUID := p_round_id;
  v_assignment_id UUID := p_assignment_id;
  v_round_num INTEGER := COALESCE(NULLIF(p_round_number, 0), 1);
  v_photo_id UUID;
  v_flagged BOOLEAN := p_is_mock_location;
  v_flag_reason TEXT := CASE WHEN p_is_mock_location THEN 'Lokasi GPS terdeteksi palsu (mock)' ELSE NULL END;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- Ensure the target patrol round exists in Postgres even if the guard opened
  -- the round offline before this flush.
  IF v_resolved_round_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM patrol_rounds
    WHERE id = v_resolved_round_id AND complex_id = v_complex_id
  ) THEN
    IF v_assignment_id IS NULL THEN
      SELECT a.assignment_id INTO v_assignment_id
      FROM attendance a
      WHERE a.complex_id = v_complex_id
        AND a.guard_id = p_guard_id
        AND a.logout_at IS NULL
      ORDER BY a.login_at DESC
      LIMIT 1;
    END IF;

    IF v_assignment_id IS NULL THEN
      SELECT sa.id INTO v_assignment_id
      FROM shift_assignments sa
      WHERE sa.complex_id = v_complex_id
        AND sa.guard_id = p_guard_id
      ORDER BY sa.shift_date DESC
      LIMIT 1;
    END IF;

    IF v_assignment_id IS NULL THEN
      RAISE EXCEPTION 'ROUND_NOT_FOUND'
        USING HINT = 'Ronde patroli dan jadwal shift satpam tidak ditemukan di server.';
    END IF;

    SELECT pr.id INTO v_resolved_round_id
    FROM patrol_rounds pr
    WHERE pr.complex_id = v_complex_id
      AND pr.assignment_id = v_assignment_id
      AND pr.guard_id = p_guard_id
      AND pr.round_number = v_round_num
    LIMIT 1;

    IF v_resolved_round_id IS NULL THEN
      INSERT INTO patrol_rounds (
        id,
        complex_id,
        assignment_id,
        guard_id,
        round_number,
        window_start,
        window_end,
        tolerance_end,
        status
      ) VALUES (
        COALESCE(p_round_id, gen_random_uuid()),
        v_complex_id,
        v_assignment_id,
        p_guard_id,
        v_round_num,
        p_client_captured_at - INTERVAL '15 minutes',
        p_client_captured_at + INTERVAL '3 hours',
        p_client_captured_at + INTERVAL '3 hours 15 minutes',
        'open'
      )
      ON CONFLICT (id) DO NOTHING
      RETURNING id INTO v_resolved_round_id;

      IF v_resolved_round_id IS NULL THEN
        SELECT pr.id INTO v_resolved_round_id
        FROM patrol_rounds pr
        WHERE pr.complex_id = v_complex_id
          AND pr.assignment_id = v_assignment_id
          AND pr.guard_id = p_guard_id
          AND pr.round_number = v_round_num
        LIMIT 1;
      END IF;
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM patrol_photos
    WHERE complex_id = v_complex_id
      AND round_id = v_resolved_round_id
      AND photo_sha256 = p_photo_sha256
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PATROL_PHOTO'
      USING HINT = 'Foto yang sama tidak dapat diunggah dua kali pada ronde ini.';
  END IF;

  INSERT INTO patrol_photos (
    complex_id, round_id, checkpoint_id, guard_id, client_operation_id,
    photo_url, photo_sha256, photo_dhash, latitude, longitude,
    gps_accuracy_meters, is_mock_location, device_uptime_ms,
    client_captured_at, server_received_at, is_offline_queued,
    is_flagged, flag_reason
  ) VALUES (
    v_complex_id, v_resolved_round_id, p_checkpoint_id, p_guard_id, p_client_operation_id,
    p_photo_url, p_photo_sha256, p_photo_dhash, p_latitude, p_longitude,
    p_gps_accuracy_meters, p_is_mock_location, p_device_uptime_ms,
    p_client_captured_at, NOW(), p_is_offline_queued,
    v_flagged, v_flag_reason
  )
  RETURNING id INTO v_photo_id;

  v_result := jsonb_build_object(
    'photo_id', v_photo_id,
    'round_id', v_resolved_round_id,
    'server_received_at', NOW(),
    'is_flagged', v_flagged
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, 'submit_patrol_photo', p_client_captured_at, v_result
  );

  RETURN v_result;
END;
$$;

GRANT EXECUTE ON FUNCTION submit_patrol_photo_idempotent(
  UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN, UUID, INTEGER
) TO authenticated;

-- Idempotent offline sync for guard gate events (`extra_activity`, `guest_visit`, `logbook`)
CREATE OR REPLACE FUNCTION submit_offline_gate_event_idempotent(
  p_client_operation_id UUID,
  p_event_type TEXT,
  p_payload JSONB,
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW()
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
  v_guard_id UUID;
  v_record_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  BEGIN
    v_guard_id := NULLIF(p_payload->>'guardId', '')::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    v_guard_id := NULL;
  END;

  IF p_event_type = 'extra_activity' AND v_guard_id IS NOT NULL THEN
    INSERT INTO extra_activities (
      complex_id,
      guard_id,
      activity_type,
      activity_date,
      points_awarded,
      notes
    ) VALUES (
      v_complex_id,
      v_guard_id,
      COALESCE(NULLIF(TRIM(p_payload->>'activityType'), ''), 'Aktivitas tambahan'),
      (p_client_recorded_at AT TIME ZONE 'Asia/Jakarta')::DATE,
      COALESCE((p_payload->>'pointsAwarded')::INTEGER, 5),
      COALESCE(p_payload->>'notes', '')
    )
    RETURNING id INTO v_record_id;
  ELSIF p_event_type = 'guest_visit' THEN
    INSERT INTO guest_visits (
      complex_id,
      guest_name,
      destination_house_label,
      vehicle_plate,
      purpose,
      recorded_by_guard_id,
      entered_at
    ) VALUES (
      v_complex_id,
      COALESCE(NULLIF(TRIM(p_payload->>'guestName'), ''), 'Tamu'),
      COALESCE(NULLIF(TRIM(p_payload->>'houseLabel'), ''), '-'),
      NULLIF(TRIM(COALESCE(p_payload->>'vehiclePlate', '')), ''),
      COALESCE(NULLIF(TRIM(p_payload->>'purpose'), ''), 'Berkunjung'),
      v_guard_id,
      p_client_recorded_at
    )
    RETURNING id INTO v_record_id;
  ELSIF p_event_type = 'logbook' THEN
    INSERT INTO logbook_entries (
      complex_id,
      guard_id,
      entry_type,
      summary,
      occurred_at
    ) VALUES (
      v_complex_id,
      v_guard_id,
      COALESCE(NULLIF(TRIM(p_payload->>'entryType'), ''), 'catatan'),
      COALESCE(NULLIF(TRIM(p_payload->>'summary'), ''), 'Catatan pos'),
      p_client_recorded_at
    )
    RETURNING id INTO v_record_id;
  ELSE
    INSERT INTO audit_logs (
      complex_id, actor_user_id, actor_label, module, action, old_value, new_value
    ) VALUES (
      v_complex_id,
      v_user_id,
      'Pos Satpam (Offline)',
      'satpam',
      'Sinkronisasi event offline: ' || COALESCE(p_event_type, 'unknown'),
      '-',
      COALESCE(p_payload::TEXT, '{}')
    )
    RETURNING id INTO v_record_id;
  END IF;

  v_result := jsonb_build_object(
    'ok', TRUE,
    'event_type', p_event_type,
    'record_id', v_record_id,
    'synced_at', NOW()
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'offline_' || COALESCE(p_event_type, 'event'), p_client_recorded_at, v_result
  );

  RETURN v_result;
END;
$$;

GRANT EXECUTE ON FUNCTION submit_offline_gate_event_idempotent(
  UUID, TEXT, JSONB, TIMESTAMPTZ
) TO authenticated;
