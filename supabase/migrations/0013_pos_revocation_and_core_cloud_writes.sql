-- 0013_pos_revocation_and_core_cloud_writes.sql
-- Gelombang 3 Hardening:
--   1. `revoke_pos_device(...)` + explicit `POS_REVOKED` detection in
--      `get_my_session_profile()` and `guard_check_in(...)` so revoked shared
--      post phones never fall through to "Buat Komplek Baru" or generic errors.
--   2. Core cloud write RPCs so critical resident & committee mutations persist
--      directly to Supabase with RLS, audit logs, and outbox triggers:
--      - `trigger_emergency_alert(...)`
--      - `resolve_emergency_alert(...)`
--      - `publish_announcement(...)`
--      - `submit_complaint(...)`
--      - `record_expense_idempotent(...)`

-- ---------------------------------------------------------------------------
-- 1. Helper: detect whether current Firebase sub belongs to a revoked POS phone
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.is_revoked_pos_device()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM pos_devices pd
    WHERE pd.firebase_anon_sub = app.current_sub()
      AND pd.is_active = FALSE
  )
  AND NOT EXISTS (
    SELECT 1
    FROM pos_devices pd
    WHERE pd.firebase_anon_sub = app.current_sub()
      AND pd.is_active = TRUE
  )
  AND NOT EXISTS (
    SELECT 1
    FROM users u
    WHERE u.auth_uid = app.current_sub()
      AND u.is_active = TRUE
  );
$$;

-- ---------------------------------------------------------------------------
-- 2. Committee RPC: revoke a paired POS phone immediately
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION revoke_pos_device(p_pos_device_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor_id UUID := current_app_user_id();
  v_pos RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya Ketua atau Koordinator Keamanan yang dapat mencabut HP Pos.';
  END IF;

  SELECT id, label, is_active
  INTO v_pos
  FROM pos_devices
  WHERE id = p_pos_device_id
    AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'POS_NOT_FOUND'
      USING HINT = 'Perangkat HP Pos tidak ditemukan.';
  END IF;

  UPDATE pos_devices
  SET is_active = FALSE,
      revoked_at = COALESCE(revoked_at, NOW())
  WHERE id = v_pos.id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id,
    v_actor_id,
    COALESCE((SELECT full_name FROM users WHERE id = v_actor_id), 'Pengurus'),
    'pos_devices',
    'pos_devices',
    v_pos.id,
    'Cabut akses perangkat HP Pos',
    jsonb_build_object('label', v_pos.label, 'is_active', v_pos.is_active),
    jsonb_build_object('label', v_pos.label, 'is_active', FALSE)
  );

  RETURN jsonb_build_object(
    'ok', TRUE,
    'pos_device_id', v_pos.id
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Update `get_my_session_profile()` to raise `POS_REVOKED` for revoked POS
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION get_my_session_profile()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_complex RECORD;
  v_user RECORD;
  v_pos RECORD;
  v_house_ids JSONB := '[]'::jsonb;
  v_committee_roles JSONB := '[]'::jsonb;
  v_guard_id UUID;
  v_is_pos BOOLEAN := FALSE;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Sesi login tidak ditemukan.';
  END IF;

  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  IF v_complex_id IS NULL THEN
    RETURN jsonb_build_object(
      'has_active_complex', FALSE,
      'is_pos_device', FALSE
    );
  END IF;

  SELECT id, name, join_code, is_setup_locked
  INTO v_complex
  FROM complexes
  WHERE id = v_complex_id;

  SELECT id, label
  INTO v_pos
  FROM pos_devices
  WHERE firebase_anon_sub = v_sub
    AND complex_id = v_complex_id
    AND is_active = TRUE
  LIMIT 1;

  IF FOUND THEN
    v_is_pos := TRUE;
  END IF;

  IF v_user_id IS NOT NULL THEN
    SELECT id, full_name, phone, email, primary_role, is_approved, whatsapp_reminder_enabled
    INTO v_user
    FROM users
    WHERE id = v_user_id
      AND complex_id = v_complex_id
      AND is_active = TRUE;

    SELECT COALESCE(jsonb_agg(hm.house_id ORDER BY hm.created_at), '[]'::jsonb)
    INTO v_house_ids
    FROM house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.user_id = v_user_id
      AND hm.is_active = TRUE
      AND hm.house_id IS NOT NULL;

    SELECT COALESCE(jsonb_agg(DISTINCT cr.code), '[]'::jsonb)
    INTO v_committee_roles
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_complex_id
      AND ct.user_id = v_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

    SELECT g.id
    INTO v_guard_id
    FROM guards g
    WHERE g.complex_id = v_complex_id
      AND g.user_id = v_user_id
      AND g.is_active = TRUE
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'has_active_complex', TRUE,
    'complex_id', v_complex.id,
    'complex_name', v_complex.name,
    'join_code', COALESCE(v_complex.join_code, ''),
    'is_setup_locked', COALESCE(v_complex.is_setup_locked, FALSE),
    'is_pos_device', v_is_pos,
    'pos_label', v_pos.label,
    'user_id', v_user.id,
    'full_name', COALESCE(v_user.full_name, v_pos.label, 'Warga'),
    'phone', COALESCE(v_user.phone, ''),
    'email', v_user.email,
    'primary_role', COALESCE(v_user.primary_role, CASE WHEN v_is_pos THEN 'satpam' ELSE 'warga' END),
    'is_approved', COALESCE(v_user.is_approved, v_is_pos),
    'whatsapp_reminder_enabled', COALESCE(v_user.whatsapp_reminder_enabled, TRUE),
    'house_ids', v_house_ids,
    'committee_roles', v_committee_roles,
    'guard_id', v_guard_id
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Update `guard_check_in(...)` to explicitly reject revoked POS phones
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION guard_check_in(
  p_guard_id UUID,
  p_pin TEXT,
  p_selfie_url TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_client_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id AND is_active = TRUE
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;

  IF v_guard.pin_locked_until IS NOT NULL AND v_guard.pin_locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'attempts', v_guard.failed_pin_attempts,
      'locked_until', v_guard.pin_locked_until,
      'message', 'PIN terkunci karena 5x salah. Minta koordinator keamanan reset PIN.'
    );
  END IF;

  IF crypt(p_pin, v_guard.pin_hash) <> v_guard.pin_hash THEN
    v_new_attempts := v_guard.failed_pin_attempts + 1;
    UPDATE guards
    SET failed_pin_attempts = v_new_attempts,
        pin_locked_at = CASE WHEN v_new_attempts >= 5 THEN NOW() ELSE pin_locked_at END,
        pin_locked_until = CASE WHEN v_new_attempts >= 5 THEN NOW() + INTERVAL '24 hours' ELSE pin_locked_until END
    WHERE id = v_guard.id;
    IF v_new_attempts >= 5 THEN
      RETURN jsonb_build_object(
        'ok', FALSE,
        'code', 'PIN_LOCKED',
        'attempts', v_new_attempts,
        'message', 'PIN salah 5 kali dan sekarang terkunci. Hubungi koordinator keamanan.'
      );
    END IF;
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'INVALID_PIN',
      'attempts', v_new_attempts,
      'message', format('PIN salah (%s/5).', v_new_attempts)
    );
  END IF;

  IF nullif(trim(coalesce(p_selfie_url, '')), '') IS NULL THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'SELFIE_REQUIRED',
      'message', 'Selfie awal shift wajib diambil.'
    );
  END IF;

  UPDATE guards
  SET failed_pin_attempts = 0, pin_locked_at = NULL, pin_locked_until = NULL
  WHERE id = v_guard.id;

  SELECT sa.id, sa.shift_date, s.code, s.label, s.start_hour, s.end_hour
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

  UPDATE attendance
  SET logout_at = NOW()
  WHERE complex_id = v_complex_id AND logout_at IS NULL AND guard_id <> v_guard.id;

  IF EXISTS (
    SELECT 1 FROM attendance
    WHERE assignment_id = v_assignment.id AND guard_id = v_guard.id AND logout_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ALREADY_CHECKED_IN' USING HINT = 'Anda sudah masuk shift ini.';
  END IF;

  INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, selfie_url)
  VALUES (v_complex_id, v_assignment.id, v_guard.id, NOW(), p_selfie_url)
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
  VALUES (p_client_operation_id, v_complex_id, v_guard.user_id, 'guard_check_in', v_result);

  RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Emergency alerts cloud write RPCs (feeds 0009 urgent push trigger)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION trigger_emergency_alert(
  p_house_id UUID,
  p_incident_type TEXT DEFAULT 'medis'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_type TEXT := lower(COALESCE(NULLIF(trim(p_incident_type), ''), 'medis'));
  v_active_guard_id UUID;
  v_alert_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_type NOT IN ('maling', 'kebakaran', 'medis', 'lainnya') THEN
    v_type := 'lainnya';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'sekretaris'])
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT a.guard_id INTO v_active_guard_id
  FROM attendance a
  WHERE a.complex_id = v_complex_id
    AND a.logout_at IS NULL
  ORDER BY a.login_at DESC
  LIMIT 1;

  INSERT INTO emergency_alerts (
    complex_id,
    house_id,
    triggered_by,
    incident_type,
    status,
    responding_guard_id,
    responded_at
  ) VALUES (
    v_complex_id,
    p_house_id,
    v_user_id,
    v_type,
    CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END,
    v_active_guard_id,
    CASE WHEN v_active_guard_id IS NOT NULL THEN NOW() ELSE NULL END
  )
  RETURNING id INTO v_alert_id;

  RETURN jsonb_build_object(
    'alert_id', v_alert_id,
    'status', CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END
  );
END;
$$;

CREATE OR REPLACE FUNCTION resolve_emergency_alert(
  p_alert_id UUID,
  p_status TEXT,
  p_resolution_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_clean_status TEXT := lower(trim(COALESCE(p_status, '')));
  v_alert RECORD;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF v_clean_status NOT IN ('resolved', 'false_alarm_cancelled') THEN
    RAISE EXCEPTION 'INVALID_STATUS';
  END IF;

  SELECT * INTO v_alert
  FROM emergency_alerts
  WHERE id = p_alert_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ALERT_NOT_FOUND';
  END IF;

  UPDATE emergency_alerts
  SET status = v_clean_status,
      resolved_at = NOW(),
      resolution_note = NULLIF(trim(COALESCE(p_resolution_note, '')), '')
  WHERE id = v_alert.id;

  IF v_user_id IS NOT NULL THEN
    INSERT INTO audit_logs (
      complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
    ) VALUES (
      v_complex_id,
      v_user_id,
      COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengguna'),
      'emergency',
      'emergency_alerts',
      v_alert.id,
      CASE WHEN v_clean_status = 'false_alarm_cancelled'
        THEN 'Batalkan alarm darurat (salah tekan)'
        ELSE 'Selesaikan penanganan darurat'
      END,
      jsonb_build_object('status', v_alert.status),
      jsonb_build_object('status', v_clean_status, 'note', COALESCE(p_resolution_note, ''))
    );
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'alert_id', v_alert.id, 'status', v_clean_status);
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Announcements cloud write RPC (feeds 0009 push trigger)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION publish_announcement(
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_title TEXT := trim(COALESCE(p_title, ''));
  v_body TEXT := trim(COALESCE(p_body, ''));
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang dapat menerbitkan pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;

  INSERT INTO announcements (
    complex_id, title, body, is_important, published_by
  ) VALUES (
    v_complex_id, left(v_title, 160), left(v_body, 2000), COALESCE(p_is_important, FALSE), v_user_id
  )
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'announcements', 'announcements', v_id, 'Terbitkan pengumuman', jsonb_build_object('title', left(v_title, 160))
  );

  RETURN jsonb_build_object('announcement_id', v_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Resident complaint cloud write RPC (enforces anonymous monthly cap)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION submit_complaint(
  p_house_id UUID,
  p_category TEXT,
  p_description TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE,
  p_location_label TEXT DEFAULT NULL,
  p_before_photo_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := trim(COALESCE(p_category, 'umum'));
  v_anon_count INTEGER;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF COALESCE(p_is_anonymous, FALSE) THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM complaints
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND is_anonymous = TRUE
      AND date_trunc('month', created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  INSERT INTO complaints (
    complex_id,
    house_id,
    reporter_user_id,
    is_anonymous,
    category,
    description,
    location_label,
    before_photo_url,
    status
  ) VALUES (
    v_complex_id,
    p_house_id,
    v_user_id,
    COALESCE(p_is_anonymous, FALSE),
    left(v_cat, 60),
    left(v_desc, 2000),
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    NULLIF(trim(COALESCE(p_before_photo_url, '')), ''),
    'received'
  )
  RETURNING id INTO v_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, v_id, NULL, 'received', 'Laporan diterima', v_user_id
  );

  RETURN jsonb_build_object('complaint_id', v_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 8. Committee expense cloud write RPC (idempotent + atomic bank balance)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION record_expense_idempotent(
  p_client_operation_id UUID,
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT,
  p_tx_date DATE,
  p_proof_url TEXT DEFAULT NULL,
  p_linked_component_id UUID DEFAULT NULL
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
  v_acc RECORD;
  v_tx_id UUID;
  v_new_balance BIGINT;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya Ketua atau Bendahara yang dapat mencatat pengeluaran kas.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 OR length(trim(COALESCE(p_description, ''))) = 0 THEN
    RAISE EXCEPTION 'INVALID_EXPENSE';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT id, balance_idr
  INTO v_acc
  FROM bank_accounts
  WHERE id = p_bank_account_id
    AND complex_id = v_complex_id
    AND is_active = TRUE
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND';
  END IF;

  INSERT INTO transactions (
    complex_id,
    bank_account_id,
    tx_type,
    category,
    amount_idr,
    tx_date,
    description,
    proof_url,
    linked_component_id,
    requires_second_approval,
    input_by
  ) VALUES (
    v_complex_id,
    v_acc.id,
    'expense',
    left(trim(COALESCE(p_category, 'Operasional')), 80),
    p_amount_idr,
    COALESCE(p_tx_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date),
    left(trim(p_description), 500),
    NULLIF(trim(COALESCE(p_proof_url, '')), ''),
    p_linked_component_id,
    p_amount_idr >= 1000000,
    v_user_id
  )
  RETURNING id INTO v_tx_id;

  v_new_balance := v_acc.balance_idr - p_amount_idr;
  UPDATE bank_accounts
  SET balance_idr = v_new_balance
  WHERE id = v_acc.id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'transactions',
    'transactions',
    v_tx_id,
    'Input pengeluaran kas',
    jsonb_build_object('balance_idr', v_acc.balance_idr),
    jsonb_build_object('balance_idr', v_new_balance, 'amount_idr', p_amount_idr, 'description', left(trim(p_description), 160))
  );

  v_result := jsonb_build_object(
    'transaction_id', v_tx_id,
    'new_balance_idr', v_new_balance
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'record_expense', v_result
  );

  RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- 9. Grants
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION app.is_revoked_pos_device() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.is_revoked_pos_device() TO authenticated;

REVOKE ALL ON FUNCTION revoke_pos_device(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION revoke_pos_device(UUID) TO authenticated;

REVOKE ALL ON FUNCTION get_my_session_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_my_session_profile() TO authenticated;

REVOKE ALL ON FUNCTION guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO authenticated;

REVOKE ALL ON FUNCTION trigger_emergency_alert(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION trigger_emergency_alert(UUID, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION resolve_emergency_alert(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION resolve_emergency_alert(UUID, TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION publish_announcement(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION publish_announcement(TEXT, TEXT, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION record_expense_idempotent(UUID, UUID, TEXT, BIGINT, TEXT, DATE, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION record_expense_idempotent(UUID, UUID, TEXT, BIGINT, TEXT, DATE, TEXT, UUID) TO authenticated;
