-- pgTAP tests for Migration 0054 (S-01, S-04, S-07)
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

SELECT pg_temp.as_user('t18_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T18', 'Ketua T18', '08118', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('18000000-0000-0000-0000-000000000101', :'cx', 't18_guard', 'Satpam T18', '081180', 'satpam', TRUE);

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES ('18000000-0000-0000-0000-000000000201', :'cx', '18000000-0000-0000-0000-000000000101', 'permanent', 'personal', 'h1', DATE '2026-01-01');

SELECT pg_temp.as_user('t18_ketua');

-- 1. S-01: record_payroll_paid rejects negative net_pay_idr
SELECT throws_ok(
  $q$
  SELECT public.record_payroll_paid(
    '18000000-0000-0000-0000-000000000201'::uuid,
    DATE '2026-12-01',
    -1000
  )
  $q$,
  'P0001',
  NULL,
  'S-01: record_payroll_paid rejects negative net_pay_idr'
);

-- 2. S-07: record_other_income rejects bank account from another complex
SELECT throws_ok(
  $q$
  SELECT public.record_other_income(
    '99999999-0000-0000-0000-000000000099'::uuid,
    'Donasi',
    50000,
    'Akun kompleks lain'
  )
  $q$,
  'P0001',
  NULL,
  'S-07: record_other_income rejects foreign/nonexistent bank_account_id'
);

-- 3. S-07: submit_reconciliation rejects bank account from another complex
SELECT throws_ok(
  $q$
  SELECT public.submit_reconciliation(
    '99999999-0000-0000-0000-000000000099'::uuid,
    100000,
    'Test'
  )
  $q$,
  'P0001',
  NULL,
  'S-07: submit_reconciliation rejects foreign/nonexistent bank_account_id'
);

RESET ROLE;

-- 4. S-04: get_system_capacity_metrics_service is executable by service_role
SELECT ok(
  has_function_privilege('service_role', 'public.get_system_capacity_metrics_service()', 'EXECUTE'),
  'S-04: service_role can execute get_system_capacity_metrics_service'
);

SELECT * FROM finish();
ROLLBACK;
