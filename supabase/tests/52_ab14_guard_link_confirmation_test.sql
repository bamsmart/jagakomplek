-- supabase/tests/52_ab14_guard_link_confirmation_test.sql
-- AB-14: link satpam berlaku 24 jam dan HP satpam baru aktif setelah dikonfirmasi pengurus.
BEGIN;
SELECT plan(15);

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

SELECT pg_temp.as_user('t52_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T52', 'Ketua T52', '081252000101',
  'A', '01', 'occupied', 'BCA', '5212223334', 'Ketua T52',
  100000, 50000, 'op-t52-create'
) \gset
SELECT guard_id AS gid, invite_code AS code
FROM public.add_guard_quick('Pak Anto', '081252000121', 'personal', 'permanent', NULL) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't52_ketua' \gset
SELECT user_id AS guard_user FROM public.guards WHERE id = :'gid' \gset

-- 1. Link satpam berlaku paling lama 24 jam.
SELECT ok((SELECT expires_at <= created_at + INTERVAL '1 day' FROM public.complex_invites WHERE code = :'code'),
  '1. Link satpam berlaku paling lama 24 jam');

-- 2-3. Membuka link belum menautkan akun.
SELECT pg_temp.as_user('t52_satpam');
SELECT is(public.accept_guard_invite(:'code', '482916', 'fp-t52')::text, :'gid',
  '2. Membuka link mengembalikan data satpam yang dimaksud');
RESET ROLE;
SELECT is((SELECT auth_uid FROM public.users WHERE id = :'guard_user'), NULL,
  '3. Sebelum dikonfirmasi, akun belum menjadi satpam');

-- 4. Pengurus diberi tahu.
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'ketua_id' AND payload->>'type' = 'guard_link_pending'
), '4. Pengurus diberi tahu saat link dibuka');

-- 5. Akun lain tidak bisa memakai link yang sedang menunggu.
SELECT pg_temp.as_user('t52_penyusup');
SELECT throws_ok(format($q$SELECT public.accept_guard_invite(%L, '739204', 'fp-x')$q$, :'code'),
  'P0001', 'INVITE_IN_USE', '5. Link yang sudah dibuka tidak bisa dipakai akun lain');
-- 6. Orang luar tidak bisa melihat daftar permintaan.
SELECT throws_ok($q$SELECT * FROM public.list_guard_link_requests()$q$,
  'P0001', 'NOT_SIGNED_IN', '6. Orang luar tidak bisa melihat permintaan HP satpam');
RESET ROLE;

-- 7. Pengurus melihat permintaan.
SELECT pg_temp.as_user('t52_ketua');
SELECT invite_id AS req_id FROM public.list_guard_link_requests() WHERE guard_id = :'gid' \gset
SELECT is((SELECT guard_name FROM public.list_guard_link_requests() WHERE invite_id = :'req_id'), 'Pak Anto',
  '7. Pengurus melihat nama satpam yang menunggu konfirmasi');
-- 8. Pengurus mengonfirmasi.
SELECT is(public.decide_guard_link(:'req_id', TRUE)::text, :'gid', '8. Pengurus mengonfirmasi HP satpam');
RESET ROLE;

SELECT is((SELECT auth_uid FROM public.users WHERE id = :'guard_user'), 't52_satpam',
  '9. Setelah dikonfirmasi, akun menjadi satpam');
SELECT ok((SELECT pin_hash = crypt('482916', pin_hash) FROM public.guards WHERE id = :'gid'),
  '10. PIN yang dipilih satpam dipakai');
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'guard_user' AND payload->>'type' = 'guard_link_approved'
), '11. Satpam diberi tahu HP-nya sudah dikonfirmasi');

-- 12. Link baru membatalkan link lama yang belum dipakai.
SELECT pg_temp.as_user('t52_ketua');
SELECT public.renew_guard_invite(:'gid') AS code2 \gset
SELECT public.renew_guard_invite(:'gid') AS code3 \gset
RESET ROLE;
SELECT ok((SELECT revoked_at IS NOT NULL FROM public.complex_invites WHERE code = :'code2'),
  '12. Membuat link baru membatalkan link lama');

-- 13. Penolakan tidak menautkan akun dan membatalkan link.
SELECT pg_temp.as_user('t52_penyusup');
SELECT public.accept_guard_invite(:'code3', '739204', 'fp-x');
RESET ROLE;
SELECT pg_temp.as_user('t52_ketua');
SELECT invite_id AS req2 FROM public.list_guard_link_requests() \gset
SELECT public.decide_guard_link(:'req2', FALSE);
RESET ROLE;
SELECT ok(
  (SELECT auth_uid FROM public.users WHERE id = :'guard_user') = 't52_satpam'
  AND (SELECT revoked_at IS NOT NULL FROM public.complex_invites WHERE code = :'code3'),
  '13. Penolakan tidak mengubah akun satpam dan membatalkan link');

-- 14. Link yang dibuat lebih dari 24 jam lalu ditolak.
SELECT pg_temp.as_user('t52_ketua');
SELECT public.renew_guard_invite(:'gid') AS code4 \gset
RESET ROLE;
UPDATE public.complex_invites SET created_at = NOW() - INTERVAL '2 days' WHERE code = :'code4';
SELECT pg_temp.as_user('t52_satpam_baru');
SELECT throws_ok(format($q$SELECT public.accept_guard_invite(%L, '582913', 'fp-y')$q$, :'code4'),
  'P0001', 'INVITE_EXPIRED', '14. Link lebih dari 24 jam ditolak');
RESET ROLE;

-- 15. Data PIN yang menunggu tidak terbaca lewat REST.
SELECT ok(NOT has_table_privilege('authenticated', 'app.guard_link_requests', 'SELECT'),
  '15. Data permintaan HP satpam tidak terbaca lewat REST');

SELECT * FROM finish();
ROLLBACK;
