-- supabase/tests/95_keluarkan_warga_dari_rumah_test.sql
-- 0142: pengurus inti mengeluarkan warga yang pindah atau salah disetujui.

BEGIN;
SELECT plan(20);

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

SELECT pg_temp.as_user('t95_ketua');
SELECT complex_id AS cx, join_code AS jc FROM create_complex('Komplek Melati', 'Ketua Melati', '08111111195', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua FROM users WHERE auth_uid = 't95_ketua' \gset

SELECT pg_temp.as_user('t95_a');
SELECT submit_registration_v2(:'jc', 'Warga Pindah', '081122950001', 'A', '1', 'tenant', 'rented') ->> 'request_id' AS ra \gset
RESET ROLE;
SELECT pg_temp.as_user('t95_ketua');
SELECT approve_registration(:'ra', TRUE) ->> 'house_id' AS h_a \gset
RESET ROLE;
SELECT id AS ua FROM users WHERE auth_uid = 't95_a' \gset
SELECT count(*) AS n_bill FROM bills WHERE house_id = :'h_a' \gset
INSERT INTO push_tokens (complex_id, user_id, auth_sub, token, platform) VALUES (:'cx', :'ua', 't95_a', 'token-t95-a', 'android');

-- 1. Hanya pengurus inti, dengan alasan, dan bukan dirinya sendiri.
SELECT pg_temp.as_user('t95_a');
SELECT throws_ok(format('SELECT remove_house_member(%L, %L, %L)', :'h_a', :'ua', 'Sudah pindah'), 'FORBIDDEN', '0142: warga tidak bisa mengeluarkan orang');
RESET ROLE;
SELECT pg_temp.as_user('t95_ketua');
SELECT throws_ok(format('SELECT remove_house_member(%L, %L, %L)', :'h_a', :'ua', ' x '), 'REASON_REQUIRED', '0142: alasan wajib');
SELECT throws_ok(format('SELECT remove_house_member(%L, %L, %L)', :'h_a', :'ketua', 'Sudah pindah'), 'SELF_HOUSE', '0142: tidak bisa mengeluarkan diri sendiri');
SELECT is(remove_house_member(:'h_a', :'ua', 'Sudah pindah') ->> 'keeps_access', 'false', '0142: warga tanpa rumah lain kehilangan akses');
SELECT throws_ok(format('SELECT remove_house_member(%L, %L, %L)', :'h_a', :'ua', 'Sudah pindah'), 'NOT_FOUND', '0142: tidak bisa dua kali');
RESET ROLE;

-- 2. Orangnya tidak melihat data komplek lagi, tetapi melihat alasannya.
SELECT pg_temp.as_user('t95_a');
SELECT is(get_my_session_profile() ->> 'has_active_complex', 'false', '0142: komplek tidak terbuka lagi');
SELECT is((SELECT count(*) FROM houses), 0::bigint, '0142: data rumah tidak terbaca');
SELECT is(get_my_session_profile() ->> 'registration_rejection_note', 'Sudah pindah', '0142: alasan terbaca');
SELECT is(get_my_onboarding_state() -> 'registration' ->> 'removed', 'true', '0142: ditandai dikeluarkan, bukan ditolak');
RESET ROLE;
SELECT is(
  (SELECT count(*) FROM notification_outbox WHERE recipient_user_id = :'ua' AND payload ->> 'type' = 'house_member_removed'),
  1::bigint, '0142: orangnya dikabari');
SELECT is((SELECT count(*) FROM push_tokens WHERE user_id = :'ua'), 1::bigint, '0142: kabarnya masih bisa terkirim ke HP');

-- 3. Rumah dan tagihannya tidak berubah.
SELECT is((SELECT status FROM houses WHERE id = :'h_a'), 'rented', '0142: status rumah tetap');
SELECT is((SELECT count(*) FROM bills WHERE house_id = :'h_a'), :'n_bill'::bigint, '0142: tagihan tetap');

-- 4. Mendaftar lagi, membatalkan, lalu mendaftar dan diterima.
SELECT pg_temp.as_user('t95_a');
SELECT submit_registration_v2(:'jc', 'Warga Pindah', '081122950001', 'A', '2', 'owner', 'occupied') ->> 'request_id' AS ra2 \gset
SELECT cancel_my_registration(:'ra2');
SELECT is(get_my_onboarding_state() -> 'registration', 'null'::jsonb, '0142: persetujuan lama tidak muncul lagi setelah batal');
SELECT submit_registration_v2(:'jc', 'Warga Pindah', '081122950001', 'A', '1', 'owner', 'occupied') ->> 'request_id' AS ra3 \gset
RESET ROLE;
SELECT pg_temp.as_user('t95_ketua');
SELECT approve_registration(:'ra3', TRUE);
RESET ROLE;
SELECT pg_temp.as_user('t95_a');
SELECT is(get_my_session_profile() ->> 'has_active_complex', 'true', '0142: bisa diterima lagi');
RESET ROLE;
SELECT is(
  (SELECT member_type || ':' || is_active FROM house_members WHERE user_id = :'ua' AND house_id = :'h_a'),
  'owner:true', '0142: status barunya yang dipakai');

-- 5. Punya rumah lain: tetap di komplek.
SELECT pg_temp.as_user('t95_a');
SELECT submit_registration_v2(:'jc', 'Warga Pindah', '081122950001', 'B', '1', 'owner', 'occupied') ->> 'request_id' AS rb \gset
RESET ROLE;
SELECT pg_temp.as_user('t95_ketua');
SELECT approve_registration(:'rb', TRUE);
SELECT is(remove_house_member(:'h_a', :'ua', 'Salah disetujui') ->> 'keeps_access', 'true', '0142: rumah lain menjaga akses');
RESET ROLE;
SELECT pg_temp.as_user('t95_a');
SELECT is(jsonb_array_length(get_my_session_profile() -> 'house_ids'), 1, '0142: tinggal satu rumah');
RESET ROLE;

-- 6. Pengurus yang dikeluarkan dari rumahnya tetap pengurus.
SELECT pg_temp.as_user('t95_ketua');
SELECT create_committee_invite('sekretaris') AS kode \gset
RESET ROLE;
SELECT pg_temp.as_user('t95_sekre');
SELECT accept_committee_invite_v2(:'kode', 'Sekre Melati', '081122950009', 'C', '1', 'occupied', 'owner') ->> 'request_id' AS jr \gset
RESET ROLE;
SELECT pg_temp.as_user('t95_ketua');
SELECT decide_committee_join_request(:'jr', TRUE) ->> 'user_id' AS us \gset
SELECT is(
  remove_house_member((SELECT id FROM houses WHERE block = 'C' AND number = '1'), :'us', 'Salah alamat') ->> 'keeps_access',
  'true', '0142: jabatan menjaga akses');
RESET ROLE;
SELECT is((SELECT count(*) FROM audit_logs WHERE complex_id = :'cx' AND target_table = 'house_members' AND action LIKE 'Keluarkan %'), 3::bigint, '0142: semua tercatat di jejak audit');

SELECT * FROM finish();
ROLLBACK;
