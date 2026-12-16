-- supabase/tests/62_ab16_storage_owner_and_guard_photo_test.sql
-- AB-16: file storage hanya bisa diganti pemiliknya, nota tulis-sekali,
-- foto satpam wajib unggahan sendiri, dan pemeriksaan isi file.
BEGIN;
SELECT plan(16);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t62_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T62', 'Ketua T62', '081262000101',
  'A', '01', 'occupied', 'BCA', '6212223334', 'Ketua T62',
  100000, 50000, 'op-t62-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't62_ketua' \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('62000000-0000-0000-0000-000000000121', :'cx', 't62_satpam_a', 'Pak Anto', '081262000121', 'satpam', TRUE),
  ('62000000-0000-0000-0000-000000000122', :'cx', 't62_satpam_b', 'Pak Budi', '081262000122', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('62000000-0000-0000-0000-000000000221', :'cx', '62000000-0000-0000-0000-000000000121', 'permanent', 'personal', 'hash', CURRENT_DATE),
  ('62000000-0000-0000-0000-000000000222', :'cx', '62000000-0000-0000-0000-000000000122', 'permanent', 'post_shared', 'hash', CURRENT_DATE);
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't62_pos', 'Pos Depan', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('62000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '62000000-0000-0000-0000-000000000601', :'cx'::uuid, CURRENT_DATE, s.id,
       '62000000-0000-0000-0000-000000000222'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
-- Pak Budi sedang absen di HP Pos.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES (:'cx', '62000000-0000-0000-0000-000000000601', '62000000-0000-0000-0000-000000000222',
        NOW() - INTERVAL '1 hour', NULL, 'selfies/t62b.jpg', 't62_pos');

INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('avatars', :'cx' || '/2026/12/ketua.jpg', 't62_ketua', '{"size": 1000}'),
  ('avatars', :'cx' || '/2026/12/anto.jpg', 't62_satpam_a', '{"size": 1000}'),
  ('avatars', :'cx' || '/2026/12/pos.jpg', 't62_pos', '{"size": 1000}');

-- 1-3. Policy storage.
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'rls_storage_complex_update'
      AND qual NOT LIKE '%expense-receipts%'
      AND qual LIKE '%owner_id%'
      AND with_check LIKE '%owner_id%'
  ),
  '1. Ganti file hanya untuk pemiliknya, nota pengeluaran tulis-sekali'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'rls_storage_complex_insert'
      AND with_check LIKE '%avatars%is_executive_committee%'
  ),
  '2. Unggah avatar hanya pengurus inti atau satpam'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'rls_storage_upload_quota' AND permissive = 'RESTRICTIVE'
  ),
  '3. Batas kuota unggah tetap berlaku'
);

-- 4-6. Pengurus.
SELECT pg_temp.as_user('t62_ketua');
SELECT throws_ok(
  format($$SELECT set_guard_photo('62000000-0000-0000-0000-000000000221', '%s/2026/12/belum_ada.jpg')$$, :'cx'),
  'P0001', 'INVALID_PHOTO_PATH', '4. Foto yang belum diunggah ditolak');
SELECT throws_ok(
  format($$SELECT set_guard_photo('62000000-0000-0000-0000-000000000221', '%s/2026/12/anto.jpg')$$, :'cx'),
  'P0001', 'INVALID_PHOTO_PATH', '5. Foto unggahan akun lain ditolak');
SELECT is(
  (set_guard_photo('62000000-0000-0000-0000-000000000221', :'cx' || '/2026/12/ketua.jpg')) ->> 'photo_url',
  :'cx' || '/2026/12/ketua.jpg', '6. Pengurus bisa memasang foto unggahannya sendiri');
RESET ROLE;

-- 7-8. Satpam dari akun pribadi.
SELECT pg_temp.as_user('t62_satpam_a');
SELECT throws_ok(
  format($$SELECT set_guard_photo('62000000-0000-0000-0000-000000000222', '%s/2026/12/anto.jpg')$$, :'cx'),
  'P0001', 'FORBIDDEN', '7. Satpam tidak bisa mengganti foto satpam lain');
SELECT is(
  (set_guard_photo('62000000-0000-0000-0000-000000000221', :'cx' || '/2026/12/anto.jpg')) ->> 'photo_url',
  :'cx' || '/2026/12/anto.jpg', '8. Satpam bisa mengganti fotonya sendiri');
RESET ROLE;

-- 9-10. HP Pos hanya untuk satpam yang sedang absen di HP itu.
SELECT pg_temp.as_user('t62_pos');
SELECT throws_ok(
  format($$SELECT set_guard_photo('62000000-0000-0000-0000-000000000221', '%s/2026/12/pos.jpg')$$, :'cx'),
  'P0001', 'FORBIDDEN', '9. HP Pos tidak bisa mengganti foto satpam yang tidak absen di situ');
SELECT is(
  (set_guard_photo('62000000-0000-0000-0000-000000000222', :'cx' || '/2026/12/pos.jpg')) ->> 'photo_url',
  :'cx' || '/2026/12/pos.jpg', '10. HP Pos bisa mengganti foto satpam yang sedang absen di situ');
RESET ROLE;

-- 11. Hapus foto tetap bisa.
SELECT pg_temp.as_user('t62_ketua');
SELECT is(
  (set_guard_photo('62000000-0000-0000-0000-000000000221', NULL)) ->> 'photo_url',
  NULL, '11. Pengurus bisa menghapus foto satpam');
RESET ROLE;

-- 12-16. Pemeriksaan isi file.
SELECT ok(
  (SELECT count(*) FROM public.list_unscanned_uploads(500) u WHERE u.name LIKE :'cx' || '/%') = 3,
  '12. File baru masuk daftar periksa');
SELECT is(
  public.record_upload_scans(jsonb_build_array(
    jsonb_build_object('bucket_id', 'avatars', 'name', :'cx' || '/2026/12/ketua.jpg', 'result', 'image', 'detected', 'jpeg'),
    jsonb_build_object('bucket_id', 'avatars', 'name', :'cx' || '/2026/12/pos.jpg', 'result', 'not_image', 'detected', 'html'),
    jsonb_build_object('bucket_id', 'avatars', 'name', 'x', 'result', 'bohong'))),
  2, '13. Hasil periksa disimpan, hasil tidak dikenal diabaikan');
SELECT ok(
  (SELECT count(*) FROM public.list_unscanned_uploads(500) u WHERE u.name LIKE :'cx' || '/%') = 1,
  '14. File yang sudah diperiksa tidak diperiksa ulang');
SELECT ok(
  NOT has_function_privilege('authenticated', 'public.list_unscanned_uploads(int)', 'EXECUTE')
  AND NOT has_function_privilege('authenticated', 'public.record_upload_scans(jsonb)', 'EXECUTE'),
  '15. Aplikasi tidak bisa memanggil fungsi pemeriksaan');
SELECT ok(
  NOT has_table_privilege('authenticated', 'app.upload_scans', 'SELECT'),
  '16. Aplikasi tidak bisa membaca catatan pemeriksaan');

SELECT * FROM finish();
ROLLBACK;
