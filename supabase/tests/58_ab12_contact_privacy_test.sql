-- supabase/tests/58_ab12_contact_privacy_test.sql
-- AB-12: nomor HP dan email warga hanya terbaca lewat fungsi yang memeriksa peran.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t58_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T58', 'Ketua T58', '08111111158', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't58_ketua' \gset
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved) VALUES
  ('58000000-0000-0000-0000-000000000101', :'cx', 't58_warga1', 'Warga Satu', '081258000001', 'satu@contoh.id', 'warga', TRUE),
  ('58000000-0000-0000-0000-000000000102', :'cx', 't58_warga2', 'Warga Dua', '081258000002', 'dua@contoh.id', 'warga', TRUE),
  ('58000000-0000-0000-0000-000000000103', :'cx', 't58_satpam', 'Satpam T58', '081258000003', NULL, 'satpam', TRUE);
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('58000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied'),
  ('58000000-0000-0000-0000-000000000002', :'cx', 'A', '2', 'A', 2, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '58000000-0000-0000-0000-000000000001', '58000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '58000000-0000-0000-0000-000000000002', '58000000-0000-0000-0000-000000000102', 'owner');

-- 1. Warga tidak bisa membaca kolom HP langsung.
SELECT pg_temp.as_user('t58_warga1');
SELECT throws_ok(
  $$SELECT phone FROM users$$,
  '42501', NULL,
  'AB-12: warga tidak bisa membaca nomor HP langsung dari tabel'
);
-- 2. Nama tetap bisa dibaca.
SELECT is(
  (SELECT count(*)::int FROM users WHERE full_name = 'Warga Dua'),
  1,
  'AB-12: nama warga tetap terbaca'
);
-- 3. Warga lain -> FORBIDDEN.
SELECT throws_ok(
  $$SELECT get_contact('58000000-0000-0000-0000-000000000102')$$,
  'P0001', 'FORBIDDEN',
  'AB-12: warga tidak bisa melihat kontak warga lain'
);
-- 4. Warga bisa melihat kontak pengurus.
SELECT is(
  get_contact(:'ketua_uid')->>'phone',
  '08111111158',
  'AB-12: warga bisa melihat nomor pengurus'
);
-- 5. Daftar kontak warga: dirinya sendiri dan pengurus saja.
SELECT is(
  (SELECT count(*)::int FROM list_contacts()),
  2,
  'AB-12: daftar kontak warga hanya berisi dirinya dan pengurus'
);
-- 6. Email pengurus tidak ikut ke warga.
SELECT ok(
  (SELECT email IS NULL FROM list_contacts() WHERE user_id = :'ketua_uid'),
  'AB-12: email pengurus tidak dikirim ke warga'
);
RESET ROLE;

-- 7-8. Pengurus melihat semua dan tercatat di audit.
SELECT pg_temp.as_user('t58_ketua');
SELECT is(
  get_contact('58000000-0000-0000-0000-000000000102')->>'phone',
  '081258000002',
  'AB-12: pengurus bisa melihat kontak warga'
);
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM audit_logs WHERE complex_id = :'cx' AND module = 'privacy'
          AND target_id = '58000000-0000-0000-0000-000000000102'),
  'AB-12: pembacaan kontak oleh pengurus tercatat di audit'
);

-- 9-10. Satpam: hanya rumah dengan alarm aktif.
SELECT pg_temp.as_user('t58_satpam');
SELECT throws_ok(
  $$SELECT get_contact('58000000-0000-0000-0000-000000000101')$$,
  'P0001', 'FORBIDDEN',
  'AB-12: satpam tidak bisa melihat kontak rumah tanpa alarm'
);
RESET ROLE;
INSERT INTO emergency_alerts (complex_id, house_id, triggered_by, incident_type, status)
VALUES (:'cx', '58000000-0000-0000-0000-000000000001', '58000000-0000-0000-0000-000000000101', 'medis', 'sent');
SELECT pg_temp.as_user('t58_satpam');
SELECT is(
  get_contact('58000000-0000-0000-0000-000000000101')->>'phone',
  '081258000001',
  'AB-12: satpam bisa melihat kontak rumah yang alarmnya aktif'
);
RESET ROLE;

-- 11. Batas 30 kali per jam.
SELECT pg_temp.as_user('t58_ketua');
SELECT throws_ok(
  $$SELECT get_contact('58000000-0000-0000-0000-000000000101') FROM generate_series(1, 31)$$,
  'P0001', 'RATE_LIMITED',
  'AB-12: membaca kontak dibatasi 30 kali per jam'
);
RESET ROLE;

-- 12. Riwayat alarm yang sudah selesai milik rumah lain tidak terlihat warga.
UPDATE emergency_alerts SET status = 'resolved', resolved_at = NOW(), resolution_note = 'Sudah ditangani'
WHERE house_id = '58000000-0000-0000-0000-000000000001';
SELECT pg_temp.as_user('t58_warga2');
SELECT is(
  (SELECT count(*)::int FROM emergency_alerts),
  0,
  'AB-12: warga tidak melihat riwayat alarm rumah lain'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
