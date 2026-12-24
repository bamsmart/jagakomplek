-- supabase/tests/94_celah_pendaftaran_rumah_test.sql
-- 0141: rumah gabungan, "Blok F", status rumah, pembatalan, pengingat, dan
-- status pengurus di rumahnya sendiri.

BEGIN;
SELECT plan(23);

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

SELECT pg_temp.as_user('t94_ketua');
SELECT complex_id AS cx, join_code AS jc FROM create_complex('Komplek Cemara', 'Ketua Cemara', '08111111194', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua FROM users WHERE auth_uid = 't94_ketua' \gset

INSERT INTO houses (complex_id, block, number, gang, unique_code, status) VALUES
  (:'cx', 'A', '1', 'A', 901, 'occupied'),
  (:'cx', 'A', '2', 'A', 902, 'occupied'),
  (:'cx', 'F', '12', 'F', 903, 'vacant'),
  (:'cx', 'R', '1', 'R', 904, 'occupied');
SELECT id AS h_a1 FROM houses WHERE complex_id = :'cx' AND unique_code = 901 \gset
SELECT id AS h_f12 FROM houses WHERE complex_id = :'cx' AND unique_code = 903 \gset
SELECT id AS h_r1 FROM houses WHERE complex_id = :'cx' AND unique_code = 904 \gset
UPDATE houses SET merged_into_house_id = :'h_a1' WHERE complex_id = :'cx' AND unique_code = 902;

-- 1. Alamat rumah yang sudah digabung masuk ke rumah tujuannya.
SELECT pg_temp.as_user('t94_gabung');
SELECT submit_registration_v2(:'jc', 'Warga Gabung', '081122710001', 'A', '2', 'owner', 'occupied') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT is(approve_registration(:'r', TRUE) ->> 'house_id', :'h_a1', '0141: alamat rumah gabungan masuk ke rumah tujuan');
RESET ROLE;

-- 2. "Blok F" adalah blok F.
SELECT is(
  ARRAY(SELECT app.strip_block_word(x) FROM unnest(ARRAY['Blok F', 'blokf', 'BLK.12', 'Blokir', 'Blok', ' f ']) x),
  ARRAY['F', 'F', '12', 'BLOKIR', 'BLOK', 'F'], '0141: kata Blok dibuang, kata lain tetap');
SELECT pg_temp.as_user('t94_blok');
SELECT submit_registration_v2(:'jc', 'Warga Blok', '081122710002', 'Blok F', '012', 'owner', 'occupied') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT is(approve_registration(:'r', TRUE) ->> 'house_id', :'h_f12', '0141: "Blok F" 012 cocok dengan rumah F-12');
RESET ROLE;
SELECT is((SELECT status FROM houses WHERE id = :'h_f12'), 'occupied', '0141: rumah kosong menjadi dihuni');

-- 3. Penyewa aktif menentukan status; keluarga tidak mengubahnya.
SELECT pg_temp.as_user('t94_sewa');
SELECT submit_registration_v2(:'jc', 'Penyewa Rumah', '081122710003', 'R', '1', 'tenant', 'rented') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT approve_registration(:'r', TRUE);
RESET ROLE;
SELECT pg_temp.as_user('t94_anak');
SELECT submit_registration_v2(:'jc', 'Anak Penyewa', '081122710004', 'R', '1', 'family', 'occupied') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT approve_registration(:'r', TRUE);
RESET ROLE;
SELECT is((SELECT status FROM houses WHERE id = :'h_r1'), 'rented', '0141: keluarga penyewa tidak mengubah rumah sewa');
SELECT pg_temp.as_user('t94_istri');
SELECT submit_registration_v2(:'jc', 'Istri Pemilik', '081122710005', 'F', '12', 'family', 'rented') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT approve_registration(:'r', TRUE);
RESET ROLE;
SELECT is((SELECT status FROM houses WHERE id = :'h_f12'), 'occupied', '0141: keluarga tidak mengubah rumah yang sudah berpenghuni');

-- 4. Ditolak, ajukan ulang, batal: penolakan lama tidak muncul lagi, dan
--    pendaftaran yang pernah ditolak tidak menghabiskan jatah harian.
SELECT pg_temp.as_user('t94_batal');
SELECT submit_registration_v2(:'jc', 'Warga Batal', '081122710006', 'C', '1', 'owner', 'occupied') ->> 'request_id' AS r \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT approve_registration(:'r', FALSE, 'Alamat salah');
RESET ROLE;
SELECT pg_temp.as_user('t94_batal');
SELECT is(get_my_session_profile() ->> 'registration_status', 'rejected', '0141: penolakan terbaca sebelum diperbaiki');
SELECT resubmit_registration('Warga Batal', '081122710006', 'C', '2', 'owner', 'occupied') ->> 'request_id' AS r \gset
SELECT cancel_my_registration(:'r');
SELECT is(get_my_session_profile() ->> 'registration_status', 'none', '0141: setelah batal tidak kembali ke penolakan lama');
SELECT submit_registration_v2(:'jc', 'Warga Batal', '081122710006', 'C', '3', 'owner', 'occupied') ->> 'request_id' AS r \gset
SELECT cancel_my_registration(:'r');
SELECT lives_ok(
  format($$SELECT submit_registration_v2('%s', 'Warga Batal', '081122710006', 'C', '4', 'owner', 'occupied')$$, :'jc'),
  '0141: yang ditolak pengurus tidak dihitung ke batas 3 kali');
RESET ROLE;

-- 5. Isian terlalu panjang ditolak dengan pesan yang jelas.
SELECT pg_temp.as_user('t94_panjang');
SELECT throws_ok(
  format($$SELECT submit_registration_v2('%s', repeat('x', 101), '081122710007', 'D', '1', 'owner', 'occupied')$$, :'jc'),
  'P0001', 'INVALID_REGISTRATION', '0141: nama lebih dari 100 huruf ditolak');
SELECT throws_ok(
  format($$SELECT submit_registration_v2('%s', 'Warga Panjang', '081122710007', repeat('D', 21), '1', 'owner', 'occupied')$$, :'jc'),
  'P0001', 'INVALID_ADDRESS', '0141: blok lebih dari 20 huruf ditolak');
RESET ROLE;

-- 6. Pengurus yang menyewakan rumahnya tetap pemilik.
SELECT pg_temp.as_user('t94_ketua');
SELECT create_committee_invite('bendahara') AS kode \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_bendahara');
SELECT throws_ok(
  format($$SELECT accept_committee_invite_v2('%s', 'Bu Bendahara', '081122710008', 'Blok G', '1', 'occupied', 'tenant')$$, :'kode'),
  'P0001', 'INVALID_HOUSE_STATUS', '0141: penyewa di rumah yang dihuni pemilik ditolak');
SELECT accept_committee_invite_v2(:'kode', 'Bu Bendahara', '081122710008', 'Blok G', '1', 'rented', 'owner') ->> 'request_id' AS jr \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT decide_committee_join_request(:'jr', TRUE);
RESET ROLE;
SELECT is(
  (SELECT hm.member_type || ' ' || h.block || ' ' || h.status FROM house_members hm
   JOIN houses h ON h.id = hm.house_id JOIN users u ON u.id = hm.user_id
   WHERE u.auth_uid = 't94_bendahara'),
  'owner G rented', '0141: pengurus yang menyewakan rumah tercatat pemilik');

SELECT pg_temp.as_user('t94_bendahara');
SELECT set_my_house('G', '1', 'rented', 'tenant');
RESET ROLE;
SELECT is(
  (SELECT hm.member_type FROM house_members hm JOIN users u ON u.id = hm.user_id WHERE u.auth_uid = 't94_bendahara'),
  'tenant', '0141: pengurus bisa membetulkan statusnya sendiri');
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
SELECT :'cx', hm.house_id, (SELECT id FROM users WHERE auth_uid = 't94_anak'), 'owner'
FROM house_members hm JOIN users u ON u.id = hm.user_id WHERE u.auth_uid = 't94_bendahara';
SELECT pg_temp.as_user('t94_bendahara');
SELECT throws_ok(
  $$SELECT set_my_house('G', '1', 'rented', 'owner')$$,
  'P0001', 'OWNER_EXISTS', '0141: tidak bisa mengaku pemilik rumah yang sudah punya pemilik lain');
RESET ROLE;

-- 7. Aplikasi lama (tanpa status) tetap berjalan seperti sebelumnya.
SELECT pg_temp.as_user('t94_ketua');
SELECT create_committee_invite('sekretaris') AS kode \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_sekre');
SELECT accept_committee_invite_v2(:'kode', 'Pak Sekretaris', '081122710009', 'H', '1', 'rented') ->> 'request_id' AS jr \gset
RESET ROLE;
SELECT pg_temp.as_user('t94_ketua');
SELECT decide_committee_join_request(:'jr', TRUE);
RESET ROLE;
SELECT is(
  (SELECT hm.member_type FROM house_members hm JOIN users u ON u.id = hm.user_id WHERE u.auth_uid = 't94_sekre'),
  'tenant', '0141: aplikasi lama tanpa status tetap diterima');

-- 8. Semua pengurus inti dikabari, pendaftar tidak.
DELETE FROM notification_outbox WHERE complex_id = :'cx';
SELECT pg_temp.as_user('t94_palsu');
SELECT submit_registration_v2(:'jc', 'Pemilik Kedua', '081122710010', 'F', '12', 'owner', 'occupied') ->> 'request_id' AS rp \gset
RESET ROLE;
SELECT is(
  (SELECT count(*) FROM notification_outbox WHERE complex_id = :'cx' AND payload ->> 'type' = 'registration_submitted'),
  3::bigint, '0141: ketua, bendahara, dan sekretaris dikabari');

-- 9. Membatalkan pendaftaran menutup persetujuan pengurus kedua.
SELECT pg_temp.as_user('t94_ketua');
SELECT is(approve_registration(:'rp', TRUE) ->> 'pending_approval', 'true', '0141: pemilik ganda tetap butuh pengurus kedua');
RESET ROLE;
SELECT pg_temp.as_user('t94_bendahara');
SELECT is((SELECT count(*) FROM list_finance_approvals()), 1::bigint, '0141: kartu persetujuan tampil');
RESET ROLE;
SELECT pg_temp.as_user('t94_palsu');
SELECT cancel_my_registration(:'rp');
RESET ROLE;
SELECT pg_temp.as_user('t94_bendahara');
SELECT is((SELECT count(*) FROM list_finance_approvals()), 0::bigint, '0141: kartu hilang setelah pendaftar membatalkan');
RESET ROLE;

-- 10. Pengingat: hanya yang lewat sehari, tidak setiap hari.
DELETE FROM notification_outbox WHERE complex_id = :'cx';
UPDATE registration_requests SET status = 'cancelled' WHERE complex_id = :'cx' AND status = 'pending';
SELECT pg_temp.as_user('t94_lama');
SELECT submit_registration_v2(:'jc', 'Warga Lama', '081122710011', 'J', '1', 'owner', 'occupied') ->> 'request_id' AS rl \gset
RESET ROLE;
DELETE FROM notification_outbox WHERE complex_id = :'cx';
SELECT app.job_remind_pending_registrations();
SELECT is((SELECT count(*) FROM notification_outbox WHERE complex_id = :'cx'), 0::bigint, '0141: belum sehari belum diingatkan');
UPDATE registration_requests SET created_at = NOW() - INTERVAL '2 days' WHERE id = :'rl';
SELECT app.job_remind_pending_registrations();
SELECT app.job_remind_pending_registrations();
SELECT is(
  (SELECT count(*) FROM notification_outbox WHERE complex_id = :'cx' AND payload ? 'reminder'),
  3::bigint, '0141: setiap pengurus inti diingatkan sekali');
SELECT pg_temp.as_user('t94_baru');
SELECT submit_registration_v2(:'jc', 'Warga Baru', '081122710012', 'J', '2', 'owner', 'occupied');
RESET ROLE;
SELECT is(
  (SELECT count(*) FROM notification_outbox WHERE complex_id = :'cx' AND NOT payload ? 'reminder'),
  3::bigint, '0141: pengingat tidak menahan kabar pendaftaran baru');

SELECT * FROM finish();
ROLLBACK;
