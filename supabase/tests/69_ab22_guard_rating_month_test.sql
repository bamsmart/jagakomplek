-- supabase/tests/69_ab22_guard_rating_month_test.sql
-- AB-22: penilaian satpam hanya bulan berjalan, tanggal 20 sampai akhir bulan (WIB);
-- rumah baru tidak dihitung. Waktu diuji lewat app.ab22_submit_guard_ratings.
BEGIN;
SELECT plan(13);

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
-- Hanya di dalam tes ini (dibatalkan di akhir): izinkan memanggil fungsi isi
-- dengan waktu pilihan.
GRANT EXECUTE ON FUNCTION app.ab22_submit_guard_ratings(DATE, JSONB, TIMESTAMPTZ) TO authenticated;

SELECT pg_temp.as_user('t69_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T69', 'Ketua T69', '081269000101',
  'A', '01', 'occupied', 'BCA', '6912223334', 'Ketua T69',
  100000, 50000, 'op-t69-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('69000000-0000-0000-0000-000000000101', :'cx', 't69_lama', 'Warga Lama', '081269000102', 'warga', TRUE),
  ('69000000-0000-0000-0000-000000000102', :'cx', 't69_baru', 'Warga Baru', '081269000103', 'warga', TRUE),
  ('69000000-0000-0000-0000-000000000103', :'cx', 't69_satpam', 'Satpam T69', '081269000104', 'satpam', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('69000000-0000-0000-0000-000000000001', :'cx', 'B', '1', 'Gang 1', 691, 'occupied'),
  ('69000000-0000-0000-0000-000000000002', :'cx', 'B', '2', 'Gang 1', 692, 'occupied');
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_at, created_at) VALUES
  (:'cx', '69000000-0000-0000-0000-000000000001', '69000000-0000-0000-0000-000000000101', 'owner',
   TIMESTAMPTZ '2026-09-01 10:00+07', TIMESTAMPTZ '2026-09-01 10:00+07'),
  (:'cx', '69000000-0000-0000-0000-000000000002', '69000000-0000-0000-0000-000000000102', 'owner',
   TIMESTAMPTZ '2026-11-27 10:00+07', TIMESTAMPTZ '2026-11-27 10:00+07');
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('69000000-0000-0000-0000-000000000201', :'cx', '69000000-0000-0000-0000-000000000103',
   'permanent', 'post_shared', 'hash', DATE '2026-01-01');

SELECT pg_temp.as_user('t69_lama');
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-12-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-11-25 10:00+07')$$,
  'P0001', 'INVALID_MONTH', '1. Bulan depan ditolak');
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-10-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-11-25 10:00+07')$$,
  'P0001', 'INVALID_MONTH', '2. Bulan lalu ditolak');
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-11-19 23:30+07')$$,
  'P0001', 'RATING_NOT_OPEN', '3. Tanggal 19 belum dibuka');
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000999","stars":5}]', TIMESTAMPTZ '2026-11-25 10:00+07')$$,
  'P0001', 'INVALID_RATING', '4. Satpam yang bukan dari komplek ini ditolak');
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5},{"guard_id":"69000000-0000-0000-0000-000000000201","stars":1}]', TIMESTAMPTZ '2026-11-25 10:00+07')$$,
  'P0001', 'INVALID_RATING', '5. Satpam yang sama dua kali dalam satu kiriman ditolak');
-- 20 Nov 00.30 WIB = 19 Nov 17.30 UTC: batas memakai tanggal WIB.
SELECT is(app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-11-20 00:30+07'), 1,
  '6. Tanggal 20 jam 00.30 WIB sudah dibuka');
RESET ROLE;

SELECT ok(
  (SELECT bool_and(is_counted) FROM public.ratings
   WHERE house_id = '69000000-0000-0000-0000-000000000001'),
  '7. Nilai dari rumah lama dihitung');

SELECT pg_temp.as_user('t69_baru');
SELECT is(app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":1}]', TIMESTAMPTZ '2026-11-30 23:00+07'), 1,
  '8. Rumah yang baru 3 hari tetap bisa mengirim di hari terakhir bulan');
RESET ROLE;
SELECT is(
  (SELECT is_counted FROM public.ratings WHERE house_id = '69000000-0000-0000-0000-000000000002'),
  FALSE, '9. Nilai rumah yang baru disetujui < 14 hari tidak dihitung');

SELECT pg_temp.as_user('t69_lama');
SELECT throws_like(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-11-26 10:00+07')$$,
  'ALREADY_RATED%', '10. Satu rumah satu kiriman per bulan');
-- 1 Des 00.30 WIB: penilaian November sudah tertutup.
SELECT throws_ok(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-11-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-12-01 00:30+07')$$,
  'P0001', 'INVALID_MONTH', '11. Setelah bulan berganti, bulan itu tertutup');
RESET ROLE;

SELECT pg_temp.as_user('t69_ketua');
SELECT public.lock_monthly_guard_ratings(DATE '2026-12-01');
RESET ROLE;
SELECT pg_temp.as_user('t69_lama');
SELECT throws_like(
  $$SELECT app.ab22_submit_guard_ratings(DATE '2026-12-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]', TIMESTAMPTZ '2026-12-22 10:00+07')$$,
  'RATING_LOCKED%', '12. Bulan yang sudah dikunci pengurus tertutup');
-- Jalur yang dipanggil aplikasi selalu memakai waktu sekarang.
SELECT throws_ok(
  $$SELECT public.submit_guard_ratings(DATE '2020-01-01', '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]')$$,
  'P0001', 'INVALID_MONTH', '13. submit_guard_ratings menolak bulan lama');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
