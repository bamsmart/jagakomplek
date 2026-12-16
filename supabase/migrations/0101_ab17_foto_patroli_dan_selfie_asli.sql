-- 0101_ab17_foto_patroli_dan_selfie_asli.sql
-- AB-17: foto patroli dan selfie absen lebih sulit dipalsukan.
--
--   1. Foto patroli yang sama (eTag file di server) tidak boleh dipakai ulang
--      oleh satpam yang sama selama 30 hari -> DUPLICATE_PATROL_PHOTO.
--   2. Foto yang diambil lebih dari 2 jam sebelum dikirim tetap diterima
--      tetapi ditandai (is_flagged) dengan alasan.
--   3. Lokasi foto dibandingkan dengan lokasi titik patroli di server:
--      lebih dari 75 m (atau radius titik bila lebih besar) atau akurasi GPS
--      lebih dari 100 m -> ditandai dengan alasan.
--   4. Selfie absen wajib file di bucket selfies, di folder komplek, diunggah
--      dari akun/HP yang sama, paling lama 10 menit sebelum absen.
--
-- Foto yang ditandai tetap tersimpan; pengurus melihat tandanya di aplikasi.

ALTER TABLE public.patrol_photos
  ADD COLUMN IF NOT EXISTS server_etag TEXT;
CREATE INDEX IF NOT EXISTS patrol_photos_guard_etag_idx
  ON public.patrol_photos (guard_id, server_etag)
  WHERE server_etag IS NOT NULL;
COMMENT ON COLUMN public.patrol_photos.server_etag IS
  'eTag file di storage saat foto dikirim (AB-17), untuk menolak foto yang dipakai ulang.';

-- Jarak dua titik GPS dalam meter (rumus haversine).
CREATE OR REPLACE FUNCTION app.distance_meters(
  p_lat1 DOUBLE PRECISION, p_lng1 DOUBLE PRECISION,
  p_lat2 DOUBLE PRECISION, p_lng2 DOUBLE PRECISION
)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
  SELECT 2 * 6371000 * asin(sqrt(
    power(sin(radians(p_lat2 - p_lat1) / 2), 2)
    + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lng2 - p_lng1) / 2), 2)
  ));
$$;

-- Pesan masalah selfie, atau NULL bila selfie bisa dipakai.
CREATE OR REPLACE FUNCTION app.selfie_problem(p_complex_id UUID, p_path TEXT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_path TEXT := NULLIF(btrim(COALESCE(p_path, '')), '');
  v_obj RECORD;
BEGIN
  IF v_path IS NULL THEN
    RETURN 'Selfie awal shift wajib diambil.';
  END IF;
  IF v_path ~* '^[a-z][a-z0-9+.-]*:'
     OR position('..' IN v_path) > 0
     OR split_part(v_path, '/', 1) <> p_complex_id::text
     OR length(v_path) > 300 THEN
    RETURN 'Selfie tidak valid. Ambil selfie lagi dari aplikasi.';
  END IF;
  IF to_regclass('storage.objects') IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT o.owner_id::text AS owner_id, o.created_at INTO v_obj
  FROM storage.objects o
  WHERE o.bucket_id = 'selfies' AND o.name = v_path
  LIMIT 1;
  IF NOT FOUND THEN
    RETURN 'Selfie belum terkirim. Periksa internet lalu coba lagi.';
  END IF;
  IF v_obj.owner_id IS DISTINCT FROM app.current_sub() THEN
    RETURN 'Selfie harus diambil dari HP ini. Ambil selfie lagi.';
  END IF;
  IF v_obj.created_at < NOW() - INTERVAL '10 minutes' THEN
    RETURN 'Selfie sudah lebih dari 10 menit. Ambil selfie baru.';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.selfie_problem(UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Absen satpam (salinan 0086 + cek selfie setelah PIN benar)
-- ---------------------------------------------------------------------------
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
  v_selfie_problem TEXT;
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

REVOKE ALL ON FUNCTION app._guard_check_in_impl(uuid, text, text, double precision, double precision, uuid) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Foto patroli (salinan 0098 + cek AB-17)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_patrol_photo_idempotent(
  p_client_operation_id uuid,
  p_round_id uuid,
  p_checkpoint_id uuid,
  p_guard_id uuid,
  p_photo_url text,
  p_photo_sha256 text,
  p_photo_dhash text,
  p_latitude double precision,
  p_longitude double precision,
  p_gps_accuracy_meters double precision,
  p_is_mock_location boolean,
  p_device_uptime_ms bigint,
  p_client_captured_at timestamptz,
  p_is_offline_queued boolean DEFAULT false,
  p_assignment_id uuid DEFAULT NULL,
  p_round_number integer DEFAULT NULL,
  p_qr_token text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_is_pos BOOLEAN;
  v_existing JSONB;
  v_secret TEXT;
  -- AB-17
  v_meta JSONB;
  v_etag TEXT;
  v_flags TEXT[] := ARRAY[]::TEXT[];
  v_cp RECORD;
  v_distance DOUBLE PRECISION;
  v_result JSONB;
  v_photo_id UUID;
  v_reason TEXT;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Foto patroli hanya dari HP pos atau akun satpam.';
  END IF;
  v_is_pos := COALESCE(app.is_pos_device(v_complex_id), FALSE);
  IF NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = p_guard_id
      AND complex_id = v_complex_id
      AND (v_is_pos OR user_id = current_app_user_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Satpam tidak dikenal di komplek ini.';
  END IF;

  -- Kiriman ulang dari antrean offline yang sudah tercatat: kembalikan hasil lama.
  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF p_client_captured_at IS NULL OR p_client_captured_at > NOW() + INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'INVALID_CAPTURE_TIME' USING HINT = 'Jam HP tidak sesuai. Atur jam otomatis lalu ulangi.';
  END IF;

  -- Satpam harus sedang bertugas saat foto diambil. Dari HP Pos, absennya
  -- harus dibuat di HP Pos ini juga.
  IF NOT EXISTS (
    SELECT 1 FROM attendance a
    WHERE a.complex_id = v_complex_id
      AND a.guard_id = p_guard_id
      AND a.login_at <= p_client_captured_at + INTERVAL '10 minutes'
      AND (a.logout_at IS NULL OR a.logout_at >= p_client_captured_at - INTERVAL '5 minutes')
      AND a.login_at > NOW() - INTERVAL '3 days'
      AND (NOT v_is_pos OR a.session_sub = app.current_sub())
  ) THEN
    RAISE EXCEPTION 'NO_ACTIVE_SHIFT' USING HINT = 'Satpam belum masuk shift.';
  END IF;

  IF p_checkpoint_id IS NULL THEN
    -- "Keliling komplek" hanya boleh selama komplek belum punya titik patroli
    -- (atau foto diambil sebelum titik pertama disimpan).
    IF EXISTS (
      SELECT 1 FROM checkpoints c
      WHERE c.complex_id = v_complex_id
        AND c.is_active
        AND c.updated_at <= p_client_captured_at
    ) THEN
      RAISE EXCEPTION 'CHECKPOINT_REQUIRED' USING HINT = 'Pilih titik patroli.';
    END IF;
  ELSE
    SELECT c.qr_secret INTO v_secret
    FROM checkpoints c
    WHERE c.id = p_checkpoint_id AND c.complex_id = v_complex_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CHECKPOINT_NOT_FOUND' USING HINT = 'Titik patroli tidak ada di komplek ini.';
    END IF;
    IF app.feature_flag_on(v_complex_id, 'qrCheckpoint') THEN
      IF NULLIF(btrim(COALESCE(p_qr_token, '')), '') IS NULL THEN
        RAISE EXCEPTION 'QR_REQUIRED' USING HINT = 'Pindai QR di titik patroli dulu.';
      END IF;
      IF NOT app.checkpoint_qr_matches(p_checkpoint_id, v_secret, p_qr_token) THEN
        RAISE EXCEPTION 'QR_INVALID' USING HINT = 'QR bukan milik titik ini.';
      END IF;
    END IF;
  END IF;

  -- AB-17: foto yang sama tidak boleh dipakai ulang oleh satpam yang sama
  -- selama 30 hari. Dicek dari eTag file di server, bukan hash dari aplikasi.
  PERFORM pg_advisory_xact_lock(hashtext('patrol_photo:' || p_guard_id::text));
  IF to_regclass('storage.objects') IS NOT NULL THEN
    SELECT o.metadata INTO v_meta
    FROM storage.objects o
    WHERE o.bucket_id = 'patrol-photos' AND o.name = p_photo_url
    LIMIT 1;
    IF NOT FOUND THEN
      v_flags := v_flags || 'Foto tidak ditemukan di server saat dikirim'::text;
    ELSE
      v_etag := NULLIF(btrim(COALESCE(v_meta ->> 'eTag', ''), '"'), '');
    END IF;
  END IF;
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM patrol_photos pp
    WHERE pp.complex_id = v_complex_id
      AND pp.guard_id = p_guard_id
      AND pp.server_etag = v_etag
      AND pp.server_received_at > NOW() - INTERVAL '30 days'
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PATROL_PHOTO'
      USING HINT = 'Foto ini sudah pernah dikirim. Ambil foto baru di titik patroli.';
  END IF;

  -- AB-17: foto lama tetap diterima tetapi ditandai untuk diperiksa.
  IF p_client_captured_at < NOW() - INTERVAL '2 hours' THEN
    v_flags := v_flags || CASE
      WHEN p_is_offline_queued THEN 'Foto dari antrean offline, diambil lebih dari 2 jam sebelum terkirim'
      ELSE 'Foto diambil lebih dari 2 jam sebelum dikirim'
    END;
  END IF;

  -- AB-17: lokasi foto dibandingkan dengan lokasi titik patroli di server.
  IF p_checkpoint_id IS NOT NULL THEN
    SELECT c.latitude, c.longitude, c.radius_meters INTO v_cp
    FROM checkpoints c WHERE c.id = p_checkpoint_id;
    IF FOUND AND NOT (v_cp.latitude = 0 AND v_cp.longitude = 0) THEN
      IF p_latitude IS NULL OR p_longitude IS NULL OR (p_latitude = 0 AND p_longitude = 0) THEN
        v_flags := v_flags || 'Lokasi GPS tidak terbaca'::text;
      ELSE
        v_distance := app.distance_meters(p_latitude, p_longitude, v_cp.latitude, v_cp.longitude);
        IF v_distance > GREATEST(75, COALESCE(v_cp.radius_meters, 0)) THEN
          v_flags := v_flags || format('Lokasi foto %s m dari titik patroli', round(v_distance)::bigint);
        END IF;
      END IF;
    END IF;
  END IF;
  IF p_gps_accuracy_meters IS NULL OR p_gps_accuracy_meters > 100 THEN
    v_flags := v_flags || 'Sinyal GPS kurang akurat (lebih dari 100 m)'::text;
  END IF;

  v_result := app._submit_patrol_photo_impl(
    p_client_operation_id, p_round_id, p_checkpoint_id, p_guard_id, p_photo_url,
    p_photo_sha256, p_photo_dhash, p_latitude, p_longitude, p_gps_accuracy_meters,
    p_is_mock_location, p_device_uptime_ms, p_client_captured_at, p_is_offline_queued,
    p_assignment_id, p_round_number
  );
  v_photo_id := NULLIF(v_result ->> 'photo_id', '')::uuid;
  IF v_photo_id IS NOT NULL THEN
    UPDATE patrol_photos pp
    SET server_etag = v_etag,
        is_flagged = pp.is_flagged OR cardinality(v_flags) > 0,
        flag_reason = NULLIF(concat_ws('; ', pp.flag_reason, NULLIF(array_to_string(v_flags, '; '), '')), '')
    WHERE pp.id = v_photo_id
    RETURNING pp.flag_reason INTO v_reason;
    IF cardinality(v_flags) > 0 THEN
      v_result := v_result || jsonb_build_object('is_flagged', TRUE, 'flag_reason', v_reason);
      UPDATE sync_queue_receipts
      SET result_payload = v_result
      WHERE client_operation_id = p_client_operation_id;
    END IF;
  END IF;
  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.submit_patrol_photo_idempotent(
  uuid, uuid, uuid, uuid, text, text, text, double precision, double precision,
  double precision, boolean, bigint, timestamptz, boolean, uuid, integer, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_patrol_photo_idempotent(
  uuid, uuid, uuid, uuid, text, text, text, double precision, double precision,
  double precision, boolean, bigint, timestamptz, boolean, uuid, integer, text
) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0101', 'AB-17: foto patroli tidak dipakai ulang, foto lama dan jauh ditandai, selfie absen wajib baru')
ON CONFLICT (version) DO NOTHING;
