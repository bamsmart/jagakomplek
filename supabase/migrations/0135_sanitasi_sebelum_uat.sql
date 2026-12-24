-- 0135: perbaikan bug yang ditemukan saat sanitasi sebelum UAT.
--
-- 1. Satpam berikutnya boleh absen 30 menit sebelum shift mulai. Dulu absen itu
--    langsung menutup sesi satpam yang masih bertugas, sehingga foto ronde
--    terakhirnya ditolak dan rondenya tercatat terlewat (memotong gaji).
--    Sekarang sesi rekannya baru ditutup setelah jam shift-nya selesai.
-- 2. Ronde patroli hanya selesai oleh foto yang diambil pada jam ronde itu.
--    Dulu semua ronde bisa diisi sekaligus di awal shift.
-- 3. sampai 11. (bagian bawah): pemilik kedua, gabung rumah, tarif iuran, alarm,
--    hapus akun, masa berlaku iuran, dan pemberhentian pengurus.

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

-- 3. Persetujuan pendaftaran pemilik kedua selalu lewat dua pengurus, juga bila
--    rumahnya baru dibuat setelah pendaftaran dikirim.
CREATE OR REPLACE FUNCTION public.approve_registration(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app, 'pg_temp'
AS $function$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_name TEXT;
  v_approval UUID;
  v_house_id UUID;
BEGIN
  SELECT * INTO v_req FROM public.registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = public.current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  -- AB-09: daftar sebagai pemilik untuk rumah yang sudah punya pemilik aktif
  -- perlu pengurus kedua (kalau komplek punya lebih dari satu pengurus inti).
  -- Rumah dicari lagi dari alamatnya: rumah baru bisa saja sudah dibuat untuk
  -- pendaftar lain setelah pendaftaran ini dikirim.
  v_house_id := COALESCE(v_req.house_id, (
    SELECT h.id FROM public.houses h
    WHERE h.complex_id = v_req.complex_id
      AND h.merged_into_house_id IS NULL
      AND app.normalize_house_block(h.block) = app.normalize_house_block(v_req.proposed_block)
      AND app.normalize_house_number(h.number) = app.normalize_house_number(v_req.proposed_number)
    LIMIT 1
  ));
  IF COALESCE(p_approve, FALSE)
     AND v_req.member_type = 'owner'
     AND v_house_id IS NOT NULL
     AND app.executive_committee_count(v_req.complex_id) > 1
     AND EXISTS (
       SELECT 1 FROM public.house_members hm
       WHERE hm.house_id = v_house_id AND hm.member_type = 'owner'
         AND hm.is_active = TRUE AND hm.user_id IS DISTINCT FROM v_req.user_id
     )
  THEN
    SELECT coalesce(nullif(trim(full_name), ''), 'Pendaftar') INTO v_name
    FROM public.users WHERE id = v_req.user_id;
    v_approval := app.queue_finance_approval(
      v_req.complex_id, 'owner_registration', v_req.id::text,
      jsonb_build_object('request_id', v_req.id),
      format('%s mendaftar sebagai pemilik Rumah %s-%s, padahal rumah itu sudah punya pemilik.',
             coalesce(v_name, 'Pendaftar'), v_req.proposed_block, v_req.proposed_number)
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval);
  END IF;

  RETURN jsonb_build_object(
    'house_id', app.ab09_approve_registration_impl(p_request_id, COALESCE(p_approve, FALSE), p_note)
  );
END;
$function$;

-- 4. Rumah yang sudah digabung tidak bisa digabung lagi atau menjadi tujuan.
--    Dulu A ke B lalu B ke A membuat kedua rumah tidak pernah ditagih.
CREATE OR REPLACE FUNCTION app.assert_houses_can_merge(p_complex_id UUID, p_child_house_id UUID, p_target_house_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  -- Dua persetujuan bersamaan tidak boleh sama-sama lolos.
  PERFORM pg_advisory_xact_lock(hashtext('merge_houses:' || p_complex_id::text));
  IF EXISTS (
    SELECT 1 FROM houses
    WHERE complex_id = p_complex_id AND id = p_child_house_id AND merged_into_house_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'HOUSE_MERGED' USING HINT = 'Rumah asal sudah digabung ke rumah lain.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM houses
    WHERE complex_id = p_complex_id AND id = p_target_house_id AND merged_into_house_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'HOUSE_MERGED' USING HINT = 'Rumah tujuan sudah digabung ke rumah lain. Pilih rumah utamanya.';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.assert_houses_can_merge(UUID, UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merge_houses(p_child_house_id uuid, p_target_house_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_child_label TEXT;
  v_target_label TEXT;
  v_approval_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menggabungkan rumah.';
  END IF;
  IF p_child_house_id = p_target_house_id THEN
    RAISE EXCEPTION 'SAME_HOUSE: Pilih dua rumah yang berbeda untuk digabung.';
  END IF;
  SELECT block || '-' || number INTO v_child_label FROM public.houses
  WHERE id = p_child_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;
  SELECT block || '-' || number INTO v_target_label FROM public.houses
  WHERE id = p_target_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;
  IF app.is_own_house(p_child_house_id) OR app.is_own_house(p_target_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Penggabungan rumah Anda sendiri harus diurus pengurus lain.';
  END IF;

  PERFORM app.assert_houses_can_merge(v_complex_id, p_child_house_id, p_target_house_id);

  IF app.executive_committee_count(v_complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_complex_id, 'merge_houses', p_child_house_id::text,
      jsonb_build_object('child_house_id', p_child_house_id, 'target_house_id', p_target_house_id),
      'Rumah ' || v_child_label || ' akan digabung ke ' || v_target_label || '.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  -- Only one committee member: no one else to ask. Old bills stay unpaid.
  PERFORM app.ab26_exec_merge_houses(v_complex_id, p_child_house_id, p_target_house_id, FALSE);
  RETURN jsonb_build_object('pending_approval', FALSE);
END;
$function$;

CREATE OR REPLACE FUNCTION app.ab26_exec_merge_houses(p_complex_id uuid, p_child_house_id uuid, p_target_house_id uuid, p_writeoff_unpaid boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_child_label TEXT;
  v_target_label TEXT;
  v_written_off INTEGER := 0;
BEGIN
  SELECT block || '-' || number INTO v_child_label FROM public.houses
  WHERE id = p_child_house_id AND complex_id = p_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;
  SELECT block || '-' || number INTO v_target_label FROM public.houses
  WHERE id = p_target_house_id AND complex_id = p_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;
  -- Diperiksa lagi saat disetujui: rumahnya bisa sudah digabung lebih dulu.
  PERFORM app.assert_houses_can_merge(p_complex_id, p_child_house_id, p_target_house_id);
  -- Rumah yang dulu digabung ke rumah asal ikut pindah ke rumah tujuan.
  UPDATE public.houses SET merged_into_house_id = p_target_house_id
  WHERE complex_id = p_complex_id AND merged_into_house_id = p_child_house_id;
  UPDATE public.houses
  SET merged_into_house_id = p_target_house_id,
      agreement_note = 'Digabung dengan ' || v_target_label || ' (bayar 1 iuran)'
  WHERE id = p_child_house_id AND complex_id = p_complex_id;
  IF COALESCE(p_writeoff_unpaid, FALSE) THEN
    WITH w AS (
      UPDATE public.bills SET status = 'exempt'
      WHERE complex_id = p_complex_id AND house_id = p_child_house_id AND status = 'unpaid'
      RETURNING 1
    )
    SELECT count(*) INTO v_written_off FROM w;
  END IF;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'houses',
          'Gabungkan rumah ' || v_child_label || ' ke ' || v_target_label,
          'houses', p_child_house_id, to_jsonb(v_child_label),
          jsonb_build_object('target', v_target_label, 'tagihan_dihapus', v_written_off));
END;
$function$;

-- 5. Tarif yang dinaikkan lalu dikoreksi turun tidak meninggalkan tagihan selisih.
CREATE OR REPLACE FUNCTION app.ab26_set_fee_rate_impl(p_component_id uuid, p_amount_idr bigint, p_effective_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_component fee_components%ROWTYPE;
  v_old_amount BIGINT;
  v_updated INTEGER := 0;
  v_diffs INTEGER := 0;
BEGIN
  SELECT * INTO v_component FROM fee_components WHERE id = p_component_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komponen iuran tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_component.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah tarif iuran.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi tarif iuran yang benar.';
  END IF;
  IF v_month IS NULL OR v_month <= v_this_month THEN
    RAISE EXCEPTION 'RATE_BACKDATE'
      USING HINT = 'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.';
  END IF;
  SELECT amount_idr INTO v_old_amount FROM fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_month
  ORDER BY effective_month DESC LIMIT 1;
  INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month, approved_by, approved_at)
  VALUES (v_component.complex_id, p_component_id, p_amount_idr, v_month, current_app_user_id(), NOW())
  ON CONFLICT (component_id, effective_month)
  DO UPDATE SET amount_idr = EXCLUDED.amount_idr, approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;
  WITH target AS (
    SELECT b.id,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE AND b.status = 'unpaid' AND b.paid_amount_idr = 0
  ),
  changed AS (
    UPDATE bills b SET amount_idr = t.rate
    FROM target t WHERE b.id = t.id AND t.rate IS NOT NULL AND b.amount_idr <> t.rate
    RETURNING 1
  )
  SELECT count(*) INTO v_updated FROM changed;
  -- Tarif diturunkan lagi: tagihan selisih yang belum dibayar tidak berlaku.
  DELETE FROM bills d
  WHERE d.component_id = p_component_id AND d.billing_month >= v_month
    AND d.is_rate_hike_diff = TRUE AND d.status = 'unpaid' AND d.paid_amount_idr = 0
    AND NOT EXISTS (
      SELECT 1 FROM bills b
      WHERE b.house_id = d.house_id AND b.component_id = d.component_id
        AND b.billing_month = d.billing_month AND b.is_rate_hike_diff = FALSE
        AND b.amount_idr < (SELECT fr.amount_idr FROM fee_rates fr
                            WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
                            ORDER BY fr.effective_month DESC LIMIT 1)
    );

  WITH paid AS (
    SELECT b.complex_id, b.house_id, b.billing_month, b.amount_idr,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE AND b.status IN ('paid', 'pending_verification')
  ),
  diffs AS (
    INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, is_rate_hike_diff, amount_idr, status)
    SELECT p.complex_id, p.house_id, p.billing_month, p_component_id,
           'Selisih kenaikan ' || v_component.name, TRUE, p.rate - p.amount_idr, 'unpaid'
    FROM paid p WHERE p.rate > p.amount_idr
    ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff)
    DO UPDATE SET amount_idr = EXCLUDED.amount_idr
      WHERE bills.status = 'unpaid' AND bills.paid_amount_idr = 0
    RETURNING 1
  )
  SELECT count(*) INTO v_diffs FROM diffs;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_component.complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah tarif ' || v_component.name || ' mulai ' || to_char(v_month, 'MM/YYYY'),
          'fee_rates', p_component_id,
          jsonb_build_object('amount_idr', v_old_amount),
          jsonb_build_object('amount_idr', p_amount_idr, 'effective_month', v_month,
                             'bills_updated', v_updated, 'diff_bills', v_diffs));
  RETURN jsonb_build_object('component_id', p_component_id, 'amount_idr', p_amount_idr,
                            'effective_month', v_month, 'bills_updated', v_updated, 'diff_bills', v_diffs);
END;
$function$;

-- 6. Pengurus yang masa jabatannya punya tanggal akhir di masa depan masih
--    menjabat, jadi tetap menerima alarm darurat. Dulu dilewati.
CREATE OR REPLACE FUNCTION public.trg_outbox_on_emergency_alert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_incident TEXT := NULLIF(trim(COALESCE(NEW.incident_type, '')), '');
  v_body TEXT;
  v_payload JSONB;
  v_house_label TEXT;
BEGIN
  IF COALESCE(NEW.needs_confirmation, FALSE) THEN
    -- Satu ringkasan per jam per akun untuk pengurus, lewat kanal biasa.
    IF NOT EXISTS (
      SELECT 1 FROM emergency_alerts ea
      WHERE ea.triggered_by = NEW.triggered_by
        AND ea.id <> NEW.id
        AND ea.needs_confirmation = TRUE
        AND ea.created_at > NOW() - INTERVAL '1 hour'
    ) THEN
      SELECT trim(COALESCE(h.block, '') || ' ' || COALESCE(h.number, ''))
      INTO v_house_label
      FROM houses h WHERE h.id = NEW.house_id;

      PERFORM app.notify_committee(
        NEW.complex_id,
        ARRAY[NEW.triggered_by],
        'Tombol darurat ditekan berulang',
        'Akun dari rumah ' || COALESCE(NULLIF(v_house_label, ''), '-')
          || ' menekan tombol darurat berkali-kali. Alarm berikutnya dicatat tanpa membunyikan HP Pos. Mohon cek ke warga tersebut.',
        jsonb_build_object('type', 'emergency_needs_confirmation', 'alert_id', NEW.id)
      );
    END IF;
    RETURN NEW;
  END IF;

  v_body := CASE
    WHEN v_incident IS NOT NULL THEN 'Darurat (' || v_incident || '). Segera cek lokasi!'
    ELSE 'Warga menekan tombol darurat. Segera cek lokasi!'
  END;
  v_payload := jsonb_build_object(
    'type', 'emergency',
    'channel', 'darurat',
    'alert_id', NEW.id
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload
  ) VALUES (
    NEW.complex_id,
    'pos',
    'darurat',
    'ALARM DARURAT KOMPLEK',
    v_body,
    v_payload
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT DISTINCT u.complex_id, u.id, 'darurat',
    'ALARM DARURAT KOMPLEK',
    v_body,
    v_payload
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND EXISTS (
      SELECT 1 FROM committee_terms ct
      WHERE ct.user_id = u.id
        AND ct.complex_id = NEW.complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    )
    AND NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.user_id = u.id
        AND g.complex_id = NEW.complex_id
        AND g.is_active = TRUE
    );

  RETURN NEW;
END;
$function$;

-- 7. Alasan yang sama: bendahara dengan tanggal akhir jabatan tidak lagi
--    menerima dua notifikasi untuk satu bukti bayar.
CREATE OR REPLACE FUNCTION public.trg_outbox_on_payment_submitted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app, pg_temp
AS $function$
DECLARE
  v_holder UUID;
  v_is_active_bendahara BOOLEAN := FALSE;
BEGIN
  IF NEW.recorded_by_committee OR NEW.status <> 'pending' THEN
    RETURN NEW;
  END IF;

  SELECT holder_user_id INTO v_holder
  FROM public.bank_accounts
  WHERE id = NEW.bank_account_id;

  IF v_holder IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.committee_terms ct
      JOIN public.committee_roles cr ON cr.id = ct.role_id
      WHERE ct.complex_id = NEW.complex_id
        AND ct.user_id = v_holder
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
        AND cr.code = 'bendahara'
    ) INTO v_is_active_bendahara;

    IF NOT v_is_active_bendahara THEN
      INSERT INTO public.notification_outbox (
        complex_id, recipient_user_id, channel, title, body, payload
      ) VALUES (
        NEW.complex_id,
        v_holder,
        'iuran',
        'Bukti pembayaran iuran masuk',
        'Ada bukti transfer baru menunggu verifikasi 1 ketukan di dashboard bendahara.',
        jsonb_build_object('type', 'payment_submitted', 'payment_id', NEW.id)
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

-- 8. Dua orang menutup alarm yang sama: catatan orang pertama dipertahankan.
CREATE OR REPLACE FUNCTION public.resolve_emergency_alert(p_alert_id uuid, p_status text, p_resolution_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app, extensions
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_alert RECORD;
  v_status TEXT := lower(trim(COALESCE(p_status, '')));
  v_is_reporter BOOLEAN;
  v_is_committee BOOLEAN;
  v_result JSONB;
  v_actor TEXT;
  v_house TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_alert FROM emergency_alerts
  WHERE id = p_alert_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ALERT_NOT_FOUND';
  END IF;

  v_is_reporter := COALESCE(v_alert.triggered_by = v_user_id, FALSE);
  v_is_committee := COALESCE(app.is_executive_committee(v_complex_id), FALSE);

  IF NOT (v_is_reporter OR v_is_committee) THEN
    IF NOT app.is_guard_session(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Alarm hanya bisa ditutup oleh satpam yang bertugas, pengurus komplek, atau pelapornya.';
    END IF;
    IF v_status <> 'resolved' THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Satpam hanya bisa menandai alarm selesai ditangani. Salah tekan dibatalkan oleh pelapor atau pengurus.';
    END IF;
    IF NOT app.is_guard_on_duty(v_complex_id) THEN
      RAISE EXCEPTION 'NO_ACTIVE_SHIFT'
        USING HINT = 'Masuk shift dulu sebelum menutup alarm.';
    END IF;
  END IF;

  -- Alarm yang sudah ditutup tidak ditulis ulang dan tidak diumumkan dua kali.
  IF v_alert.status IN ('resolved', 'false_alarm_cancelled') THEN
    RETURN jsonb_build_object('ok', TRUE, 'alert_id', v_alert.id, 'status', v_alert.status,
                              'already_closed', TRUE);
  END IF;

  v_result := app._resolve_emergency_alert_impl(p_alert_id, p_status, p_resolution_note);

  IF NOT v_is_reporter THEN
    v_actor := app.session_actor_label(v_complex_id);
    SELECT 'Rumah ' || h.block || '-' || h.number INTO v_house FROM houses h WHERE h.id = v_alert.house_id;
    PERFORM app.notify_user(
      v_complex_id, v_alert.triggered_by,
      'Alarm darurat ditutup',
      format('Alarm darurat Anda ditutup oleh %s. Bila belum aman, tekan tombol darurat lagi.', v_actor),
      jsonb_build_object('type', 'emergency_closed', 'alert_id', v_alert.id, 'status', v_status)
    );
    PERFORM app.notify_committee(
      v_complex_id,
      ARRAY_REMOVE(ARRAY[v_user_id, v_alert.triggered_by], NULL),
      'Alarm darurat ditutup',
      format('Alarm darurat %s ditutup oleh %s.', COALESCE(v_house, ''), v_actor),
      jsonb_build_object('type', 'emergency_closed', 'alert_id', v_alert.id, 'status', v_status)
    );
  END IF;

  RETURN v_result;
END;
$function$;

-- 9. Hapus akun: keanggotaan rumah dan status satpam ikut berakhir. Dulu
--    "Mantan Warga" tetap tercatat sebagai pemilik rumah dan satpam aktif.
CREATE OR REPLACE FUNCTION app.trg_close_requests_of_deleted_account()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
BEGIN
  UPDATE public.registration_requests
  SET status = 'cancelled'
  WHERE user_id = NEW.id AND status = 'pending';
  IF OLD.auth_uid IS NOT NULL THEN
    UPDATE public.committee_join_requests
    SET status = 'dibatalkan', decided_at = NOW()
    WHERE auth_uid = OLD.auth_uid AND status = 'menunggu';
  END IF;
  -- Rumah dan daftar satpam tidak lagi memuat akun yang sudah dihapus.
  UPDATE public.house_members
  SET is_active = FALSE
  WHERE user_id = NEW.id AND is_active = TRUE;
  UPDATE public.shift_assignments sa
  SET guard_id = NULL, updated_at = NOW()
  FROM public.guards g
  WHERE g.user_id = NEW.id AND sa.guard_id = g.id
    AND sa.shift_date > (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  UPDATE public.guards
  SET is_active = FALSE, end_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
  WHERE user_id = NEW.id AND is_active = TRUE;
  RETURN NEW;
END;
$function$;

-- 10. Memendekkan masa berlaku iuran bulanan tidak lagi menghapus cicilan
--     iuran khusus yang jatuh di bulan sesudahnya.
CREATE OR REPLACE FUNCTION public.set_dues_period(p_complex_id uuid, p_until_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_until DATE := date_trunc('month', p_until_month)::date;
  v_old DATE;
  v_house RECORD;
  v_bills INTEGER := 0;
BEGIN
  IF NOT app.is_executive_committee(p_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur masa berlaku iuran.';
  END IF;
  SELECT dues_issued_until INTO v_old FROM complexes WHERE id = p_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komplek tidak ditemukan.';
  END IF;
  IF v_until IS NULL OR v_until < v_this_month THEN
    RAISE EXCEPTION 'DUES_PERIOD_INVALID' USING HINT = 'Pilih bulan terakhir mulai bulan ini.';
  END IF;
  IF v_until > (v_this_month + INTERVAL '23 months')::date THEN
    RAISE EXCEPTION 'DUES_PERIOD_TOO_LONG' USING HINT = 'Masa berlaku iuran paling lama 24 bulan.';
  END IF;
  IF v_old IS NOT NULL AND v_until < v_old THEN
    IF EXISTS (
      SELECT 1 FROM bills b
      WHERE b.complex_id = p_complex_id
        AND b.billing_month > v_until
        AND NOT EXISTS (
          SELECT 1 FROM fee_components fc
          WHERE fc.id = b.component_id AND fc.is_routine = FALSE
        )
        AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0)
    ) THEN
      RAISE EXCEPTION 'DUES_PERIOD_SHORTER'
        USING HINT = 'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.';
    END IF;
    DELETE FROM bills b
    WHERE b.complex_id = p_complex_id
      AND b.billing_month > v_until
      AND NOT EXISTS (
        SELECT 1 FROM fee_components fc
        WHERE fc.id = b.component_id AND fc.is_routine = FALSE
      )
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0;
  END IF;
  UPDATE complexes SET dues_issued_until = v_until WHERE id = p_complex_id;
  FOR v_house IN
    SELECT h.id FROM houses h
    WHERE h.complex_id = p_complex_id AND h.status IN ('occupied', 'rented') AND h.merged_into_house_id IS NULL
  LOOP
    v_bills := v_bills + issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah masa berlaku iuran sampai ' || to_char(v_until, 'MM/YYYY'), 'complexes', p_complex_id,
          jsonb_build_object('dues_issued_until', v_old),
          jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills));
  RETURN jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills);
END;
$function$;

-- 11. Pemberhentian yang sudah dijadwalkan batal bila orang itu satu-satunya
--     pengurus yang tersisa.
CREATE OR REPLACE FUNCTION app.finish_committee_removal(p_request_id uuid, p_decided_by uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_req public.committee_removal_requests%ROWTYPE;
  v_target_name TEXT;
BEGIN
  SELECT * INTO v_req FROM public.committee_removal_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN;
  END IF;
  -- Selama masa tunggu, pengurus lain bisa sudah mundur. Komplek tidak boleh
  -- ditinggal tanpa pengurus yang bisa mengatur.
  IF NOT app.has_other_executive_committee(v_req.complex_id, v_req.target_user_id) THEN
    UPDATE public.committee_removal_requests
    SET status = 'cancelled', decided_at = NOW(), updated_at = NOW()
    WHERE id = v_req.id;
    RETURN;
  END IF;

  SELECT full_name INTO v_target_name FROM public.users WHERE id = v_req.target_user_id;

  PERFORM app.end_committee_terms(v_req.complex_id, v_req.target_user_id);

  UPDATE public.committee_removal_requests
  SET status = 'approved', decided_by = p_decided_by, decided_at = NOW(), updated_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, v_req.target_user_id, 'umum',
    'Anda tidak lagi menjadi pengurus',
    'Pengurus komplek menyetujui pemberhentian Anda. Akun Anda tetap bisa dipakai sebagai warga.',
    jsonb_build_object('type', 'committee_removed', 'request_id', v_req.id)
  );
  PERFORM app.notify_committee(
    v_req.complex_id, ARRAY[v_req.target_user_id],
    'Pengurus diberhentikan',
    COALESCE(v_target_name, 'Seorang pengurus') || ' tidak lagi menjadi pengurus.',
    jsonb_build_object('type', 'committee_removal_approved', 'request_id', v_req.id)
  );
  IF v_req.target_is_ketua THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_req.complex_id, 'all_warga', 'umum',
      'Ketua komplek diberhentikan',
      COALESCE(v_target_name, 'Ketua') || ' tidak lagi menjadi ketua komplek.',
      jsonb_build_object('type', 'committee_removal_approved', 'request_id', v_req.id)
    );
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.trg_outbox_on_emergency_alert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_outbox_on_payment_submitted() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.trg_close_requests_of_deleted_account() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.finish_committee_removal(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.resolve_emergency_alert(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_emergency_alert(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.set_dues_period(UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_dues_period(UUID, DATE) TO authenticated;
REVOKE ALL ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.merge_houses(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_houses(UUID, UUID) TO authenticated;
REVOKE ALL ON FUNCTION app.ab26_exec_merge_houses(UUID, UUID, UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.ab26_set_fee_rate_impl(UUID, BIGINT, DATE) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID, DOUBLE PRECISION, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.patrol_round_result(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.job_check_patrol_and_late_guards() FROM PUBLIC, anon, authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0135', 'Sanitasi sebelum UAT: serah terima shift, jam ronde, pemilik kedua, gabung rumah, tagihan selisih')
ON CONFLICT (version) DO NOTHING;
