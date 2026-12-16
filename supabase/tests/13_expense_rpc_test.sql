-- supabase/tests/13_expense_rpc_test.sql
-- Behavioral pgTAP tests for K-02 (record_expense_idempotent).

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

SELECT pg_temp.as_user('t13_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Melati Uji', 'Ketua M', '0811', 100000, 50000) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't13_ketua' \gset

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('13000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****9999', 'Kas M', 'Bendahara');

INSERT INTO opening_balances (complex_id, bank_account_id, balance_date, amount_idr)
VALUES (:'cx', '13000000-0000-0000-0000-000000000301', DATE '2026-01-01', 500000);

SELECT pg_temp.as_user('t13_ketua');
SELECT (record_expense_idempotent(
  '13000000-0000-0000-0000-00000000e001',
  '13000000-0000-0000-0000-000000000301',
  'Operasional',
  125000,
  'Beli lampu pos',
  DATE '2026-12-14'
)->>'new_balance_idr')::bigint AS bal1 \gset

SELECT is(:'bal1'::bigint, 375000::bigint, 'K-02: saldo baru dihitung dari opening_balances - pengeluaran');

-- Idempotent replay returns same balance without inserting a second transaction.
SELECT (record_expense_idempotent(
  '13000000-0000-0000-0000-00000000e001',
  '13000000-0000-0000-0000-000000000301',
  'Operasional',
  125000,
  'Beli lampu pos',
  DATE '2026-12-14'
)->>'new_balance_idr')::bigint AS bal2 \gset
RESET ROLE;

SELECT is(:'bal2'::bigint, 375000::bigint, 'K-02: panggilan ulang idempoten mengembalikan saldo sama');
SELECT is(
  (SELECT count(*) FROM transactions WHERE complex_id = :'cx' AND tx_type = 'expense'),
  1::bigint,
  'K-02: hanya ada satu baris transaksi pengeluaran'
);

SELECT pg_temp.as_user('t13_ketua');
SELECT throws_ok(
  $$SELECT record_expense_idempotent(
      '13000000-0000-0000-0000-00000000e002',
      '13000000-0000-0000-0000-000000000301',
      'Operasional', 0, 'Nol', DATE '2026-12-14')$$,
  'P0001', 'INVALID_EXPENSE',
  'K-02: pengeluaran 0 rupiah ditolak'
);

SELECT * FROM finish();
ROLLBACK;
