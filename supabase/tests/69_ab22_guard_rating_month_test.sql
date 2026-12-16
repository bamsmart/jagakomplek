-- supabase/tests/69_ab22_guard_rating_month_test.sql
-- AB-22: penilaian satpam hanya bulan ini/bulan lalu; rumah baru tidak dihitung.
BEGIN;
SELECT plan(10);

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

SELECT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date AS this_month \gset
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month')::date AS prev_month \gset
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS next_month \gset
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '2 month')::date AS old_month \gset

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
   NOW() - INTERVAL '60 days', NOW() - INTERVAL '60 days'),
  (:'cx', '69000000-0000-0000-0000-000000000002', '69000000-0000-0000-0000-000000000102', 'owner',
   NOW() - INTERVAL '3 days', NOW() - INTERVAL '3 days');
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('69000000-0000-0000-0000-000000000201', :'cx', '69000000-0000-0000-0000-000000000103',
   'permanent', 'post_shared', 'hash', DATE '2026-01-01');

SELECT pg_temp.as_user('t69_lama');
SELECT throws_ok(
  format($$SELECT public.submit_guard_ratings(%L::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]')$$, :'next_month'),
  'P0001', 'INVALID_MONTH', '1. Bulan depan ditolak');
SELECT throws_ok(
  format($$SELECT public.submit_guard_ratings(%L::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]')$$, :'old_month'),
  'P0001', 'INVALID_MONTH', '2. Dua bulan lalu ditolak');
SELECT throws_ok(
  format($$SELECT public.submit_guard_ratings(%L::date, '[{"guard_id":"69000000-0000-0000-0000-000000000999","stars":5}]')$$, :'prev_month'),
  'P0001', 'INVALID_RATING', '3. Satpam yang bukan dari komplek ini ditolak');
SELECT throws_ok(
  format($$SELECT public.submit_guard_ratings(%L::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5},{"guard_id":"69000000-0000-0000-0000-000000000201","stars":1}]')$$, :'prev_month'),
  'P0001', 'INVALID_RATING', '4. Satpam yang sama dua kali dalam satu kiriman ditolak');
SELECT is(
  public.submit_guard_ratings(:'prev_month'::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]'),
  1, '5. Bulan lalu boleh dinilai');
SELECT is(
  public.submit_guard_ratings(:'this_month'::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":4}]'),
  1, '6. Bulan ini boleh dinilai');
RESET ROLE;

SELECT ok(
  (SELECT bool_and(is_counted) FROM public.ratings
   WHERE house_id = '69000000-0000-0000-0000-000000000001'),
  '7. Nilai dari rumah lama dihitung');

SELECT pg_temp.as_user('t69_baru');
SELECT is(
  public.submit_guard_ratings(:'prev_month'::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":1}]'),
  1, '8. Rumah yang baru 3 hari tetap bisa mengirim');
RESET ROLE;
SELECT is(
  (SELECT is_counted FROM public.ratings WHERE house_id = '69000000-0000-0000-0000-000000000002'),
  FALSE, '9. Nilai rumah yang baru disetujui < 14 hari tidak dihitung');

SELECT pg_temp.as_user('t69_ketua');
SELECT public.lock_monthly_guard_ratings(:'prev_month'::date);
RESET ROLE;
SELECT pg_temp.as_user('t69_lama');
SELECT throws_like(
  format($$SELECT public.submit_guard_ratings(%L::date, '[{"guard_id":"69000000-0000-0000-0000-000000000201","stars":5}]')$$, :'prev_month'),
  'RATING_LOCKED%', '10. Bulan lalu yang sudah dikunci tetap tertutup');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
