-- =============================================================================
-- Jaga Komplek — Migration 0047: FCM Deduplication, Atomic Outbox Claim &
-- HP Pos Emergency Alerts
--
-- Fixes four notification outbox edge cases:
--   1. `trg_outbox_on_emergency_alert`: also enqueues `recipient_role = 'pos'`
--      so paired shared guard post phones (`pos_devices`, where `user_id` is
--      NULL and `auth_sub` is the Firebase Anonymous UID) receive urgent
--      `darurat` push alerts immediately, while avoiding duplicate alerts to
--      personal-phone guards already covered by `recipient_role = 'pos'`.
--   2. `trg_attendance_shift_started_outbox`: dropped because `guard_check_in`
--      (migrations 0008/0013) is the sole `attendance` writer and already
--      enqueues an idempotent (`client_op_id`) `shift_started` notification
--      with guard name, shift label, coordinates, and `action_not_me`.
--   3. `trg_outbox_on_payment_submitted`: skips inserting a second outbox row
--      when the bank account holder is already an active `bendahara` (since
--      `submit_payment_idempotent` already enqueues a `payment_submitted` row
--      for `recipient_role = 'bendahara'`). Non-bendahara holders (e.g. Ketua)
--      continue to be notified once.
--   4. Atomic claim (`claim_pending_notifications`) using `FOR UPDATE SKIP
--      LOCKED` + `'processing'` status + `claimed_at` timestamp so concurrent
--      `send-push` invocations (e.g., burst `darurat` inserts overlapping with
--      `jk-invoke-send-push` cron) never deliver duplicate pushes, and stuck
--      claims > 3 minutes are automatically reclaimed.
-- =============================================================================

-- 1. Drop redundant attendance insert trigger (guard_check_in handles it with client_op_id)
DROP TRIGGER IF EXISTS trg_attendance_shift_started_outbox ON attendance;
DROP FUNCTION IF EXISTS trg_outbox_on_guard_shift_started();

-- 2. Avoid duplicate `payment_submitted` when bank account holder is already an active bendahara
CREATE OR REPLACE FUNCTION trg_outbox_on_payment_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_holder UUID;
  v_is_active_bendahara BOOLEAN := FALSE;
BEGIN
  SELECT holder_user_id INTO v_holder
  FROM bank_accounts
  WHERE id = NEW.bank_account_id;

  IF v_holder IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM committee_terms ct
      JOIN committee_roles cr ON cr.id = ct.role_id
      WHERE ct.complex_id = NEW.complex_id
        AND ct.user_id = v_holder
        AND ct.is_active = TRUE
        AND ct.end_date IS NULL
        AND cr.code = 'bendahara'
    ) INTO v_is_active_bendahara;

    IF NOT v_is_active_bendahara THEN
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
  END IF;
  RETURN NEW;
END;
$$;

-- 3. Include shared HP Pos (`recipient_role = 'pos'`) in emergency alerts without duplicating guards
CREATE OR REPLACE FUNCTION trg_outbox_on_emergency_alert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_incident TEXT := NULLIF(trim(COALESCE(NEW.incident_type, '')), '');
  v_body TEXT;
  v_payload JSONB;
BEGIN
  v_body := CASE
    WHEN v_incident IS NOT NULL THEN 'Darurat (' || v_incident || '). Segera cek lokasi!'
    ELSE 'Warga menekan tombol darurat. Segera cek lokasi!'
  END;
  v_payload := jsonb_build_object(
    'type', 'emergency',
    'channel', 'darurat',
    'alert_id', NEW.id
  );

  -- 3a. Notify all paired HP Pos devices AND active personal-phone guards via `pos` role.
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

  -- 3b. Notify active committee members (excluding users already covered as active guards).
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
        AND ct.end_date IS NULL
    )
    AND NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.user_id = u.id
        AND g.complex_id = NEW.complex_id
        AND g.is_active = TRUE
    );

  RETURN NEW;
END;
$$;

-- 4. Atomic claim support on `notification_outbox` (`processing` + `claimed_at`)
ALTER TABLE notification_outbox
  ADD COLUMN IF NOT EXISTS claimed_at TIMESTAMPTZ;

DO $$
DECLARE
  v_constraint TEXT;
BEGIN
  FOR v_constraint IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.notification_outbox'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%status%pending%'
  LOOP
    EXECUTE format('ALTER TABLE public.notification_outbox DROP CONSTRAINT %I', v_constraint);
  END LOOP;

  ALTER TABLE public.notification_outbox
    ADD CONSTRAINT notification_outbox_status_check
    CHECK (status IN ('pending', 'processing', 'sent', 'failed'));
END;
$$;

CREATE INDEX IF NOT EXISTS idx_notification_outbox_claimable
  ON notification_outbox(status, claimed_at, created_at)
  WHERE status IN ('pending', 'processing');

CREATE OR REPLACE FUNCTION claim_pending_notifications(p_limit INTEGER DEFAULT 50)
RETURNS SETOF notification_outbox
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
BEGIN
  RETURN QUERY
  WITH picked AS (
    SELECT nox.id
    FROM notification_outbox nox
    WHERE nox.attempts < 3
      AND (
        nox.status = 'pending'
        OR (
          nox.status = 'processing'
          AND COALESCE(nox.claimed_at, nox.created_at) < NOW() - INTERVAL '3 minutes'
        )
      )
    ORDER BY
      CASE WHEN nox.channel = 'darurat' THEN 0 ELSE 1 END,
      nox.created_at ASC
    LIMIT v_limit
    FOR UPDATE SKIP LOCKED
  )
  UPDATE notification_outbox nox
  SET status = 'processing',
      claimed_at = NOW()
  FROM picked
  WHERE nox.id = picked.id
  RETURNING nox.*;
END;
$$;

REVOKE ALL ON FUNCTION claim_pending_notifications(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION claim_pending_notifications(INTEGER) TO service_role;

-- Also reclaim stuck `processing` rows in the 1-minute quota-friendly dispatcher
CREATE OR REPLACE FUNCTION app.dispatch_pending_notifications()
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM notification_outbox
    WHERE attempts < 3
      AND (
        status = 'pending'
        OR (
          status = 'processing'
          AND COALESCE(claimed_at, created_at) < NOW() - INTERVAL '3 minutes'
        )
      )
  ) THEN
    RETURN NULL;
  END IF;

  RETURN app.invoke_edge_function('send-push', '{}'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION app.dispatch_pending_notifications() FROM PUBLIC, anon, authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0047', 'Deduplicate payment_submitted/shift_started outbox inserts, atomic claim RPC, and HP Pos emergency alerts')
ON CONFLICT (version) DO NOTHING;
