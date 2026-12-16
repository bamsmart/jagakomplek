-- pgTAP tests for Migration 0074 (TA-06 pembersihan laporan error).

BEGIN;
SELECT plan(3);

INSERT INTO public.client_errors (auth_sub, platform, error_message, created_at)
VALUES ('t36', 'web', 'lama', NOW() - INTERVAL '31 days'),
       ('t36', 'web', 'baru', NOW());

SELECT is(app.job_cleanup_client_errors(), 1, '1. Satu laporan lama dihapus');
SELECT is(
  (SELECT array_agg(error_message) FROM public.client_errors WHERE auth_sub = 't36'),
  ARRAY['baru'],
  '2. Laporan baru tetap ada'
);
SELECT ok(
  NOT has_function_privilege('authenticated', 'app.job_cleanup_client_errors()', 'EXECUTE'),
  '3. Pengguna biasa tidak bisa menjalankan job'
);

SELECT * FROM finish();
ROLLBACK;
