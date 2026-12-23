-- 0131_titik_lokasi_absen_satpam.sql
-- Titik lokasi absen satpam.
--   * Opsional: selama pengurus belum mengatur titik, absen masuk berjalan
--     seperti biasa dan GPS yang gagal tidak menghalangi.
--   * Wajib setelah diatur: absen masuk hanya diterima di dalam radius salah
--     satu titik. Server yang memutuskan, bukan aplikasi.
--   * GPS rusak tidak membuat satpam buntu: satpam minta izin, pengurus
--     menyetujui, izin berlaku sekali untuk shift dan HP itu saja.
--   * Lokasi palsu (fake GPS) selalu ditolak dan tidak bisa dimintakan izin.
--   * Semua percobaan (diterima maupun ditolak) tercatat 90 hari. Yang disimpan
--     jarak ke titik, bukan koordinat satpam.

-- ---------------------------------------------------------------------------
-- 1. Tabel. Di skema `app`, jadi tidak terbuka lewat API tabel.
-- ---------------------------------------------------------------------------
CREATE TABLE app.check_in_points (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (length(name) BETWEEN 2 AND 60),
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  radius_meters INTEGER NOT NULL DEFAULT 50 CHECK (radius_meters BETWEEN 20 AND 200),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX check_in_points_name_uidx
  ON app.check_in_points (complex_id, lower(name)) WHERE is_active;

CREATE TABLE app.check_in_location_checks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES public.guards(id) ON DELETE CASCADE,
  assignment_id UUID REFERENCES public.shift_assignments(id) ON DELETE SET NULL,
  attendance_id UUID REFERENCES public.attendance(id) ON DELETE SET NULL,
  session_sub TEXT NOT NULL,
  code TEXT NOT NULL,
  point_name TEXT,
  distance_m INTEGER,
  accuracy_m INTEGER,
  attempts INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX check_in_location_checks_recent_idx
  ON app.check_in_location_checks (complex_id, created_at DESC);
CREATE INDEX check_in_location_checks_guard_idx
  ON app.check_in_location_checks (guard_id, assignment_id, created_at DESC);

CREATE TABLE app.check_in_permits (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES public.guards(id) ON DELETE CASCADE,
  assignment_id UUID NOT NULL REFERENCES public.shift_assignments(id) ON DELETE CASCADE,
  attendance_id UUID REFERENCES public.attendance(id) ON DELETE SET NULL,
  session_sub TEXT NOT NULL,
  problem_code TEXT NOT NULL,
  point_name TEXT,
  distance_m INTEGER,
  accuracy_m INTEGER,
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected', 'used', 'cancelled')),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  decided_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  decided_at TIMESTAMPTZ,
  valid_until TIMESTAMPTZ
);
CREATE UNIQUE INDEX check_in_permits_one_pending_uidx
  ON app.check_in_permits (guard_id, assignment_id) WHERE status = 'pending';
CREATE INDEX check_in_permits_complex_idx
  ON app.check_in_permits (complex_id, status, requested_at DESC);

-- Tombol nyala/mati di layar pengurus. Tanpa baris berarti menyala. Kalau ada
-- masalah, pengurus mematikan satu aturan tanpa kehilangan titik atau riwayat.
CREATE TABLE app.check_in_rules (
  complex_id UUID PRIMARY KEY REFERENCES public.complexes(id) ON DELETE CASCADE,
  point_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  selfie_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE app.check_in_rules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app.check_in_rules FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.check_in_rule_on(p_complex_id UUID, p_rule TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT COALESCE((
    SELECT CASE p_rule WHEN 'titik' THEN r.point_enabled WHEN 'selfie' THEN r.selfie_enabled END
    FROM app.check_in_rules r WHERE r.complex_id = p_complex_id
  ), TRUE);
$$;
REVOKE ALL ON FUNCTION app.check_in_rule_on(UUID, TEXT) FROM PUBLIC, anon, authenticated;

ALTER TABLE app.check_in_points ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.check_in_location_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.check_in_permits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app.check_in_points, app.check_in_location_checks, app.check_in_permits
  FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Penilaian lokasi. Satu fungsi untuk pratinjau dan untuk absen, supaya
--    layar satpam dan keputusan server tidak pernah berbeda.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.distance_label(p_meters DOUBLE PRECISION)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app, pg_temp
AS $$
  SELECT CASE
    WHEN p_meters >= 1000 THEN replace(round((p_meters / 1000)::NUMERIC, 1)::TEXT, '.', ',') || ' km'
    ELSE ceil(p_meters)::INTEGER || ' m'
  END;
$$;

CREATE OR REPLACE FUNCTION app.check_in_location_result(
  p_complex_id UUID,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_accuracy_meters DOUBLE PRECISION,
  p_is_mock BOOLEAN,
  p_location_error TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_required BOOLEAN;
  v_point RECORD;
  v_code TEXT;
  v_message TEXT;
  -- Batas akurasi: GPS yang terlalu kabur tidak membuktikan apa-apa.
  v_max_accuracy DOUBLE PRECISION;
BEGIN
  -- Dimatikan pengurus: lokasi tidak menghalangi apa pun.
  IF NOT app.check_in_rule_on(p_complex_id, 'titik') THEN
    RETURN jsonb_build_object('ok', TRUE, 'required', FALSE, 'code', 'NOT_REQUIRED');
  END IF;
  v_required := EXISTS (
    SELECT 1 FROM app.check_in_points WHERE complex_id = p_complex_id AND is_active
  );

  IF COALESCE(p_is_mock, FALSE) THEN
    RETURN jsonb_build_object(
      'ok', FALSE, 'required', v_required, 'code', 'FAKE_GPS',
      'message', 'Lokasi palsu (Fake GPS) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi. Percobaan ini tercatat untuk pengurus.'
    );
  END IF;

  IF NOT v_required THEN
    RETURN jsonb_build_object('ok', TRUE, 'required', FALSE, 'code', 'NOT_REQUIRED');
  END IF;

  IF p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR (p_lat = 0 AND p_lng = 0) THEN
    RETURN jsonb_build_object(
      'ok', FALSE, 'required', TRUE, 'code', 'LOCATION_REQUIRED',
      'message', CASE upper(COALESCE(p_location_error, ''))
        WHEN 'GPS_OFF' THEN 'GPS HP mati. Absen di komplek ini wajib di titik absen. Nyalakan Lokasi lalu coba lagi.'
        WHEN 'GPS_DENIED' THEN 'Izin lokasi ditolak. Absen di komplek ini wajib di titik absen. Izinkan Lokasi untuk aplikasi ini lalu coba lagi.'
        ELSE 'Lokasi belum terbaca. Absen di komplek ini wajib di titik absen. Pindah ke tempat terbuka lalu coba lagi.'
      END
    );
  END IF;

  -- Titik yang paling "dekat" dihitung terhadap radiusnya masing-masing.
  SELECT p.id, p.name, p.radius_meters,
         app.distance_meters(p_lat, p_lng, p.latitude, p.longitude) AS distance
  INTO v_point
  FROM app.check_in_points p
  WHERE p.complex_id = p_complex_id AND p.is_active
  ORDER BY app.distance_meters(p_lat, p_lng, p.latitude, p.longitude) - p.radius_meters
  LIMIT 1;

  v_max_accuracy := GREATEST(50, v_point.radius_meters);

  IF p_accuracy_meters IS NULL THEN
    v_code := 'LOCATION_APP_OUTDATED';
    v_message := 'Aplikasi di HP ini versi lama dan belum bisa absen di titik lokasi. Perbarui aplikasi lalu coba lagi.';
  ELSIF v_point.distance - GREATEST(LEAST(p_accuracy_meters, 5000), 0) > v_point.radius_meters THEN
    v_code := 'OUTSIDE_CHECK_IN_POINT';
  ELSIF NOT (p_accuracy_meters > 0 AND p_accuracy_meters <= v_max_accuracy) THEN
    v_code := 'GPS_INACCURATE';
    v_message := format(
      'Sinyal GPS kurang tepat%s. Berdiri di tempat terbuka dekat %s, tunggu sebentar, lalu coba lagi.',
      CASE WHEN p_accuracy_meters > 0 AND p_accuracy_meters < 100000
        THEN ' (meleset sampai ' || app.distance_label(p_accuracy_meters) || ')' ELSE '' END,
      v_point.name
    );
  ELSIF v_point.distance > v_point.radius_meters THEN
    v_code := 'OUTSIDE_CHECK_IN_POINT';
  ELSE
    v_code := 'OK';
  END IF;

  IF v_code = 'OUTSIDE_CHECK_IN_POINT' THEN
    v_message := format(
      'Anda sekitar %s dari %s. Absen hanya bisa dalam jarak %s m dari titik itu. Dekati titik absen lalu coba lagi.',
      app.distance_label(v_point.distance), v_point.name, v_point.radius_meters
    );
  END IF;

  RETURN jsonb_strip_nulls(jsonb_build_object(
    'ok', v_code = 'OK',
    'required', TRUE,
    'code', v_code,
    'message', v_message,
    'point_name', v_point.name,
    'radius_m', v_point.radius_meters,
    'distance_m', ceil(v_point.distance)::INTEGER,
    'accuracy_m', CASE WHEN p_accuracy_meters BETWEEN 0 AND 1000000 THEN ceil(p_accuracy_meters)::INTEGER END
  ));
END;
$$;

-- Mencatat satu percobaan. Paling banyak 20 baris per satpam per shift;
-- setelah itu baris terakhir diperbarui supaya tabel tidak bisa dibanjiri.
CREATE OR REPLACE FUNCTION app.record_check_in_location(
  p_complex_id UUID,
  p_guard_id UUID,
  p_assignment_id UUID,
  p_session_sub TEXT,
  p_result JSONB,
  p_permit_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_id UUID;
  v_code TEXT := CASE WHEN p_permit_id IS NOT NULL THEN 'PERMIT' ELSE p_result ->> 'code' END;
  v_name TEXT;
  v_guard_user UUID;
BEGIN
  IF (SELECT count(*) FROM app.check_in_location_checks
      WHERE guard_id = p_guard_id AND assignment_id = p_assignment_id) >= 20 THEN
    UPDATE app.check_in_location_checks c
    SET code = v_code,
        session_sub = p_session_sub,
        point_name = p_result ->> 'point_name',
        distance_m = (p_result ->> 'distance_m')::INTEGER,
        accuracy_m = (p_result ->> 'accuracy_m')::INTEGER,
        attempts = c.attempts + 1,
        created_at = clock_timestamp()
    WHERE c.id = (
      SELECT id FROM app.check_in_location_checks
      WHERE guard_id = p_guard_id AND assignment_id = p_assignment_id
        AND attendance_id IS NULL
      ORDER BY created_at DESC LIMIT 1
    )
    RETURNING c.id INTO v_id;
  END IF;
  IF v_id IS NULL THEN
    INSERT INTO app.check_in_location_checks (
      complex_id, guard_id, assignment_id, session_sub, code, point_name, distance_m, accuracy_m, created_at
    ) VALUES (
      p_complex_id, p_guard_id, p_assignment_id, p_session_sub, v_code,
      p_result ->> 'point_name', (p_result ->> 'distance_m')::INTEGER,
      (p_result ->> 'accuracy_m')::INTEGER, clock_timestamp()
    )
    RETURNING id INTO v_id;
  END IF;

  -- Lokasi palsu langsung dikabarkan ke pengurus, sekali per satpam per shift.
  IF v_code = 'FAKE_GPS' AND NOT EXISTS (
    SELECT 1 FROM public.notification_outbox n
    WHERE n.complex_id = p_complex_id
      AND n.payload ->> 'type' = 'check_in_fake_gps'
      AND n.payload ->> 'assignment_id' = p_assignment_id::TEXT
      AND n.payload ->> 'guard_id' = p_guard_id::TEXT
  ) THEN
    SELECT u.full_name, u.id INTO v_name, v_guard_user
    FROM public.guards g JOIN public.users u ON u.id = g.user_id WHERE g.id = p_guard_id;
    PERFORM app.notify_committee(
      p_complex_id, ARRAY[v_guard_user],
      'Absen dengan lokasi palsu ditolak',
      format('%s mencoba masuk shift dengan aplikasi lokasi palsu (Fake GPS). Absennya ditolak.', COALESCE(v_name, 'Satpam')),
      jsonb_build_object('type', 'check_in_fake_gps', 'guard_id', p_guard_id, 'assignment_id', p_assignment_id)
    );
  END IF;
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION app.distance_label(DOUBLE PRECISION) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.check_in_location_result(UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.record_check_in_location(UUID, UUID, UUID, TEXT, JSONB, UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Pengurus: atur titik absen.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.notify_check_in_points_changed(
  p_complex_id UUID, p_actor UUID, p_title TEXT, p_committee_body TEXT, p_guard_body TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  -- Pengurus lain selalu tahu, supaya titik tidak bisa dipindah diam-diam.
  PERFORM app.notify_committee(
    p_complex_id, ARRAY[p_actor], p_title, p_committee_body,
    jsonb_build_object('type', 'check_in_point_changed')
  );
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  SELECT p_complex_id, g.user_id, 'jadwal', p_title, p_guard_body,
         jsonb_build_object('type', 'check_in_point_info')
  FROM public.guards g
  WHERE g.complex_id = p_complex_id AND g.is_active AND g.phone_mode = 'personal'
    AND g.user_id IS NOT NULL AND g.user_id IS DISTINCT FROM p_actor
    AND app.check_in_rule_on(p_complex_id, 'titik');
END;
$$;
REVOKE ALL ON FUNCTION app.notify_check_in_points_changed(UUID, UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.list_check_in_points()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(
    v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa melihat titik absen.';
  END IF;
  RETURN jsonb_build_object(
    'can_manage', app.is_executive_committee(v_complex_id),
    'point_enabled', app.check_in_rule_on(v_complex_id, 'titik'),
    'selfie_enabled', app.check_in_rule_on(v_complex_id, 'selfie'),
    'points', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'latitude', p.latitude, 'longitude', p.longitude,
        'radius_m', p.radius_meters, 'updated_at', p.updated_at, 'updated_by_name', u.full_name
      ) ORDER BY p.created_at, p.id)
      FROM app.check_in_points p LEFT JOIN users u ON u.id = p.updated_by
      WHERE p.complex_id = v_complex_id AND p.is_active
    ), '[]'::JSONB)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.save_check_in_point(
  p_point_id UUID,
  p_name TEXT,
  p_radius_meters INTEGER,
  p_latitude DOUBLE PRECISION DEFAULT NULL,
  p_longitude DOUBLE PRECISION DEFAULT NULL,
  p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
  p_is_mock BOOLEAN DEFAULT NULL,
  p_checkpoint_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_name TEXT := regexp_replace(trim(COALESCE(p_name, '')), '\s+', ' ', 'g');
  v_old app.check_in_points%ROWTYPE;
  v_lat DOUBLE PRECISION := p_latitude;
  v_lng DOUBLE PRECISION := p_longitude;
  v_id UUID;
  v_active INTEGER;
  v_actor_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_actor IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur titik absen.';
  END IF;
  IF length(v_name) < 2 OR length(v_name) > 60 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama titik, misalnya Pos Satpam Depan.';
  END IF;
  IF p_radius_meters IS NULL OR p_radius_meters NOT BETWEEN 20 AND 200 THEN
    RAISE EXCEPTION 'INVALID_RADIUS' USING HINT = 'Jarak absen harus antara 20 dan 200 meter.';
  END IF;

  -- Dua pengurus menyimpan bersamaan: antre, supaya batas jumlah titik tepat.
  PERFORM pg_advisory_xact_lock(hashtextextended('check_in_points:' || v_complex_id::TEXT, 0));

  IF p_point_id IS NOT NULL THEN
    SELECT * INTO v_old FROM app.check_in_points
    WHERE id = p_point_id AND complex_id = v_complex_id AND is_active
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik absen ini sudah dihapus pengurus lain. Muat ulang daftarnya.';
    END IF;
  END IF;

  IF p_checkpoint_id IS NOT NULL THEN
    SELECT c.latitude, c.longitude INTO v_lat, v_lng FROM checkpoints c
    WHERE c.id = p_checkpoint_id AND c.complex_id = v_complex_id AND c.is_active;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CHECKPOINT_NOT_FOUND' USING HINT = 'Titik patroli itu sudah tidak aktif. Pilih titik lain.';
    END IF;
  ELSIF p_latitude IS NULL AND p_longitude IS NULL AND p_point_id IS NOT NULL THEN
    -- Hanya ganti nama atau jarak; lokasinya tetap.
    v_lat := v_old.latitude;
    v_lng := v_old.longitude;
  ELSE
    IF COALESCE(p_is_mock, FALSE) THEN
      RAISE EXCEPTION 'FAKE_GPS' USING HINT = 'Lokasi palsu (Fake GPS) terdeteksi. Matikan aplikasi lokasi palsu lalu coba lagi.';
    END IF;
    IF p_accuracy_meters IS NULL OR NOT (p_accuracy_meters > 0 AND p_accuracy_meters <= 50) THEN
      RAISE EXCEPTION 'GPS_INACCURATE'
        USING HINT = 'Sinyal GPS kurang tepat (lebih dari 50 m). Pindah ke tempat terbuka, tunggu sebentar, lalu simpan lagi.';
    END IF;
  END IF;
  IF v_lat IS NULL OR v_lng IS NULL
     OR v_lat NOT BETWEEN -90 AND 90 OR v_lng NOT BETWEEN -180 AND 180
     OR (v_lat = 0 AND v_lng = 0) THEN
    RAISE EXCEPTION 'INVALID_LOCATION' USING HINT = 'Lokasi belum terbaca. Nyalakan GPS lalu coba lagi.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM app.check_in_points
    WHERE complex_id = v_complex_id AND is_active AND lower(name) = lower(v_name)
      AND id IS DISTINCT FROM p_point_id
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_POINT' USING HINT = 'Nama titik ini sudah dipakai.';
  END IF;

  SELECT count(*) INTO v_active FROM app.check_in_points WHERE complex_id = v_complex_id AND is_active;
  SELECT full_name INTO v_actor_name FROM users WHERE id = v_actor;

  IF p_point_id IS NULL THEN
    IF v_active >= 5 THEN
      RAISE EXCEPTION 'TOO_MANY_POINTS' USING HINT = 'Paling banyak 5 titik absen. Hapus salah satu dulu.';
    END IF;
    INSERT INTO app.check_in_points (complex_id, name, latitude, longitude, radius_meters, updated_by)
    VALUES (v_complex_id, v_name, v_lat, v_lng, p_radius_meters, v_actor)
    RETURNING id INTO v_id;
    v_active := v_active + 1;
  ELSE
    v_id := p_point_id;
    IF v_old.name = v_name AND v_old.radius_meters = p_radius_meters
       AND v_old.latitude = v_lat AND v_old.longitude = v_lng THEN
      RETURN jsonb_build_object('id', v_id, 'changed', FALSE);
    END IF;
    UPDATE app.check_in_points
    SET name = v_name, latitude = v_lat, longitude = v_lng, radius_meters = p_radius_meters,
        updated_by = v_actor, updated_at = NOW()
    WHERE id = v_id;
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (
    v_complex_id, v_actor, COALESCE(v_actor_name, 'Pengurus'), 'satpam',
    CASE WHEN p_point_id IS NULL THEN 'Tambah titik absen ' ELSE 'Ubah titik absen ' END || v_name,
    'check_in_points', v_id,
    CASE WHEN p_point_id IS NOT NULL THEN jsonb_build_object(
      'nama', v_old.name, 'radius_m', v_old.radius_meters,
      'lat', round(v_old.latitude::NUMERIC, 5), 'lng', round(v_old.longitude::NUMERIC, 5)) END,
    jsonb_build_object(
      'nama', v_name, 'radius_m', p_radius_meters,
      'lat', round(v_lat::NUMERIC, 5), 'lng', round(v_lng::NUMERIC, 5),
      'pindah_m', CASE WHEN p_point_id IS NOT NULL
        THEN ceil(app.distance_meters(v_old.latitude, v_old.longitude, v_lat, v_lng))::INTEGER END)
  );

  PERFORM app.notify_check_in_points_changed(
    v_complex_id, v_actor,
    CASE WHEN p_point_id IS NULL THEN 'Titik absen satpam ditambah' ELSE 'Titik absen satpam diubah' END,
    format('%s menyimpan titik absen %s (jarak %s m). %s',
           COALESCE(v_actor_name, 'Pengurus'), v_name, p_radius_meters,
           CASE WHEN app.check_in_rule_on(v_complex_id, 'titik')
             THEN 'Satpam hanya bisa masuk shift di titik absen.'
             ELSE 'Aturan titik absen masih dimatikan.' END),
    format('Absen masuk shift sekarang harus di titik absen. %s: dalam jarak %s m.', v_name, p_radius_meters)
  );

  RETURN jsonb_build_object('id', v_id, 'changed', TRUE, 'active_points', v_active);
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_check_in_point(p_point_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_actor_name TEXT;
  v_name TEXT;
  v_left INTEGER;
BEGIN
  IF v_complex_id IS NULL OR v_actor IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur titik absen.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('check_in_points:' || v_complex_id::TEXT, 0));
  UPDATE app.check_in_points SET is_active = FALSE, updated_by = v_actor, updated_at = NOW()
  WHERE id = p_point_id AND complex_id = v_complex_id AND is_active
  RETURNING name INTO v_name;
  SELECT count(*) INTO v_left FROM app.check_in_points WHERE complex_id = v_complex_id AND is_active;
  -- Tekan dua kali atau sudah dihapus pengurus lain: hasil akhirnya sama.
  IF v_name IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM app.check_in_points WHERE id = p_point_id AND complex_id = v_complex_id) THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik absen tidak ditemukan.';
    END IF;
    RETURN jsonb_build_object('ok', TRUE, 'active_points', v_left);
  END IF;

  SELECT full_name INTO v_actor_name FROM users WHERE id = v_actor;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_actor, COALESCE(v_actor_name, 'Pengurus'), 'satpam',
          'Hapus titik absen ' || v_name, 'check_in_points', p_point_id,
          jsonb_build_object('sisa_titik', v_left));
  PERFORM app.notify_check_in_points_changed(
    v_complex_id, v_actor,
    CASE WHEN v_left = 0 THEN 'Aturan titik absen dimatikan' ELSE 'Titik absen satpam dihapus' END,
    CASE WHEN v_left = 0
      THEN format('%s menghapus titik absen terakhir (%s). Satpam sekarang bisa masuk shift tanpa cek lokasi.', COALESCE(v_actor_name, 'Pengurus'), v_name)
      ELSE format('%s menghapus titik absen %s. Tersisa %s titik.', COALESCE(v_actor_name, 'Pengurus'), v_name, v_left) END,
    CASE WHEN v_left = 0
      THEN 'Absen masuk shift tidak lagi harus di titik tertentu.'
      ELSE format('Titik absen %s tidak dipakai lagi. Pakai titik absen yang lain.', v_name) END
  );
  RETURN jsonb_build_object('ok', TRUE, 'active_points', v_left);
END;
$$;

CREATE OR REPLACE FUNCTION public.set_check_in_rule(p_rule TEXT, p_enabled BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_actor_name TEXT;
  v_label TEXT := CASE p_rule WHEN 'titik' THEN 'titik absen' WHEN 'selfie' THEN 'cek selfie absen' END;
  v_title TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_actor IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah aturan absen.';
  END IF;
  IF v_label IS NULL OR p_enabled IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT' USING HINT = 'Aturan absen tidak dikenal.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('check_in_points:' || v_complex_id::TEXT, 0));
  IF app.check_in_rule_on(v_complex_id, p_rule) = p_enabled THEN
    RETURN jsonb_build_object('enabled', p_enabled, 'changed', FALSE);
  END IF;
  INSERT INTO app.check_in_rules (complex_id, point_enabled, selfie_enabled)
  VALUES (v_complex_id, p_rule <> 'titik' OR p_enabled, p_rule <> 'selfie' OR p_enabled)
  ON CONFLICT (complex_id) DO UPDATE SET
    point_enabled = CASE WHEN p_rule = 'titik' THEN p_enabled ELSE app.check_in_rules.point_enabled END,
    selfie_enabled = CASE WHEN p_rule = 'selfie' THEN p_enabled ELSE app.check_in_rules.selfie_enabled END,
    updated_at = NOW();

  SELECT full_name INTO v_actor_name FROM users WHERE id = v_actor;
  v_title := format('Aturan %s %s', v_label, CASE WHEN p_enabled THEN 'dinyalakan' ELSE 'dimatikan' END);
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_actor, COALESCE(v_actor_name, 'Pengurus'), 'satpam', v_title,
          'check_in_rules', v_complex_id,
          jsonb_build_object('menyala', NOT p_enabled), jsonb_build_object('menyala', p_enabled));
  -- Pengurus lain selalu tahu, supaya aturan tidak bisa dimatikan diam-diam.
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_actor], v_title,
    format('%s %s aturan %s satpam.', COALESCE(v_actor_name, 'Pengurus'),
           CASE WHEN p_enabled THEN 'menyalakan' ELSE 'mematikan' END, v_label),
    jsonb_build_object('type', 'check_in_point_changed')
  );
  RETURN jsonb_build_object('enabled', p_enabled, 'changed', TRUE);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Absen masuk: tolak di luar titik (parameter baru punya nilai bawaan,
--    jadi aplikasi lama tetap bisa memanggil fungsi ini).
-- ---------------------------------------------------------------------------
DROP FUNCTION public.guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID);
DROP FUNCTION app._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID);

CREATE OR REPLACE FUNCTION app._guard_check_in_impl(p_guard_id uuid, p_pin text, p_selfie_url text, p_lat double precision, p_lng double precision, p_client_operation_id uuid, p_accuracy_meters double precision DEFAULT NULL::double precision, p_is_mock boolean DEFAULT NULL::boolean, p_location_error text DEFAULT NULL::text)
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

  -- T-21: Close only older open sessions from DIFFERENT shifts for this complex
  -- so two guards working the same dual-guard shift stay checked in together.
  -- Sesi lama satpam ini sendiri di shift lain juga ditutup.
  UPDATE attendance a
  SET logout_at = GREATEST(a.login_at, LEAST(NOW(), app.shift_end_at(sa.shift_date, os.start_hour, os.end_hour)))
  FROM shift_assignments sa JOIN shifts os ON os.id = sa.shift_id
  WHERE a.assignment_id = sa.id
    AND a.complex_id = v_complex_id
    AND a.logout_at IS NULL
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
REVOKE ALL ON FUNCTION app._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID, DOUBLE PRECISION, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.guard_check_in(p_guard_id uuid, p_pin text, p_selfie_url text, p_lat double precision, p_lng double precision, p_client_operation_id uuid, p_accuracy_meters double precision DEFAULT NULL::double precision, p_is_mock boolean DEFAULT NULL::boolean, p_location_error text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Masuk shift hanya dari HP pos atau akun satpam.';
  END IF;
  -- Akun satpam pribadi hanya boleh masuk shift untuk dirinya sendiri.
  IF NOT app.is_pos_device(v_complex_id) AND NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = p_guard_id
      AND complex_id = v_complex_id
      AND user_id = current_app_user_id()
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Akun satpam pribadi hanya bisa masuk shift atas nama sendiri.';
  END IF;
  -- PIN wajib 6 digit; tolak input aneh sebelum menyentuh hitungan salah PIN.
  IF p_pin IS NULL OR p_pin !~ '^[0-9]{6}$' THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'INVALID_PIN',
      'message', 'PIN harus 6 angka.'
    );
  END IF;

  RETURN app._guard_check_in_impl(
    p_guard_id, p_pin, p_selfie_url, p_lat, p_lng, p_client_operation_id,
    p_accuracy_meters, p_is_mock, p_location_error
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID, DOUBLE PRECISION, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID, DOUBLE PRECISION, BOOLEAN, TEXT) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. Kesiapan komplek (opsional) dan pembersihan catatan lama.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_complex_readiness()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_complex RECORD;
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(
    v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT setup_dismissed, resident_link_shared_at INTO v_complex FROM complexes WHERE id = v_complex_id;

  RETURN jsonb_build_object(
    'pengurus_bergabung', (
      SELECT count(DISTINCT ct.user_id) > 1 FROM committee_terms ct
      WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= v_today)),
    'hp_satpam_aktif', (
      EXISTS (SELECT 1 FROM pos_devices WHERE complex_id = v_complex_id AND is_active = TRUE)
      OR EXISTS (
        SELECT 1 FROM devices d JOIN guards g ON g.user_id = d.user_id AND g.complex_id = d.complex_id
        WHERE d.complex_id = v_complex_id AND d.is_active = TRUE AND d.is_post_shared = FALSE
          AND g.is_active = TRUE)),
    'satpam_terdaftar', EXISTS (SELECT 1 FROM guards WHERE complex_id = v_complex_id AND is_active = TRUE),
    'titik_patroli', EXISTS (SELECT 1 FROM checkpoints WHERE complex_id = v_complex_id AND is_active = TRUE),
    'titik_absen', EXISTS (SELECT 1 FROM app.check_in_points WHERE complex_id = v_complex_id AND is_active = TRUE),
    'jadwal_shift', EXISTS (
      SELECT 1 FROM shift_assignments
      WHERE complex_id = v_complex_id AND is_published = TRUE AND shift_date >= v_today AND guard_id IS NOT NULL),
    'masuk_shift_pertama', EXISTS (SELECT 1 FROM attendance WHERE complex_id = v_complex_id),
    'rekening', EXISTS (
      SELECT 1 FROM bank_accounts WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE),
    'saldo_awal', EXISTS (SELECT 1 FROM opening_balances WHERE complex_id = v_complex_id),
    'link_warga_dibagikan', v_complex.resident_link_shared_at IS NOT NULL
      OR EXISTS (SELECT 1 FROM registration_requests WHERE complex_id = v_complex_id),
    'warga_pertama_disetujui', EXISTS (
      SELECT 1 FROM registration_requests rr
      WHERE rr.complex_id = v_complex_id AND rr.status = 'approved'
        AND NOT EXISTS (
          SELECT 1 FROM committee_terms ct WHERE ct.user_id = rr.user_id AND ct.is_active = TRUE)),
    'info_komplek', EXISTS (SELECT 1 FROM links WHERE complex_id = v_complex_id),
    -- ML-05: selesai bila ada data lama, sudah dikonfirmasi tanpa tunggakan, atau sudah dikunci.
    'tunggakan_lama', (
      app.legacy_is_locked(v_complex_id)
      OR EXISTS (SELECT 1 FROM bills b WHERE b.complex_id = v_complex_id AND b.bill_origin <> 'routine')
      OR EXISTS (
        SELECT 1 FROM configurations cfg
        WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'legacy_none_confirmed'
          AND (cfg.config_value #>> '{}') = 'true')),
    'dismissed', to_jsonb(coalesce(v_complex.setup_dismissed, '{}'::TEXT[]))
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_setup_item_dismissed(p_item text, p_dismissed boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  -- Hanya item opsional yang boleh dilewati; item wajib selesai dari datanya.
  IF p_item NOT IN ('tunggakan_lama', 'info_komplek', 'aturan_poin', 'impor_excel', 'titik_absen') THEN
    RAISE EXCEPTION 'INVALID_SETUP_ITEM' USING HINT = 'Item ini wajib dan tidak bisa dilewati.';
  END IF;
  UPDATE complexes
  SET setup_dismissed = CASE
        WHEN coalesce(p_dismissed, TRUE) THEN
          (SELECT array_agg(DISTINCT x) FROM unnest(array_append(setup_dismissed, p_item)) x)
        ELSE array_remove(setup_dismissed, p_item)
      END
  WHERE id = v_complex_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app.job_cleanup_growing_tables()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_receipts INTEGER;
  v_previews INTEGER;
  v_checks INTEGER;
BEGIN
  -- Antrean offline di HP dikirim dalam hitungan hari; 30 hari cukup untuk
  -- menolak kiriman ganda.
  DELETE FROM public.sync_queue_receipts
  WHERE server_received_at < NOW() - INTERVAL '30 days';
  GET DIAGNOSTICS v_receipts = ROW_COUNT;

  DELETE FROM public.invite_preview_attempts
  WHERE attempted_at < NOW() - INTERVAL '7 days';
  GET DIAGNOSTICS v_previews = ROW_COUNT;

  -- 0131: catatan lokasi absen disimpan 90 hari, sama seperti selfie.
  DELETE FROM app.check_in_permits WHERE requested_at < NOW() - INTERVAL '90 days';
  DELETE FROM app.check_in_location_checks WHERE created_at < NOW() - INTERVAL '90 days';
  GET DIAGNOSTICS v_checks = ROW_COUNT;

  RETURN jsonb_build_object(
    'sync_queue_receipts_deleted', v_receipts,
    'invite_preview_attempts_deleted', v_previews,
    'check_in_location_checks_deleted', v_checks
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Satpam: lihat aturan, cek posisi, dan minta izin.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.check_in_guard_allowed(p_complex_id UUID, p_guard_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM guards g
    WHERE g.id = p_guard_id AND g.complex_id = p_complex_id AND g.is_active
      AND (app.is_pos_device(p_complex_id) OR g.user_id = current_app_user_id())
  );
$$;
REVOKE ALL ON FUNCTION app.check_in_guard_allowed(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- Pratinjau untuk layar absen. Tidak mencatat apa pun dan tidak memutuskan
-- absen; koordinat titik tidak dikirim ke HP satpam.
CREATE OR REPLACE FUNCTION public.check_in_point_status(
  p_guard_id UUID DEFAULT NULL,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL,
  p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
  p_is_mock BOOLEAN DEFAULT NULL,
  p_location_error TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_permit JSONB;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED' USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL OR NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya untuk HP pos atau akun satpam.';
  END IF;
  IF p_guard_id IS NOT NULL AND app.check_in_guard_allowed(v_complex_id, p_guard_id) THEN
    SELECT jsonb_build_object(
      'id', p.id, 'reason', p.reason, 'requested_at', p.requested_at, 'valid_until', p.valid_until,
      'status', CASE WHEN p.status = 'approved' AND p.valid_until <= NOW() THEN 'expired' ELSE p.status END
    ) INTO v_permit
    FROM app.check_in_permits p
    JOIN shift_assignments sa ON sa.id = p.assignment_id
    JOIN shifts s ON s.id = sa.shift_id
    WHERE p.complex_id = v_complex_id
      AND p.guard_id = p_guard_id
      AND p.session_sub = app.current_sub()
      AND p.status IN ('pending', 'approved', 'rejected')
      AND app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) > NOW()
    ORDER BY p.requested_at DESC
    LIMIT 1;
  END IF;
  RETURN jsonb_build_object(
    'required', app.check_in_rule_on(v_complex_id, 'titik')
      AND EXISTS (SELECT 1 FROM app.check_in_points WHERE complex_id = v_complex_id AND is_active),
    'selfie_enabled', app.check_in_rule_on(v_complex_id, 'selfie'),
    'points', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('name', p.name, 'radius_m', p.radius_meters) ORDER BY p.created_at, p.id)
      FROM app.check_in_points p WHERE p.complex_id = v_complex_id AND p.is_active
    ), '[]'::JSONB),
    'check', CASE WHEN p_lat IS NOT NULL OR p_location_error IS NOT NULL THEN
      app.check_in_location_result(v_complex_id, p_lat, p_lng, p_accuracy_meters, p_is_mock, p_location_error) END,
    'permit', v_permit
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.request_check_in_permit(p_check_id UUID, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_reason TEXT := regexp_replace(trim(COALESCE(p_reason, '')), '\s+', ' ', 'g');
  v_check app.check_in_location_checks%ROWTYPE;
  v_permit app.check_in_permits%ROWTYPE;
  v_guard RECORD;
  v_shift RECORD;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED' USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL OR NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya untuk HP pos atau akun satpam.';
  END IF;
  IF length(v_reason) < 5 OR length(v_reason) > 200 THEN
    RAISE EXCEPTION 'INVALID_REASON' USING HINT = 'Tulis alasannya, 5 sampai 200 huruf.';
  END IF;

  -- Izin hanya lahir dari percobaan absen yang PIN dan selfienya sudah benar
  -- di HP ini, jadi tidak bisa dimintakan atas nama satpam lain.
  SELECT * INTO v_check FROM app.check_in_location_checks
  WHERE id = p_check_id AND complex_id = v_complex_id AND session_sub = app.current_sub();
  IF NOT FOUND OR NOT app.check_in_guard_allowed(v_complex_id, v_check.guard_id) THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Coba Mulai shift sekali lagi, lalu minta izin.';
  END IF;
  IF v_check.code = 'FAKE_GPS' THEN
    RAISE EXCEPTION 'FAKE_GPS' USING HINT = 'Matikan aplikasi lokasi palsu lalu coba lagi. Izin tidak bisa diminta untuk lokasi palsu.';
  END IF;
  IF v_check.attendance_id IS NOT NULL OR v_check.code IN ('OK', 'PERMIT') THEN
    RAISE EXCEPTION 'ALREADY_CHECKED_IN' USING HINT = 'Anda sudah masuk shift ini.';
  END IF;
  IF v_check.assignment_id IS NULL OR v_check.created_at < NOW() - INTERVAL '30 minutes' THEN
    RAISE EXCEPTION 'CHECK_EXPIRED' USING HINT = 'Coba Mulai shift sekali lagi, lalu minta izin.';
  END IF;
  IF NOT app.check_in_rule_on(v_complex_id, 'titik')
     OR NOT EXISTS (SELECT 1 FROM app.check_in_points WHERE complex_id = v_complex_id AND is_active) THEN
    RAISE EXCEPTION 'NOT_REQUIRED' USING HINT = 'Absen sudah tidak harus di titik tertentu. Tekan Mulai shift lagi.';
  END IF;

  -- Kunci baris satpam: urutannya sama dengan guard_check_in.
  SELECT g.id, g.user_id, u.full_name INTO v_guard
  FROM guards g JOIN users u ON u.id = g.user_id
  WHERE g.id = v_check.guard_id
  FOR UPDATE OF g;
  SELECT s.label, app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) AS ends_at INTO v_shift
  FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id WHERE sa.id = v_check.assignment_id;
  IF v_shift.ends_at IS NULL OR v_shift.ends_at <= NOW() THEN
    RAISE EXCEPTION 'SHIFT_ENDED' USING HINT = 'Shift ini sudah selesai.';
  END IF;

  SELECT * INTO v_permit FROM app.check_in_permits
  WHERE guard_id = v_check.guard_id AND assignment_id = v_check.assignment_id
    AND (status = 'pending'
         OR (status = 'approved' AND valid_until > NOW() AND session_sub = v_check.session_sub))
  ORDER BY (status = 'approved') DESC LIMIT 1;
  IF v_permit.status = 'approved' THEN
    RETURN jsonb_build_object('id', v_permit.id, 'status', 'approved', 'valid_until', v_permit.valid_until);
  END IF;
  IF v_permit.status = 'pending' THEN
    -- Kirim ulang memperbarui permintaan yang sama; pengurus tidak dikirimi dua kali.
    UPDATE app.check_in_permits
    SET reason = v_reason, session_sub = v_check.session_sub, problem_code = v_check.code,
        point_name = v_check.point_name, distance_m = v_check.distance_m, accuracy_m = v_check.accuracy_m
    WHERE id = v_permit.id;
    RETURN jsonb_build_object('id', v_permit.id, 'status', 'pending');
  END IF;
  IF (SELECT count(*) FROM app.check_in_permits
      WHERE guard_id = v_check.guard_id AND assignment_id = v_check.assignment_id) >= 3 THEN
    RAISE EXCEPTION 'PERMIT_LIMIT'
      USING HINT = 'Izin sudah diminta 3 kali untuk shift ini. Hubungi pengurus langsung.';
  END IF;

  INSERT INTO app.check_in_permits (
    complex_id, guard_id, assignment_id, session_sub, problem_code, point_name, distance_m, accuracy_m, reason
  ) VALUES (
    v_complex_id, v_check.guard_id, v_check.assignment_id, v_check.session_sub, v_check.code,
    v_check.point_name, v_check.distance_m, v_check.accuracy_m, v_reason
  ) RETURNING * INTO v_permit;

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_guard.user_id],
    'Satpam minta izin absen di luar titik',
    format('%s (Shift %s)%s: %s', v_guard.full_name, v_shift.label,
      CASE WHEN v_check.distance_m IS NULL THEN ', lokasi tidak terbaca'
           ELSE ', sekitar ' || app.distance_label(v_check.distance_m) || ' dari ' || v_check.point_name END,
      v_reason),
    jsonb_build_object('type', 'check_in_permit_requested', 'permit_id', v_permit.id)
  );
  RETURN jsonb_build_object('id', v_permit.id, 'status', 'pending');
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Pengurus: setujui izin dan lihat riwayat lokasi absen.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_check_in_permits()
RETURNS TABLE (
  id UUID, guard_name TEXT, shift_label TEXT, problem_code TEXT, point_name TEXT,
  distance_m INTEGER, accuracy_m INTEGER, reason TEXT, requested_at TIMESTAMPTZ, can_decide BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa melihat permintaan ini.';
  END IF;
  RETURN QUERY
  SELECT p.id, u.full_name, s.label, p.problem_code, p.point_name, p.distance_m, p.accuracy_m,
         p.reason, p.requested_at, g.user_id IS DISTINCT FROM v_actor
  FROM app.check_in_permits p
  JOIN guards g ON g.id = p.guard_id
  JOIN users u ON u.id = g.user_id
  JOIN shift_assignments sa ON sa.id = p.assignment_id
  JOIN shifts s ON s.id = sa.shift_id
  WHERE p.complex_id = v_complex_id AND p.status = 'pending' AND g.is_active
    AND app.check_in_rule_on(v_complex_id, 'titik')
    AND app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) > NOW()
  ORDER BY p.requested_at;
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_check_in_permit(p_permit_id UUID, p_approve BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_permit app.check_in_permits%ROWTYPE;
  v_guard RECORD;
  v_ends_at TIMESTAMPTZ;
  v_valid_until TIMESTAMPTZ;
  v_status TEXT := CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END;
BEGIN
  IF v_complex_id IS NULL OR v_actor IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memutuskan izin absen.';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT' USING HINT = 'Pilih Izinkan atau Tolak.';
  END IF;
  SELECT * INTO v_permit FROM app.check_in_permits
  WHERE id = p_permit_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Permintaan izin tidak ditemukan.';
  END IF;
  SELECT g.user_id, u.full_name INTO v_guard
  FROM guards g JOIN users u ON u.id = g.user_id WHERE g.id = v_permit.guard_id;
  IF v_guard.user_id = v_actor THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Izin untuk diri sendiri harus diputuskan pengurus lain.';
  END IF;
  -- Tekan dua kali dengan pilihan yang sama: tidak ada perubahan, tidak ada kabar ganda.
  IF v_permit.status = v_status THEN
    RETURN jsonb_build_object('id', v_permit.id, 'status', v_permit.status, 'valid_until', v_permit.valid_until);
  END IF;
  IF v_permit.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = CASE v_permit.status
      WHEN 'approved' THEN 'Izin ini sudah disetujui pengurus lain.'
      WHEN 'rejected' THEN 'Izin ini sudah ditolak pengurus lain.'
      ELSE 'Satpam ini sudah masuk shift, izinnya tidak diperlukan lagi.' END;
  END IF;
  SELECT app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) INTO v_ends_at
  FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id WHERE sa.id = v_permit.assignment_id;
  IF v_ends_at <= NOW() THEN
    RAISE EXCEPTION 'SHIFT_ENDED' USING HINT = 'Shift ini sudah selesai, izinnya tidak bisa dipakai lagi.';
  END IF;
  IF p_approve THEN
    v_valid_until := LEAST(NOW() + INTERVAL '30 minutes', v_ends_at);
  END IF;

  UPDATE app.check_in_permits
  SET status = v_status, decided_by = v_actor, decided_at = NOW(), valid_until = v_valid_until
  WHERE id = v_permit.id;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason, new_value)
  VALUES (
    v_complex_id, v_actor, COALESCE((SELECT full_name FROM users WHERE users.id = v_actor), 'Pengurus'), 'satpam',
    CASE WHEN p_approve THEN 'Izinkan absen di luar titik: ' ELSE 'Tolak izin absen di luar titik: ' END || v_guard.full_name,
    'check_in_permits', v_permit.id, v_permit.reason,
    jsonb_build_object('jarak_m', v_permit.distance_m, 'titik', v_permit.point_name)
  );
  PERFORM app.notify_user(
    v_complex_id, v_guard.user_id,
    CASE WHEN p_approve THEN 'Izin absen disetujui' ELSE 'Izin absen ditolak' END,
    CASE WHEN p_approve THEN 'Buka layar Masuk shift lalu tekan Mulai shift. Izin berlaku 30 menit dan hanya sekali.'
         ELSE 'Datang ke titik absen lalu coba lagi, atau hubungi pengurus.' END,
    jsonb_build_object('type', 'check_in_permit_decided', 'permit_id', v_permit.id)
  );
  RETURN jsonb_build_object('id', v_permit.id, 'status', v_status, 'valid_until', v_valid_until);
END;
$$;

CREATE OR REPLACE FUNCTION public.list_check_in_locations(p_limit INTEGER DEFAULT 30)
RETURNS TABLE (
  id UUID, guard_name TEXT, shift_label TEXT, shift_date DATE, code TEXT, point_name TEXT,
  distance_m INTEGER, accuracy_m INTEGER, attempts INTEGER, created_at TIMESTAMPTZ,
  permit_reason TEXT, permit_by TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(
    v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa melihat riwayat lokasi absen.';
  END IF;
  RETURN QUERY
  SELECT c.id, u.full_name, s.label, sa.shift_date, c.code, c.point_name, c.distance_m, c.accuracy_m,
         c.attempts, c.created_at, p.reason, du.full_name
  FROM app.check_in_location_checks c
  JOIN guards g ON g.id = c.guard_id
  JOIN users u ON u.id = g.user_id
  LEFT JOIN shift_assignments sa ON sa.id = c.assignment_id
  LEFT JOIN shifts s ON s.id = sa.shift_id
  LEFT JOIN app.check_in_permits p ON p.attendance_id = c.attendance_id AND p.status = 'used'
  LEFT JOIN users du ON du.id = p.decided_by
  WHERE c.complex_id = v_complex_id
  ORDER BY c.created_at DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
END;
$$;

DO $$
DECLARE
  v_sig TEXT;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.list_check_in_points()',
    'public.save_check_in_point(uuid, text, integer, double precision, double precision, double precision, boolean, uuid)',
    'public.delete_check_in_point(uuid)',
    'public.set_check_in_rule(text, boolean)',
    'public.check_in_point_status(uuid, double precision, double precision, double precision, boolean, text)',
    'public.request_check_in_permit(uuid, text)',
    'public.list_check_in_permits()',
    'public.decide_check_in_permit(uuid, boolean)',
    'public.list_check_in_locations(integer)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', v_sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', v_sig);
  END LOOP;
END;
$$;
