-- supabase/tests/87_moderasi_foto_lapor_blokir_test.sql
-- 0134: foto keluhan menunggu pengurus, lapor, blokir, dan persetujuan syarat.
BEGIN;
SELECT plan(47);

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

SELECT pg_temp.as_user('t87_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T87', 'Ketua T87', '081287000101',
  'A', '01', 'occupied', 'BCA', '8712223334', 'Ketua T87',
  100000, 50000, 'op-t87-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('87000000-0000-0000-0000-000000000101', :'cx', 't87_warga_a', 'Warga A', '081287000102', 'warga', TRUE),
  ('87000000-0000-0000-0000-000000000102', :'cx', 't87_warga_b', 'Warga B', '081287000103', 'warga', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('87000000-0000-0000-0000-000000000001', :'cx', 'M', '1', 'Gang 1', 11, 'occupied'),
  ('87000000-0000-0000-0000-000000000002', :'cx', 'M', '2', 'Gang 1', 12, 'occupied');
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '87000000-0000-0000-0000-000000000001', '87000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '87000000-0000-0000-0000-000000000002', '87000000-0000-0000-0000-000000000102', 'owner');
GRANT SELECT, UPDATE ON storage.objects TO authenticated;
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('complaints', :'cx' || '/a1.jpg', 't87_warga_a', '{"size": 1000}'),
  ('complaints', :'cx' || '/a2.jpg', 't87_warga_a', '{"size": 1000}'),
  ('complaints', :'cx' || '/anon.jpg', 't87_warga_a', '{"size": 1000}'),
  ('complaints', :'cx' || '/after.jpg', 't87_ketua', '{"size": 1000}');

-- ===== Foto menunggu pengurus, keluhannya langsung terlihat =====
SELECT pg_temp.as_user('t87_warga_a');
WITH u AS (UPDATE storage.objects SET metadata = '{"size": 1001}' WHERE name = :'cx' || '/a1.jpg' RETURNING 1)
SELECT is((SELECT count(*) FROM u), 1::bigint, 'foto yang belum dipakai masih bisa diganti pengunggahnya');
SELECT (submit_complaint('87000000-0000-0000-0000-000000000001', 'sampah',
  'Sampah menumpuk di depan rumah', FALSE, NULL, :'cx' || '/a1.jpg') ->> 'complaint_id')::uuid AS c1 \gset
SELECT (submit_complaint('87000000-0000-0000-0000-000000000001', 'jalan',
  'Jalan berlubang dekat pos depan', FALSE, NULL, :'cx' || '/a2.jpg') ->> 'complaint_id')::uuid AS c2 \gset
SELECT (submit_complaint('87000000-0000-0000-0000-000000000001', 'keamanan',
  'Ada orang mondar-mandir malam hari', TRUE, NULL, :'cx' || '/anon.jpg') ->> 'complaint_id')::uuid AS anon1 \gset
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'complaints'), 3::bigint,
  'pengirim melihat ketiga fotonya sendiri, bukan foto lain yang belum dipakai');
SELECT is((SELECT before_photo_status FROM complaints WHERE id = :'anon1'), 'approved',
  'foto keluhan anonim tidak masuk antrean periksa');
WITH u AS (UPDATE storage.objects SET metadata = '{"size": 5}' WHERE name = :'cx' || '/a1.jpg' RETURNING 1)
SELECT is((SELECT count(*) FROM u), 0::bigint, 'foto yang sudah dipakai keluhan tidak bisa ditukar');
RESET ROLE;

SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT before_photo_status FROM complaints WHERE id = :'c1'), 'pending',
  'keluhan langsung terlihat warga lain, fotonya menunggu');
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'complaints'), 0::bigint,
  'file foto yang menunggu tidak bisa dibuka warga lain');
SELECT throws_ok(format($$SELECT moderate_complaint_photo('%s', TRUE)$$, :'c1'), 'P0001', 'FORBIDDEN',
  'warga tidak bisa menampilkan foto');
SELECT throws_ok($$SELECT * FROM list_content_reports()$$, 'P0001', 'FORBIDDEN', 'warga tidak bisa membaca laporan');
RESET ROLE;

SELECT pg_temp.as_user('t87_ketua');
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'complaints'), 4::bigint, 'pengurus bisa membuka semua foto');
SELECT lives_ok(format($$SELECT moderate_complaint_photo('%s', TRUE)$$, :'c1'), 'pengurus menampilkan foto');
SELECT lives_ok(format($$SELECT moderate_complaint_photo('%s', FALSE)$$, :'c2'), 'pengurus menolak foto');
SELECT throws_ok(format($$SELECT moderate_complaint_photo('%s', TRUE)$$, :'c2'), 'P0001', 'PHOTO_NOT_AVAILABLE',
  'foto yang sudah ditolak tidak bisa ditampilkan lagi');
RESET ROLE;

SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT array_agg(name) FROM storage.objects WHERE bucket_id = 'complaints'), ARRAY[:'cx' || '/a1.jpg'],
  'warga lain hanya bisa membuka foto yang ditampilkan');
SELECT is((SELECT before_photo_url IS NULL AND before_photo_status = 'rejected' FROM complaints WHERE id = :'c2'), TRUE,
  'keluhan dengan foto ditolak tetap ada tanpa foto');
RESET ROLE;
SELECT is((SELECT count(*) FROM notification_outbox
  WHERE recipient_user_id = '87000000-0000-0000-0000-000000000101' AND title = 'Foto keluhan tidak ditampilkan'),
  1::bigint, 'pengirim diberi tahu fotonya ditolak');

-- Foto pengurus sendiri tidak menunggu; foto "sesudah" terlihat warga.
INSERT INTO complaints (complex_id, house_id, reporter_user_id, category, description, before_photo_url)
SELECT :'cx', '87000000-0000-0000-0000-000000000001', u.id, 'jalan', 'Keluhan dari ketua', :'cx' || '/ketua.jpg'
FROM users u WHERE u.auth_uid = 't87_ketua' RETURNING id AS ck \gset
SELECT is((SELECT before_photo_status FROM complaints WHERE id = :'ck'), 'approved', 'foto dari pengurus langsung tampil');
UPDATE complaints SET after_photo_url = :'cx' || '/after.jpg' WHERE id = :'c1';
SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT count(*) FROM storage.objects WHERE name = :'cx' || '/after.jpg'), 1::bigint, 'foto sesudah terlihat warga');

-- ===== Lapor =====
SELECT (submit_content_report('complaint', :'c1', 'pornografi', 'Tolong dicek') ->> 'report_id')::uuid AS r1 \gset
SELECT is(submit_content_report('complaint', :'c1', 'kekerasan') ->> 'report_id', :'r1'::text, 'laporan yang sama tidak digandakan');
SELECT throws_ok(format($$SELECT submit_content_report('complaint', '%s', 'pornografi')$$, :'anon1'),
  'P0001', 'REPORT_TARGET_GONE', 'keluhan tanpa nama tidak bocor lewat laporan');
SELECT throws_ok(format($$SELECT submit_content_report('complaint', '%s', 'asal')$$, :'c1'),
  'P0001', 'INVALID_REPORT', 'alasan harus dari daftar');
RESET ROLE;
SELECT pg_temp.as_user('t87_warga_a');
SELECT throws_ok(format($$SELECT submit_content_report('complaint', '%s', 'pornografi')$$, :'c1'),
  'P0001', 'SELF_REPORT', 'kiriman sendiri tidak bisa dilaporkan');
RESET ROLE;

SELECT pg_temp.as_user('t87_ketua');
SELECT is((SELECT count(*) FROM list_content_reports() WHERE report_id = :'r1' AND author_name = 'Warga A'), 1::bigint,
  'pengurus melihat laporan');
SELECT lives_ok(format($$SELECT decide_content_report('%s', TRUE)$$, :'r1'), 'pengurus menyembunyikan keluhan');
SELECT throws_ok(format($$SELECT decide_content_report('%s', TRUE)$$, :'r1'), 'P0001', 'REQUEST_NOT_FOUND',
  'laporan tidak diputuskan dua kali');
SELECT is((SELECT is_hidden FROM complaints WHERE id = :'c1'), TRUE, 'pengurus tetap melihat keluhan tersembunyi');
RESET ROLE;
SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'c1'), 0::bigint, 'keluhan tersembunyi hilang untuk warga lain');
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'complaints'), 0::bigint, 'fotonya ikut tertutup');

-- Pengirimnya dilaporkan: semua keluhannya tersembunyi, yang baru juga.
SELECT submit_content_report('complaint', :'c2', 'lainnya');
SELECT (submit_content_report('complaint_author', :'c2', 'kebencian') ->> 'report_id')::uuid AS r2 \gset
RESET ROLE;
SELECT pg_temp.as_user('t87_ketua');
SELECT decide_content_report(:'r2', TRUE);
SELECT is((SELECT count(*) FROM list_content_reports()), 0::bigint, 'laporan keluhan dari pengirim yang sama ikut selesai');
RESET ROLE;
SELECT pg_temp.as_user('t87_warga_a');
SELECT (submit_complaint('87000000-0000-0000-0000-000000000001', 'lampu',
  'Lampu taman mati di blok M') ->> 'complaint_id')::uuid AS c3 \gset
SELECT is((SELECT count(*) FROM complaints WHERE id IN (:'c2', :'c3')), 2::bigint, 'pengirim tetap melihat keluhannya');
RESET ROLE;
SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT count(*) FROM complaints WHERE id IN (:'c2', :'c3')), 0::bigint,
  'keluhan pengirim yang ditindak tidak tampil ke warga lain');

SELECT throws_ok(format($$SELECT restore_complaint('%s')$$, :'c2'), 'P0001', 'FORBIDDEN',
  'warga tidak bisa menampilkan lagi keluhan');
RESET ROLE;
SELECT pg_temp.as_user('t87_ketua');
SELECT lives_ok(format($$SELECT restore_complaint('%s')$$, :'c2'), 'pengurus menampilkan lagi keluhan');
RESET ROLE;
SELECT is((SELECT count(*) FROM app.content_restrictions WHERE complex_id = :'cx'), 0::bigint, 'batasan pengirim dicabut');
SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'c2'), 1::bigint, 'keluhan tampil lagi ke warga lain');

-- ===== Pengumuman dilaporkan =====
RESET ROLE;
INSERT INTO announcements (complex_id, title, body, published_by, updated_at)
SELECT :'cx', 'Pengumuman uji', 'Isi pengumuman uji', id, NOW() - INTERVAL '1 day'
FROM users WHERE auth_uid = 't87_ketua' RETURNING id AS an \gset
SELECT pg_temp.as_user('t87_warga_b');
SELECT (submit_content_report('announcement', :'an', 'penipuan') ->> 'report_id')::uuid AS r3 \gset
RESET ROLE;
SELECT pg_temp.as_user('t87_ketua');
SELECT lives_ok(format($$SELECT decide_content_report('%s', TRUE)$$, :'r3'), 'satu-satunya pengurus tetap bisa memutuskan');
RESET ROLE;
SELECT is((SELECT updated_at > NOW() - INTERVAL '1 hour' FROM announcements WHERE id = :'an'), TRUE,
  'HP warga lain ikut memuat ulang pengumuman');
SELECT pg_temp.as_user('t87_warga_b');
SELECT is((SELECT count(*) FROM announcements WHERE id = :'an'), 0::bigint, 'pengumuman yang ditindak hilang');

-- ===== Blokir =====
SELECT is((SELECT count(*) FROM complaints WHERE id = :'ck'), 1::bigint, 'keluhan ketua terlihat sebelum diblokir');
SELECT block_complaint_author(:'ck') ->> 'blocked_user_id' AS blocked \gset
SELECT is((SELECT count(*) FROM complaints WHERE id = :'ck'), 0::bigint, 'keluhan pengirim yang diblokir hilang');
SELECT is(get_my_content_safety() #>> '{blocked,0,name}', 'Ketua T87', 'daftar blokir menampilkan nama');
SELECT unblock_user(:'blocked');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'ck'), 1::bigint, 'buka blokir menampilkan lagi');

-- ===== Syarat penggunaan =====
SELECT is(get_my_content_safety() -> 'accepted_terms', '[]'::jsonb, 'belum menyetujui syarat');
SELECT accept_terms('2026-12-24');
SELECT is(get_my_content_safety() -> 'accepted_terms', '["2026-12-24"]'::jsonb, 'persetujuan syarat tercatat');
SELECT throws_ok($$SELECT accept_terms('2099-01-01')$$, 'P0001', 'INVALID_INPUT', 'versi syarat dibatasi');
SELECT throws_ok($$SELECT count(*) FROM app.content_reports$$, '42501', NULL, 'tabel laporan tidak bisa dibaca langsung');
SELECT block_complaint_author(:'ck');
SELECT request_account_deletion();
RESET ROLE;
SELECT is((SELECT count(*) FROM app.terms_acceptances WHERE user_id = '87000000-0000-0000-0000-000000000102'), 0::bigint,
  'hapus akun ikut menghapus persetujuan syarat');
SELECT is((SELECT count(*) FROM app.user_blocks WHERE blocker_user_id = '87000000-0000-0000-0000-000000000102'), 0::bigint,
  'hapus akun ikut menghapus daftar blokir');

SELECT * FROM finish();
ROLLBACK;
