-- supabase/tests/06_vehicles_test.sql
-- pgTAP regression tests for migration 0041 (add_vehicle, remove_vehicle).

BEGIN;
SELECT plan(7);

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

SELECT pg_temp.as_user('v06_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Anggrek', 'Ketua A', '0811000011', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('60000000-0000-0000-0000-000000000101', :'cx', 'v06_warga1', 'Warga 1', '08120001', 'warga', TRUE),
  ('60000000-0000-0000-0000-000000000102', :'cx', 'v06_warga2', 'Warga 2', '08120002', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('60000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'Gang 1', 11, 'occupied'),
  ('60000000-0000-0000-0000-000000000002', :'cx', 'A', '2', 'Gang 1', 12, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '60000000-0000-0000-0000-000000000001', '60000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '60000000-0000-0000-0000-000000000002', '60000000-0000-0000-0000-000000000102', 'owner');

-- 1. Warga 1 adds a vehicle to their own house
SELECT pg_temp.as_user('v06_warga1');
SELECT add_vehicle('60000000-0000-0000-0000-000000000001', 'b 1234 abc', 'Motor', 'Honda Beat Hitam') AS veh_id \gset
SELECT isnt(:'veh_id'::UUID, NULL, 'warga 1 dapat menambahkan kendaraan');
RESET ROLE;
SELECT is(
  (SELECT new_value #>> '{}' FROM audit_logs WHERE target_table = 'vehicles' AND target_id = :'veh_id'::UUID),
  'Honda Beat Hitam',
  'audit_logs.new_value tersimpan sebagai JSONB yang valid'
);

-- 2. Duplicate normalized plate is rejected
SELECT pg_temp.as_user('v06_warga1');
SELECT throws_ok(
  $$SELECT add_vehicle('60000000-0000-0000-0000-000000000001', 'B1234ABC', 'Motor', 'Beat Duplikat')$$,
  'P0001', NULL,
  'plat nomor ganda ditolak'
);

-- 3. Warga 1 cannot add a vehicle to Warga 2's house
SELECT throws_ok(
  $$SELECT add_vehicle('60000000-0000-0000-0000-000000000002', 'B 9999 XYZ', 'Mobil', 'Avanza')$$,
  'P0001', NULL,
  'warga tidak bisa menambah kendaraan di rumah orang lain'
);
RESET ROLE;

-- 4. Warga 2 cannot remove Warga 1's vehicle
SELECT pg_temp.as_user('v06_warga2');
SELECT throws_ok(
  format($$SELECT remove_vehicle('%s')$$, :'veh_id'),
  'P0001', NULL,
  'warga lain tidak bisa menghapus kendaraan'
);
RESET ROLE;

-- 5-6. Warga 1 can remove their own vehicle
SELECT pg_temp.as_user('v06_warga1');
SELECT lives_ok(
  format($$SELECT remove_vehicle('%s')$$, :'veh_id'),
  'warga 1 dapat menghapus kendaraannya sendiri'
);
SELECT is(
  (SELECT count(*)::INT FROM vehicles WHERE id = :'veh_id'::UUID),
  0,
  'kendaraan terhapus dari tabel vehicles'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
