-- supabase/tests/96_wajah_satpam_bertugas_test.sql
-- pgTAP: warga hanya melihat selfie satpam yang sedang bertugas (0143).

BEGIN;
SELECT plan(6);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('g96_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek 96', 'Ketua 96', '0811000096', 100000, 50000) \gset
SELECT pg_temp.as_user('g96_ketua_lain');
SELECT complex_id AS lain FROM create_complex('Komplek 96 Lain', 'Ketua Lain', '0811000097', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('96000000-0000-0000-0000-000000000101', :'cx', 'g96_warga', 'Warga 96', '08120096', 'warga', TRUE),
  ('96000000-0000-0000-0000-000000000102', :'cx', 'g96_satpam', 'Satpam 96', '081300960001', 'satpam', TRUE),
  ('96000000-0000-0000-0000-000000000103', :'lain', 'g96_warga_lain', 'Warga Lain', '08120097', 'warga', TRUE);
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('96000000-0000-0000-0000-000000000201', :'cx', '96000000-0000-0000-0000-000000000102', 'permanent', 'personal', 'hash', CURRENT_DATE);
INSERT INTO shifts (complex_id, code, label, start_hour, end_hour)
VALUES (:'cx', 'pagi', 'Shift Uji', 0, 8) ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id::uuid, :'cx'::uuid, CURRENT_DATE - v.n, s.id, '96000000-0000-0000-0000-000000000201', FALSE, TRUE
FROM shifts s, (VALUES ('96000000-0000-0000-0000-000000000301', 0), ('96000000-0000-0000-0000-000000000302', 1)) v(id, n)
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('selfies', :'cx' || '/hari_ini.jpg', 'g96_satpam', '{"size": 1000, "eTag": "e96-1"}'),
  ('selfies', :'cx' || '/kemarin.jpg', 'g96_satpam', '{"size": 1000, "eTag": "e96-2"}');
INSERT INTO attendance (id, complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url) VALUES
  ('96000000-0000-0000-0000-000000000401', :'cx', '96000000-0000-0000-0000-000000000302', '96000000-0000-0000-0000-000000000201',
   NOW() - INTERVAL '20 hours', NOW() - INTERVAL '12 hours', :'cx' || '/kemarin.jpg'),
  ('96000000-0000-0000-0000-000000000402', :'cx', '96000000-0000-0000-0000-000000000301', '96000000-0000-0000-0000-000000000201',
   NOW() - INTERVAL '1 hour', NULL, :'cx' || '/hari_ini.jpg');

GRANT SELECT ON storage.objects TO authenticated;
SELECT pg_temp.as_user('g96_warga');
SELECT is((SELECT array_agg(name) FROM storage.objects WHERE bucket_id = 'selfies'),
  ARRAY[:'cx' || '/hari_ini.jpg'], 'warga hanya melihat selfie satpam yang sedang bertugas');
SELECT pg_temp.as_user('g96_warga_lain');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'selfies'), 0,
  'warga komplek lain tidak melihat selfie');
SELECT pg_temp.as_user('g96_ketua');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'selfies'), 2,
  'pengurus tetap melihat semua selfie kompleknya');
RESET ROLE;

UPDATE attendance SET hijack_reported_at = NOW() WHERE id = '96000000-0000-0000-0000-000000000402';
SELECT pg_temp.as_user('g96_warga');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'selfies'), 0,
  'absen yang dilaporkan "Bukan saya" tertutup untuk warga');
RESET ROLE;

UPDATE attendance SET hijack_reported_at = NULL, login_at = NOW() - INTERVAL '30 hours'
WHERE id = '96000000-0000-0000-0000-000000000402';
SELECT pg_temp.as_user('g96_warga');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'selfies'), 0,
  'absen yang lupa ditutup tidak membuka foto lebih dari 24 jam');
RESET ROLE;

UPDATE attendance SET login_at = NOW() - INTERVAL '1 hour', logout_at = NOW()
WHERE id = '96000000-0000-0000-0000-000000000402';
SELECT pg_temp.as_user('g96_warga');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'selfies'), 0,
  'sesudah shift selesai, selfie tertutup lagi untuk warga');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
