-- supabase/tests/14_kritis_isolation_and_balances_test.sql
-- Behavioral pgTAP tests for K-01, K-07, and K-08.

BEGIN;
SELECT plan(8);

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

SELECT pg_temp.as_user('t14_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Dahlia', 'Ketua D', '0811', 100000, 50000) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't14_ketua' \gset

-- Setup pending registrant, two guards, payslips, and bank account balance.
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved, is_active) VALUES
  ('14000000-0000-0000-0000-000000000101', :'cx', 't14_pending', 'Calon Warga', '0812', 'warga', FALSE, TRUE),
  ('14000000-0000-0000-0000-000000000102', :'cx', 't14_guard1', 'Satpam 1', '0813', 'satpam', TRUE, TRUE),
  ('14000000-0000-0000-0000-000000000103', :'cx', 't14_guard2', 'Satpam 2', '0814', 'satpam', TRUE, TRUE);

INSERT INTO registration_requests (id, complex_id, user_id, proposed_block, proposed_number, member_type, status) VALUES
  ('14000000-0000-0000-0000-000000000201', :'cx', '14000000-0000-0000-0000-000000000101', 'B', '2', 'owner', 'pending');

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('14000000-0000-0000-0000-000000000301', :'cx', '14000000-0000-0000-0000-000000000102', 'permanent', 'personal', 'h1', DATE '2026-01-01'),
  ('14000000-0000-0000-0000-000000000302', :'cx', '14000000-0000-0000-0000-000000000103', 'permanent', 'personal', 'h2', DATE '2026-01-01');

INSERT INTO payslips (id, complex_id, guard_id, period_month, base_salary_idr, scheduled_shifts, attended_shifts, prorated_base_idr, net_pay_idr, is_locked) VALUES
  ('14000000-0000-0000-0000-000000000401', :'cx', '14000000-0000-0000-0000-000000000301', DATE '2026-12-01', 2000000, 26, 26, 2000000, 2000000, TRUE),
  ('14000000-0000-0000-0000-000000000402', :'cx', '14000000-0000-0000-0000-000000000302', DATE '2026-12-01', 2500000, 26, 26, 2500000, 2500000, TRUE);

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('14000000-0000-0000-0000-000000000501', :'cx', :'ketua_uid', 'BCA', '****4444', 'Kas D', 'Bendahara');

INSERT INTO opening_balances (complex_id, bank_account_id, balance_date, amount_idr)
VALUES (:'cx', '14000000-0000-0000-0000-000000000501', DATE '2026-01-01', 100000);

INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
VALUES (:'cx', '14000000-0000-0000-0000-000000000501', 'income', 'Iuran', 500000, DATE '2026-12-14', 'Setor', :'ketua_uid');

-- K-01: Pending user cannot read complex users, but can read own registration_requests.
SELECT pg_temp.as_user('t14_pending');
SELECT is((SELECT count(*) FROM users WHERE complex_id = :'cx'), 0::bigint, 'K-01: pendaftar menunggu tidak bisa baca users kompleks');
SELECT is((SELECT count(*) FROM registration_requests WHERE id = '14000000-0000-0000-0000-000000000201'), 1::bigint, 'K-01: pendaftar menunggu tetap bisa lihat pengajuannya sendiri');
RESET ROLE;

-- K-01 / KA-01: Rejecting registration keeps user isolated from complex tables while allowing rejection note visibility.
SELECT pg_temp.as_user('t14_ketua');
SELECT approve_registration('14000000-0000-0000-0000-000000000201', FALSE, 'Data tidak valid');
RESET ROLE;

SELECT pg_temp.as_user('t14_pending');
SELECT is((SELECT count(*) FROM users WHERE complex_id = :'cx'), 0::bigint, 'KA-01: pendaftar yang ditolak tetap terisolasi dari users komplek');
RESET ROLE;

-- K-07: get_account_balances returns exact sum (100000 + 500000 = 600000).
SELECT pg_temp.as_user('t14_ketua');
SELECT is(
  (SELECT balance_idr FROM get_account_balances() WHERE bank_account_id = '14000000-0000-0000-0000-000000000501'),
  600000::bigint,
  'K-07: get_account_balances mengembalikan saldo akurat'
);
RESET ROLE;

-- K-08: Guard 1 can read own payslip (1 row), cannot read Guard 2's payslip, and cannot request cash advance for Guard 2.
SELECT pg_temp.as_user('t14_guard1');
SELECT is((SELECT count(*) FROM payslips), 1::bigint, 'K-08: satpam hanya melihat slip gajinya sendiri');
SELECT is((SELECT count(*) FROM payslips WHERE guard_id = '14000000-0000-0000-0000-000000000302'), 0::bigint, 'K-08: satpam 1 tidak bisa membaca slip satpam 2');
SELECT throws_ok(
  $$SELECT request_cash_advance('14000000-0000-0000-0000-000000000302', 200000, 'Kasbon palsu')$$,
  'P0001',
  'FORBIDDEN: Tidak berhak mengajukan kasbon untuk satpam ini.',
  'K-08: satpam 1 dilarang mengajukan kasbon atas nama satpam 2'
);
SELECT lives_ok(
  $$SELECT request_cash_advance('14000000-0000-0000-0000-000000000301', 150000, 'Keperluan pribadi')$$,
  'K-08: satpam 1 tetap bisa mengajukan kasbon untuk dirinya sendiri'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
