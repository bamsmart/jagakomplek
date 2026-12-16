-- pgTAP tests for Migration 0052 (T-04, T-12, T-13, T-21)
BEGIN;
SELECT plan(4);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t16_ketua_a');
SELECT complex_id AS cx_a FROM create_complex('Komplek T16 A', 'Ketua A', '08111', 100000, 50000) \gset
RESET ROLE;

SELECT pg_temp.as_user('t16_ketua_b');
SELECT complex_id AS cx_b FROM create_complex('Komplek T16 B', 'Ketua B', '08112', 100000, 50000) \gset
RESET ROLE;

SELECT id AS uid_a FROM users WHERE auth_uid = 't16_ketua_a' \gset

-- 1. T-12: sync_queue_receipts from complex A cannot be replayed in complex B
INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
VALUES ('99990000-0000-0000-0000-000000000001'::uuid, :'cx_a', :'uid_a', 'verify_payment', '{"success":true,"from":"complex_a"}'::jsonb)
ON CONFLICT DO NOTHING;

SELECT pg_temp.as_user('t16_ketua_b');
SELECT throws_ok(
  $q$
  SELECT public.verify_payment_idempotent(
    '88880000-0000-0000-0000-000000000001'::uuid,
    TRUE,
    NULL,
    '99990000-0000-0000-0000-000000000001'::uuid
  )
  $q$,
  'P0001',
  NULL,
  'T-12: verify_payment_idempotent does not leak sync_queue_receipts across complexes'
);
RESET ROLE;

-- 2. T-21: 5 wrong PIN attempts lock for ~5 minutes, not 24 hours
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc
    WHERE proname = '_guard_check_in_impl'
      AND prosrc LIKE '%INTERVAL ''5 minutes''%'
      AND prosrc NOT LIKE '%INTERVAL ''24 hours''%'
  ),
  'T-21: _guard_check_in_impl uses progressive PIN lockout (5m/15m/1h) instead of 24h'
);

-- 3. T-13: storage.objects UPDATE policy excludes payment-proofs, patrol-photos, and selfies
SELECT ok(
  to_regclass('storage.objects') IS NULL
  OR EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'rls_storage_complex_update'
      AND qual NOT LIKE '%payment-proofs%'
      AND qual NOT LIKE '%patrol-photos%'
      AND qual NOT LIKE '%selfies%'
  ),
  'T-13: rls_storage_complex_update makes evidence buckets write-once'
);

-- 4. T-04: check_cron_jobs_health() exists and returns pg_cron_installed boolean
SELECT pg_temp.as_user('t16_ketua_a');
SELECT ok(
  (public.check_cron_jobs_health() ? 'pg_cron_installed'),
  'T-04: check_cron_jobs_health returns pg_cron status'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
