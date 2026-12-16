-- pgTAP tests for Migration 0055 (S-02, S-03, S-05)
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

SELECT pg_temp.as_user('t19_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T19', 'Ketua T19', '08119', 100000, 50000) \gset
RESET ROLE;

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('19000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied');

-- 1. S-02: job_daily_maintenance does not auto-checkout overnight guests
INSERT INTO guest_visits (
  id, complex_id, target_house_id, guest_name, is_overnight, checked_in_at, checked_out_at, expires_at
)
VALUES (
  '91110000-0000-0000-0000-000000000001'::uuid,
  :'cx',
  '19000000-0000-0000-0000-000000000001'::uuid,
  'Tamu Menginap',
  TRUE,
  NOW() - INTERVAL '2 days',
  NULL,
  NOW() + INTERVAL '1 day'
);
SELECT public.job_daily_maintenance();
SELECT is(
  (SELECT checked_out_at FROM guest_visits WHERE id = '91110000-0000-0000-0000-000000000001'::uuid),
  NULL::timestamptz,
  'S-02: job_daily_maintenance preserves open overnight guest visits'
);

-- 2. S-03: create_ad_hoc_fee rejects <= 0 amount and backdated start month
SELECT pg_temp.as_user('t19_ketua');
SELECT throws_ok(
  $q$
  SELECT public.create_ad_hoc_fee('Iuran Nol', 0, DATE '2030-01-01', 3, ARRAY['occupied'])
  $q$,
  'P0001',
  NULL,
  'S-03: create_ad_hoc_fee rejects non-positive amount'
);
SELECT throws_ok(
  $q$
  SELECT public.create_ad_hoc_fee('Iuran Lampau', 50000, DATE '2020-01-01', 3, ARRAY['occupied'])
  $q$,
  'P0001',
  NULL,
  'S-03: create_ad_hoc_fee rejects backdated start month'
);
RESET ROLE;

-- 3. S-05: claim_pending_notifications increments attempts on claim
INSERT INTO notification_outbox (
  id, complex_id, recipient_role, channel, title, body, status, attempts
)
VALUES (
  '92220000-0000-0000-0000-000000000001'::uuid,
  :'cx',
  'pos',
  'darurat',
  'Test Claim',
  'Body',
  'pending',
  0
);
SELECT is(
  (SELECT attempts::int FROM public.claim_pending_notifications(10) WHERE id = '92220000-0000-0000-0000-000000000001'::uuid),
  1,
  'S-05: claim_pending_notifications increments attempts on claim'
);

SELECT * FROM finish();
ROLLBACK;
