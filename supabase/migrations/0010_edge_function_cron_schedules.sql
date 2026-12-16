-- =============================================================================
-- Jaga Komplek — Migration 0010: pg_cron + pg_net Edge Function Schedules
-- (F5.6, F6.4, F7.1, F10.11)
--
-- Schedules automated HTTP invocations for:
--   1. `send-push`       — every 1 minute ONLY when `notification_outbox` has
--                          pending items (0 invocations when idle), plus instant
--                          async dispatch on `darurat` emergency inserts.
--   2. `archive-photos`  — daily at 03:00 WIB (20:00 UTC) to archive >30d photos
--                          to Google Drive and purge >90d Drive files.
--   3. `quota-check`     — daily at 06:00 WIB (23:00 UTC) for free-tier 80% alerts.
--
-- Required Supabase Vault secrets (set once in SQL Editor — never in git):
--   SELECT vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
--   SELECT vault.create_secret('<CRON_SECRET>', 'cron_secret');
--
-- Note: Sends BOTH `Authorization: Bearer <secret>` and `x-cron-secret: <secret>`
-- so all three Edge Functions authorize cleanly with either a dedicated
-- `CRON_SECRET` or `SUPABASE_SERVICE_ROLE_KEY`.
-- =============================================================================

-- Enable pg_net / pg_cron safely when supported by the host Postgres cluster.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_net') THEN
    CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_net extension setup skipped: %', SQLERRM;
END;
$$;

-- ---------------------------------------------------------------------------
-- 1. Internal helper: invoke a Supabase Edge Function asynchronously via pg_net
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.invoke_edge_function(
  p_function_name TEXT,
  p_body JSONB DEFAULT '{}'::jsonb
)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_project_url TEXT;
  v_secret TEXT;
  v_url TEXT;
  v_headers JSONB;
  v_request_id BIGINT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
    RAISE NOTICE 'pg_net is not enabled; skipping Edge Function %', p_function_name;
    RETURN NULL;
  END IF;

  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    RAISE NOTICE 'Supabase Vault is unavailable; skipping Edge Function %', p_function_name;
    RETURN NULL;
  END IF;

  EXECUTE $q$
    SELECT decrypted_secret
    FROM vault.decrypted_secrets
    WHERE name = 'project_url'
    ORDER BY created_at DESC
    LIMIT 1
  $q$ INTO v_project_url;

  EXECUTE $q$
    SELECT decrypted_secret
    FROM vault.decrypted_secrets
    WHERE name IN ('cron_secret', 'service_role_key')
    ORDER BY CASE WHEN name = 'cron_secret' THEN 0 ELSE 1 END, created_at DESC
    LIMIT 1
  $q$ INTO v_secret;

  IF coalesce(trim(v_project_url), '') = '' OR coalesce(trim(v_secret), '') = '' THEN
    RAISE NOTICE 'Vault secrets project_url/cron_secret not set; skipping %', p_function_name;
    RETURN NULL;
  END IF;

  v_url := rtrim(trim(v_project_url), '/') || '/functions/v1/' || p_function_name;
  v_headers := jsonb_build_object(
    'Content-Type', 'application/json',
    'Authorization', 'Bearer ' || trim(v_secret),
    'x-cron-secret', trim(v_secret)
  );

  EXECUTE 'SELECT net.http_post(url := $1, headers := $2, body := $3)'
    INTO v_request_id
    USING v_url, v_headers, coalesce(p_body, '{}'::jsonb);

  RETURN v_request_id;
END;
$$;

REVOKE ALL ON FUNCTION app.invoke_edge_function(TEXT, JSONB) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Quota-friendly `send-push` dispatcher (zero invocations when outbox empty)
-- ---------------------------------------------------------------------------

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
    WHERE status = 'pending'
      AND attempts < 3
  ) THEN
    RETURN NULL;
  END IF;

  RETURN app.invoke_edge_function('send-push', '{}'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION app.dispatch_pending_notifications() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Immediate async push dispatch for `darurat` emergency alerts (P0)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.trg_dispatch_urgent_outbox()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
BEGIN
  BEGIN
    PERFORM app.invoke_edge_function(
      'send-push',
      jsonb_build_object('urgent', true, 'outbox_id', NEW.id)
    );
  EXCEPTION WHEN OTHERS THEN
    -- Never block inserting an emergency alert if pg_net/Vault is unavailable.
    RAISE NOTICE 'Urgent push dispatch deferred to cron: %', SQLERRM;
  END;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notification_outbox_urgent_dispatch ON notification_outbox;
CREATE TRIGGER trg_notification_outbox_urgent_dispatch
AFTER INSERT ON notification_outbox
FOR EACH ROW
WHEN (NEW.channel = 'darurat' AND NEW.status = 'pending')
EXECUTE FUNCTION app.trg_dispatch_urgent_outbox();

-- ---------------------------------------------------------------------------
-- 4. Register pg_cron schedules safely (UTC; WIB = UTC+7)
-- ---------------------------------------------------------------------------

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- Drain notification_outbox every minute (only calls Edge Function if pending rows exist)
    PERFORM cron.schedule(
      'jk-invoke-send-push',
      '* * * * *',
      $cron$SELECT app.dispatch_pending_notifications();$cron$
    );

    -- Archive patrol photos >30d to Google Drive & purge >90d at 03:00 WIB (20:00 UTC)
    PERFORM cron.schedule(
      'jk-invoke-archive-photos',
      '0 20 * * *',
      $cron$SELECT app.invoke_edge_function('archive-photos');$cron$
    );

    -- Daily free-tier capacity & 80% warning check at 06:00 WIB (23:00 UTC)
    PERFORM cron.schedule(
      'jk-invoke-quota-check',
      '0 23 * * *',
      $cron$SELECT app.invoke_edge_function('quota-check');$cron$
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron Edge Function schedule registration skipped: %', SQLERRM;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0010', 'pg_cron + pg_net schedules for send-push, archive-photos, quota-check & urgent push dispatch')
ON CONFLICT (version) DO NOTHING;
