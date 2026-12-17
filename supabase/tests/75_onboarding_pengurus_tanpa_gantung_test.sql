-- supabase/tests/75_onboarding_pengurus_tanpa_gantung_test.sql
-- 0118 & 0123: satu rumah satu pengurus, permintaan pengurus kedaluwarsa 24 jam,
-- pembuka link bisa membatalkan, pembuka link tahu hasil permintaannya, rumah
-- langsung aktif setelah disetujui, dan pending candidate bisa daftar FCM.
-- Lihat docs/usecase/Onboarding.md.
BEGIN;
SELECT plan(34);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', p_sub || '@example.com',
      'email_verified', TRUE,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

-- Mengembalikan "KODE|HINT" dari perintah yang gagal, atau 'ok'.
CREATE OR REPLACE FUNCTION pg_temp.error_of(p_sql TEXT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
  v_msg TEXT;
  v_hint TEXT;
BEGIN
  EXECUTE p_sql;
  RETURN 'ok';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_hint = PG_EXCEPTION_HINT;
  RETURN v_msg || '|' || coalesce(v_hint, '');
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.error_of(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t75_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T75', 'Ketua T75', '081275000101',
  'A', '01', 'occupied', 'BCA', '4112227775', 'Ketua T75',
  100000, 50000, 'op-t75-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081275000102') AS inv_b \gset
SELECT public.create_committee_invite('sekretaris', '081275000103') AS inv_s \gset
RESET ROLE;

-- 1-4. Calon pengurus mengisi rumah ketua (ditulis berbeda) ditolak jelas.
SELECT pg_temp.as_user('t75_bendahara');
SELECT pg_temp.error_of(format(
  $q$SELECT public.accept_committee_invite_v2(%L, 'Bendahara T75', '081275000102', ' a ', '001', 'occupied')$q$,
  :'inv_b')) AS err1 \gset
RESET ROLE;
SELECT is(split_part(:'err1', '|', 1), 'HOUSE_HAS_COMMITTEE',
  '1. Rumah yang sudah dipakai ketua ditolak walau ditulis " a " dan "001"');
SELECT ok(:'err1' LIKE '%Satu rumah hanya boleh satu pengurus%',
  '2. Pesan menjelaskan satu rumah hanya boleh satu pengurus');
SELECT ok(:'err1' NOT LIKE '%Ketua T75%',
  '3. Pesan untuk pembuka link tidak menyebut nama pengurus lain');
SELECT ok(
  (SELECT used_at IS NULL FROM complex_invites WHERE code = :'inv_b'),
  '4. Link belum terpakai, jadi alamat bisa diperbaiki'
);

-- 5. Alamat lain diterima.
SELECT pg_temp.as_user('t75_bendahara');
SELECT is(
  (public.accept_committee_invite_v2(:'inv_b', 'Bendahara T75', '081275000102', 'A', '02', 'occupied')) ->> 'status',
  'pending_approval',
  '5. Rumah lain diterima dan menunggu persetujuan'
);
RESET ROLE;

-- 6. Calon pengurus lain tidak bisa memakai rumah calon yang masih menunggu.
SELECT pg_temp.as_user('t75_sekretaris');
SELECT is(
  split_part(pg_temp.error_of(format(
    $q$SELECT public.accept_committee_invite_v2(%L, 'Sekretaris T75', '081275000103', 'A', '2', 'occupied')$q$,
    :'inv_s')), '|', 1),
  'HOUSE_HAS_COMMITTEE',
  '6. Rumah calon pengurus yang masih menunggu juga ditolak'
);
SELECT is(
  (public.accept_committee_invite_v2(:'inv_s', 'Sekretaris T75', '081275000103', 'B', '05', 'occupied')) ->> 'status',
  'pending_approval',
  '7. Sekretaris dengan rumah lain menunggu persetujuan'
);
RESET ROLE;

-- 8-10. Pengurus inti melihat permintaan dan statusnya di daftar undangan.
SELECT r.id AS req_b FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_b' \gset
SELECT r.id AS req_s FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_s' \gset
SELECT pg_temp.as_user('t75_ketua');
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.list_committee_join_requests()) e
   WHERE (e ->> 'is_open')::boolean),
  2,
  '8. Ketua melihat dua permintaan yang menunggu'
);
SELECT is(
  (SELECT e ->> 'join_request_status' FROM jsonb_array_elements(public.list_invites()) e
   WHERE e ->> 'code' = :'inv_b'),
  'menunggu',
  '9. list_invites membawa status permintaan pengurus'
);
SELECT is(
  (SELECT e ->> 'join_request_id' FROM jsonb_array_elements(public.list_invites()) e
   WHERE e ->> 'code' = :'inv_b'),
  :'req_b',
  '10. list_invites membawa id permintaan untuk tombol Setujui'
);
RESET ROLE;

-- 11-14. Pembuka link membatalkan permintaannya sendiri.
SELECT pg_temp.as_user('t75_penyusup');
SELECT is(
  split_part(pg_temp.error_of(format(
    $q$SELECT public.cancel_my_committee_join_request(%L)$q$, :'inv_s')), '|', 1),
  'NOT_FOUND',
  '11. Akun lain tidak bisa membatalkan permintaan orang lain'
);
RESET ROLE;
SELECT pg_temp.as_user('t75_sekretaris');
SELECT is(
  (public.cancel_my_committee_join_request(:'inv_s')) ->> 'status',
  'dibatalkan',
  '12. Pembuka link bisa membatalkan permintaannya'
);
SELECT is(
  (public.preview_invite(:'inv_s')) ->> 'request_status',
  'dibatalkan',
  '13. Pratinjau memberi tahu permintaan sudah dibatalkan'
);
RESET ROLE;
SELECT pg_temp.as_user('t75_ketua');
SELECT is(
  split_part(pg_temp.error_of(format(
    $q$SELECT public.decide_committee_join_request(%L, TRUE)$q$, :'req_s')), '|', 1),
  'JOIN_REQUEST_CLOSED',
  '14. Permintaan yang dibatalkan tidak bisa disetujui'
);
RESET ROLE;

-- 15-17. Ditolak: pembuka link tahu hasilnya.
SELECT pg_temp.as_user('t75_ketua');
SELECT public.create_committee_invite('sekretaris', '081275000104') AS inv_r \gset
RESET ROLE;
SELECT pg_temp.as_user('t75_ditolak');
SELECT public.accept_committee_invite_v2(:'inv_r', 'Ditolak T75', '081275000104', 'B', '06', 'occupied');
RESET ROLE;
SELECT r.id AS req_r FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_r' \gset
SELECT pg_temp.as_user('t75_ketua');
SELECT is((public.decide_committee_join_request(:'req_r', FALSE)) ->> 'status', 'ditolak',
  '15. Ketua bisa menolak');
RESET ROLE;
SELECT pg_temp.as_user('t75_ditolak');
SELECT is(((public.preview_invite(:'inv_r')) ->> 'status') || '/' || ((public.preview_invite(:'inv_r')) ->> 'request_status'), 'rejected/ditolak',
  '16. Pembuka link melihat permintaannya ditolak');
RESET ROLE;
SELECT ok(
  (SELECT updated_at >= NOW() FROM complex_invites WHERE code = :'inv_r'),
  '17. Undangan disentuh supaya HP pengurus lain memuat ulang'
);

-- 18-21. Permintaan yang 24 jam tidak diputuskan ditutup.
SELECT pg_temp.as_user('t75_ketua');
SELECT public.create_committee_invite('koordinator_keamanan', '081275000105') AS inv_k \gset
SELECT public.create_committee_invite('pemeriksa_kas', '081275000106') AS inv_p \gset
RESET ROLE;
SELECT pg_temp.as_user('t75_koord');
SELECT public.accept_committee_invite_v2(:'inv_k', 'Koordinator T75', '081275000105', 'C', '01', 'occupied');
RESET ROLE;
SELECT pg_temp.as_user('t75_pemeriksa');
SELECT public.accept_committee_invite_v2(:'inv_p', 'Pemeriksa T75', '081275000106', 'D', '01', 'occupied');
RESET ROLE;
UPDATE committee_join_requests SET requested_at = NOW() - INTERVAL '25 hours'
WHERE invite_id IN (SELECT id FROM complex_invites WHERE code IN (:'inv_k', :'inv_p'));
SELECT r.id AS req_k FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_k' \gset
SELECT r.id AS req_p FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_p' \gset

SELECT pg_temp.as_user('t75_ketua');
SELECT is(
  split_part(pg_temp.error_of(format(
    $q$SELECT public.decide_committee_join_request(%L, TRUE)$q$, :'req_p')), '|', 1),
  'JOIN_REQUEST_EXPIRED',
  '18. Setujui setelah 24 jam ditolak server'
);
SELECT is(
  (SELECT e ->> 'status' FROM jsonb_array_elements(public.list_committee_join_requests()) e
   WHERE e ->> 'id' = :'req_p'),
  'kedaluwarsa',
  '19. Membuka daftar menutup permintaan itu sebagai kedaluwarsa'
);
RESET ROLE;
SELECT pg_temp.as_user('t75_koord');
SELECT is((public.preview_invite(:'inv_k')) ->> 'request_status', 'kedaluwarsa',
  '20. Pembuka link melihat permintaannya kedaluwarsa');
RESET ROLE;
SELECT is(app.expire_committee_join_requests(), 0,
  '21. Tidak ada lagi permintaan lewat 24 jam yang masih menunggu');

-- 22-24. Cek ulang saat Setujui: rumah sudah dipakai pengurus lain.
SELECT pg_temp.as_user('t75_ketua');
SELECT is((public.decide_committee_join_request(:'req_b', TRUE)) ->> 'status', 'disetujui',
  '22. Bendahara rumah A-02 disetujui');
SELECT public.create_committee_invite('sekretaris', '081275000107') AS inv_x \gset
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM notification_outbox o JOIN users u ON u.id = o.recipient_user_id
          WHERE u.auth_uid = 't75_bendahara' AND o.payload ->> 'type' = 'committee_join_approved'),
  '22b. Bendahara diberi tahu bahwa dia sudah disetujui'
);
SELECT pg_temp.as_user('t75_kembar');
SELECT public.accept_committee_invite_v2(:'inv_x', 'Kembar T75', '081275000107', 'E', '01', 'occupied');
RESET ROLE;
-- Data lama sebelum aturan ini: permintaan menunggu dengan rumah yang sama.
UPDATE committee_join_requests SET house_block = 'A', house_number = '02'
WHERE invite_id = (SELECT id FROM complex_invites WHERE code = :'inv_x');
SELECT r.id AS req_x FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_x' \gset
SELECT pg_temp.as_user('t75_ketua');
SELECT ok(
  (SELECT e ->> 'house_conflict' FROM jsonb_array_elements(public.list_committee_join_requests()) e
   WHERE e ->> 'id' = :'req_x') LIKE '%Bendahara T75%',
  '23. Daftar permintaan memberi peringatan rumah yang sudah dipakai'
);
SELECT pg_temp.error_of(format(
  $q$SELECT public.decide_committee_join_request(%L, TRUE)$q$, :'req_x')) AS err24 \gset
RESET ROLE;
SELECT ok(
  split_part(:'err24', '|', 1) = 'HOUSE_HAS_COMMITTEE' AND :'err24' LIKE '%Bendahara T75%',
  '24. Setujui ditolak dan menyebut pengurus yang memakai rumah itu'
);

-- 25. Undangan untuk warga terpilih yang serumah dengan pengurus ditolak.
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('75000000-0000-4000-8000-000000000001', :'cx', 't75_serumah', 'Warga Serumah', '081275000108',
        'warga', TRUE);
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
SELECT :'cx', h.id, '75000000-0000-4000-8000-000000000001', 'family'
FROM houses h WHERE h.complex_id = :'cx' AND h.block = 'A' AND h.number = '01';
SELECT pg_temp.as_user('t75_ketua');
SELECT is(
  split_part(pg_temp.error_of(
    $q$SELECT public.create_committee_invite('pemeriksa_kas', NULL, '75000000-0000-4000-8000-000000000001')$q$
  ), '|', 1),
  'HOUSE_HAS_COMMITTEE',
  '25. Ketua tidak bisa mengundang warga yang serumah dengan pengurus'
);
RESET ROLE;

-- 26. Warga serumah yang membuka link pengurus juga ditolak.
SELECT pg_temp.as_user('t75_ketua');
SELECT public.create_committee_invite('pemeriksa_kas', '081275000108') AS inv_w \gset
RESET ROLE;
SELECT pg_temp.as_user('t75_serumah');
SELECT is(
  split_part(pg_temp.error_of(format(
    $q$SELECT public.accept_committee_invite_v2(%L, 'Warga Serumah', '081275000108', NULL, NULL, NULL)$q$,
    :'inv_w')), '|', 1),
  'HOUSE_HAS_COMMITTEE',
  '26. Warga serumah dengan ketua tidak bisa menjadi pengurus'
);
RESET ROLE;

-- 27-28. Rumah bendahara langsung aktif setelah disetujui (0123), dan hapus akun menutup pendaftaran yang menunggu.
SELECT ok(
  EXISTS (
    SELECT 1 FROM house_members hm
    JOIN users u ON u.id = hm.user_id
    WHERE u.auth_uid = 't75_bendahara' AND hm.is_active
  )
  AND NOT EXISTS (
    SELECT 1 FROM registration_requests rr
    JOIN users u ON u.id = rr.user_id
    WHERE u.auth_uid = 't75_bendahara' AND rr.status = 'pending'
  ),
  '27. Bendahara yang baru disetujui langsung punya rumah aktif tanpa menunggu persetujuan pengurus lain'
);

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('75000000-0000-4000-8000-000000000002', :'cx', 't75_hapus', 'Warga Hapus', '081275000109',
        'warga', FALSE);
INSERT INTO registration_requests (complex_id, user_id, proposed_block, proposed_number, member_type, house_status, status)
VALUES (:'cx', '75000000-0000-4000-8000-000000000002', 'F', '09', 'owner', 'occupied', 'pending');
UPDATE users SET auth_uid = NULL, is_active = FALSE
WHERE id = '75000000-0000-4000-8000-000000000002';
SELECT ok(
  NOT EXISTS (SELECT 1 FROM registration_requests rr
              WHERE rr.user_id = '75000000-0000-4000-8000-000000000002' AND rr.status = 'pending'),
  '28. Setelah akun dihapus, pendaftaran rumahnya tidak lagi menunggu'
);

-- 29-30. Fungsi bantu tidak bisa dipanggil akun biasa; RPC baru tertutup untuk anon.
SELECT ok(
  NOT has_function_privilege('authenticated', 'app.expire_committee_join_requests(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('authenticated',
        'app.house_committee_holder(uuid, text, text, uuid, text, uuid)', 'EXECUTE'),
  '29. Fungsi bantu hanya untuk server'
);
SELECT ok(
  NOT has_function_privilege('anon', 'public.cancel_my_committee_join_request(text)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.cancel_my_committee_join_request(text)', 'EXECUTE'),
  '30. Batal permintaan hanya untuk akun yang masuk'
);

-- 31-33. 0123: preview_invite mengembalikan status 'approved' setelah disetujui, dan calon menunggu bisa daftar/cleanup token FCM.
SELECT pg_temp.as_user('t75_bendahara');
SELECT is(
  ((public.preview_invite(:'inv_b')) ->> 'status') || '/' || ((public.preview_invite(:'inv_b')) ->> 'complex_id'),
  'approved/' || :'cx',
  '31. preview_invite mengembalikan status approved untuk calon yang sudah disetujui'
);
RESET ROLE;

SELECT pg_temp.as_user('t75_ketua');
SELECT public.create_committee_invite('sekretaris') AS inv_fcm \gset
RESET ROLE;
SELECT pg_temp.as_user('t75_calon_fcm');
SELECT public.accept_committee_invite_v2(:'inv_fcm', 'Calon FCM', '081275000110', 'G', '01', 'occupied');
SELECT lives_ok(
  $q$SELECT public.upsert_push_token('t75-pending-fcm-token', 'android')$q$,
  '32. Calon pengurus yang menunggu persetujuan bisa menyimpan token FCM sementara'
);
RESET ROLE;
SELECT pg_temp.as_user('t75_calon_fcm');
SELECT public.cancel_my_committee_join_request(:'inv_fcm');
RESET ROLE;
SELECT ok(
  NOT EXISTS (SELECT 1 FROM push_tokens WHERE token = 't75-pending-fcm-token'),
  '33. Token FCM sementara dibersihkan saat permintaan dibatalkan'
);

SELECT * FROM finish();
ROLLBACK;
