-- supabase/tests/93_pendaftaran_warga_tanpa_buntu_test.sql
-- 0140: status pembuka link warga dan notifikasi "Pendaftaran rumah terkirim".

BEGIN;
SELECT plan(12);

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

SELECT pg_temp.as_user('t93_ketua');
SELECT complex_id AS cx, join_code AS jc FROM create_complex('Komplek Kenanga', 'Ketua Kenanga', '08111111193', 100000, 50000) \gset
RESET ROLE;

-- 1. Orang baru: tidak ada status, dan id komplek tidak ikut terbuka.
SELECT pg_temp.as_user('t93_warga');
SELECT is(preview_invite(:'jc') ->> 'status', 'active', '0140: kode warga aktif');
SELECT ok(NOT (preview_invite(:'jc') ? 'my_status'), '0140: orang baru tidak punya my_status');
SELECT ok(NOT (preview_invite(:'jc') ? 'complex_id'), '0140: orang baru tidak melihat complex_id');

-- 2. Mendaftar, lalu token dicatat: satu notifikasi "terkirim".
SELECT (submit_registration_v2(:'jc', 'Taufik Al', '081122710093', 'f', '12', 'owner', 'occupied') ->> 'request_id')::uuid AS req \gset
SELECT is(preview_invite(:'jc') ->> 'my_status', 'pending', '0140: yang menunggu dapat my_status pending');
SELECT upsert_push_token('fcm_t93_a', 'android');
RESET ROLE;
SELECT is(
  (SELECT count(*) FROM notification_outbox
   WHERE payload ->> 'type' = 'registration_received' AND payload ->> 'request_id' = :'req'),
  1::bigint, '0140: pendaftar dikabari pendaftarannya terkirim');
SELECT ok(
  (SELECT body FROM notification_outbox
   WHERE payload ->> 'type' = 'registration_received' AND payload ->> 'request_id' = :'req') LIKE 'Rumah F-12 %',
  '0140: isi notifikasi menyebut rumahnya');

-- 3. Token diperbarui atau HP kedua: tidak dikabari ulang.
SELECT pg_temp.as_user('t93_warga');
SELECT upsert_push_token('fcm_t93_a', 'android');
SELECT upsert_push_token('fcm_t93_b', 'web');
RESET ROLE;
SELECT is(
  (SELECT count(*) FROM notification_outbox
   WHERE payload ->> 'type' = 'registration_received' AND payload ->> 'request_id' = :'req'),
  1::bigint, '0140: tidak dikabari dua kali');

-- 4. Disetujui: link yang sama menjawab approved dan menyebut kompleknya.
SELECT pg_temp.as_user('t93_ketua');
SELECT approve_registration(:'req', TRUE, NULL);
RESET ROLE;
SELECT pg_temp.as_user('t93_warga');
SELECT is(preview_invite(:'jc') ->> 'my_status', 'approved', '0140: yang diterima dapat my_status approved');
SELECT is(preview_invite(:'jc') ->> 'complex_id', :'cx', '0140: approved menyebut kompleknya');
RESET ROLE;

SELECT is(
  (SELECT count(*) FROM push_tokens pt JOIN registration_requests rr ON rr.user_id = pt.user_id
   WHERE rr.id = :'req' AND pt.complex_id = rr.complex_id),
  2::bigint, '0140: token pendaftar cocok dengan penerima notifikasi persetujuan');

-- 5. Rumahnya sudah tidak aktif: boleh mendaftar lagi.
UPDATE house_members SET is_active = FALSE
WHERE user_id = (SELECT user_id FROM registration_requests WHERE id = :'req');
SELECT pg_temp.as_user('t93_warga');
SELECT ok(NOT (preview_invite(:'jc') ? 'my_status'), '0140: tanpa rumah aktif formulir tetap terbuka');
RESET ROLE;

SELECT ok(
  NOT has_function_privilege('authenticated', 'app.my_status_in_complex(uuid)', 'EXECUTE'),
  '0140: fungsi status tidak bisa dipanggil langsung');

SELECT * FROM finish();
ROLLBACK;
