-- supabase/tests/85_selfie_absen_asli_test.sql
-- 0132: selfie absen harus baru menurut jam server, sekali pakai, milik
-- satpam yang absen, dan bukan foto lama.
BEGIN;
SELECT plan(29);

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

CREATE OR REPLACE FUNCTION pg_temp.absen(p_path TEXT, p_guard UUID DEFAULT '85000000-0000-0000-0000-000000000221',
  p_pin TEXT DEFAULT '615283', p_op UUID DEFAULT gen_random_uuid())
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.guard_check_in(p_guard, p_pin, p_path, -6.2, 106.8, p_op, 8, FALSE);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.absen(TEXT, UUID, TEXT, UUID) TO PUBLIC;

-- Meniru unggahan foto dari HP yang sedang masuk; mengembalikan path-nya.
CREATE OR REPLACE FUNCTION pg_temp.unggah(p_nama TEXT, p_isi TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_name TEXT := public.current_user_complex_id()::text || '/2026/12/' || p_nama || '.jpg';
BEGIN
  INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
  VALUES ('selfies', v_name, app.current_sub(), jsonb_build_object('size', 1000, 'eTag', '"' || p_isi || '"'));
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.unggah(TEXT, TEXT) TO PUBLIC;
CREATE OR REPLACE FUNCTION pg_temp.tiket(p_guard UUID DEFAULT '85000000-0000-0000-0000-000000000221')
RETURNS TEXT
LANGUAGE sql
AS $$ SELECT public.begin_check_in_selfie(p_guard) ->> 'ticket_id'; $$;
GRANT EXECUTE ON FUNCTION pg_temp.tiket(UUID) TO PUBLIC;

-- Tutup absen supaya bisa diuji lagi dari awal.
CREATE OR REPLACE FUNCTION pg_temp.ulang()
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
AS $$
  UPDATE public.attendance SET logout_at = NOW() WHERE logout_at IS NULL;
$$;

SELECT pg_temp.as_user('t85_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T85', 'Ketua T85', '081285000101',
  'A', '01', 'occupied', 'BCA', '8412223334', 'Ketua T85',
  100000, 50000, 'op-t85-create'
) \gset
RESET ROLE;
SELECT pg_temp.as_user('t85_lain');
SELECT complex_id AS cx2
FROM public.create_complex_v2(
  'Komplek Lain T85', 'Ketua Lain', '081285000199',
  'A', '01', 'occupied', 'BCA', '8412223399', 'Ketua Lain',
  100000, 50000, 'op-t85-lain'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('85000000-0000-0000-0000-000000000121', :'cx', 't85_satpam_a', 'Pak Anto', '081285000121', 'satpam', TRUE),
  ('85000000-0000-0000-0000-000000000122', :'cx', 't85_satpam_b', 'Pak Budi', '081285000122', 'satpam', TRUE),
  ('85000000-0000-0000-0000-000000000123', :'cx', 't85_warga', 'Bu Warga', '081285000123', 'warga', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('85000000-0000-0000-0000-000000000221', :'cx', '85000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('85000000-0000-0000-0000-000000000222', :'cx', '85000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);
-- Dua shift uji yang sama-sama sedang berjalan sekarang (jam WIB).
INSERT INTO public.shifts (complex_id, code, label, start_hour, end_hour)
SELECT :'cx'::uuid, v.code, 'Shift Uji ' || v.code,
  EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::smallint,
  ((EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::int + 8) % 24)::smallint
FROM (VALUES ('pagi'), ('malam')) AS v(code)
ON CONFLICT (complex_id, code) DO UPDATE
  SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id, :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date, s.id, v.guard_id, FALSE, TRUE
FROM (VALUES ('85000000-0000-0000-0000-000000000601'::uuid, '85000000-0000-0000-0000-000000000221'::uuid, 'pagi'),
             ('85000000-0000-0000-0000-000000000602'::uuid, '85000000-0000-0000-0000-000000000222'::uuid, 'malam')) AS v(id, guard_id, code)
JOIN public.shifts s ON s.complex_id = :'cx'::uuid AND s.code = v.code;

SELECT pg_temp.as_user('t85_satpam_a');
SELECT is(pg_temp.absen(pg_temp.unggah('lama-1', 'e1')) ->> 'ok', 'true', '1. Aplikasi lama tanpa tiket tetap bisa absen');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t85_satpam_a');
SELECT ok(pg_temp.absen(pg_temp.unggah('lama-2', 'e1')) ->> 'message' LIKE '%sudah pernah dipakai%', '2. Foto yang sama dengan nama lain ditolak');

-- ===== Tiket =====
SELECT pg_temp.tiket() AS t1 \gset
SELECT ok((public.begin_check_in_selfie('85000000-0000-0000-0000-000000000221') ->> 'server_time')::timestamptz = NOW(), '3. Tiket membawa jam server');
SELECT ok(pg_temp.absen(pg_temp.unggah('tanpa-tiket', 'e2')) ->> 'message' LIKE '%langsung dari kamera%', '4. HP yang sudah memakai tiket tidak bisa kembali ke cara lama');
SELECT ok(pg_temp.absen(pg_temp.unggah('85000000-0000-0000-0000-0000000000ff', 'e2b')) ->> 'message' LIKE '%langsung dari kamera%', '5. Nomor tiket karangan ditolak');
SELECT ok(pg_temp.absen(public.current_user_complex_id()::text || '/2026/12/' || :'t1' || '.jpg') ->> 'message' LIKE '%belum terkirim%', '6. Tiket tanpa foto ditolak');
SELECT pg_temp.unggah(:'t1', 'e3') AS p1 \gset
SELECT gen_random_uuid() AS op1 \gset
SELECT is(pg_temp.absen(:'p1', '85000000-0000-0000-0000-000000000221', '000000') ->> 'code', 'INVALID_PIN', '7. PIN salah tidak menghabiskan tiket');
SELECT is(pg_temp.absen(:'p1', '85000000-0000-0000-0000-000000000221', '615283', :'op1') ->> 'ok', 'true', '8. Selfie bertiket diterima');
SELECT is(pg_temp.absen(:'p1', '85000000-0000-0000-0000-000000000221', '615283', :'op1') ->> 'ok', 'true', '9. Kiriman ulang karena sinyal putus mendapat jawaban yang sama');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.attendance WHERE logout_at IS NULL), 1, '10. Kiriman ulang tidak membuat absen kedua');
SELECT ok((SELECT login_at = NOW() FROM public.attendance WHERE logout_at IS NULL), '11. Jam masuk adalah jam server');
SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t85_satpam_a');
SELECT ok(pg_temp.absen(:'p1') ->> 'message' LIKE '%sudah dipakai absen%', '12. Tiket hanya sekali pakai');
SELECT ok(pg_temp.absen(pg_temp.unggah(pg_temp.tiket(), 'e3')) ->> 'message' LIKE '%sudah pernah dipakai%', '13. Tiket baru dengan foto lama ditolak');

-- ===== Foto disimpan dulu, dipakai nanti (jam HP tidak berpengaruh) =====
SELECT pg_temp.tiket() AS t2 \gset
RESET ROLE; UPDATE app.check_in_selfies SET issued_at = NOW() - INTERVAL '11 minutes' WHERE id = :'t2'; SELECT pg_temp.as_user('t85_satpam_a');
SELECT ok(pg_temp.absen(pg_temp.unggah(:'t2', 'e4')) ->> 'message' LIKE '%lebih dari 10 menit%', '14. Selfie lama ditolak walau baru diunggah');

-- ===== Milik satpam lain =====
SELECT pg_temp.tiket() AS t3 \gset
SELECT throws_ok($$SELECT pg_temp.tiket('85000000-0000-0000-0000-000000000222')$$, 'P0001', 'FORBIDDEN', '15. Satpam tidak bisa meminta tiket untuk satpam lain');
RESET ROLE; UPDATE app.check_in_selfies SET guard_id = '85000000-0000-0000-0000-000000000222' WHERE id = :'t3'; SELECT pg_temp.as_user('t85_satpam_a');
SELECT pg_temp.unggah(:'t3', 'e5') AS p3 \gset
SELECT throws_ok(format('SELECT pg_temp.absen(%L)', :'p3'), 'P0001', 'SELFIE_REQUIRED', '16. Selfie untuk satpam lain ditolak');
RESET ROLE; SELECT pg_temp.as_user('t85_satpam_b');
SELECT ok(pg_temp.absen(:'p3', '85000000-0000-0000-0000-000000000222', '739204') ->> 'message' LIKE '%dari HP ini%', '17. Tiket dari HP lain ditolak');
SELECT throws_ok(format('SELECT public.flag_check_in_selfie(%L)', :'t3'), 'P0001', 'SELFIE_REQUIRED', '18. Tiket HP lain tidak bisa ditandai');
SELECT throws_ok($$SELECT * FROM app.check_in_selfies$$, '42501', NULL, '19. Tabel tiket tidak bisa dibaca langsung');
RESET ROLE; SELECT pg_temp.as_user('t85_warga');
SELECT throws_ok($$SELECT pg_temp.tiket()$$, 'P0001', 'FORBIDDEN', '20. Warga tidak bisa meminta tiket selfie');
RESET ROLE; SELECT pg_temp.as_user('t85_satpam_a');

-- ===== Wajah tidak terbaca: tidak buntu, pengurus memeriksa =====
SELECT pg_temp.tiket() AS t4 \gset
SELECT lives_ok(format('SELECT public.flag_check_in_selfie(%L)', :'t4'), '21. Foto tanpa wajah bisa ditandai');
SELECT is(pg_temp.absen(pg_temp.unggah(:'t4', 'e6')) ->> 'ok', 'true', '22. Absen tetap diterima');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox WHERE complex_id = :'cx' AND payload ->> 'type' = 'check_in_selfie_review'), '23. Pengurus diminta memeriksa fotonya');

-- ===== Tombol nyala/mati =====
SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t85_ketua');
SELECT is(public.set_check_in_rule('selfie', FALSE) ->> 'changed', 'true', '24. Pengurus mematikan cek selfie');
SELECT is(public.list_check_in_points() ->> 'point_enabled', 'true', '25. Aturan titik absen tidak ikut mati');
RESET ROLE; SELECT pg_temp.as_user('t85_satpam_a');
SELECT ok(public.begin_check_in_selfie('85000000-0000-0000-0000-000000000221') ->> 'ticket_id' IS NULL, '26. Saat mati, tiket tidak diperlukan');
SELECT is(pg_temp.absen(pg_temp.unggah('saat-mati', 'e6')) ->> 'ok', 'true', '27. Saat mati, selfie tanpa tiket diterima');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t85_satpam_a');
SELECT is(pg_temp.absen('') ->> 'code', 'SELFIE_REQUIRED', '28. Saat mati, selfie tetap harus ada');
RESET ROLE; SELECT pg_temp.as_user('t85_ketua');
SELECT public.set_check_in_rule('selfie', TRUE);
RESET ROLE; SELECT pg_temp.as_user('t85_satpam_a');
SELECT is(pg_temp.absen(pg_temp.unggah('sesudah-nyala', 'e7')) ->> 'code', 'SELFIE_REQUIRED', '29. Sesudah dinyalakan, tiket wajib lagi');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
