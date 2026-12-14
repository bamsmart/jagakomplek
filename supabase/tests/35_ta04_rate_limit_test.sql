-- pgTAP tests for Migration 0073 (TA-04 rate limit).

BEGIN;
SELECT plan(7);

SELECT set_config('request.headers',
  '{"x-forwarded-for": "6.6.6.6, 10.0.0.1, 203.0.113.9"}', TRUE);
SELECT is(app.client_ip(), '203.0.113.9', '1. IP dari entri paling kanan x-forwarded-for');

SELECT set_config('request.headers',
  '{"cf-connecting-ip": "198.51.100.7", "x-forwarded-for": "6.6.6.6"}', TRUE);
SELECT is(app.client_ip(), '198.51.100.7', '2. cf-connecting-ip diutamakan');

SELECT set_config('request.headers', '', TRUE);
SELECT is(app.client_ip(), NULL, '3. Tanpa header: NULL');

-- Tamu anonim dengan IP sama, ganti-ganti entri kiri: kuota tetap satu.
SELECT set_config('request.headers',
  '{"x-forwarded-for": "1.1.1.1, 203.0.113.50"}', TRUE);
SELECT set_config('request.jwt.claims', '{}', TRUE);
SET LOCAL ROLE anon;
SELECT lives_ok(
  $q$SELECT public.lookup_complex_server('ZZZZZ' || n) FROM generate_series(1, 10) n$q$,
  '4. Sepuluh kode salah masih diterima'
);
SELECT set_config('request.headers',
  '{"x-forwarded-for": "9.9.9.9, 203.0.113.50"}', TRUE);
SELECT throws_ok(
  $q$SELECT public.lookup_complex_server('ZZZZZX')$q$,
  'P0001', 'RATE_LIMITED',
  '5. Kode salah ke-11 dari IP yang sama ditolak walau entri kiri diganti'
);
RESET ROLE;

INSERT INTO public.rpc_rate_limits (bucket_key, window_started_at, request_count)
VALUES ('t35_old', NOW() - INTERVAL '2 days', 3),
       ('t35_new', NOW(), 1);
SELECT ok(app.job_cleanup_rate_limits() >= 1, '6. Job menghapus baris lama');
SELECT is(
  (SELECT array_agg(bucket_key ORDER BY bucket_key) FROM public.rpc_rate_limits
   WHERE bucket_key LIKE 't35_%'),
  ARRAY['t35_new'],
  '7. Baris baru tetap ada'
);

SELECT * FROM finish();
ROLLBACK;
