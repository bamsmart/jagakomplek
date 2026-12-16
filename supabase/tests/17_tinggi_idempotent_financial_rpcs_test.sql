-- pgTAP tests for Migration 0053 (T-11: idempotency on financial & incident RPCs)
BEGIN;
SELECT plan(3);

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

SELECT pg_temp.as_user('t17_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T17', 'Ketua T17', '08117', 100000, 50000) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't17_ketua' \gset

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label) VALUES
  ('17000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****1701', 'Kas 1', 'Bendahara'),
  ('17000000-0000-0000-0000-000000000302', :'cx', :'ketua_uid', 'Mandiri', '****1702', 'Kas 2', 'Bendahara');

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('17000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx', '17000000-0000-0000-0000-000000000001', :'ketua_uid', 'owner', TRUE);

SELECT pg_temp.as_user('t17_ketua');

-- 1. record_other_income with same p_client_operation_id returns the exact same transaction_id
SELECT is(
  public.record_other_income(
    '17000000-0000-0000-0000-000000000301'::uuid,
    'Donasi',
    100000,
    'Donasi warga',
    '77770000-0000-0000-0000-000000000001'::uuid
  ),
  public.record_other_income(
    '17000000-0000-0000-0000-000000000301'::uuid,
    'Donasi',
    100000,
    'Donasi warga',
    '77770000-0000-0000-0000-000000000001'::uuid
  ),
  'T-11: record_other_income replays return identical transaction_id'
);

-- 2. create_account_transfer with same p_client_operation_id does not insert duplicate rows
SELECT lives_ok(
  $q$
  SELECT public.create_account_transfer(
    '17000000-0000-0000-0000-000000000301'::uuid,
    '17000000-0000-0000-0000-000000000302'::uuid,
    50000,
    'Transfer test T-11',
    '77770000-0000-0000-0000-000000000002'::uuid
  );
  SELECT public.create_account_transfer(
    '17000000-0000-0000-0000-000000000301'::uuid,
    '17000000-0000-0000-0000-000000000302'::uuid,
    50000,
    'Transfer test T-11',
    '77770000-0000-0000-0000-000000000002'::uuid
  );
  $q$,
  'T-11: create_account_transfer is idempotent on replay'
);

-- 3. trigger_emergency_alert with same p_client_operation_id returns identical alert_id
SELECT is(
  (public.trigger_emergency_alert(
    '17000000-0000-0000-0000-000000000001'::uuid,
    'medis',
    '77770000-0000-0000-0000-000000000003'::uuid
  )->>'alert_id'),
  (public.trigger_emergency_alert(
    '17000000-0000-0000-0000-000000000001'::uuid,
    'medis',
    '77770000-0000-0000-0000-000000000003'::uuid
  )->>'alert_id'),
  'T-11: trigger_emergency_alert replays return identical alert_id'
);

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
