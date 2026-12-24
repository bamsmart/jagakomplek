-- 0135: serah terima shift dan jam ronde patroli.
--
-- 1. Satpam berikutnya boleh absen 30 menit sebelum shift mulai. Dulu absen itu
--    langsung menutup sesi satpam yang masih bertugas, sehingga foto ronde
--    terakhirnya ditolak dan rondenya tercatat terlewat (memotong gaji).
--    Sekarang sesi rekannya baru ditutup setelah jam shift-nya selesai.
-- 2. Ronde patroli hanya selesai oleh foto yang diambil pada jam ronde itu.
--    Dulu semua ronde bisa diisi sekaligus di awal shift.

-- Menutup sesi pada jam selesai shift-nya, bila satpam shift lain sudah absen
-- setelahnya. Sesi tanpa penerus dibiarkan sampai satpam mengakhirinya.
CREATE OR REPLACE FUNCTION app.close_finished_attendance(p_complex_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_closed INTEGER;
BEGIN
  UPDATE attendance a
  SET logout_at = GREATEST(a.login_at, app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour))
  FROM shift_assignments sa
  JOIN shifts s ON s.id = sa.shift_id
  WHERE a.assignment_id = sa.id
    AND (p_complex_id IS NULL OR a.complex_id = p_complex_id)
    AND a.logout_at IS NULL
    AND app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) <= NOW()
    AND EXISTS (
      SELECT 1
      FROM attendance n
      JOIN shift_assignments nsa ON nsa.id = n.assignment_id
      WHERE n.complex_id = a.complex_id
        AND n.login_at > a.login_at
        AND (nsa.shift_id <> sa.shift_id OR nsa.shift_date <> sa.shift_date)
    );
  GET DIAGNOSTICS v_closed = ROW_COUNT;
  RETURN v_closed;
END;
$$;

REVOKE ALL ON FUNCTION app.close_finished_attendance(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app._guard_check_in_impl(p_guard_id uuid, p_pin text, p_selfie_url text, p_lat double precision, p_lng double precision, p_client_operation_id uuid, p_accuracy_meters double precision DEFAULT NULL::double precision, p_is_mock boolean DEFAULT NULL::boolean, p_location_error text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app, extensions
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_existing JSONB;
  v_guard guards%ROWTYPE;
  v_guard_name TEXT;
  v_assignment RECORD;
  v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_attendance_id UUID;
  v_result JSONB;
  v_new_attempts INTEGER;
  v_lock_interval INTERVAL;
  v_session_key TEXT := COALESCE(app.current_sub(), 'tanpa-sesi');
  v_fail app.guard_pin_failures%ROWTYPE;
  v_throttle app.pin_session_throttle%ROWTYPE;
  v_pos_device_id UUID;
  v_selfie_problem TEXT;
  v_loc JSONB;
  v_check_id UUID;
  v_permit_id UUID;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id AND is_active = TRUE
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;

  -- AB-23 dan pengurus masih bisa mengunci PIN untuk semua perangkat lewat guards.pin_locked_until.
  IF v_guard.pin_locked_until IS NOT NULL AND v_guard.pin_locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'locked_until', v_guard.pin_locked_until,
      'message', 'PIN terkunci sementara. Minta koordinator keamanan membuka kunci atau reset PIN.'
    );
  END IF;

  -- AB-10: batas PIN salah per HP (untuk satpam mana pun).
  SELECT * INTO v_throttle FROM app.pin_session_throttle WHERE session_key = v_session_key;
  IF FOUND AND v_throttle.throttled_until IS NOT NULL AND v_throttle.throttled_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'POS_THROTTLED',
      'locked_until', v_throttle.throttled_until,
      'message', 'Terlalu banyak PIN salah dari HP ini. Coba lagi nanti atau minta pengurus memeriksa HP ini.'
    );
  END IF;

  -- AB-10: kunci per pasangan satpam + HP. Salah di HP lain tidak ikut mengunci.
  SELECT * INTO v_fail FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key
  FOR UPDATE;
  IF FOUND AND v_fail.locked_until IS NOT NULL AND v_fail.locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'attempts', v_fail.failed_attempts,
      'locked_until', v_fail.locked_until,
      'message', 'PIN terkunci sementara di HP ini karena salah berulang. Tunggu sebentar, pakai HP satpam sendiri, atau minta koordinator keamanan membuka kunci.'
    );
  END IF;

  -- T-12: Verify PIN BEFORE checking sync_queue_receipts so replay cannot bypass PIN.
  IF crypt(p_pin, v_guard.pin_hash) <> v_guard.pin_hash THEN
    -- Hitungan salah turun lagi setelah 24 jam tanpa salah.
    v_new_attempts := CASE
      WHEN v_fail.guard_id IS NULL OR v_fail.last_failed_at < NOW() - INTERVAL '1 day' THEN 1
      ELSE v_fail.failed_attempts + 1
    END;
    v_lock_interval := CASE
      WHEN v_new_attempts = 5 THEN INTERVAL '5 minutes'
      WHEN v_new_attempts = 6 THEN INTERVAL '15 minutes'
      WHEN v_new_attempts >= 7 THEN INTERVAL '1 hour'
      ELSE NULL
    END;
    INSERT INTO app.guard_pin_failures (guard_id, session_key, complex_id, failed_attempts, last_failed_at, locked_until)
    VALUES (v_guard.id, v_session_key, v_complex_id, v_new_attempts, NOW(),
            CASE WHEN v_lock_interval IS NOT NULL THEN NOW() + v_lock_interval END)
    ON CONFLICT (guard_id, session_key) DO UPDATE
      SET failed_attempts = EXCLUDED.failed_attempts,
          last_failed_at = EXCLUDED.last_failed_at,
          locked_until = EXCLUDED.locked_until;

    PERFORM app.record_session_pin_failure(v_complex_id, v_session_key);

    IF v_lock_interval IS NOT NULL THEN
      RETURN jsonb_build_object(
        'ok', FALSE,
        'code', 'PIN_LOCKED',
        'attempts', v_new_attempts,
        'locked_until', NOW() + v_lock_interval,
        'message', 'PIN salah berulang dan terkunci sementara di HP ini. Tunggu sebentar, pakai HP satpam sendiri, atau minta koordinator keamanan membuka kunci.'
      );
    END IF;
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'INVALID_PIN',
      'attempts', v_new_attempts,
      'message', format('PIN salah (%s/5).', v_new_attempts)
    );
  END IF;

  -- T-12: Scoped idempotency lookup after PIN verification.
  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'guard_check_in'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid) =
        COALESCE(v_guard.user_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF nullif(trim(coalesce(p_selfie_url, '')), '') IS NULL THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'SELFIE_REQUIRED',
      'message', 'Selfie awal shift wajib diambil.'
    );
  END IF;

  -- AB-17: selfie harus foto yang baru diunggah dari HP ini.
  v_selfie_problem := app.selfie_problem(v_complex_id, p_selfie_url);
  IF v_selfie_problem IS NOT NULL THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'SELFIE_REQUIRED',
      'message', v_selfie_problem
    );
  END IF;

  DELETE FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key;

  SELECT sa.id, sa.shift_id, sa.shift_date, s.code, s.label, s.start_hour, s.end_hour
  INTO v_assignment
  FROM shift_assignments sa
  JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.complex_id = v_complex_id
    AND sa.guard_id = v_guard.id
    AND sa.is_published = TRUE
    AND sa.is_weekly_off_slot = FALSE
    AND sa.shift_date BETWEEN (v_today - 1) AND (v_today + 1)
    AND v_now_wib >= ((sa.shift_date::timestamp + make_interval(hours => s.start_hour)) 
         - make_interval(mins => app.complex_config_int(v_complex_id, 'shiftCheckInEarlyMinutes', 30)::INTEGER))
    AND v_now_wib < (
      CASE
        WHEN s.end_hour <= s.start_hour
          THEN ((sa.shift_date + 1)::timestamp + make_interval(hours => s.end_hour))
        ELSE (sa.shift_date::timestamp + make_interval(hours => s.end_hour))
      END
    )
  ORDER BY sa.shift_date DESC, s.start_hour DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ELIGIBLE_SHIFT' USING HINT = 'Belum waktunya masuk shift atau tidak ada jadwal aktif (lihat jam mulai shift di jadwal).';
  END IF;

  -- 0131: titik absen. Kalau pengurus sudah mengatur titik, absen hanya
  -- diterima di titik itu atau dengan izin pengurus yang masih berlaku.
  -- Diperiksa sebelum sesi lama ditutup, supaya penolakan tidak mengubah apa pun.
  IF NOT EXISTS (
    SELECT 1 FROM attendance
    WHERE assignment_id = v_assignment.id AND guard_id = v_guard.id AND logout_at IS NULL
  ) THEN
    v_loc := app.check_in_location_result(
      v_complex_id, p_lat, p_lng, p_accuracy_meters, p_is_mock, p_location_error
    );
    IF NOT (v_loc ->> 'ok')::BOOLEAN AND v_loc ->> 'code' <> 'FAKE_GPS' THEN
      SELECT p.id INTO v_permit_id
      FROM app.check_in_permits p
      WHERE p.complex_id = v_complex_id
        AND p.guard_id = v_guard.id
        AND p.assignment_id = v_assignment.id
        AND p.session_sub = v_session_key
        AND p.status = 'approved'
        AND p.valid_until > NOW()
      ORDER BY p.decided_at DESC
      LIMIT 1
      FOR UPDATE;
    END IF;
    IF (v_loc ->> 'required')::BOOLEAN OR NOT (v_loc ->> 'ok')::BOOLEAN THEN
      v_check_id := app.record_check_in_location(
        v_complex_id, v_guard.id, v_assignment.id, v_session_key, v_loc, v_permit_id
      );
    END IF;
    IF NOT (v_loc ->> 'ok')::BOOLEAN AND v_permit_id IS NULL THEN
      RETURN v_loc || jsonb_build_object('check_id', v_check_id);
    END IF;
  END IF;

  -- T-21: sesi satpam ini sendiri di shift lain ditutup sekarang. Sesi satpam
  -- lain hanya ditutup bila shift-nya sudah selesai: penerus boleh absen 30
  -- menit lebih awal tanpa memotong shift dan ronde terakhir rekannya.
  UPDATE attendance a
  SET logout_at = GREATEST(a.login_at, LEAST(NOW(), app.shift_end_at(sa.shift_date, os.start_hour, os.end_hour)))
  FROM shift_assignments sa JOIN shifts os ON os.id = sa.shift_id
  WHERE a.assignment_id = sa.id
    AND a.complex_id = v_complex_id
    AND a.guard_id = v_guard.id
    AND a.logout_at IS NULL
    AND a.assignment_id <> v_assignment.id;

  IF EXISTS (
    SELECT 1 FROM attendance
    WHERE assignment_id = v_assignment.id AND guard_id = v_guard.id AND logout_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ALREADY_CHECKED_IN' USING HINT = 'Anda sudah masuk shift ini.';
  END IF;

  SELECT pd.id INTO v_pos_device_id
  FROM pos_devices pd
  WHERE pd.complex_id = v_complex_id
    AND pd.firebase_anon_sub = app.current_sub()
    AND pd.is_active = TRUE
  LIMIT 1;

  -- AB-10/AB-11: catat dari sesi mana satpam masuk shift.
  INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub, pos_device_id)
  VALUES (v_complex_id, v_assignment.id, v_guard.id, NOW(), p_selfie_url, app.current_sub(), v_pos_device_id)
  RETURNING id INTO v_attendance_id;

  PERFORM app.close_finished_attendance(v_complex_id);

  -- 0131: izin hanya sekali pakai; permintaan lain untuk shift ini ditutup.
  UPDATE app.check_in_location_checks SET attendance_id = v_attendance_id WHERE id = v_check_id;
  UPDATE app.check_in_permits
  SET status = CASE WHEN id = v_permit_id THEN 'used' ELSE 'cancelled' END,
      attendance_id = CASE WHEN id = v_permit_id THEN v_attendance_id END
  WHERE guard_id = v_guard.id
    AND assignment_id = v_assignment.id
    AND status IN ('pending', 'approved');

  SELECT full_name INTO v_guard_name FROM users WHERE id = v_guard.user_id;

  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload, client_op_id
  ) VALUES (
    v_complex_id,
    v_guard.user_id,
    'jadwal',
    'Shift Anda dimulai',
    format('%s masuk Shift %s. Jika bukan Anda, segera tekan Bukan saya.', v_guard_name, v_assignment.label),
    jsonb_build_object(
      'type', 'shift_started',
      'attendance_id', v_attendance_id,
      'guard_id', v_guard.id,
      'action_not_me', TRUE
    ),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object(
    'ok', TRUE,
    'attendance_id', v_attendance_id,
    'assignment_id', v_assignment.id,
    'shift_label', v_assignment.label,
    'server_time', NOW(),
    'location_code', CASE WHEN v_permit_id IS NOT NULL THEN 'PERMIT' ELSE v_loc ->> 'code' END,
    'point_name', v_loc ->> 'point_name',
    'distance_m', v_loc -> 'distance_m'
  );

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_guard.user_id, 'guard_check_in', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION app.patrol_round_result(p_round_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_round RECORD;
  v_min INTEGER;
  v_points INTEGER;
  v_done BOOLEAN;
  v_from TIMESTAMPTZ;
  v_until TIMESTAMPTZ;
BEGIN
  SELECT * INTO v_round FROM public.patrol_rounds WHERE id = p_round_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  v_min := GREATEST(app.complex_config_int(v_round.complex_id, 'patrolMinPhotosPerCheckpoint', 3), 1)::INTEGER;

  -- Foto di luar jam ronde tetap tersimpan, tetapi tidak menyelesaikan ronde.
  -- Kelonggaran 10 menit untuk selisih jam HP.
  v_from := v_round.window_start - INTERVAL '10 minutes';
  v_until := v_round.tolerance_end + INTERVAL '10 minutes';

  SELECT count(*) INTO v_points FROM public.checkpoints c
  WHERE c.complex_id = v_round.complex_id AND c.is_active;

  -- "Keliling komplek": foto sebelum titik patroli dibuat.
  v_done := (
    SELECT count(*) FROM public.patrol_photos p
    WHERE p.round_id = p_round_id AND p.checkpoint_id IS NULL
      AND p.client_captured_at BETWEEN v_from AND v_until
  ) >= v_min;

  IF NOT v_done AND v_points > 0 THEN
    v_done := NOT EXISTS (
      SELECT 1 FROM public.checkpoints c
      WHERE c.complex_id = v_round.complex_id AND c.is_active
        AND (
          SELECT count(*) FROM public.patrol_photos p
          WHERE p.round_id = p_round_id AND p.checkpoint_id = c.id
            AND p.client_captured_at BETWEEN v_from AND v_until
        ) < v_min
    );
  END IF;

  IF NOT v_done THEN
    RETURN NULL;
  END IF;
  RETURN CASE WHEN EXISTS (
    SELECT 1 FROM public.patrol_photos p WHERE p.round_id = p_round_id AND p.is_flagged
  ) THEN 'flagged' ELSE 'valid' END;
END;
$function$;

CREATE OR REPLACE FUNCTION public.job_check_patrol_and_late_guards()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app, extensions
AS $function$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_missed INTEGER := 0;
  v_late INTEGER := 0;
BEGIN
  -- 0) Sesi yang shift-nya sudah selesai dan sudah ada penerusnya.
  PERFORM app.close_finished_attendance(NULL);

  -- 1) Ronde yang fotonya lengkap tetapi belum dinilai.
  UPDATE patrol_rounds pr
  SET status = app.patrol_round_result(pr.id)
  WHERE pr.status = 'open'
    AND pr.tolerance_end < NOW()
    AND app.patrol_round_result(pr.id) IS NOT NULL;

  -- 2) Ronde lewat batas waktu, atau tidak pernah dimulai, tercatat terlewat.
  WITH expired_rounds AS (
    UPDATE patrol_rounds pr
    SET status = 'missed'
    WHERE pr.status = 'open'
      AND pr.tolerance_end < NOW()
    RETURNING pr.id, pr.complex_id, pr.guard_id, pr.round_number
  ),
  never_started AS (
    INSERT INTO patrol_rounds (
      complex_id, assignment_id, guard_id, round_number,
      window_start, window_end, tolerance_end, status
    )
    SELECT DISTINCT ON (a.assignment_id, w.round_number)
      a.complex_id, a.assignment_id, a.guard_id, w.round_number,
      w.window_start, w.window_end, w.tolerance_end, 'missed'
    FROM attendance a
    CROSS JOIN LATERAL app.patrol_windows(a.assignment_id) w
    WHERE a.login_at > NOW() - INTERVAL '2 days'
      AND a.hijack_reported_at IS NULL
      AND w.tolerance_end < NOW()
      AND a.login_at < w.window_end
      AND (a.logout_at IS NULL OR a.logout_at > w.window_start)
      AND NOT EXISTS (
        SELECT 1 FROM patrol_rounds pr
        WHERE pr.assignment_id = a.assignment_id AND pr.round_number = w.round_number
      )
    ORDER BY a.assignment_id, w.round_number, a.login_at DESC
    ON CONFLICT (assignment_id, round_number) DO NOTHING
    RETURNING id, complex_id, guard_id, round_number
  ),
  missed AS (
    SELECT * FROM expired_rounds
    UNION ALL
    SELECT * FROM never_started
  ),
  notified_missed AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT m.complex_id, ct.user_id, 'patroli',
      format('Ronde %s melewati batas waktu', m.round_number),
      'Satpam belum menyelesaikan ronde patroli sampai batas waktunya.',
      jsonb_build_object('type', 'patrol_late', 'round_id', m.id)
    FROM missed m
    JOIN committee_terms ct ON ct.complex_id = m.complex_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    JOIN committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    RETURNING 1
  )
  SELECT count(*) INTO v_missed FROM missed;

  -- 3) Shift yang sudah mulai lebih dari 15 menit tanpa absen masuk.
  WITH late_shifts AS (
    SELECT sa.id, sa.complex_id, sa.guard_id
    FROM shift_assignments sa
    JOIN shifts s ON s.id = sa.shift_id
    WHERE sa.shift_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
      AND sa.is_published = TRUE
      AND sa.is_weekly_off_slot = FALSE
      AND sa.guard_id IS NOT NULL
      AND app.shift_start_at(sa.shift_date, s.start_hour) + INTERVAL '15 minutes' < NOW()
      AND app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) > NOW()
      AND NOT EXISTS (
        SELECT 1 FROM attendance a WHERE a.assignment_id = sa.id
      )
      AND NOT EXISTS (
        SELECT 1 FROM notification_outbox nox
        WHERE nox.complex_id = sa.complex_id
          AND nox.payload->>'late_assignment_id' = sa.id::text
      )
  ),
  notified_late AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT ls.complex_id, ct.user_id, 'jadwal',
      'Satpam belum masuk shift (>15 menit)',
      'Belum ada absen masuk shift di pos. Pertimbangkan menawarkan shift ke satpam cadangan.',
      jsonb_build_object('type', 'shift_offer', 'late_assignment_id', ls.id)
    FROM late_shifts ls
    JOIN committee_terms ct ON ct.complex_id = ls.complex_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    JOIN committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    RETURNING 1
  )
  SELECT count(*) INTO v_late FROM late_shifts;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'check_patrol_and_late_guards',
    'success',
    jsonb_build_object('missed_rounds', v_missed, 'late_shifts', v_late),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object('missed_rounds', v_missed, 'late_shifts', v_late);
END;
$function$;

REVOKE ALL ON FUNCTION app._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID, DOUBLE PRECISION, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.patrol_round_result(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.job_check_patrol_and_late_guards() FROM PUBLIC, anon, authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0135', 'Serah terima shift tidak memotong sesi satpam lama; ronde hanya selesai oleh foto pada jamnya')
ON CONFLICT (version) DO NOTHING;
