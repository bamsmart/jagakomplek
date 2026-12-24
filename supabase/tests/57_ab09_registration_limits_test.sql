-- supabase/tests/57_ab09_registration_limits_test.sql
-- AB-09: batas pendaftaran per akun, pemberitahuan ketua digabung, pemilik rumah
-- diberi tahu, dan daftar pemilik ganda perlu dua pengurus.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t57_ketua');
SELECT complex_id AS cx, join_code AS jc FROM create_complex('Komplek T57', 'Ketua T57', '08111111157', 100000, 50000) \gset
SELECT set_config('t57.jc', :'jc', FALSE);
RESET ROLE;
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('57000000-0000-0000-0000-000000000101', :'cx', 't57_pemilik', 'Pemilik Asli', '081200000001', 'warga', TRUE),
  ('57000000-0000-0000-0000-000000000104', :'cx', 't57_bendahara', 'Bendahara T57', '081200000004', 'warga', TRUE);
INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '57000000-0000-0000-0000-000000000104', r.id, CURRENT_DATE
FROM committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('57000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
VALUES (:'cx', '57000000-0000-0000-0000-000000000001', '57000000-0000-0000-0000-000000000101', 'owner');

-- 1. Fungsi lama tertutup untuk aplikasi.
SELECT pg_temp.as_user('t57_lama');
SELECT throws_ok(
  format($$SELECT submit_registration_by_address('%s', 'Orang Lama', '081255500001', 'B', '1', 'owner')$$, :'jc'),
  '42501', NULL,
  'AB-09: fungsi pendaftaran lama tidak bisa dipanggil aplikasi'
);
RESET ROLE;
-- 2. Kalau tetap dipanggil dari server, pemeriksaannya sama dengan versi baru.
SELECT set_config('request.jwt.claims', jsonb_build_object(
  'sub', 't57_lama', 'role', 'authenticated', 'kind', 'user')::text, TRUE);
SELECT throws_ok(
  format($$SELECT submit_registration_by_address('%s', 'Orang Lama', '12345', 'B', '1', 'owner')$$, :'jc'),
  'P0001', 'INVALID_PHONE',
  'AB-09: fungsi pendaftaran lama menolak nomor HP yang salah'
);

-- 3-4. Daftar–batal berulang: yang keempat dalam sehari ditolak.
SELECT pg_temp.as_user('t57_spam');
DO $$
DECLARE
  v_req UUID;
  i INTEGER;
BEGIN
  FOR i IN 1..3 LOOP
    v_req := (public.submit_registration_v2(current_setting('t57.jc'), 'Pendaftar Spam', '081255500002', 'C', i::text, 'family', 'occupied')->>'request_id')::uuid;
    PERFORM public.cancel_my_registration(v_req);
  END LOOP;
END;
$$;
RESET ROLE;
SELECT pg_temp.as_user('t57_spam');
SELECT throws_ok(
  format($$SELECT submit_registration_v2('%s', 'Pendaftar Spam', '081255500002', 'C', '9', 'family', 'occupied')$$, :'jc'),
  'P0001', 'RATE_LIMITED',
  'AB-09: daftar-batal lebih dari 3 kali sehari ditolak'
);
RESET ROLE;
SELECT is(
  (SELECT max(attempt_count) FROM registration_requests rr JOIN users u ON u.id = rr.user_id WHERE u.auth_uid = 't57_spam'),
  3,
  'AB-09: jumlah percobaan daftar tercatat untuk pengurus'
);

-- 5. Dua pendaftaran dalam 15 menit -> satu pemberitahuan ke ketua.
SELECT pg_temp.as_user('t57_warga1');
SELECT submit_registration_v2(:'jc', 'Warga Satu', '081255500003', 'D', '1', 'owner', 'occupied');
RESET ROLE;
SELECT pg_temp.as_user('t57_warga2');
SELECT submit_registration_v2(:'jc', 'Warga Dua', '081255500004', 'D', '2', 'owner', 'occupied');
RESET ROLE;
SELECT is(
  (SELECT array_agg(n ORDER BY n)::text FROM (
     SELECT count(*) AS n FROM notification_outbox
     WHERE complex_id = :'cx' AND payload->>'type' = 'registration_submitted'
     GROUP BY recipient_user_id) x),
  '{1,1}',
  'AB-09: pendaftaran beruntun dalam 15 menit hanya mengirim satu pemberitahuan ke ketua dan bendahara'
);

-- 6. Daftar sebagai pemilik rumah yang sudah punya pemilik -> pemilik diberi tahu.
SELECT pg_temp.as_user('t57_palsu');
SELECT (submit_registration_v2(:'jc', 'Pemilik Palsu', '081255500005', 'A', '1', 'owner', 'occupied')->>'request_id')::uuid AS fake_req \gset
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM notification_outbox
          WHERE recipient_user_id = '57000000-0000-0000-0000-000000000101'
            AND payload->>'type' = 'owner_claim'),
  'AB-09: pemilik rumah diberi tahu ada yang mendaftar sebagai pemilik'
);

-- 7-8. Ketua menyetujui -> belum berlaku, perlu pengurus kedua.
SELECT pg_temp.as_user('t57_ketua');
SELECT is(
  (approve_registration(:'fake_req', TRUE)->>'pending_approval')::boolean,
  TRUE,
  'AB-09: pemilik ganda perlu persetujuan pengurus kedua'
);
RESET ROLE;
SELECT is(
  (SELECT status FROM registration_requests WHERE id = :'fake_req'),
  'pending',
  'AB-09: pendaftaran belum aktif sebelum pengurus kedua setuju'
);
SELECT id AS owner_appr FROM app.finance_approvals
WHERE complex_id = :'cx' AND kind = 'owner_registration' AND target_key = :'fake_req' \gset

-- 9. Ketua tidak bisa menyetujui permintaannya sendiri.
SELECT pg_temp.as_user('t57_ketua');
SELECT throws_ok(
  format($$SELECT decide_finance_approval('%s', TRUE)$$, :'owner_appr'),
  'P0001', 'SELF_APPROVAL',
  'AB-09: pengurus yang sama tidak bisa menyetujui dua kali'
);
RESET ROLE;

-- 10-11. Bendahara menyetujui -> pendaftaran aktif.
SELECT pg_temp.as_user('t57_bendahara');
SELECT is((decide_finance_approval(:'owner_appr', TRUE)->>'approved')::boolean, TRUE,
  'bendahara menyetujui pendaftaran pemilik');
RESET ROLE;
SELECT is(
  (SELECT status FROM registration_requests WHERE id = :'fake_req'),
  'approved',
  'AB-09: setelah dua pengurus setuju, pendaftaran aktif'
);

-- 12. Pendaftaran biasa (rumah tanpa pemilik) tetap cukup satu pengurus.
SELECT id AS normal_req FROM registration_requests rr
WHERE rr.complex_id = :'cx' AND rr.proposed_block = 'D' AND rr.proposed_number = '1' \gset
SELECT pg_temp.as_user('t57_ketua');
SELECT ok(
  (approve_registration(:'normal_req', TRUE)->>'house_id') IS NOT NULL,
  'AB-09: pendaftaran biasa langsung aktif dengan satu pengurus'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
