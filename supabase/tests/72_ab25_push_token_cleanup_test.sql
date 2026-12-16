-- supabase/tests/72_ab25_push_token_cleanup_test.sql
-- AB-25: token push pendaftar ditolak/batal dibersihkan; token tidak pindah akun diam-diam.
BEGIN;
SELECT plan(10);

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

\set sub_a 't72_pendaftar_a'
\set sub_b 't72_pendaftar_b'
\set sub_k 't72_ketua'

SELECT pg_temp.as_user('t72_ketua');
SELECT complex_id AS cx, join_code AS jc FROM create_complex('Komplek T72', 'Ketua T72', '08117200001', 100000, 50000) \gset
SELECT upsert_push_token('token-k', 'android');
RESET ROLE;

-- Pendaftar A mendaftar dan mendaftarkan token.
SELECT pg_temp.as_user('t72_pendaftar_a');
SELECT (submit_registration_v2(:'jc', 'Pendaftar A', '081272000002', 'B', '1', 'owner', 'occupied') ->> 'request_id')::uuid AS req_a \gset
SELECT upsert_push_token('token-a', 'android');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_a'), 1,
  '1. Pendaftar yang menunggu boleh punya token');

-- Ketua menolak: pemberitahuan penolakan masih perlu token.
SELECT pg_temp.as_user('t72_ketua');
SELECT approve_registration(:'req_a', FALSE, 'Nomor rumah salah');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_a'), 1,
  '2. Token tetap ada sampai pemberitahuan penolakan terkirim');

-- Pengirim notifikasi menandai pemberitahuan penolakan terkirim.
UPDATE notification_outbox SET status = 'sent', sent_at = NOW()
WHERE payload ->> 'type' = 'registration_rejected' AND payload ->> 'request_id' = :'req_a';
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_a'), 0,
  '3. Setelah pemberitahuan penolakan terkirim, token pendaftar ditolak dihapus');

-- Pendaftar ditolak membuka aplikasi lagi: token tidak tercatat lagi, tanpa galat.
SELECT pg_temp.as_user('t72_pendaftar_a');
SELECT lives_ok($$SELECT upsert_push_token('token-a', 'android')$$,
  '4. Pendaftar ditolak yang membuka aplikasi tidak mendapat galat');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_a'), 0,
  '5. Pendaftar ditolak tidak bisa mendaftarkan token lagi');

-- Ajukan ulang: kembali boleh punya token.
SELECT pg_temp.as_user('t72_pendaftar_a');
SELECT resubmit_registration('Pendaftar A', '081272000002', 'B', '2', 'owner', 'occupied');
SELECT upsert_push_token('token-a', 'android');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_a'), 1,
  '6. Setelah mengajukan ulang, token boleh didaftarkan lagi');

-- Pendaftar B mendaftar lalu membatalkan: token langsung dihapus.
SELECT pg_temp.as_user('t72_pendaftar_b');
SELECT (submit_registration_v2(:'jc', 'Pendaftar B', '081272000003', 'C', '1', 'owner', 'occupied') ->> 'request_id')::uuid AS req_b \gset
SELECT upsert_push_token('token-b', 'android');
SELECT cancel_my_registration(:'req_b');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_b'), 0,
  '7. Pendaftaran dibatalkan: token langsung dihapus');

-- Token yang sama dipakai akun lain (HP ganti akun): baris lama dihapus, baris baru milik akun baru.
SELECT id AS old_token_row FROM push_tokens WHERE token = 'token-k' \gset
SELECT pg_temp.as_user('t72_pendaftar_a');
SELECT upsert_push_token('token-k', 'android');
RESET ROLE;
SELECT is((SELECT auth_sub FROM push_tokens WHERE token = 'token-k'), :'sub_a',
  '8. Token yang dipakai akun lain kini tercatat untuk akun yang sedang masuk');
SELECT ok(NOT EXISTS (SELECT 1 FROM push_tokens WHERE id = :'old_token_row'),
  '9. Baris token akun lama dihapus, bukan dipindahkan');

-- Akun yang sudah disetujui tetap bisa memperbarui tokennya sendiri.
SELECT pg_temp.as_user('t72_ketua');
SELECT upsert_push_token('token-k2', 'android');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE auth_sub = :'sub_k'), 1,
  '10. Pengurus tetap bisa mendaftarkan token');

SELECT * FROM finish();
ROLLBACK;
