-- supabase/tests/08_guard_ops_payroll_rating_test.sql
-- pgTAP regression tests for migration 0043 (T30).

BEGIN;
SELECT plan(6);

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

SELECT pg_temp.as_user('g08_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T30', 'Ketua 8', '0811000088', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('80000000-0000-0000-0000-000000000101', :'cx', 'g08_warga', 'Warga 8', '08120008', 'warga', TRUE),
  ('80000000-0000-0000-0000-000000000102', :'cx', 'g08_satpam', 'Satpam 8', '08130008', 'satpam', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('80000000-0000-0000-0000-000000000001', :'cx', 'D', '1', 'Gang 1', 31, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '80000000-0000-0000-0000-000000000001', '80000000-0000-0000-0000-000000000101', 'owner');

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('80000000-0000-0000-0000-000000000201', :'cx', '80000000-0000-0000-0000-000000000102', 'permanent', 'post_shared', 'hash', DATE '2026-01-01');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register) VALUES
  ('80000000-0000-0000-0000-000000000301', :'cx', (SELECT id FROM users WHERE auth_uid = 'g08_ketua'), 'Kas Tunai', '-', 'Ketua 8', 'Ketua', TRUE);

-- 1-2. Payroll paid once, second attempt rejected
SELECT pg_temp.as_user('g08_ketua');
SELECT isnt(
  record_payroll_paid('80000000-0000-0000-0000-000000000201', DATE '2026-12-01', 2500000)::UUID,
  NULL,
  'ketua dapat mencatat gaji dibayar'
);
SELECT throws_ok(
  $$SELECT record_payroll_paid('80000000-0000-0000-0000-000000000201', DATE '2026-12-01', 2500000)$$,
  'P0001', NULL,
  'catat gaji dibayar dua kali ditolak'
);
RESET ROLE;

-- 3-4. Cash advance request + committee approval
SELECT pg_temp.as_user('g08_satpam');
SELECT request_cash_advance('80000000-0000-0000-0000-000000000201', 500000, 'Kebutuhan keluarga') AS ca_id \gset
SELECT isnt(:'ca_id'::UUID, NULL, 'satpam dapat mengajukan kasbon');
RESET ROLE;

SELECT pg_temp.as_user('g08_ketua');
SELECT lives_ok(
  format($$SELECT approve_cash_advance('%s')$$, :'ca_id'),
  'ketua dapat menyetujui kasbon'
);
RESET ROLE;

-- 5-6. Resident submits guard rating, then committee locks month
GRANT EXECUTE ON FUNCTION app.ab22_submit_guard_ratings(DATE, JSONB, TIMESTAMPTZ) TO authenticated;
SELECT pg_temp.as_user('g08_warga');
-- AB-22: hanya bulan berjalan, tanggal 20 sampai akhir bulan. Tes memakai
-- tanggal 25 bulan ini lewat fungsi isi supaya lulus di tanggal berapa pun.
SELECT is(
  app.ab22_submit_guard_ratings(
    date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date,
    '[{"guard_id":"80000000-0000-0000-0000-000000000201","stars":5}]'::jsonb,
    (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '24 days 10 hours') AT TIME ZONE 'Asia/Jakarta'
  ),
  1,
  'warga dapat mengirim rating satpam'
);
RESET ROLE;

SELECT pg_temp.as_user('g08_ketua');
SELECT lives_ok(
  $$SELECT lock_monthly_guard_ratings(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date)$$,
  'ketua dapat mengunci penilaian bulanan'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
