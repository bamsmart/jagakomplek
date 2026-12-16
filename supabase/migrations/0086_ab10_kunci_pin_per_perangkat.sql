-- AB-10: kunci PIN satpam per HP, bukan untuk semua perangkat.
-- - Salah PIN dihitung per pasangan (satpam, sesi HP). Salah di HP Pos A tidak mengunci
--   satpam saat masuk dari HP Pos B atau HP pribadinya.
-- - Hitungan salah turun lagi setelah 24 jam tanpa salah.
-- - HP yang membuat lebih dari 10 PIN salah dalam satu jam (satpam mana pun) ditahan 1 jam,
--   dan pengurus diberi tahu sekali.
-- - Absen mencatat sesi dan HP Pos tempat satpam masuk shift (dipakai AB-11, AB-28, AB-31).

ALTER TABLE public.attendance
  ADD COLUMN IF NOT EXISTS session_sub TEXT,
  ADD COLUMN IF NOT EXISTS pos_device_id UUID REFERENCES public.pos_devices(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS attendance_open_session_idx
  ON public.attendance (complex_id, session_sub)
  WHERE logout_at IS NULL;

CREATE TABLE IF NOT EXISTS app.guard_pin_failures (
  guard_id UUID NOT NULL REFERENCES public.guards(id) ON DELETE CASCADE,
  session_key TEXT NOT NULL,
  complex_id UUID NOT NULL,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  last_failed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  locked_until TIMESTAMPTZ,
  PRIMARY KEY (guard_id, session_key)
);

CREATE TABLE IF NOT EXISTS app.pin_session_throttle (
  session_key TEXT PRIMARY KEY,
  complex_id UUID NOT NULL,
  window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  failures INTEGER NOT NULL DEFAULT 0,
  throttled_until TIMESTAMPTZ,
  notified_at TIMESTAMPTZ
);

REVOKE ALL ON app.guard_pin_failures, app.pin_session_throttle FROM PUBLIC, anon, authenticated;

-- Catat satu PIN salah untuk sesi ini; tahan sesi bila > 10 salah dalam satu jam.
CREATE OR REPLACE FUNCTION app.record_session_pin_failure(p_complex_id UUID, p_session_key TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_row app.pin_session_throttle%ROWTYPE;
  v_label TEXT;
BEGIN
  INSERT INTO app.pin_session_throttle AS t (session_key, complex_id, window_start, failures)
  VALUES (p_session_key, p_complex_id, NOW(), 1)
  ON CONFLICT (session_key) DO UPDATE
    SET failures = CASE WHEN t.window_start < NOW() - INTERVAL '1 hour' THEN 1 ELSE t.failures + 1 END,
        window_start = CASE WHEN t.window_start < NOW() - INTERVAL '1 hour' THEN NOW() ELSE t.window_start END,
        complex_id = EXCLUDED.complex_id
  RETURNING * INTO v_row;

  IF v_row.failures > 10 THEN
    UPDATE app.pin_session_throttle
    SET throttled_until = NOW() + INTERVAL '1 hour'
    WHERE session_key = p_session_key;

    IF v_row.notified_at IS NULL OR v_row.notified_at < NOW() - INTERVAL '1 hour' THEN
      UPDATE app.pin_session_throttle SET notified_at = NOW() WHERE session_key = p_session_key;

      SELECT pd.label INTO v_label
      FROM public.pos_devices pd
      WHERE pd.complex_id = p_complex_id AND pd.firebase_anon_sub = p_session_key
      LIMIT 1;

      PERFORM app.notify_committee(
        p_complex_id,
        ARRAY[]::uuid[],
        'Banyak PIN salah',
        CASE
          WHEN v_label IS NOT NULL THEN format('HP Pos %s mencoba banyak PIN satpam yang salah dan ditahan 1 jam. Cabut HP Pos itu bila bukan milik pos.', v_label)
          ELSE 'Satu HP mencoba banyak PIN satpam yang salah dan ditahan 1 jam.'
        END,
        jsonb_build_object('type', 'pin_throttled', 'pos_label', v_label)
      );
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION app.record_session_pin_failure(UUID, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app._guard_check_in_impl(p_guard_id uuid, p_pin text, p_selfie_url text, p_lat double precision, p_lng double precision, p_client_operation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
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
    AND v_now_wib >= ((sa.shift_date::timestamp + make_interval(hours => s.start_hour)) - INTERVAL '30 minutes')
    AND v_now_wib <= (
      CASE
        WHEN s.end_hour <= s.start_hour
          THEN ((sa.shift_date + 1)::timestamp + make_interval(hours => s.end_hour))
        ELSE (sa.shift_date::timestamp + make_interval(hours => s.end_hour))
      END
    )
  ORDER BY sa.shift_date DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ELIGIBLE_SHIFT' USING HINT = 'Belum waktunya masuk shift atau tidak ada jadwal aktif (paling cepat 30 menit sebelum shift).';
  END IF;

  -- T-21: Close only older open sessions from DIFFERENT shifts for this complex
  -- so two guards working the same dual-guard shift stay checked in together.
  UPDATE attendance a
  SET logout_at = NOW()
  FROM shift_assignments sa
  WHERE a.assignment_id = sa.id
    AND a.complex_id = v_complex_id
    AND a.logout_at IS NULL
    AND a.guard_id <> v_guard.id
    AND (sa.shift_id <> v_assignment.shift_id OR sa.shift_date <> v_assignment.shift_date);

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
      'action_not_me', TRUE,
      'lat', p_lat,
      'lng', p_lng
    ),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object(
    'ok', TRUE,
    'attendance_id', v_attendance_id,
    'assignment_id', v_assignment.id,
    'shift_label', v_assignment.label,
    'server_time', NOW()
  );

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_guard.user_id, 'guard_check_in', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.reset_guard_pin(p_guard_id uuid, p_new_pin text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_custom_pin TEXT := nullif(trim(coalesce(p_new_pin, '')), '');
  v_phone TEXT;
  v_new_pin TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengatur atau mereset PIN satpam.';
  END IF;

  SELECT u.phone INTO v_phone
  FROM guards g
  LEFT JOIN users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  FOR UPDATE OF g;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND';
  END IF;

  PERFORM app.check_rate_limit('reset_guard_pin:' || coalesce(v_actor::text, 'x'), 10, INTERVAL '1 hour');

  v_new_pin := app.choose_guard_pin(v_complex_id, v_custom_pin, v_phone, p_guard_id);

  UPDATE guards
  SET pin_hash = crypt(v_new_pin, gen_salt('bf')),
      failed_pin_attempts = 0,
      pin_locked_at = NULL,
      pin_locked_until = NULL,
      pin_updated_at = NOW()
  WHERE id = p_guard_id AND complex_id = v_complex_id;

  -- AB-10: reset juga membuka kunci di semua HP.
  DELETE FROM app.guard_pin_failures WHERE guard_id = p_guard_id;

  -- Tanpa PIN di log.
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (
    v_complex_id,
    v_actor,
    COALESCE((SELECT full_name FROM users WHERE id = v_actor), 'Pengurus'),
    'satpam',
    CASE WHEN v_custom_pin IS NOT NULL THEN 'Atur PIN satpam' ELSE 'Reset PIN satpam' END,
    'guards',
    p_guard_id
  );

  RETURN v_new_pin;
END;
$function$;
