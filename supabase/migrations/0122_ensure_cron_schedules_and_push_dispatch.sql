-- =============================================================================
-- Jaga Komplek — Migration 0122: Idempotent pg_cron & pg_net Setup for Push
-- Dispatch & Scheduled Jobs (T-04)
--
-- Fixes silent pg_cron skip from migrations 0009/0010/0014+:
--   1. Attempts to enable `pg_cron` and `pg_net` when available on the host
--      Postgres cluster (emitting a clear WARNING instead of silent skip if
--      unavailable, e.g. minimal local test containers).
--   2. Provides idempotent `app.ensure_cron_schedules()` so all 18 scheduled
--      jobs (including `jk-invoke-send-push` every minute) can be registered
--      or repaired at any time, plus checks Vault secrets required by
--      `app.invoke_edge_function` (`project_url`, `cron_secret`,
--      `edge_gateway_jwt`).
-- =============================================================================

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
  ELSE
    RAISE WARNING 'T-04: ekstensi pg_cron tidak tersedia di cluster Postgres ini; jadwal otomatis tidak aktif.';
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'T-04: gagal mengaktifkan pg_cron (%). Aktifkan lewat Database -> Extensions lalu jalankan SELECT app.ensure_cron_schedules();', SQLERRM;
END;
$$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_net') THEN
    CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
  ELSE
    RAISE WARNING 'T-04: ekstensi pg_net tidak tersedia; pemanggilan Edge Function send-push dari database tidak aktif.';
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'T-04: gagal mengaktifkan pg_net (%).', SQLERRM;
END;
$$;

CREATE OR REPLACE FUNCTION app.ensure_cron_schedules()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_has_cron BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron');
  v_has_net BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net');
  v_missing_vault TEXT[] := ARRAY[]::TEXT[];
  v_job_count INTEGER := 0;
  v_req_secret TEXT;
  v_has_secret BOOLEAN;
BEGIN
  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    v_missing_vault := ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt'];
    RAISE WARNING 'T-04: Supabase Vault belum tersedia; send-push tidak akan terpicu dari database.';
  ELSE
    FOREACH v_req_secret IN ARRAY ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt']
    LOOP
      EXECUTE $q$
        SELECT EXISTS (
          SELECT 1
          FROM vault.decrypted_secrets
          WHERE name = $1
            AND coalesce(trim(decrypted_secret), '') <> ''
        )
      $q$ INTO v_has_secret USING v_req_secret;
      IF NOT coalesce(v_has_secret, FALSE) THEN
        v_missing_vault := array_append(v_missing_vault, v_req_secret);
      END IF;
    END LOOP;

    IF array_length(v_missing_vault, 1) IS NOT NULL THEN
      RAISE WARNING 'T-04: Vault secret belum lengkap untuk send-push: %. Isi lewat SQL Editor (vault.create_secret).', array_to_string(v_missing_vault, ', ');
    END IF;
  END IF;

  IF NOT v_has_cron THEN
    RAISE WARNING 'T-04: pg_cron tidak aktif; 18 jadwal (termasuk jk-invoke-send-push) belum terpasang.';
    RETURN jsonb_build_object(
      'ok', FALSE,
      'pg_cron', FALSE,
      'pg_net', v_has_net,
      'missing_vault_secrets', to_jsonb(v_missing_vault),
      'scheduled_jobs', 0
    );
  END IF;

  -- Push & Edge Function schedules (`0010`, `0082`)
  PERFORM cron.schedule(
    'jk-invoke-send-push',
    '* * * * *',
    $cron$SELECT app.dispatch_pending_notifications();$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-archive-photos',
    '0 20 * * *',
    $cron$SELECT app.invoke_edge_function('archive-photos');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-quota-check',
    '0 23 * * *',
    $cron$SELECT app.invoke_edge_function('quota-check');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-cleanup-uploads',
    '0 21 * * *',
    $cron$SELECT app.invoke_edge_function('cleanup-uploads');$cron$
  );

  -- Billing, patrol, and maintenance schedules (`0009`, `0014`, `0070`, `0107`)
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
    '0 1 20 * *',
    $cron$SELECT job_monthly_rating_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-daily-noon-unpaid-reminder',
    '30 5 * * *',
    $cron$SELECT job_daily_unpaid_noon_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-house-watch-daily',
    '0 23 * * *',
    $cron$SELECT app.job_house_watch_daily();$cron$
  );

  -- Security & lifecycle cleanup schedules (`0073`, `0074`, `0080`, `0091`, `0103`..`0105`, `0118`)
  PERFORM cron.schedule(
    'jk-rate-limit-cleanup',
    '0 20 * * *',
    $cron$SELECT app.job_cleanup_rate_limits();$cron$
  );
  PERFORM cron.schedule(
    'jk-client-errors-cleanup',
    '15 20 * * *',
    $cron$SELECT app.job_cleanup_client_errors();$cron$
  );
  PERFORM cron.schedule(
    'jk-apply-bank-account-changes',
    '*/10 * * * *',
    $cron$SELECT app.apply_due_bank_account_changes();$cron$
  );
  PERFORM cron.schedule(
    'ab26_weekly_finance_summary',
    '0 1 * * 1',
    $cron$SELECT app.send_weekly_finance_summary();$cron$
  );
  PERFORM cron.schedule(
    'jk-growing-tables-cleanup',
    '30 20 * * *',
    $cron$SELECT app.job_cleanup_growing_tables();$cron$
  );
  PERFORM cron.schedule(
    'jk-dormant-complexes',
    '45 20 * * *',
    $cron$SELECT app.job_mark_dormant_complexes();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-removals',
    '*/15 * * * *',
    $cron$SELECT app.apply_due_committee_removals();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-join-requests-expire',
    '20 * * * *',
    $cron$SELECT app.expire_committee_join_requests();$cron$
  );

  SELECT count(*)
  INTO v_job_count
  FROM cron.job
  WHERE jobname LIKE 'jk-%'
     OR jobname = 'ab26_weekly_finance_summary';

  RETURN jsonb_build_object(
    'ok', v_has_net AND array_length(v_missing_vault, 1) IS NULL,
    'pg_cron', v_has_cron,
    'pg_net', v_has_net,
    'missing_vault_secrets', to_jsonb(v_missing_vault),
    'scheduled_jobs', v_job_count
  );
END;
$$;

REVOKE ALL ON FUNCTION app.ensure_cron_schedules() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.ensure_cron_schedules() TO service_role;

SELECT app.ensure_cron_schedules();

INSERT INTO public.schema_migrations (version, description)
VALUES ('0122', 'T-04: idempotent pg_cron/pg_net setup and ensure_cron_schedules() for send-push and scheduled jobs')
ON CONFLICT (version) DO NOTHING;
