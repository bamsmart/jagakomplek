-- supabase/tests/03_job_health_test.sql
-- Regresi untuk 0016_job_health_alerts.sql (tasklist 1.17): laporan kesehatan
-- tugas terjadwal menandai gagal/macet/terlewat, dan hanya service_role yang
-- boleh memanggilnya.

BEGIN;
SELECT plan(10);

DELETE FROM job_runs;

-- Semua tugas wajib baru saja sukses.
INSERT INTO job_runs (job_name, status, started_at, finished_at) VALUES
  ('daily_maintenance', 'success', NOW() - INTERVAL '3 hours', NOW() - INTERVAL '3 hours'),
  ('daily_unpaid_noon_reminder', 'success', NOW() - INTERVAL '5 hours', NOW() - INTERVAL '5 hours'),
  ('check_patrol_and_late_guards', 'success', NOW() - INTERVAL '4 minutes', NOW() - INTERVAL '4 minutes'),
  ('archive-photos', 'success', NOW() - INTERVAL '10 hours', NOW() - INTERVAL '10 hours'),
  ('quota-check', 'success', NOW() - INTERVAL '8 hours', NOW() - INTERVAL '8 hours');

SELECT is(
  (job_health_report() -> 'stale_jobs'),
  '[]'::jsonb,
  'tidak ada tugas terlewat bila semua sukses dalam batas waktunya'
);

SELECT is(
  (job_health_report() ->> 'cron_installed')::boolean,
  to_regclass('cron.job') IS NOT NULL,
  'cron_installed mengikuti keberadaan pg_cron'
);

SELECT ok(
  to_regclass('cron.job') IS NOT NULL
    OR jsonb_array_length(job_health_report() -> 'cron_missing') = 8,
  'tanpa pg_cron, semua 8 jadwal dilaporkan belum terdaftar'
);

SELECT ok(
  to_regclass('cron.job') IS NOT NULL OR NOT (job_health_report() ->> 'healthy')::boolean,
  'tanpa pg_cron laporan tidak sehat (jadwal belum aktif)'
);

-- Satu kegagalan baru dan satu kegagalan lama (di luar jendela).
INSERT INTO job_runs (job_name, status, started_at, error_message) VALUES
  ('archive-photos', 'failed', NOW() - INTERVAL '1 hour', 'Drive token kedaluwarsa'),
  ('quota-check', 'failed', NOW() - INTERVAL '3 days', 'lama');

SELECT is(
  jsonb_array_length(job_health_report() -> 'failed_runs'),
  1,
  'hanya kegagalan di dalam jendela 26 jam yang dilaporkan'
);

SELECT is(
  job_health_report() -> 'failed_runs' -> 0 ->> 'error',
  'Drive token kedaluwarsa',
  'pesan error ikut dilaporkan'
);

SELECT is(
  (job_health_report() ->> 'healthy')::boolean,
  FALSE,
  'ada kegagalan -> healthy = false'
);

-- Tugas macet di status running > 2 jam.
INSERT INTO job_runs (job_name, status, started_at) VALUES
  ('daily_maintenance', 'running', NOW() - INTERVAL '5 hours');
SELECT is(
  jsonb_array_length(job_health_report() -> 'stuck_runs'),
  1,
  'tugas running > 2 jam dilaporkan macet'
);

-- Ronde patroli 5-menitan berhenti > 1 jam.
UPDATE job_runs SET started_at = NOW() - INTERVAL '2 hours'
WHERE job_name = 'check_patrol_and_late_guards';
SELECT is(
  job_health_report() -> 'stale_jobs' -> 0 ->> 'job_name',
  'check_patrol_and_late_guards',
  'cek patroli 5-menitan yang berhenti > 1 jam ditandai terlewat'
);

-- Hanya service_role.
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  'SELECT job_health_report()',
  '42501',
  NULL,
  'warga/pengurus tidak boleh memanggil job_health_report'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
