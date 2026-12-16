-- supabase/tests/64_ab18_notification_limits_test.sql
-- AB-18: batas notifikasi dari ganti nomor WA, pengumuman, dan token push.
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

SELECT pg_temp.as_user('t64_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T64', 'Ketua T64', '081264000101',
  'A', '01', 'occupied', 'BCA', '6412223334', 'Ketua T64',
  100000, 50000, 'op-t64-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('64000000-0000-0000-0000-000000000101', :'cx', 't64_warga', 'Warga A', '081264000102', 'warga', TRUE);

-- 1-4. Ganti nomor WA.
SELECT pg_temp.as_user('t64_warga');
SELECT ok((public.update_my_profile(p_new_phone => '081264000201') ->> 'phone_change_requested')::boolean,
  '1. Permintaan ganti nomor diterima');
SELECT ok((public.update_my_profile(p_new_phone => '081264000202') ->> 'phone_change_requested')::boolean,
  '2. Permintaan berikutnya menggantikan yang lama');
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE complex_id = :'cx' AND payload ->> 'type' = 'phone_change_requested'),
  1, '3. Hanya satu notifikasi ke pengurus untuk dua permintaan');
SELECT is((SELECT pending_phone FROM public.users WHERE auth_uid = 't64_warga'), '081264000202',
  '4. Nomor yang menunggu adalah permintaan terakhir');
SELECT pg_temp.as_user('t64_warga');
SELECT lives_ok($$SELECT public.update_my_profile(p_new_phone => '081264000203')$$,
  '5. Permintaan ketiga minggu ini masih boleh');
SELECT throws_ok($$SELECT public.update_my_profile(p_new_phone => '081264000204')$$,
  'P0001', 'RATE_LIMITED', '6. Permintaan keempat dalam seminggu ditolak');
RESET ROLE;

-- 7-10. Pengumuman.
SELECT pg_temp.as_user('t64_ketua');
SELECT is((public.publish_announcement('Info 1', 'Isi 1', TRUE) ->> 'important_downgraded')::boolean, FALSE,
  '7. Pengumuman penting pertama hari ini tetap penting');
SELECT is((public.publish_announcement('Info 2', 'Isi 2', TRUE) ->> 'important_downgraded')::boolean, TRUE,
  '8. Pengumuman penting kedua hari ini terbit sebagai biasa');
SELECT public.publish_announcement('Info ' || g, 'Isi', FALSE) FROM generate_series(3, 5) g;
SELECT is((public.publish_announcement('Info 6', 'Isi 6', FALSE) ->> 'push_sent')::boolean, FALSE,
  '9. Pengumuman keenam hari ini terbit tanpa notifikasi');
RESET ROLE;
SELECT is(
  (SELECT count(DISTINCT payload ->> 'announcement_id')::int FROM public.notification_outbox
   WHERE complex_id = :'cx' AND payload ->> 'type' = 'announcement'),
  5, '10. Hanya lima pengumuman yang dikirim sebagai notifikasi');

-- 11-13. Token push.
SELECT pg_temp.as_user('t64_warga');
SELECT public.upsert_push_token('token-' || g, 'android') FROM generate_series(1, 4) g;
SELECT is((SELECT count(*)::int FROM public.push_tokens WHERE auth_sub = 't64_warga'), 3,
  '11. Paling banyak 3 token per akun');
SELECT throws_ok(format($$SELECT public.upsert_push_token(%L, 'android')$$, repeat('x', 4097)),
  'P0001', 'INVALID_PUSH_TOKEN', '12. Token terlalu panjang ditolak');
RESET ROLE;
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.push_tokens', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.push_tokens', 'UPDATE'),
  '13. Token hanya ditulis lewat aplikasi resmi (RPC), bukan langsung');

SELECT * FROM finish();
ROLLBACK;
