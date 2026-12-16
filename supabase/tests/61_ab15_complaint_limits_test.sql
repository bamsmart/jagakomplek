-- supabase/tests/61_ab15_complaint_limits_test.sql
-- AB-15: batas keluhan, gabung keluhan serupa, foto keluhan milik sendiri,
-- pelapor keluhan tanpa nama tidak terlihat pengurus.
BEGIN;
SELECT plan(17);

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

SELECT pg_temp.as_user('t61_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T61', 'Ketua T61', '081261000101',
  'A', '01', 'occupied', 'BCA', '6112223334', 'Ketua T61',
  100000, 50000, 'op-t61-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('61000000-0000-0000-0000-000000000101', :'cx', 't61_warga_a', 'Warga A', '081261000102', 'warga', TRUE),
  ('61000000-0000-0000-0000-000000000102', :'cx', 't61_warga_b', 'Warga B', '081261000103', 'warga', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('61000000-0000-0000-0000-000000000001', :'cx', 'M', '1', 'Gang 1', 11, 'occupied'),
  ('61000000-0000-0000-0000-000000000002', :'cx', 'M', '2', 'Gang 1', 12, 'occupied');
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '61000000-0000-0000-0000-000000000001', '61000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '61000000-0000-0000-0000-000000000002', '61000000-0000-0000-0000-000000000102', 'owner');

-- Foto keluhan: satu milik warga A, satu milik warga B.
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('complaints', :'cx' || '/2026/12/a_before.jpg', 't61_warga_a', '{"size": 1000}'),
  ('complaints', :'cx' || '/2026/12/b_before.jpg', 't61_warga_b', '{"size": 1000}'),
  ('complaints', :'cx' || '/2026/12/t61_warga_a_before.jpg', 't61_warga_a', '{"size": 1000}');

SELECT pg_temp.as_user('t61_warga_a');
-- 1. Foto milik orang lain ditolak.
SELECT throws_ok(
  format($$SELECT submit_complaint('61000000-0000-0000-0000-000000000001', 'kebersihan',
    'Sampah menumpuk di depan rumah', FALSE, NULL, '%s/2026/12/b_before.jpg')$$, :'cx'),
  'P0001', 'INVALID_PHOTO_PATH',
  'foto keluhan milik warga lain ditolak'
);
-- 2. Alamat luar ditolak.
SELECT throws_ok(
  $$SELECT submit_complaint('61000000-0000-0000-0000-000000000001', 'kebersihan',
    'Sampah menumpuk di depan rumah', FALSE, NULL, 'https://contoh.example/a.jpg')$$,
  'P0001', 'INVALID_PHOTO_PATH',
  'foto keluhan dari alamat luar ditolak'
);
-- 3. Keluhan tanpa nama dengan nama file berisi id akun ditolak.
SELECT throws_ok(
  format($$SELECT submit_complaint('61000000-0000-0000-0000-000000000001', 'kebersihan',
    'Sampah menumpuk di depan rumah', TRUE, NULL, '%s/2026/12/t61_warga_a_before.jpg')$$, :'cx'),
  'P0001', 'INVALID_PHOTO_PATH',
  'foto keluhan tanpa nama yang memuat id akun ditolak'
);
-- 4. Foto milik sendiri diterima.
SELECT (submit_complaint('61000000-0000-0000-0000-000000000001', 'kebersihan',
  'Sampah menumpuk di depan rumah sejak Senin', FALSE, NULL, :'cx' || '/2026/12/a_before.jpg')
  ->> 'complaint_id')::uuid AS c1 \gset
SELECT ok(:'c1'::uuid IS NOT NULL, 'foto keluhan milik sendiri diterima');

-- 5. Keluhan serupa dalam 24 jam digabung ke yang lama.
SELECT is(
  submit_complaint('61000000-0000-0000-0000-000000000001', 'kebersihan',
    'Sampah menumpuk di depan rumah sejak Senin!!') ->> 'complaint_id',
  :'c1'::text,
  'keluhan serupa digabung ke keluhan lama'
);
SELECT is((SELECT count(*) FROM complaints WHERE complex_id = :'cx'), 1::bigint, 'keluhan serupa tidak membuat baris baru');

-- 6. Keluhan tanpa nama: pelapor tidak tersimpan di tabel keluhan.
SELECT (submit_complaint('61000000-0000-0000-0000-000000000001', 'keamanan',
  'Ada orang asing mondar-mandir malam hari', TRUE) ->> 'complaint_id')::uuid AS anon1 \gset
RESET ROLE;
SELECT is((SELECT reporter_user_id FROM complaints WHERE id = :'anon1'), NULL::uuid,
  'reporter_user_id kosong untuk keluhan tanpa nama');
SELECT is((SELECT user_id FROM app.complaint_reporters WHERE complaint_id = :'anon1'),
  '61000000-0000-0000-0000-000000000101'::uuid, 'pelapor tanpa nama disimpan di tabel terpisah');

-- 7. Pengurus bisa membaca keluhan tetapi tidak pelapornya, juga tidak lewat tanda terima.
SELECT pg_temp.as_user('t61_ketua');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'anon1' AND reporter_user_id IS NULL), 1::bigint,
  'pengurus melihat keluhan tanpa nama tanpa pelapor');
SELECT is((SELECT count(*) FROM sync_queue_receipts WHERE operation_type = 'submit_complaint'), 0::bigint,
  'pengurus tidak bisa membaca tanda terima keluhan orang lain');
SELECT throws_ok($$SELECT count(*) FROM app.complaint_reporters$$, '42501', NULL,
  'tabel pelapor tanpa nama tidak bisa dibaca lewat REST');
RESET ROLE;

-- 8. Pelapor masih melihat keluhan tanpa namanya sendiri; warga lain tidak.
SELECT pg_temp.as_user('t61_warga_a');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'anon1'), 1::bigint, 'pelapor melihat keluhan tanpa namanya');
RESET ROLE;
SELECT pg_temp.as_user('t61_warga_b');
SELECT is((SELECT count(*) FROM complaints WHERE id = :'anon1'), 0::bigint, 'warga lain tidak melihat keluhan tanpa nama');
RESET ROLE;

-- 9. Batas 5 keluhan per hari.
SELECT pg_temp.as_user('t61_warga_a');
SELECT submit_complaint('61000000-0000-0000-0000-000000000001', 'jalan', t)
FROM unnest(ARRAY['Jalan berlubang dekat pos depan', 'Lampu taman mati di blok M', 'Pohon tumbang menutup selokan']) t;
SELECT throws_ok(
  $$SELECT submit_complaint('61000000-0000-0000-0000-000000000001', 'air', 'Air PAM mati total sejak pagi tadi')$$,
  'P0001', 'RATE_LIMITED',
  'keluhan ke-6 dalam sehari ditolak'
);
RESET ROLE;

-- 10. Buka ulang: hanya keluhan selesai, maks 3 kali, maks 14 hari.
SELECT pg_temp.as_user('t61_warga_a');
SELECT throws_ok(
  format($$SELECT reopen_complaint('%s', 'belum beres')$$, :'c1'),
  'P0001', 'COMPLAINT_NOT_CLOSED',
  'keluhan yang masih diproses tidak bisa dibuka ulang'
);
RESET ROLE;
-- Tiga kali selesai lalu dibuka ulang.
INSERT INTO complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
SELECT :'cx', :'c1', 'resolved', 'in_progress', 'buka ulang', '61000000-0000-0000-0000-000000000101'
FROM generate_series(1, 3);
UPDATE complaints SET status = 'resolved' WHERE id = :'c1';
SELECT pg_temp.as_user('t61_warga_a');
SELECT throws_ok(
  format($$SELECT reopen_complaint('%s', 'belum beres juga')$$, :'c1'),
  'P0001', 'REOPEN_LIMIT',
  'buka ulang ke-4 ditolak'
);
RESET ROLE;
DELETE FROM complaint_history WHERE complaint_id = :'c1' AND old_status = 'resolved';
INSERT INTO complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by, changed_at)
VALUES (:'cx', :'c1', 'in_progress', 'resolved', 'selesai', '61000000-0000-0000-0000-000000000101', NOW() - INTERVAL '20 days');
SELECT pg_temp.as_user('t61_warga_a');
SELECT throws_ok(
  format($$SELECT reopen_complaint('%s', 'muncul lagi')$$, :'c1'),
  'P0001', 'REOPEN_TOO_LATE',
  'keluhan yang selesai lebih dari 14 hari tidak bisa dibuka ulang'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
