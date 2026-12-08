-- 0008_rls_hardening_rpcs_and_indexes.sql
-- F1.4 (Idempotent RPCs), F1.5 (Complete RLS across all tables & role separation),
-- F1.6 (Composite indexes), F3.1-F3.2 (POS QR pairing + server-verified guard check-in),
-- F5.1-F5.2 (Private Storage buckets + path-prefix RLS).

-- ---------------------------------------------------------------------------
-- 1. Role & session helper functions
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.is_pos_device(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1 FROM pos_devices
    WHERE complex_id = p_complex_id
      AND firebase_anon_sub = app.current_sub()
      AND is_active = TRUE
  );
$$;

CREATE OR REPLACE FUNCTION app.is_guard_session(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.is_pos_device(p_complex_id)
    OR EXISTS (
      SELECT 1 FROM users
      WHERE complex_id = p_complex_id
        AND auth_uid = app.current_sub()
        AND primary_role = 'satpam'
        AND is_active = TRUE
    );
$$;

CREATE OR REPLACE FUNCTION app.is_approved_resident(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1 FROM users
    WHERE complex_id = p_complex_id
      AND auth_uid = app.current_sub()
      AND primary_role = 'warga'
      AND is_approved = TRUE
      AND is_active = TRUE
  );
$$;

GRANT EXECUTE ON FUNCTION app.is_pos_device(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.is_guard_session(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.is_approved_resident(UUID) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Enable RLS on ALL remaining public tables (F1.5 complete coverage)
-- ---------------------------------------------------------------------------

ALTER TABLE committee_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE committee_terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE sync_queue_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE opening_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE handovers ENABLE ROW LEVEL SECURITY;
ALTER TABLE shifts ENABLE ROW LEVEL SECURITY;
ALTER TABLE leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE checkpoints ENABLE ROW LEVEL SECURITY;
ALTER TABLE extra_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE point_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE complaint_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE emergency_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE links ENABLE ROW LEVEL SECURITY;
ALTER TABLE announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE announcement_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE guests ENABLE ROW LEVEL SECURITY;
ALTER TABLE guest_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE vehicles ENABLE ROW LEVEL SECURITY;
ALTER TABLE guard_logbook ENABLE ROW LEVEL SECURITY;
ALTER TABLE packages ENABLE ROW LEVEL SECURITY;
ALTER TABLE reminder_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE data_exports ENABLE ROW LEVEL SECURITY;
ALTER TABLE push_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE pos_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE device_pairing_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_errors ENABLE ROW LEVEL SECURITY;
ALTER TABLE job_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE complex_directory ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- 3. Harden existing policies & add missing policies (zero write for pemeriksa_kas;
--    POS/satpam isolated from finances & hidden 20% deduction cap)
-- ---------------------------------------------------------------------------

-- Complexes: members & paired POS can read their active complex; only ketua updates.
DROP POLICY IF EXISTS rls_complexes_read ON complexes;
CREATE POLICY rls_complexes_read ON complexes
FOR SELECT USING (id = current_user_complex_id());

DROP POLICY IF EXISTS rls_complexes_update ON complexes;
CREATE POLICY rls_complexes_update ON complexes
FOR UPDATE USING (has_committee_role(id, ARRAY['ketua']));

-- Users: members can read basic roster in their complex; POS can read guard & committee names.
DROP POLICY IF EXISTS rls_users_read ON users;
CREATE POLICY rls_users_read ON users
FOR SELECT USING (complex_id = current_user_complex_id());

-- House members: residents & committee/auditor can read; only ketua/bendahara/sekretaris manage.
DROP POLICY IF EXISTS rls_house_members_read ON house_members;
CREATE POLICY rls_house_members_read ON house_members
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND NOT app.is_pos_device(complex_id)
);

-- Committee roles & terms: readable in complex, writable only by ketua.
DROP POLICY IF EXISTS rls_committee_roles_read ON committee_roles;
CREATE POLICY rls_committee_roles_read ON committee_roles
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_committee_terms_read ON committee_terms;
CREATE POLICY rls_committee_terms_read ON committee_terms
FOR SELECT USING (complex_id = current_user_complex_id());

-- Configurations: ensure guards & POS NEVER see `is_internal_only = TRUE` (20% cap).
DROP POLICY IF EXISTS rls_configurations_read ON configurations;
CREATE POLICY rls_configurations_read ON configurations
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    is_internal_only = FALSE
    OR (
      NOT app.is_guard_session(complex_id)
      AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
    )
  )
);

DROP POLICY IF EXISTS rls_configurations_write ON configurations;
CREATE POLICY rls_configurations_write ON configurations
FOR ALL USING (has_committee_role(complex_id, ARRAY['ketua', 'bendahara']))
WITH CHECK (has_committee_role(complex_id, ARRAY['ketua', 'bendahara']));

-- Financial tables: strictly hidden from POS/guards; pemeriksa_kas is READ-ONLY.
DROP POLICY IF EXISTS rls_bank_accounts_read ON bank_accounts;
CREATE POLICY rls_bank_accounts_read ON bank_accounts
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_approved_resident(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']))
);

DROP POLICY IF EXISTS rls_fee_components_read ON fee_components;
CREATE POLICY rls_fee_components_read ON fee_components
FOR SELECT USING (complex_id = current_user_complex_id() AND NOT app.is_pos_device(complex_id));

DROP POLICY IF EXISTS rls_fee_rates_read ON fee_rates;
CREATE POLICY rls_fee_rates_read ON fee_rates
FOR SELECT USING (complex_id = current_user_complex_id() AND NOT app.is_pos_device(complex_id));

DROP POLICY IF EXISTS rls_house_fee_rules_read ON house_fee_rules;
CREATE POLICY rls_house_fee_rules_read ON house_fee_rules
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_approved_resident(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'pemeriksa_kas']))
);

DROP POLICY IF EXISTS rls_transactions_read ON transactions;
CREATE POLICY rls_transactions_read ON transactions
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND NOT app.is_guard_session(complex_id)
);

DROP POLICY IF EXISTS rls_opening_balances_read ON opening_balances;
CREATE POLICY rls_opening_balances_read ON opening_balances
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND NOT app.is_guard_session(complex_id)
);

DROP POLICY IF EXISTS rls_account_transfers_read ON account_transfers;
CREATE POLICY rls_account_transfers_read ON account_transfers
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND NOT app.is_guard_session(complex_id)
);

DROP POLICY IF EXISTS rls_handovers_read ON handovers;
CREATE POLICY rls_handovers_read ON handovers
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'sekretaris', 'pemeriksa_kas'])
);

-- Guard & patrol tables
DROP POLICY IF EXISTS rls_guards_read ON guards;
CREATE POLICY rls_guards_read ON guards
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_guard_rates_read ON guard_rates;
CREATE POLICY rls_guard_rates_read ON guard_rates
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
);

DROP POLICY IF EXISTS rls_shifts_read ON shifts;
CREATE POLICY rls_shifts_read ON shifts
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_shift_assignments_read ON shift_assignments;
CREATE POLICY rls_shift_assignments_read ON shift_assignments
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_shift_offers_read ON shift_offers;
CREATE POLICY rls_shift_offers_read ON shift_offers
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_shift_swaps_read ON shift_swaps;
CREATE POLICY rls_shift_swaps_read ON shift_swaps
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_attendance_read ON attendance;
CREATE POLICY rls_attendance_read ON attendance
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_leave_requests_read ON leave_requests;
CREATE POLICY rls_leave_requests_read ON leave_requests
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_checkpoints_read ON checkpoints;
CREATE POLICY rls_checkpoints_read ON checkpoints
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_patrol_rounds_read ON patrol_rounds;
CREATE POLICY rls_patrol_rounds_read ON patrol_rounds
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_patrol_photos_read ON patrol_photos;
CREATE POLICY rls_patrol_photos_read ON patrol_photos
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan', 'pemeriksa_kas']))
);

DROP POLICY IF EXISTS rls_extra_activities_read ON extra_activities;
CREATE POLICY rls_extra_activities_read ON extra_activities
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'pemeriksa_kas']))
);

DROP POLICY IF EXISTS rls_point_ledger_read ON point_ledger;
CREATE POLICY rls_point_ledger_read ON point_ledger
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (SELECT 1 FROM guards g WHERE g.id = point_ledger.guard_id AND g.user_id = current_app_user_id())
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

DROP POLICY IF EXISTS rls_cash_advances_read ON cash_advances;
CREATE POLICY rls_cash_advances_read ON cash_advances
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (SELECT 1 FROM guards g WHERE g.id = cash_advances.guard_id AND g.user_id = current_app_user_id())
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

DROP POLICY IF EXISTS rls_ratings_read ON ratings;
CREATE POLICY rls_ratings_read ON ratings
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    rater_user_id = current_app_user_id()
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

-- Operational & community tables
DROP POLICY IF EXISTS rls_complaint_history_read ON complaint_history;
CREATE POLICY rls_complaint_history_read ON complaint_history
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_emergency_alerts_read ON emergency_alerts;
CREATE POLICY rls_emergency_alerts_read ON emergency_alerts
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_links_read ON links;
CREATE POLICY rls_links_read ON links
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_announcements_read ON announcements;
CREATE POLICY rls_announcements_read ON announcements
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_announcement_reads_read ON announcement_reads;
CREATE POLICY rls_announcement_reads_read ON announcement_reads
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_guests_read ON guests;
CREATE POLICY rls_guests_read ON guests
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_guest_visits_read ON guest_visits;
CREATE POLICY rls_guest_visits_read ON guest_visits
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = guest_visits.target_house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_vehicles_read ON vehicles;
CREATE POLICY rls_vehicles_read ON vehicles
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan', 'sekretaris'])
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = vehicles.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_guard_logbook_read ON guard_logbook;
CREATE POLICY rls_guard_logbook_read ON guard_logbook
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR (app.is_guard_session(complex_id) AND entry_type <> 'confidential')
  )
);

DROP POLICY IF EXISTS rls_packages_read ON packages;
CREATE POLICY rls_packages_read ON packages
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = packages.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_reminder_logs_read ON reminder_logs;
CREATE POLICY rls_reminder_logs_read ON reminder_logs
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'sekretaris', 'pemeriksa_kas'])
);

DROP POLICY IF EXISTS rls_data_exports_read ON data_exports;
CREATE POLICY rls_data_exports_read ON data_exports
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'pemeriksa_kas'])
);

DROP POLICY IF EXISTS rls_devices_read ON devices;
CREATE POLICY rls_devices_read ON devices
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_sync_queue_receipts_read ON sync_queue_receipts;
CREATE POLICY rls_sync_queue_receipts_read ON sync_queue_receipts
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan']))
);

DROP POLICY IF EXISTS rls_push_tokens_self ON push_tokens;
CREATE POLICY rls_push_tokens_self ON push_tokens
FOR ALL USING (auth_sub = app.current_sub())
WITH CHECK (auth_sub = app.current_sub() AND complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_notification_outbox_committee ON notification_outbox;
CREATE POLICY rls_notification_outbox_committee ON notification_outbox
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara'])
);

DROP POLICY IF EXISTS rls_pos_devices_read ON pos_devices;
CREATE POLICY rls_pos_devices_read ON pos_devices
FOR SELECT USING (
  firebase_anon_sub = app.current_sub()
  OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
);

DROP POLICY IF EXISTS rls_device_pairing_codes_read ON device_pairing_codes;
CREATE POLICY rls_device_pairing_codes_read ON device_pairing_codes
FOR SELECT USING (
  has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
);

DROP POLICY IF EXISTS rls_client_errors_insert ON client_errors;
CREATE POLICY rls_client_errors_insert ON client_errors
FOR INSERT WITH CHECK (auth_sub = app.current_sub());

DROP POLICY IF EXISTS rls_client_errors_read ON client_errors;
CREATE POLICY rls_client_errors_read ON client_errors
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan'])
);

DROP POLICY IF EXISTS rls_job_runs_read ON job_runs;
CREATE POLICY rls_job_runs_read ON job_runs
FOR SELECT USING (
  has_committee_role(current_user_complex_id(), ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
);

DROP POLICY IF EXISTS rls_complex_directory_read ON complex_directory;
CREATE POLICY rls_complex_directory_read ON complex_directory
FOR SELECT USING (is_active = TRUE);

-- ---------------------------------------------------------------------------
-- 4. F3.1 + F3.2 + F1.4: POS QR Pairing, Guard Check-in, & Idempotent Write RPCs
-- ---------------------------------------------------------------------------

-- Pengurus creates a 10-minute one-time QR pairing code for HP pos.
CREATE OR REPLACE FUNCTION create_pos_pairing_code()
RETURNS TABLE (code TEXT, expires_at TIMESTAMPTZ)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
  v_expires TIMESTAMPTZ := NOW() + INTERVAL '10 minutes';
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa memasangkan HP pos.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM device_pairing_codes WHERE device_pairing_codes.code = v_code);
  END LOOP;
  INSERT INTO device_pairing_codes (complex_id, code, created_by, expires_at)
  VALUES (v_complex_id, v_code, current_app_user_id(), v_expires);
  RETURN QUERY SELECT v_code, v_expires;
END;
$$;

-- HP pos (signed in via Firebase Anonymous Auth) pairs itself using the QR code.
CREATE OR REPLACE FUNCTION pair_pos_device(
  p_code TEXT,
  p_device_fingerprint TEXT,
  p_label TEXT DEFAULT 'HP Pos'
)
RETURNS TABLE (pos_device_id UUID, complex_id UUID, complex_name TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_pair device_pairing_codes%ROWTYPE;
  v_device_id UUID;
  v_pos_id UUID;
  v_name TEXT;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_pair FROM device_pairing_codes
  WHERE code = upper(trim(p_code))
  FOR UPDATE;
  IF NOT FOUND OR v_pair.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_INVALID' USING HINT = 'Kode QR tidak dikenal.';
  END IF;
  IF v_pair.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_USED' USING HINT = 'Kode QR sudah digunakan. Buat kode baru dari HP pengurus.';
  END IF;
  IF v_pair.expires_at < NOW() THEN
    RAISE EXCEPTION 'PAIR_CODE_EXPIRED' USING HINT = 'Kode QR sudah kedaluwarsa (10 menit). Buat kode baru.';
  END IF;

  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by, is_active)
  VALUES (v_pair.complex_id, coalesce(nullif(trim(p_label), ''), 'HP Pos'), p_device_fingerprint, TRUE, v_pair.created_by, TRUE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, user_id = NULL, is_active = TRUE, approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_device_id;

  INSERT INTO pos_devices (complex_id, device_id, firebase_anon_sub, label, paired_by, is_active)
  VALUES (v_pair.complex_id, v_device_id, v_sub, coalesce(nullif(trim(p_label), ''), 'HP Pos'), v_pair.created_by, TRUE)
  ON CONFLICT (firebase_anon_sub)
  DO UPDATE SET complex_id = EXCLUDED.complex_id, device_id = EXCLUDED.device_id, is_active = TRUE, last_seen_at = NOW()
  RETURNING id INTO v_pos_id;

  UPDATE device_pairing_codes
  SET used_by_sub = v_sub, used_at = NOW()
  WHERE id = v_pair.id;

  SELECT name INTO v_name FROM complexes WHERE id = v_pair.complex_id;

  RETURN QUERY SELECT v_pos_id, v_pair.complex_id, v_name;
END;
$$;

-- Server-verified guard check-in (F3.2 + F1.4 idempotency):
--   1. Deduplicates repeat offline retries via `p_client_operation_id`.
--   2. Verifies bcrypt PIN hash; locks account after 5 failed attempts.
--   3. Enforces 1 active guard per post & 30-minute early check-in window.
--   4. Enqueues "Shift Anda dimulai" push notification with "Bukan saya" metadata.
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
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  -- Idempotency check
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

  -- Reset failed attempts on valid PIN
  UPDATE guards
  SET failed_pin_attempts = 0, pin_locked_at = NULL, pin_locked_until = NULL
  WHERE id = v_guard.id;

  -- Find eligible published shift assignment (earliest 30 minutes before shift start)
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

  -- Close any prior active shift on this complex (1 post = 1 active guard at a time)
  UPDATE attendance
  SET logout_at = NOW()
  WHERE complex_id = v_complex_id AND logout_at IS NULL AND guard_id <> v_guard.id;

  -- Prevent duplicate active attendance for the same guard & assignment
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

  -- Enqueue "Shift Anda dimulai" notification with "Bukan saya" action payload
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

-- Coordinator resets a locked/forgotten guard PIN (F3.7).
CREATE OR REPLACE FUNCTION reset_guard_pin(p_guard_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_new_pin TEXT := app.generate_safe_pin();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa mereset PIN satpam.';
  END IF;

  UPDATE guards
  SET pin_hash = crypt(v_new_pin, gen_salt('bf')),
      failed_pin_attempts = 0,
      pin_locked_at = NULL,
      pin_locked_until = NULL,
      pin_updated_at = NOW()
  WHERE id = p_guard_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND';
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (
    v_complex_id,
    current_app_user_id(),
    COALESCE((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Pengurus'),
    'satpam',
    'Reset PIN satpam',
    'guards',
    p_guard_id
  );

  RETURN v_new_pin;
END;
$$;

-- Idempotent patrol photo upload (F1.4 + offline queue safe)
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
  p_is_offline_queued BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_existing JSONB;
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

  IF EXISTS (
    SELECT 1 FROM patrol_photos
    WHERE complex_id = v_complex_id AND round_id = p_round_id AND photo_sha256 = p_photo_sha256
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PATROL_PHOTO' USING HINT = 'Foto yang sama tidak dapat diunggah dua kali pada ronde ini.';
  END IF;

  INSERT INTO patrol_photos (
    complex_id, round_id, checkpoint_id, guard_id, client_operation_id,
    photo_url, photo_sha256, photo_dhash, latitude, longitude,
    gps_accuracy_meters, is_mock_location, device_uptime_ms,
    client_captured_at, server_received_at, is_offline_queued,
    is_flagged, flag_reason
  ) VALUES (
    v_complex_id, p_round_id, p_checkpoint_id, p_guard_id, p_client_operation_id,
    p_photo_url, p_photo_sha256, p_photo_dhash, p_latitude, p_longitude,
    p_gps_accuracy_meters, p_is_mock_location, p_device_uptime_ms,
    p_client_captured_at, NOW(), p_is_offline_queued,
    v_flagged, v_flag_reason
  )
  RETURNING id INTO v_photo_id;

  v_result := jsonb_build_object(
    'photo_id', v_photo_id,
    'server_received_at', NOW(),
    'is_flagged', v_flagged
  );

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, 'submit_patrol_photo', p_client_captured_at, v_result);

  RETURN v_result;
END;
$$;

-- Idempotent payment verification wrapper enforcing current authenticated committee user + push outbox.
CREATE OR REPLACE FUNCTION verify_payment_idempotent(
  p_payment_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_verifier_id UUID := current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_res RECORD;
  v_result JSONB;
BEGIN
  IF v_verifier_id IS NULL OR NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau bendahara yang bisa memverifikasi pembayaran.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_pay FROM payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;

  SELECT * INTO v_res FROM verify_payment_atomic(p_payment_id, v_verifier_id, p_approve, p_rejection_reason);

  IF v_res.success THEN
    INSERT INTO notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload
    ) VALUES (
      v_complex_id,
      v_pay.submitted_by,
      'iuran',
      CASE WHEN p_approve THEN 'Pembayaran iuran diterima' ELSE 'Pembayaran iuran ditolak' END,
      CASE WHEN p_approve
        THEN 'Terima kasih! Bukti transfer Anda telah diverifikasi dan kuitansi digital tersedia.'
        ELSE format('Bukti transfer ditolak: %s. Anda dapat mengajukan sanggah atau unggah ulang.', coalesce(p_rejection_reason, 'Bukti tidak sesuai mutasi'))
      END,
      jsonb_build_object('type', 'payment_verified', 'payment_id', p_payment_id, 'approved', p_approve)
    );
  END IF;

  v_result := jsonb_build_object('success', v_res.success, 'message', v_res.message);

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'verify_payment', v_result);

  RETURN v_result;
END;
$$;

-- Upsert & delete FCM push token
CREATE OR REPLACE FUNCTION upsert_push_token(p_token TEXT, p_platform TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_sub IS NULL OR v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  INSERT INTO push_tokens (complex_id, user_id, auth_sub, token, platform, last_seen_at)
  VALUES (v_complex_id, current_app_user_id(), v_sub, trim(p_token), p_platform, NOW())
  ON CONFLICT (token)
  DO UPDATE SET
    complex_id = EXCLUDED.complex_id,
    user_id = EXCLUDED.user_id,
    auth_sub = EXCLUDED.auth_sub,
    platform = EXCLUDED.platform,
    last_seen_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION delete_push_token(p_token TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  DELETE FROM push_tokens WHERE token = trim(p_token) AND auth_sub = app.current_sub();
$$;

-- DB usage telemetry for `quota-check` Edge Function & P29 System Health
CREATE OR REPLACE FUNCTION get_system_capacity_metrics()
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT jsonb_build_object(
    'db_size_bytes', pg_database_size(current_database()),
    'db_free_limit_bytes', 524288000,
    'complex_count', (SELECT count(*) FROM complexes),
    'active_users_count', (SELECT count(*) FROM users WHERE is_active = TRUE),
    'pending_notifications', (SELECT count(*) FROM notification_outbox WHERE status = 'pending'),
    'patrol_photos_unarchived', (SELECT count(*) FROM patrol_photos WHERE deleted_from_storage_at IS NULL),
    'measured_at', NOW()
  );
$$;

REVOKE ALL ON FUNCTION create_pos_pairing_code() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION pair_pos_device(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION reset_guard_pin(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION submit_patrol_photo_idempotent(UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION verify_payment_idempotent(UUID, BOOLEAN, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION upsert_push_token(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION delete_push_token(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION get_system_capacity_metrics() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION create_pos_pairing_code() TO authenticated;
GRANT EXECUTE ON FUNCTION pair_pos_device(TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION reset_guard_pin(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION submit_patrol_photo_idempotent(UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION verify_payment_idempotent(UUID, BOOLEAN, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION upsert_push_token(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION delete_push_token(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION get_system_capacity_metrics() TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. F1.6: Composite performance indexes for home, billing, patrol, & outbox
-- ---------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_payments_complex_house_status ON payments(complex_id, house_id, status);
CREATE INDEX IF NOT EXISTS idx_shift_assignments_complex_date_guard ON shift_assignments(complex_id, shift_date, guard_id);
CREATE INDEX IF NOT EXISTS idx_attendance_active_shift ON attendance(complex_id, login_at DESC) WHERE logout_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_patrol_rounds_due ON patrol_rounds(complex_id, status, tolerance_end);
CREATE INDEX IF NOT EXISTS idx_patrol_photos_archive_queue ON patrol_photos(server_received_at) WHERE deleted_from_storage_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_notification_outbox_pending ON notification_outbox(status, created_at) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_push_tokens_complex_user ON push_tokens(complex_id, user_id);
CREATE INDEX IF NOT EXISTS idx_job_runs_name_started ON job_runs(job_name, started_at DESC);

-- ---------------------------------------------------------------------------
-- 6. F5.1 & F5.2: Private Storage buckets & `{complex_id}/` prefix RLS
-- ---------------------------------------------------------------------------

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'storage' AND table_name = 'buckets') THEN
    INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    VALUES
      ('patrol-photos', 'patrol-photos', FALSE, 524288, ARRAY['image/jpeg', 'image/webp']),
      ('selfies', 'selfies', FALSE, 524288, ARRAY['image/jpeg', 'image/webp']),
      ('payment-proofs', 'payment-proofs', FALSE, 1048576, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('expense-receipts', 'expense-receipts', FALSE, 1048576, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('complaints', 'complaints', FALSE, 1048576, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('avatars', 'avatars', FALSE, 524288, ARRAY['image/jpeg', 'image/png', 'image/webp'])
    ON CONFLICT (id) DO NOTHING;
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'storage' AND table_name = 'objects') THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_read ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_read ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          bucket_id <> ''payment-proofs''
          OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'', ''pemeriksa_kas''])
          OR split_part(name, ''/'', 2) = current_app_user_id()::text
        )
      )
    ';

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (app.is_guard_session(current_user_complex_id()) OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''koordinator_keamanan''])))
          OR (bucket_id = ''payment-proofs'' AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          OR (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
          OR (bucket_id IN (''complaints'', ''avatars'') AND current_app_user_id() IS NOT NULL)
        )
      )
    ';
  END IF;
END $$;

INSERT INTO schema_migrations (version, description)
VALUES ('0008', 'Full RLS hardening across all tables, POS QR pairing, idempotent RPCs, indexes, and Storage RLS')
ON CONFLICT (version) DO NOTHING;
