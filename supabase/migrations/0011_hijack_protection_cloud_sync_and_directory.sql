-- 0011_hijack_protection_cloud_sync_and_directory.sql
-- F3.7 + F4.3–F4.9 + F5.8:
--   1. `get_my_session_profile()`: Hydrates authenticated resident/committee/guard or paired POS
--      session context without any embedded demo fallback.
--   2. `report_unauthorized_shift_checkin(...)`: "Bukan saya" shift hijack protection — immediately
--      terminates the disputed attendance, locks the guard PIN, writes an immutable audit log,
--      and dispatches urgent alerts to security coordinators and chairperson.
--   3. `submit_payment_idempotent(...)`: Offline-queue-safe, receipt-deduplicated citizen payment
--      submission with automatic bill `pending_verification` transition & duplicate hash flagging.
--   4. `lookup_complex_server(...)`: Multi-server complex directory lookup by `join_code` (F5.8).

-- ---------------------------------------------------------------------------
-- 1. Session profile hydration RPC (F4.3–F4.7)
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
-- 2. F3.7: "Bukan saya" unauthorized shift check-in report & instant PIN lock
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION report_unauthorized_shift_checkin(
  p_attendance_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard RECORD;
  v_att RECORD;
  v_guard_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan akun pribadi satpam untuk menyanggah shift.';
  END IF;

  SELECT id, user_id
  INTO v_guard
  FROM guards
  WHERE complex_id = v_complex_id
    AND user_id = v_user_id
    AND is_active = TRUE
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya akun satpam pemilik PIN yang dapat menekan Bukan saya.';
  END IF;

  SELECT full_name INTO v_guard_name FROM users WHERE id = v_user_id;

  SELECT id, assignment_id, login_at, logout_at
  INTO v_att
  FROM attendance
  WHERE complex_id = v_complex_id
    AND guard_id = v_guard.id
    AND (p_attendance_id IS NULL OR id = p_attendance_id)
  ORDER BY login_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ACTIVE_ATTENDANCE' USING HINT = 'Tidak ditemukan catatan masuk shift untuk disanggah.';
  END IF;

  -- Terminate disputed shift immediately and stamp hijack timestamp
  UPDATE attendance
  SET hijack_reported_at = COALESCE(hijack_reported_at, NOW()),
      logout_at = COALESCE(logout_at, NOW())
  WHERE id = v_att.id;

  -- Lock the guard PIN immediately until security coordinator resets it
  UPDATE guards
  SET failed_pin_attempts = 5,
      pin_locked_at = NOW(),
      pin_locked_until = NOW() + INTERVAL '365 days',
      pin_updated_at = NOW()
  WHERE id = v_guard.id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE(v_guard_name, 'Satpam'),
    'satpam',
    'Sanggah masuk shift (Bukan saya) & kunci PIN',
    'attendance',
    v_att.id,
    'Satpam menekan Bukan saya pada notifikasi/layar shift aktif'
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload
  ) VALUES
  (
    v_complex_id,
    'koordinator_keamanan',
    'darurat',
    'PERINGATAN: Sanggahan Shift Satpam',
    format('%s melaporkan "Bukan saya" pada login shift. PIN otomatis dikunci, mohon cek pos segera.', COALESCE(v_guard_name, 'Satpam')),
    jsonb_build_object(
      'type', 'shift_hijack_reported',
      'attendance_id', v_att.id,
      'guard_id', v_guard.id
    )
  ),
  (
    v_complex_id,
    'ketua',
    'darurat',
    'PERINGATAN: Sanggahan Shift Satpam',
    format('%s melaporkan "Bukan saya" pada login shift. PIN otomatis dikunci.', COALESCE(v_guard_name, 'Satpam')),
    jsonb_build_object(
      'type', 'shift_hijack_reported',
      'attendance_id', v_att.id,
      'guard_id', v_guard.id
    )
  );

  RETURN jsonb_build_object(
    'ok', TRUE,
    'attendance_id', v_att.id,
    'guard_id', v_guard.id,
    'pin_locked', TRUE,
    'reported_at', NOW()
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. F4.4 & F4.9: Idempotent citizen payment submission RPC
-- ---------------------------------------------------------------------------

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
  v_house RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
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
    v_is_duplicate_hash,
    v_suspicious_reason,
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
    'is_flagged_suspicious', v_is_duplicate_hash
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result
  );

  RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. F5.8: Multi-server complex directory lookup by join code
-- ---------------------------------------------------------------------------

ALTER TABLE complex_directory
  ADD COLUMN IF NOT EXISTS complex_id UUID REFERENCES complexes(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS is_dedicated_server BOOLEAN NOT NULL DEFAULT FALSE;

CREATE OR REPLACE FUNCTION lookup_complex_server(p_join_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_code TEXT := upper(trim(coalesce(p_join_code, '')));
  v_dir RECORD;
  v_local RECORD;
BEGIN
  IF v_code = '' THEN
    RETURN jsonb_build_object('found', FALSE);
  END IF;

  SELECT join_code, complex_id, complex_name, supabase_url, supabase_publishable_key, is_dedicated_server
  INTO v_dir
  FROM complex_directory
  WHERE join_code = v_code
    AND is_active = TRUE
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'found', TRUE,
      'join_code', v_dir.join_code,
      'complex_id', v_dir.complex_id,
      'complex_name', v_dir.complex_name,
      'supabase_url', v_dir.supabase_url,
      'supabase_publishable_key', v_dir.supabase_publishable_key,
      'is_dedicated_server', v_dir.is_dedicated_server
    );
  END IF;

  SELECT id, name, join_code
  INTO v_local
  FROM complexes
  WHERE join_code = v_code
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'found', TRUE,
      'join_code', v_local.join_code,
      'complex_id', v_local.id,
      'complex_name', v_local.name,
      'supabase_url', '',
      'supabase_publishable_key', '',
      'is_dedicated_server', FALSE
    );
  END IF;

  RETURN jsonb_build_object('found', FALSE);
END;
$$;

GRANT EXECUTE ON FUNCTION get_my_session_profile() TO authenticated;
GRANT EXECUTE ON FUNCTION report_unauthorized_shift_checkin(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION submit_payment_idempotent(
  UUID, UUID, UUID, DATE[], BIGINT, INTEGER, BIGINT, TEXT, TEXT, TEXT, TEXT, BIGINT, DATE, TEXT, TIMESTAMPTZ
) TO authenticated;
GRANT EXECUTE ON FUNCTION lookup_complex_server(TEXT) TO anon, authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0011', 'Session profile hydration, Bukan saya shift hijack lock, idempotent payment RPC, and complex directory lookup')
ON CONFLICT (version) DO NOTHING;
