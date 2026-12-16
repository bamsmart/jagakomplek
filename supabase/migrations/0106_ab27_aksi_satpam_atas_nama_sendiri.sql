-- 0106_ab27_aksi_satpam_atas_nama_sendiri.sql
-- AB-27: satpam atau HP Pos tidak lagi bisa bertindak atas nama satpam lain.
--
-- Aturan umum:
--   * Dari akun pribadi, satpam hanya bertindak untuk dirinya sendiri.
--   * Dari HP Pos, hanya untuk satpam yang sedang masuk shift di HP Pos itu
--     (app.acting_for_guard dari 0100).
--   * Pengurus inti tetap boleh.
--   * Kasbon, izin/tukar shift dan akhiri shift dari HP Pos butuh PIN satpam
--     itu. PIN diperiksa lewat confirm_guard_pin, yang memakai hitungan salah
--     dan kunci PIN yang sama dengan absen masuk (AB-10). PIN yang benar
--     berlaku sekali, paling lama 5 menit.
--   * Aktivitas tambahan memakai jam server; jam dari HP hanya boleh mundur
--     paling lama 24 jam (antrean offline).

-- ---------------------------------------------------------------------------
-- 1. PIN yang baru dikonfirmasi di HP Pos
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS app.guard_pin_confirmations (
  guard_id UUID NOT NULL REFERENCES public.guards(id) ON DELETE CASCADE,
  session_key TEXT NOT NULL,
  complex_id UUID NOT NULL,
  confirmed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (guard_id, session_key)
);
REVOKE ALL ON app.guard_pin_confirmations FROM PUBLIC, anon, authenticated;

-- Periksa PIN satpam di HP ini. Tidak melempar error saat PIN salah supaya
-- hitungan salah dan kunci tetap tersimpan.
CREATE OR REPLACE FUNCTION app.check_guard_pin(p_complex_id UUID, p_guard_id UUID, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $$
DECLARE
  v_guard public.guards%ROWTYPE;
  v_session_key TEXT := COALESCE(app.current_sub(), 'tanpa-sesi');
  v_fail app.guard_pin_failures%ROWTYPE;
  v_throttle app.pin_session_throttle%ROWTYPE;
  v_new_attempts INTEGER;
  v_lock_interval INTERVAL;
BEGIN
  SELECT * INTO v_guard FROM public.guards
  WHERE id = p_guard_id AND complex_id = p_complex_id AND is_active = TRUE
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;

  IF v_guard.pin_locked_until IS NOT NULL AND v_guard.pin_locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE, 'code', 'PIN_LOCKED', 'locked_until', v_guard.pin_locked_until,
      'message', 'PIN terkunci sementara. Minta koordinator keamanan membuka kunci atau reset PIN.'
    );
  END IF;

  SELECT * INTO v_throttle FROM app.pin_session_throttle WHERE session_key = v_session_key;
  IF FOUND AND v_throttle.throttled_until IS NOT NULL AND v_throttle.throttled_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE, 'code', 'POS_THROTTLED', 'locked_until', v_throttle.throttled_until,
      'message', 'Terlalu banyak PIN salah dari HP ini. Coba lagi nanti atau minta pengurus memeriksa HP ini.'
    );
  END IF;

  SELECT * INTO v_fail FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key
  FOR UPDATE;
  IF FOUND AND v_fail.locked_until IS NOT NULL AND v_fail.locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE, 'code', 'PIN_LOCKED', 'attempts', v_fail.failed_attempts,
      'locked_until', v_fail.locked_until,
      'message', 'PIN terkunci sementara di HP ini karena salah berulang. Tunggu sebentar atau minta koordinator keamanan membuka kunci.'
    );
  END IF;

  IF p_pin IS NULL OR v_guard.pin_hash IS NULL OR crypt(p_pin, v_guard.pin_hash) <> v_guard.pin_hash THEN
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
    VALUES (v_guard.id, v_session_key, p_complex_id, v_new_attempts, NOW(),
            CASE WHEN v_lock_interval IS NOT NULL THEN NOW() + v_lock_interval END)
    ON CONFLICT (guard_id, session_key) DO UPDATE
      SET failed_attempts = EXCLUDED.failed_attempts,
          last_failed_at = EXCLUDED.last_failed_at,
          locked_until = EXCLUDED.locked_until;
    PERFORM app.record_session_pin_failure(p_complex_id, v_session_key);

    IF v_lock_interval IS NOT NULL THEN
      RETURN jsonb_build_object(
        'ok', FALSE, 'code', 'PIN_LOCKED', 'attempts', v_new_attempts,
        'locked_until', NOW() + v_lock_interval,
        'message', 'PIN salah berulang dan terkunci sementara di HP ini. Tunggu sebentar atau minta koordinator keamanan membuka kunci.'
      );
    END IF;
    RETURN jsonb_build_object(
      'ok', FALSE, 'code', 'INVALID_PIN', 'attempts', v_new_attempts,
      'message', format('PIN salah (%s/5).', v_new_attempts)
    );
  END IF;

  DELETE FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key;
  INSERT INTO app.guard_pin_confirmations (guard_id, session_key, complex_id, confirmed_at)
  VALUES (v_guard.id, v_session_key, p_complex_id, NOW())
  ON CONFLICT (guard_id, session_key) DO UPDATE SET confirmed_at = EXCLUDED.confirmed_at;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;
REVOKE ALL ON FUNCTION app.check_guard_pin(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- Dipanggil HP Pos sebelum kasbon, izin/tukar shift, atau akhiri shift.
CREATE OR REPLACE FUNCTION public.confirm_guard_pin(p_guard_id UUID, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  IF NOT app.acting_for_guard(v_complex_id, p_guard_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'PIN hanya bisa dipakai untuk satpam yang sedang masuk shift di HP ini.';
  END IF;
  RETURN app.check_guard_pin(v_complex_id, p_guard_id, p_pin);
END;
$$;
REVOKE ALL ON FUNCTION public.confirm_guard_pin(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_guard_pin(UUID, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Siapa yang boleh bertindak untuk satpam ini
-- ---------------------------------------------------------------------------
-- Lolos bila: akun satpam itu sendiri, pengurus inti, atau HP Pos tempat
-- satpam itu sedang masuk shift. Untuk HP Pos dan p_pin_needed = TRUE, PIN
-- satpam harus sudah dikonfirmasi lewat confirm_guard_pin dalam 5 menit
-- terakhir; konfirmasi itu terpakai satu kali.
CREATE OR REPLACE FUNCTION app.require_guard_actor(
  p_complex_id UUID,
  p_guard_id UUID,
  p_pin_needed BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_used INTEGER;
BEGIN
  IF p_guard_id IS NOT NULL AND p_guard_id = app.current_guard_id(p_complex_id) THEN
    RETURN;
  END IF;
  IF app.is_executive_committee(p_complex_id) THEN
    RETURN;
  END IF;
  IF p_guard_id IS NULL OR NOT app.acting_for_guard(p_complex_id, p_guard_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya satpam itu sendiri, HP Pos tempat satpam itu sedang masuk shift, atau pengurus yang boleh melakukan ini.';
  END IF;
  IF p_pin_needed THEN
    DELETE FROM app.guard_pin_confirmations
    WHERE guard_id = p_guard_id
      AND session_key = COALESCE(app.current_sub(), 'tanpa-sesi')
      AND confirmed_at > NOW() - INTERVAL '5 minutes';
    GET DIAGNOSTICS v_used = ROW_COUNT;
    IF v_used = 0 THEN
      RAISE EXCEPTION 'PIN_REQUIRED'
        USING HINT = 'Masukkan PIN satpam dulu untuk melanjutkan.';
    END IF;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.require_guard_actor(UUID, UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Kasbon (pembungkus 0091 + cek pelaku)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_cash_advance(
  p_guard_id UUID,
  p_amount_idr BIGINT,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_guard_user UUID;
  v_salary BIGINT;
  v_cap BIGINT;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  -- AB-27: hanya satpam itu sendiri, HP Pos tempat dia masuk shift (dengan
  -- PIN), atau pengurus inti.
  PERFORM app.require_guard_actor(v_complex_id, p_guard_id, TRUE);

  -- A retry of a request that already went through returns the same row.
  IF p_client_operation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND operation_type = 'request_cash_advance'
      AND client_operation_id = p_client_operation_id
      AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(current_app_user_id(), v_guard_user, '00000000-0000-0000-0000-000000000000'::uuid)
  ) THEN
    RETURN app.ab26_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.cash_advances
    WHERE complex_id = v_complex_id AND guard_id = p_guard_id
      AND (status = 'pending' OR (status IN ('approved', 'active') AND remaining_idr > 0))
  ) THEN
    RAISE EXCEPTION 'ADVANCE_ALREADY_ACTIVE'
      USING HINT = 'Masih ada kasbon yang berjalan atau menunggu persetujuan. Selesaikan dulu sebelum mengajukan lagi.';
  END IF;

  SELECT base_salary_idr INTO v_salary FROM public.guard_rates
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id
    AND effective_month <= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
  ORDER BY effective_month DESC LIMIT 1;
  IF NOT FOUND THEN
    SELECT base_salary_idr INTO v_salary FROM public.guard_rates
    WHERE complex_id = v_complex_id AND guard_id = p_guard_id
    ORDER BY effective_month LIMIT 1;
  END IF;
  -- Half the base salary; Rp1.000.000 while no salary has been recorded yet.
  v_cap := CASE WHEN COALESCE(v_salary, 0) > 0 THEN v_salary / 2 ELSE 1000000 END;
  IF p_amount_idr IS NOT NULL AND p_amount_idr > v_cap THEN
    RAISE EXCEPTION 'AMOUNT_TOO_HIGH'
      USING HINT = 'Kasbon paling banyak ' || app.rupiah(v_cap)
        || CASE WHEN COALESCE(v_salary, 0) > 0 THEN ' (setengah gaji pokok).' ELSE '.' END;
  END IF;

  v_id := app.ab26_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  UPDATE public.cash_advances SET requested_by = current_app_user_id()
  WHERE id = v_id AND requested_by IS NULL;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Izin / tukar shift (salinan 0058 + cek pelaku)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_leave_or_swap(
  p_guard_id UUID,
  p_assignment_id UUID,
  p_request_type TEXT,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_assignment_guard UUID;
  v_offer_id UUID;
  v_leave_type TEXT;
  v_clean_reason TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user_id FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT sa.guard_id INTO v_assignment_guard FROM public.shift_assignments sa
  WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ASSIGNMENT_NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;
  -- AB-27: izin hanya untuk shift milik satpam itu sendiri, kecuali pengurus.
  IF v_assignment_guard IS DISTINCT FROM p_guard_id
     AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Izin atau tukar shift hanya bisa untuk shift milik satpam itu sendiri.';
  END IF;
  PERFORM app.require_guard_actor(v_complex_id, p_guard_id, TRUE);

  v_leave_type := CASE
    WHEN lower(COALESCE(p_request_type, '')) IN ('sakit') THEN 'sakit'
    WHEN lower(COALESCE(p_request_type, '')) IN ('darurat_hp') THEN 'darurat_hp'
    ELSE 'izin'
  END;
  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF v_clean_reason = '' THEN
    v_clean_reason := p_request_type;
  END IF;
  INSERT INTO public.leave_requests (complex_id, guard_id, assignment_id, leave_type, reason, status)
  VALUES (v_complex_id, p_guard_id, p_assignment_id, v_leave_type, v_clean_reason, 'pending');
  INSERT INTO public.shift_offers (complex_id, assignment_id, reason, status)
  VALUES (v_complex_id, p_assignment_id, v_clean_reason, 'open')
  RETURNING id INTO v_offer_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
          'Ajukan izin/tukar shift', 'shift_offers', v_offer_id, to_jsonb(v_clean_reason));
  RETURN v_offer_id;
END;
$$;
REVOKE ALL ON FUNCTION public.request_leave_or_swap(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_leave_or_swap(UUID, UUID, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Konfirmasi perubahan jadwal (salinan 0058 + cek pelaku, tanpa PIN)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.acknowledge_schedule_change(p_assignment_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_guard_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT guard_id INTO v_guard_id FROM public.shift_assignments WHERE id = p_assignment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;
  PERFORM app.require_guard_actor(v_complex_id, v_guard_id, FALSE);
  UPDATE public.shift_assignments SET acknowledged_at = NOW(), updated_at = NOW()
  WHERE id = p_assignment_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.acknowledge_schedule_change(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acknowledge_schedule_change(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Akhiri shift (salinan 0058 + cek pelaku, PIN dari HP Pos)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_end_shift(p_guard_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_closed INTEGER;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id) THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;
  PERFORM app.require_guard_actor(v_complex_id, p_guard_id, TRUE);
  UPDATE attendance SET logout_at = NOW()
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND logout_at IS NULL;
  GET DIAGNOSTICS v_closed = ROW_COUNT;
  RETURN v_closed;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_end_shift(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.guard_end_shift(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Aktivitas tambahan (salinan 0058 + cek pelaku + tanggal dari server)
-- ---------------------------------------------------------------------------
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
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_receipt_user_id UUID;
  v_existing_id UUID;
  v_max_per_day INT := 3;
  v_captured_at TIMESTAMPTZ;
  v_today_wib DATE;
  v_today_count INT;
  v_new_id UUID;
  v_guard_user_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak ditemukan.';
  END IF;
  SELECT g.user_id INTO v_guard_user_id FROM public.guards g
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;

  -- AB-27: jam dari HP hanya boleh mundur paling lama 24 jam (antrean
  -- offline) dan tidak boleh di masa depan.
  v_captured_at := COALESCE(p_client_captured_at, NOW());
  IF v_captured_at < NOW() - INTERVAL '24 hours' OR v_captured_at > NOW() + INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'INVALID_DATE'
      USING HINT = 'Laporan aktivitas hanya bisa dikirim paling lama 24 jam setelah kegiatan. Minta pengurus mencatat yang lebih lama.';
  END IF;
  v_captured_at := LEAST(v_captured_at, NOW());

  -- AB-27: akun satpam itu sendiri, pengurus inti, atau HP Pos tempat satpam
  -- itu masuk shift saat aktivitas difoto (antrean offline boleh terkirim
  -- setelah shift selesai, asal masih dalam 24 jam).
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
    OR app.acting_for_guard(v_complex_id, p_guard_id)
    OR (app.is_pos_device(v_complex_id) AND EXISTS (
      SELECT 1 FROM public.attendance a
      WHERE a.complex_id = v_complex_id
        AND a.guard_id = p_guard_id
        AND a.session_sub IS NOT NULL
        AND a.session_sub = app.current_sub()
        AND a.login_at <= v_captured_at + INTERVAL '10 minutes'
        AND a.logout_at IS NOT NULL
        AND a.logout_at >= v_captured_at - INTERVAL '10 minutes'
    ))
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Aktivitas hanya bisa dilaporkan oleh satpam itu sendiri, HP Pos tempat dia masuk shift, atau pengurus.';
  END IF;

  IF NULLIF(btrim(p_before_photo_url), '') IS NULL OR NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto before dan after wajib dilampirkan.';
  END IF;
  v_receipt_user_id := COALESCE(v_user_id, v_guard_user_id);
  SELECT (result_payload ->> 'activity_id')::UUID INTO v_existing_id FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'extra_activity'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::UUID) = COALESCE(v_receipt_user_id, '00000000-0000-0000-0000-000000000000'::UUID)
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN jsonb_build_object('activity_id', v_existing_id, 'idempotent_hit', TRUE);
  END IF;
  SELECT COALESCE((SELECT (config_value #>> '{}')::INT FROM public.configurations WHERE complex_id = v_complex_id AND config_key = 'max_extra_activities_per_day' LIMIT 1), 3)
  INTO v_max_per_day;
  v_today_wib := (v_captured_at AT TIME ZONE 'Asia/Jakarta')::DATE;
  SELECT COUNT(*) INTO v_today_count FROM public.extra_activities
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND activity_date = v_today_wib AND status <> 'rejected';
  IF v_today_count >= v_max_per_day THEN
    RAISE EXCEPTION 'DAILY_LIMIT_REACHED: Batas laporan aktivitas tambahan hari ini (% kali) telah tercapai.', v_max_per_day;
  END IF;
  INSERT INTO public.extra_activities (
    complex_id, guard_id, activity_type, notes, before_photo_url, after_photo_url, points_awarded, status, activity_date
  ) VALUES (
    v_complex_id, p_guard_id, btrim(p_activity_type), COALESCE(btrim(p_notes), ''),
    btrim(p_before_photo_url), btrim(p_after_photo_url), 5, 'pending', v_today_wib
  )
  RETURNING id INTO v_new_id;
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_receipt_user_id, 'extra_activity', v_captured_at,
          jsonb_build_object('activity_id', v_new_id, 'status', 'pending'));
  RETURN jsonb_build_object('activity_id', v_new_id, 'status', 'pending', 'points_awarded', 0);
END;
$$;
REVOKE ALL ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_extra_activity_idempotent(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0106', 'AB-27: aksi satpam hanya untuk diri sendiri atau satpam yang masuk shift di HP Pos itu, PIN untuk kasbon/izin/akhiri shift dari HP Pos, tanggal aktivitas dari jam server')
ON CONFLICT (version) DO NOTHING;
