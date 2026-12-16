-- supabase/tests/29_ta02_delta_sync_test.sql
-- TA-02: Verify updated_at triggers & role-scoped get_changes_since(p_since).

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

SELECT pg_temp.as_user('t29_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Delta', 'Ketua D', '08127770001', 100000, 0) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('29000000-0000-0000-0000-000000000101', :'cx', 't29_satpam', 'Satpam Delta', '08127770002', 'satpam', TRUE);

-- create_complex (versi singkat) tidak membuat rumah & rekening; siapkan manual.
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't29_ketua' \gset
INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
VALUES (:'cx', 'D', '1', 'Gang 1', 101, 'occupied');
INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES (:'cx', :'ketua_uid', 'BCA', '****0002', 'Ketua D', 'Ketua');
SELECT id AS house_id FROM houses WHERE complex_id = :'cx' LIMIT 1 \gset
SELECT id AS bank_id FROM bank_accounts WHERE complex_id = :'cx' LIMIT 1 \gset
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't29_ketua' \gset

-- Baseline cursor in the future -> no changes
SELECT pg_temp.as_user('t29_ketua');
SELECT is(
  (public.get_changes_since(NOW() + INTERVAL '1 hour') -> 'changed_slices')::text,
  '[]',
  'TA-02: get_changes_since tanpa perubahan mengembalikan array kosong'
);
RESET ROLE;

-- Insert a transaction and update a house after v_cursor
SELECT NOW() - INTERVAL '1 second' AS t_before \gset

INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
VALUES (:'cx', :'bank_id', 'income', 'Iuran', 50000, DATE '2026-12-14', 'Delta tx', :'ketua_uid');

UPDATE houses SET gang = 'Blok Z' WHERE id = :'house_id';

SELECT pg_temp.as_user('t29_ketua');
SELECT ok(
  (public.get_changes_since(:'t_before'::timestamptz) -> 'changed_slices') ? 'finance',
  'TA-02: Pengurus melihat slice finance setelah transaksi baru'
);
SELECT ok(
  (public.get_changes_since(:'t_before'::timestamptz) -> 'changed_slices') ? 'residents',
  'TA-02: Trigger updated_at menandai slice residents setelah update house'
);
RESET ROLE;

-- Guard session does NOT see finance slice in get_changes_since
SELECT pg_temp.as_user('t29_satpam');
SELECT ok(
  NOT ((public.get_changes_since(:'t_before'::timestamptz) -> 'changed_slices') ? 'finance'),
  'TA-02: Satpam tidak menerima sinyal slice finance di get_changes_since'
);
SELECT ok(
  (public.get_changes_since(:'t_before'::timestamptz) -> 'changed_slices') ? 'residents',
  'TA-02: Satpam tetap menerima slice residents'
);
RESET ROLE;

-- Anon rejected
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$SELECT public.get_changes_since(NOW() - INTERVAL '1 day')$$,
  '42501', NULL,
  'TA-02: anon tidak dapat memanggil get_changes_since'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
