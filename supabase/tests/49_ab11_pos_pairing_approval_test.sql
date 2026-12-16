-- supabase/tests/49_ab11_pos_pairing_approval_test.sql
-- AB-11: HP Pos perlu persetujuan pengurus, sesi berakhir bila lama tidak dipakai,
-- dan HP Pos hanya dianggap bertugas saat ada satpam yang masuk shift di HP itu.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.claims(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
END;
$$;
CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM pg_temp.claims(p_sub);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.claims(TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t49_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T49', 'Ketua T49', '081249000101',
  'A', '01', 'occupied', 'BCA', '4912223334', 'Ketua T49',
  100000, 50000, 'op-t49-create'
) \gset
SELECT code AS qr1, expires_at AS qr1_exp FROM public.create_pos_pairing_code() \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't49_ketua' \gset

-- 1. QR berlaku 3 menit.
SELECT ok(:'qr1_exp'::timestamptz <= NOW() + INTERVAL '3 minutes', '1. QR pemasangan berlaku 3 menit');

-- HP baru memindai QR.
SELECT pg_temp.as_user('t49_pos');
SELECT pos_device_id AS pos1 FROM public.pair_pos_device(:'qr1', 'fp-t49-pos', 'HP Pos Depan') \gset
-- 2. Belum disetujui: HP menunggu.
SELECT is(public.my_pos_pairing_status(), 'waiting', '2. HP baru menunggu persetujuan');
RESET ROLE;
SELECT pg_temp.claims('t49_pos');
SELECT is(app.is_pos_device(:'cx'), FALSE, '3. HP yang menunggu belum dianggap HP Pos');
RESET ROLE;

-- 4. Pengurus melihat QR sudah dipindai, lalu menyetujui.
SELECT pg_temp.as_user('t49_ketua');
SELECT is(public.pos_pairing_code_status(:'qr1')->>'status', 'scanned', '4. Layar pengurus tahu QR sudah dipindai');
SELECT public.approve_pos_device(:'pos1');
RESET ROLE;
SELECT pg_temp.as_user('t49_pos');
SELECT is(public.my_pos_pairing_status(), 'approved', '5. Setelah disetujui, HP Pos aktif');

-- 6. HP Pos tanpa satpam yang masuk shift tidak bisa membuka daftar titip rumah.
SELECT throws_ok('SELECT * FROM public.list_active_house_watches()', 'P0001', 'FORBIDDEN',
  '6. HP Pos tanpa satpam bertugas tidak bisa membuka daftar titip rumah');
RESET ROLE;

-- Satpam masuk shift di HP Pos ini.
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('49000000-0000-0000-0000-000000000121', :'cx', 't49_satpam', 'Satpam T49', '081249000121', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES ('49000000-0000-0000-0000-000000000221', :'cx', '49000000-0000-0000-0000-000000000121',
  'permanent', 'post_shared', crypt('615283', gen_salt('bf')), CURRENT_DATE);
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('49000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '49000000-0000-0000-0000-000000000601', :'cx'::uuid, CURRENT_DATE, s.id,
       '49000000-0000-0000-0000-000000000221'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub)
VALUES (:'cx', '49000000-0000-0000-0000-000000000601', '49000000-0000-0000-0000-000000000221',
        NOW(), 'selfies/t49.jpg', 't49_pos');

-- 7. Dengan satpam bertugas, HP Pos bisa membuka daftar dan pembacaan dicatat.
SELECT pg_temp.as_user('t49_pos');
SELECT lives_ok('SELECT * FROM public.list_active_house_watches()', '7. HP Pos dengan satpam bertugas bisa membuka daftar');
SELECT * FROM public.list_active_house_watches();
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.audit_logs WHERE complex_id = :'cx' AND module = 'house_watch'
     AND action = 'HP Pos membuka daftar titip rumah'),
  1,
  '8. Pembacaan dari HP Pos dicatat sekali per jam'
);

-- 9. HP Pos yang tidak dipakai 72 jam berakhir.
UPDATE public.pos_devices SET last_seen_at = NOW() - INTERVAL '4 days' WHERE id = :'pos1';
SELECT pg_temp.as_user('t49_pos');
SELECT throws_ok('SELECT public.touch_pos_device()', 'P0001', 'POS_REVOKED', '9. HP Pos yang 4 hari tidak dipakai harus dipasang ulang');
RESET ROLE;

-- 10. Pemasangan tidak menimpa perangkat milik akun pribadi.
INSERT INTO public.devices (complex_id, user_id, device_label, device_fingerprint, is_active)
VALUES (:'cx', :'ketua_id', 'HP Ketua', 'fp-t49-ketua', TRUE);
SELECT pg_temp.as_user('t49_ketua');
SELECT code AS qr2 FROM public.create_pos_pairing_code() \gset
RESET ROLE;
SELECT pg_temp.as_user('t49_pos_2');
SELECT throws_ok(format($q$SELECT * FROM public.pair_pos_device(%L, 'fp-t49-ketua', 'HP Pos')$q$, :'qr2'),
  'P0001', 'DEVICE_IN_USE', '10. Kode perangkat pribadi tidak bisa dipakai jadi HP Pos');
RESET ROLE;
SELECT is((SELECT user_id FROM public.devices WHERE device_fingerprint = 'fp-t49-ketua'), :'ketua_id'::uuid,
  '11. Data perangkat pribadi tidak berubah');

-- 12. Persetujuan yang terlambat ditolak.
SELECT pg_temp.as_user('t49_ketua');
SELECT code AS qr3 FROM public.create_pos_pairing_code() \gset
RESET ROLE;
SELECT pg_temp.as_user('t49_pos_3');
SELECT pos_device_id AS pos3 FROM public.pair_pos_device(:'qr3', 'fp-t49-pos3', 'HP Pos') \gset
RESET ROLE;
UPDATE public.pos_devices SET paired_at = NOW() - INTERVAL '11 minutes' WHERE id = :'pos3';
SELECT pg_temp.as_user('t49_ketua');
SELECT throws_ok(format($q$SELECT public.approve_pos_device(%L::uuid)$q$, :'pos3'),
  'P0001', 'POS_PAIRING_EXPIRED', '12. Persetujuan setelah 10 menit ditolak');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
