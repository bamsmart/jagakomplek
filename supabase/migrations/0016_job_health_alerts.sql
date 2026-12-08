-- 0016_job_health_alerts.sql
-- Tasklist 1.17 / F7.7: peringatan ke developer bila tugas terjadwal gagal,
-- macet, atau tidak jalan sama sekali.
--
-- `job_health_report()` merangkum dalam satu JSON:
--   1. job_runs berstatus 'failed' di jendela waktu (default 26 jam).
--   2. job_runs yang macet di 'running' lebih dari 2 jam.
--   3. Kegagalan pg_cron (cron.job_run_details) — menangkap error SQL yang
--      me-rollback fungsi job_* sehingga tidak sempat menulis job_runs.
--   4. Jadwal pg_cron yang seharusnya terdaftar tapi tidak ada.
--   5. Tugas yang wajib sukses tiap hari/jam tapi tidak ada catatan sukses.
--
-- Dipanggil oleh workflow GitHub `backup-and-keepalive.yml` memakai kunci
-- service_role; bila `healthy = false` workflow gagal dan membuka/menambah
-- komentar di issue GitHub berlabel `ops-alert` (GitHub mengirim email ke
-- pemilik repo). Hanya service_role yang boleh memanggil.

CREATE OR REPLACE FUNCTION public.job_health_report(
  p_window INTERVAL DEFAULT INTERVAL '26 hours'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_now TIMESTAMPTZ := NOW();
  v_failed JSONB;
  v_stuck JSONB;
  v_cron_failed JSONB := '[]'::jsonb;
  v_cron_missing JSONB := '[]'::jsonb;
  v_stale JSONB;
  v_cron_installed BOOLEAN := to_regclass('cron.job') IS NOT NULL;
  -- Jadwal yang didaftarkan migrasi 0009, 0010, 0014.
  v_expected_cron TEXT[] := ARRAY[
    'jk-generate-monthly-bills',
    'jk-check-patrol-late',
    'jk-daily-maintenance',
    'jk-monthly-rating-reminder',
    'jk-invoke-send-push',
    'jk-invoke-archive-photos',
    'jk-invoke-quota-check',
    'jk-daily-noon-unpaid-reminder'
  ];
BEGIN
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'job_name', job_name,
           'started_at', started_at,
           'error', left(COALESCE(error_message, ''), 300)
         ) ORDER BY started_at DESC), '[]'::jsonb)
  INTO v_failed
  FROM (
    SELECT job_name, started_at, error_message
    FROM job_runs
    WHERE status = 'failed' AND started_at >= v_now - p_window
    ORDER BY started_at DESC
    LIMIT 20
  ) f;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'job_name', job_name,
           'started_at', started_at
         ) ORDER BY started_at DESC), '[]'::jsonb)
  INTO v_stuck
  FROM job_runs
  WHERE status = 'running'
    AND started_at < v_now - INTERVAL '2 hours'
    AND started_at >= v_now - p_window;

  -- Tugas yang wajib punya catatan sukses dalam batas waktunya.
  WITH expected(job_name, max_gap) AS (
    VALUES
      ('daily_maintenance', INTERVAL '26 hours'),
      ('daily_unpaid_noon_reminder', INTERVAL '26 hours'),
      ('check_patrol_and_late_guards', INTERVAL '1 hour'),
      ('archive-photos', INTERVAL '26 hours'),
      ('quota-check', INTERVAL '26 hours')
  ),
  last_ok AS (
    SELECT e.job_name, e.max_gap, max(r.started_at) AS last_success
    FROM expected e
    LEFT JOIN job_runs r ON r.job_name = e.job_name AND r.status = 'success'
    GROUP BY e.job_name, e.max_gap
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'job_name', job_name,
           'last_success', last_success
         ) ORDER BY job_name), '[]'::jsonb)
  INTO v_stale
  FROM last_ok
  WHERE last_success IS NULL OR last_success < v_now - max_gap;

  IF v_cron_installed THEN
    BEGIN
      EXECUTE $q$
        SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'start_time') DESC), '[]'::jsonb)
        FROM (
          SELECT jsonb_build_object(
                   'jobname', j.jobname,
                   'start_time', d.start_time,
                   'error', left(COALESCE(d.return_message, ''), 300)
                 ) AS x
          FROM cron.job_run_details d
          JOIN cron.job j ON j.jobid = d.jobid
          WHERE d.status = 'failed' AND d.start_time >= $1
          ORDER BY d.start_time DESC
          LIMIT 20
        ) s
      $q$ INTO v_cron_failed USING v_now - p_window;

      EXECUTE $q$
        SELECT COALESCE(jsonb_agg(name ORDER BY name), '[]'::jsonb)
        FROM unnest($1::text[]) AS name
        WHERE NOT EXISTS (SELECT 1 FROM cron.job j WHERE j.jobname = name AND j.active)
      $q$ INTO v_cron_missing USING v_expected_cron;
    EXCEPTION WHEN OTHERS THEN
      v_cron_failed := jsonb_build_array(jsonb_build_object(
        'jobname', 'job_health_report', 'error', 'cron tidak terbaca: ' || SQLERRM));
    END;
  ELSE
    v_cron_missing := to_jsonb(v_expected_cron);
  END IF;

  RETURN jsonb_build_object(
    'healthy', jsonb_array_length(v_failed) = 0
               AND jsonb_array_length(v_stuck) = 0
               AND jsonb_array_length(v_cron_failed) = 0
               AND jsonb_array_length(v_cron_missing) = 0
               AND jsonb_array_length(v_stale) = 0,
    'checked_at', v_now,
    'window_hours', round(extract(epoch FROM p_window) / 3600),
    'cron_installed', v_cron_installed,
    'failed_runs', v_failed,
    'stuck_runs', v_stuck,
    'cron_failures', v_cron_failed,
    'cron_missing', v_cron_missing,
    'stale_jobs', v_stale
  );
END;
$$;

REVOKE ALL ON FUNCTION public.job_health_report(INTERVAL) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.job_health_report(INTERVAL) TO service_role;

INSERT INTO schema_migrations (version, description)
VALUES ('0016', 'job_health_report(): failed/stuck/missing scheduled job alerts for developer (1.17)')
ON CONFLICT (version) DO NOTHING;
