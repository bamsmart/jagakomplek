-- =============================================================================
-- Jaga Komplek — Migration 0009: Push Outbox Triggers, Scheduled Jobs (pg_cron),
-- UU PDP Account Anonymization, & Client Error Logging (F6.5, F7.1–F7.7, F10.8, F10.10)
--
-- IMPORTANT: Zero `auth.uid()` usage — uses `app.current_sub()` exclusively.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Notification outbox triggers (F6.5 & F3.7)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION trg_outbox_on_payment_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_holder UUID;
BEGIN
  SELECT holder_user_id INTO v_holder
  FROM bank_accounts
  WHERE id = NEW.bank_account_id;

  IF v_holder IS NOT NULL THEN
    INSERT INTO notification_outbox (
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
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_payments_outbox_insert ON payments;
CREATE TRIGGER trg_payments_outbox_insert
AFTER INSERT ON payments
FOR EACH ROW
EXECUTE FUNCTION trg_outbox_on_payment_submitted();

CREATE OR REPLACE FUNCTION trg_outbox_on_emergency_alert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  -- Notify all active committee members & guards in the same complex immediately.
  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT DISTINCT u.complex_id, u.id, 'darurat',
    'ALARM DARURAT KOMPLEK',
    CASE
      WHEN NEW.incident_type IS NOT NULL THEN 'Darurat (' || NEW.incident_type || '). Segera cek lokasi!'
      ELSE 'Warga menekan tombol darurat. Segera cek lokasi!'
    END,
    jsonb_build_object('type', 'emergency', 'channel', 'darurat', 'alert_id', NEW.id)
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND (
      u.primary_role = 'satpam'
      OR EXISTS (
        SELECT 1 FROM committee_terms ct
        WHERE ct.user_id = u.id AND ct.complex_id = NEW.complex_id AND ct.end_date IS NULL
      )
    );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_emergency_alerts_outbox ON emergency_alerts;
CREATE TRIGGER trg_emergency_alerts_outbox
AFTER INSERT ON emergency_alerts
FOR EACH ROW
EXECUTE FUNCTION trg_outbox_on_emergency_alert();

CREATE OR REPLACE FUNCTION trg_outbox_on_announcement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    NEW.title,
    left(NEW.body, 140),
    jsonb_build_object('type', 'announcement', 'announcement_id', NEW.id)
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.id <> coalesce(NEW.published_by, '00000000-0000-0000-0000-000000000000'::uuid);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_announcements_outbox ON announcements;
CREATE TRIGGER trg_announcements_outbox
AFTER INSERT ON announcements
FOR EACH ROW
EXECUTE FUNCTION trg_outbox_on_announcement();

CREATE OR REPLACE FUNCTION trg_outbox_on_guard_shift_started()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_guard_user UUID;
BEGIN
  SELECT user_id INTO v_guard_user FROM guards WHERE id = NEW.guard_id;
  IF v_guard_user IS NOT NULL THEN
    INSERT INTO notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload
    ) VALUES (
      NEW.complex_id,
      v_guard_user,
      'jadwal',
      'Shift Anda dimulai',
      'Masuk shift tercatat di pos. Jika bukan Anda, segera ketuk "Bukan saya" atau hubungi koordinator.',
      jsonb_build_object('type', 'shift_started', 'attendance_id', NEW.id, 'action', 'not_me')
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_attendance_shift_started_outbox ON attendance;
CREATE TRIGGER trg_attendance_shift_started_outbox
AFTER INSERT ON attendance
FOR EACH ROW
EXECUTE FUNCTION trg_outbox_on_guard_shift_started();

-- ---------------------------------------------------------------------------
-- 2. Scheduled SQL job functions (idempotent, logged to `job_runs` — F7.2–F7.7)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION job_generate_monthly_bills(
  p_target_month DATE DEFAULT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
BEGIN
  WITH active_rates AS (
    SELECT DISTINCT ON (fr.complex_id, fr.component_id)
      fr.complex_id,
      fr.component_id,
      fr.amount_idr,
      fc.name AS component_name
    FROM fee_rates fr
    JOIN fee_components fc ON fc.id = fr.component_id
    WHERE fr.effective_month <= p_target_month
      AND fc.is_routine = TRUE
      AND fc.is_active = TRUE
    ORDER BY fr.complex_id, fr.component_id, fr.effective_month DESC
  ),
  inserted_rows AS (
    INSERT INTO bills (
      complex_id, house_id, billing_month, component_id, item_label, amount_idr, status
    )
    SELECT
      h.complex_id,
      h.id,
      p_target_month,
      ar.component_id,
      ar.component_name,
      ar.amount_idr,
      'unpaid'
    FROM houses h
    JOIN active_rates ar ON ar.complex_id = h.complex_id
    WHERE h.status IN ('occupied', 'rented')
      AND ar.amount_idr > 0
      AND NOT EXISTS (
        SELECT 1 FROM bills b
        WHERE b.house_id = h.id
          AND b.component_id = ar.component_id
          AND b.billing_month = p_target_month
      )
    RETURNING 1
  )
  SELECT count(*) INTO v_inserted FROM inserted_rows;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'generate_monthly_bills',
    'success',
    jsonb_build_object('billing_month', p_target_month, 'bills_created', v_inserted),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object('billing_month', p_target_month, 'bills_created', v_inserted);
END;
$$;

CREATE OR REPLACE FUNCTION job_check_patrol_and_late_guards()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_missed INTEGER := 0;
  v_late INTEGER := 0;
BEGIN
  -- 1) Mark expired open rounds past tolerance window as missed & alert coordinator.
  WITH expired_rounds AS (
    UPDATE patrol_rounds pr
    SET status = 'missed'
    WHERE pr.status = 'open'
      AND pr.window_end + INTERVAL '15 minutes' < NOW()
    RETURNING pr.id, pr.complex_id, pr.guard_id, pr.round_number
  ),
  notified_missed AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT er.complex_id, ct.user_id, 'patroli',
      format('Ronde %s melewati batas waktu', er.round_number),
      'Satpam belum menyelesaikan ronde patroli melewati toleransi 15 menit.',
      jsonb_build_object('type', 'patrol_late', 'round_id', er.id)
    FROM expired_rounds er
    JOIN committee_terms ct ON ct.complex_id = er.complex_id AND ct.end_date IS NULL
    JOIN committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    RETURNING 1
  )
  SELECT count(*) INTO v_missed FROM expired_rounds;

  -- 2) Detect scheduled shifts > 15 minutes past start with no attendance row.
  WITH late_shifts AS (
    SELECT sa.id, sa.complex_id, sa.guard_id
    FROM shift_assignments sa
    JOIN shifts s ON s.id = sa.shift_id
    WHERE sa.shift_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
      AND sa.is_published = TRUE
      AND (sa.shift_date + make_interval(hours => s.start_hour) + INTERVAL '15 minutes')
          < (NOW() AT TIME ZONE 'Asia/Jakarta')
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
    SELECT ls.complex_id, ct.user_id, 'jadwal',
      'Satpam belum masuk shift (>15 menit)',
      'Belum ada absen masuk shift di pos. Pertimbangkan menawarkan shift ke satpam cadangan.',
      jsonb_build_object('type', 'shift_offer', 'late_assignment_id', ls.id)
    FROM late_shifts ls
    JOIN committee_terms ct ON ct.complex_id = ls.complex_id AND ct.end_date IS NULL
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
$$;

CREATE OR REPLACE FUNCTION job_daily_maintenance()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_closed_guests INTEGER := 0;
  v_pruned_outbox INTEGER := 0;
  v_pruned_codes INTEGER := 0;
BEGIN
  -- Auto-close open guest visits at end of day WIB (F7.4).
  WITH closed AS (
    UPDATE guest_visits
    SET checked_out_at = NOW()
    WHERE checked_out_at IS NULL
      AND checked_in_at < date_trunc('day', NOW() AT TIME ZONE 'Asia/Jakarta')
    RETURNING 1
  )
  SELECT count(*) INTO v_closed_guests FROM closed;

  -- Clean processed outbox entries older than 30 days (F7.5).
  WITH pruned AS (
    DELETE FROM notification_outbox
    WHERE status IN ('sent', 'failed')
      AND created_at < NOW() - INTERVAL '30 days'
    RETURNING 1
  )
  SELECT count(*) INTO v_pruned_outbox FROM pruned;

  -- Clean expired unused POS pairing codes > 1 day old (F7.4).
  WITH pruned_codes AS (
    DELETE FROM device_pairing_codes
    WHERE expires_at < NOW() - INTERVAL '1 day'
    RETURNING 1
  )
  SELECT count(*) INTO v_pruned_codes FROM pruned_codes;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'daily_maintenance',
    'success',
    jsonb_build_object(
      'closed_guests', v_closed_guests,
      'pruned_outbox', v_pruned_outbox,
      'pruned_pairing_codes', v_pruned_codes
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'closed_guests', v_closed_guests,
    'pruned_outbox', v_pruned_outbox,
    'pruned_pairing_codes', v_pruned_codes
  );
END;
$$;

CREATE OR REPLACE FUNCTION job_monthly_rating_reminder()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_notified INTEGER := 0;
BEGIN
  WITH inserted AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT u.complex_id, u.id, 'umum',
      'Saatnya beri penilaian satpam bulan lalu',
      'Berikan bintang untuk satpam yang bertugas bulan lalu di menu Profil → Penilaian Satpam.',
      jsonb_build_object('type', 'rating_reminder')
    FROM users u
    WHERE u.is_active = TRUE AND u.is_approved = TRUE AND u.primary_role = 'warga'
    RETURNING 1
  )
  SELECT count(*) INTO v_notified FROM inserted;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'monthly_rating_reminder',
    'success',
    jsonb_build_object('recipients', v_notified),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object('recipients', v_notified);
END;
$$;

-- Register pg_cron schedules safely when pg_cron extension is active (F7.1–F7.6).
-- Note: pg_cron uses UTC. 00:05 WIB on day 1 = 17:05 UTC on last day / 00:05 UTC day 1 safe window.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-generate-monthly-bills',
      '5 17 28-31 * *',
      $cron$SELECT CASE WHEN extract(day FROM (NOW() AT TIME ZONE 'Asia/Jakarta')) = 1 THEN job_generate_monthly_bills() END;$cron$
    );
    PERFORM cron.schedule(
      'jk-check-patrol-late',
      '*/5 * * * *',
      $cron$SELECT job_check_patrol_and_late_guards();$cron$
    );
    PERFORM cron.schedule(
      'jk-daily-maintenance',
      '0 17 * * *',
      $cron$SELECT job_daily_maintenance();$cron$
    );
    PERFORM cron.schedule(
      'jk-monthly-rating-reminder',
      '0 1 1 * *',
      $cron$SELECT job_monthly_rating_reminder();$cron$
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron registration skipped: %', SQLERRM;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. UU PDP & Google Play Account Deletion / Anonymization RPC (F10.8)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION request_account_deletion()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_user RECORD;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  -- Preserve financial & audit rows while stripping personal identifiers (PII).
  FOR v_user IN
    SELECT id, complex_id FROM users WHERE auth_uid = v_sub
  LOOP
    DELETE FROM push_tokens WHERE user_id = v_user.id;
    UPDATE committee_terms
    SET end_date = CURRENT_DATE
    WHERE user_id = v_user.id AND end_date IS NULL;

    UPDATE users
    SET
      full_name = 'Mantan Warga',
      phone = '',
      email = NULL,
      auth_uid = NULL,
      is_active = FALSE
    WHERE id = v_user.id;

    INSERT INTO audit_logs (
      complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
    ) VALUES (
      v_user.complex_id, v_user.id, 'Mantan Warga', 'privasi',
      'Permintaan hapus akun & anonimisasi data pribadi (UU PDP)',
      'users', v_user.id, jsonb_build_object('anonymized', TRUE)
    );
  END LOOP;

  DELETE FROM user_active_complex WHERE auth_uid = v_sub;
END;
$$;

GRANT EXECUTE ON FUNCTION request_account_deletion() TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lightweight Client Error Logger RPC with rate limit (F10.10 / F10.7)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION log_client_error(
  p_platform TEXT,
  p_app_version TEXT,
  p_route TEXT,
  p_error_message TEXT,
  p_stack_trace TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := current_user_complex_id();
  v_platform TEXT := CASE
    WHEN lower(coalesce(p_platform, '')) IN ('android', 'web', 'ios') THEN lower(p_platform)
    ELSE 'other'
  END;
BEGIN
  IF v_sub IS NULL THEN
    RETURN;
  END IF;
  -- Simple rate limit: max 20 error logs per identity per hour.
  IF (
    SELECT count(*) FROM client_errors
    WHERE auth_sub = v_sub AND created_at > NOW() - INTERVAL '1 hour'
  ) >= 20 THEN
    RETURN;
  END IF;

  INSERT INTO client_errors (
    complex_id, auth_sub, platform, app_version, error_message, stack_trace, context
  ) VALUES (
    v_complex_id,
    v_sub,
    v_platform,
    left(coalesce(p_app_version, ''), 32),
    left(coalesce(p_error_message, ''), 500),
    left(p_stack_trace, 2000),
    jsonb_build_object('route', left(coalesce(p_route, '/'), 120))
  );
END;
$$;

GRANT EXECUTE ON FUNCTION log_client_error(TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0009', 'Push outbox triggers, pg_cron scheduled jobs, UU PDP account anonymization, and client_errors RPC')
ON CONFLICT (version) DO NOTHING;
