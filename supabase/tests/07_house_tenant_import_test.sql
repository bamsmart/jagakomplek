-- supabase/tests/07_house_tenant_import_test.sql
-- pgTAP regression tests for migration 0042 (register_tenant, update_house_status, merge_houses, import_houses).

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

SELECT pg_temp.as_user('h07_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Melati 7', 'Ketua 7', '0811000077', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('70000000-0000-0000-0000-000000000101', :'cx', 'h07_warga', 'Pemilik 1', '08120007', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('70000000-0000-0000-0000-000000000001', :'cx', 'B', '1', 'Gang 1', 21, 'occupied'),
  ('70000000-0000-0000-0000-000000000002', :'cx', 'B', '2', 'Gang 1', 22, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '70000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000101', 'owner');

-- 1. Owner registers tenant
SELECT pg_temp.as_user('h07_warga');
SELECT isnt(
  register_tenant('70000000-0000-0000-0000-000000000001', 'Pak Penyewa', '081399990000', (CURRENT_DATE + 30))::UUID,
  NULL,
  'pemilik dapat mengajukan penyewa'
);

-- 2. Non-committee cannot update house status
SELECT throws_ok(
  $$SELECT update_house_status('70000000-0000-0000-0000-000000000001', 'vacant')$$,
  'P0001', NULL,
  'warga biasa tidak dapat mengubah status rumah'
);
RESET ROLE;

-- 3-4. Committee updates house status and merges houses
SELECT pg_temp.as_user('h07_ketua');
SELECT lives_ok(
  $$SELECT update_house_status('70000000-0000-0000-0000-000000000002', 'vacant')$$,
  'pengurus dapat mengubah status rumah'
);
SELECT lives_ok(
  $$SELECT merge_houses('70000000-0000-0000-0000-000000000002', '70000000-0000-0000-0000-000000000001')$$,
  'pengurus dapat menggabungkan rumah'
);

-- 5-6. Committee imports houses (deduplicates B-01)
SELECT is(
  import_houses('[
    {"block":"B","number":"01","gang":"Gang 1","status":"occupied"},
    {"block":"C","number":"1","gang":"Gang 2","status":"occupied"},
    {"block":"C","number":"2","gang":"Gang 2","status":"vacant"}
  ]'::jsonb),
  2,
  'import_houses mengabaikan duplikat B-01 dan menambahkan 2 rumah baru'
);
SELECT is(
  (SELECT status FROM houses WHERE complex_id = :'cx' AND block = 'C' AND number = '2'),
  'vacant',
  'rumah hasil impor tersimpan dengan status yang benar'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
