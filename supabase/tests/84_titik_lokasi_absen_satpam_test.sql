-- supabase/tests/84_titik_lokasi_absen_satpam_test.sql
-- 0131: titik lokasi absen satpam. Opsional sampai diatur, wajib setelahnya,
-- dengan izin pengurus sekali pakai sebagai jalan keluar.
BEGIN;
SELECT plan(69);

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

-- Absen Pak Anto (HP pribadi). Titik uji: -6.2, 106.8; 0.001 derajat = 111 m.
CREATE OR REPLACE FUNCTION pg_temp.absen(p_lat DOUBLE PRECISION, p_acc DOUBLE PRECISION DEFAULT 8,
  p_mock BOOLEAN DEFAULT FALSE, p_err TEXT DEFAULT NULL, p_pin TEXT DEFAULT '615283',
  p_guard UUID DEFAULT '84000000-0000-0000-0000-000000000221', p_op UUID DEFAULT gen_random_uuid(),
  p_foto TEXT DEFAULT 'anto.jpg')
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.guard_check_in(p_guard, p_pin,
    public.current_user_complex_id()::text || '/2026/12/' || p_foto,
    p_lat, CASE WHEN p_lat IS NULL THEN NULL ELSE 106.8 END, p_op, p_acc, p_mock, p_err);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.absen(DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, TEXT, TEXT, UUID, UUID, TEXT) TO PUBLIC;

-- Tutup absen supaya bisa diuji lagi dari awal.
CREATE OR REPLACE FUNCTION pg_temp.ulang()
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
AS $$
  UPDATE public.attendance SET logout_at = NOW() WHERE logout_at IS NULL;
$$;

SELECT pg_temp.as_user('t84_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T84', 'Ketua T84', '081284000101',
  'A', '01', 'occupied', 'BCA', '8412223334', 'Ketua T84',
  100000, 50000, 'op-t84-create'
) \gset
RESET ROLE;
SELECT pg_temp.as_user('t84_lain');
SELECT complex_id AS cx2
FROM public.create_complex_v2(
  'Komplek Lain T84', 'Ketua Lain', '081284000199',
  'A', '01', 'occupied', 'BCA', '8412223399', 'Ketua Lain',
  100000, 50000, 'op-t84-lain'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('84000000-0000-0000-0000-000000000121', :'cx', 't84_satpam_a', 'Pak Anto', '081284000121', 'satpam', TRUE),
  ('84000000-0000-0000-0000-000000000122', :'cx', 't84_satpam_b', 'Pak Budi', '081284000122', 'satpam', TRUE),
  ('84000000-0000-0000-0000-000000000123', :'cx', 't84_warga', 'Bu Warga', '081284000123', 'warga', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('84000000-0000-0000-0000-000000000221', :'cx', '84000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('84000000-0000-0000-0000-000000000222', :'cx', '84000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);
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
FROM (VALUES ('84000000-0000-0000-0000-000000000601'::uuid, '84000000-0000-0000-0000-000000000221'::uuid, 'pagi'),
             ('84000000-0000-0000-0000-000000000602'::uuid, '84000000-0000-0000-0000-000000000222'::uuid, 'malam')) AS v(id, guard_id, code)
JOIN public.shifts s ON s.complex_id = :'cx'::uuid AND s.code = v.code;
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('selfies', :'cx' || '/2026/12/anto.jpg', 't84_satpam_a', '{"size": 1000}'),
  ('selfies', :'cx' || '/2026/12/budi.jpg', 't84_satpam_b', '{"size": 1000}');
INSERT INTO public.checkpoints (id, complex_id, name, latitude, longitude)
VALUES ('84000000-0000-0000-0000-00000000c001', :'cx', 'Gerbang', -6.2, 106.8),
       ('84000000-0000-0000-0000-00000000c002', :'cx2', 'Gerbang Lain', -6.9, 107.6);

-- ===== Belum diatur: tidak menghalangi =====
SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(public.check_in_point_status() ->> 'required', 'false', '1. Belum ada titik: tidak wajib');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_OFF') ->> 'ok', 'true', '2. Belum ada titik: absen tetap bisa walau GPS mati');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(public.guard_check_in('84000000-0000-0000-0000-000000000221', '615283',
  :'cx' || '/2026/12/anto.jpg', -7, 107, gen_random_uuid()) ->> 'ok', 'true',
  '3. Belum ada titik: aplikasi lama dengan 6 parameter tetap bisa absen');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(-6.2, 8, TRUE) ->> 'code', 'FAKE_GPS', '4. Lokasi palsu ditolak walau belum ada titik');
SELECT is((SELECT count(*)::int FROM public.attendance WHERE logout_at IS NULL), 0, '5. Percobaan lokasi palsu tidak membuat absen');

-- ===== Siapa yang boleh mengatur =====
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Rumah Anto', 200, -6.3, 106.8, 5)$$,
  'P0001', 'FORBIDDEN', '6. Satpam tidak bisa membuat titik absen');
SELECT throws_ok($$SELECT public.list_check_in_points()$$, 'P0001', 'FORBIDDEN', '7. Satpam tidak bisa melihat koordinat titik');
SELECT throws_ok($$SELECT * FROM app.check_in_points$$, '42501', NULL, '8. Tabel titik tidak bisa dibaca langsung');
RESET ROLE;
SELECT pg_temp.as_user('t84_warga');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, -6.2, 106.8, 5)$$, 'P0001', 'FORBIDDEN', '9. Warga tidak bisa membuat titik absen');
SELECT throws_ok($$SELECT * FROM public.list_check_in_locations()$$, 'P0001', 'FORBIDDEN', '10. Warga tidak bisa melihat riwayat lokasi satpam');
SELECT throws_ok($$SELECT public.check_in_point_status()$$, 'P0001', 'FORBIDDEN', '11. Warga tidak bisa memakai pengecekan posisi satpam');
RESET ROLE;

SELECT pg_temp.as_user('t84_ketua');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, -6.2, 106.8, 120)$$, 'P0001', 'GPS_INACCURATE', '12. Titik dari GPS kabur ditolak');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, -6.2, 106.8, NULL)$$, 'P0001', 'GPS_INACCURATE', '13. Titik tanpa akurasi ditolak');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, -6.2, 106.8, 5, TRUE)$$, 'P0001', 'FAKE_GPS', '14. Titik dari lokasi palsu ditolak');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 5000, -6.2, 106.8, 5)$$, 'P0001', 'INVALID_RADIUS', '15. Jarak kelewat besar ditolak');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, NULL, NULL, 5)$$, 'P0001', 'INVALID_LOCATION', '16. Titik baru tanpa lokasi ditolak');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, 'Pos', 50, p_checkpoint_id => '84000000-0000-0000-0000-00000000c002')$$,
  'P0001', 'CHECKPOINT_NOT_FOUND', '17. Titik patroli komplek lain tidak bisa dipakai');
SELECT public.save_check_in_point(NULL, 'Pos Depan', 50, p_checkpoint_id => '84000000-0000-0000-0000-00000000c001') ->> 'id' AS pt \gset
SELECT is(jsonb_array_length(public.list_check_in_points() -> 'points'), 1, '18. Titik dari titik patroli tersimpan');
SELECT throws_ok($$SELECT public.save_check_in_point(NULL, ' pos   depan ', 50, -6.2, 106.8, 5)$$, 'P0001', 'DUPLICATE_POINT', '19. Nama titik ganda ditolak');
SELECT is(public.get_complex_readiness() ->> 'titik_absen', 'true', '20. Kesiapan komplek mencentang titik absen');
SELECT lives_ok($$SELECT public.set_setup_item_dismissed('titik_absen', TRUE)$$, '21. Titik absen opsional: bisa dilewati');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox WHERE complex_id = :'cx' AND payload ->> 'type' = 'check_in_point_info'
  AND recipient_user_id = '84000000-0000-0000-0000-000000000121'), '22. Satpam HP pribadi dikabari titik absen baru');

-- ===== Setelah diatur: wajib =====
SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(public.check_in_point_status() -> 'points' -> 0, '{"name": "Pos Depan", "radius_m": 50}'::jsonb, '23. Satpam melihat nama dan jarak titik, tanpa koordinat');
SELECT is(pg_temp.absen(-6.21) ->> 'code', 'OUTSIDE_CHECK_IN_POINT', '24. 1,1 km dari titik ditolak');
SELECT ok(pg_temp.absen(-6.21) ->> 'message' LIKE '%1,1 km dari Pos Depan%', '25. Pesan menyebut jarak dan nama titik');
SELECT is(pg_temp.absen(-6.2006) ->> 'code', 'OUTSIDE_CHECK_IN_POINT', '26. 67 m dari titik radius 50 m ditolak');
SELECT is(pg_temp.absen(-6.21, 1200) ->> 'code', 'GPS_INACCURATE', '27. Akurasi kabur tidak bisa dipakai menutupi jarak');
SELECT is(pg_temp.absen(-6.2, 80) ->> 'code', 'GPS_INACCURATE', '28. Tepat di titik tapi GPS kabur tetap ditolak');
SELECT is(pg_temp.absen(-6.2, 0) ->> 'code', 'GPS_INACCURATE', '29. Akurasi nol (tidak wajar) ditolak');
SELECT is(pg_temp.absen(-6.2, 'NaN') ->> 'code', 'GPS_INACCURATE', '30. Akurasi NaN ditolak');
SELECT is(pg_temp.absen('NaN', 5) ->> 'code', 'LOCATION_REQUIRED', '31. Koordinat NaN ditolak');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_OFF') ->> 'code', 'LOCATION_REQUIRED', '32. GPS mati tidak lagi melewati aturan');
SELECT is(public.guard_check_in('84000000-0000-0000-0000-000000000221', '615283',
  :'cx' || '/2026/12/anto.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'code', 'LOCATION_APP_OUTDATED',
  '33. Panggilan lama tanpa akurasi tidak bisa melewati aturan');
SELECT is(pg_temp.absen(-6.2, 8, TRUE) ->> 'code', 'FAKE_GPS', '34. Lokasi palsu tepat di titik ditolak');
SELECT is(pg_temp.absen(-6.2, 8, FALSE, NULL, '000000') ->> 'code', 'INVALID_PIN', '35. PIN salah tetap ditolak lebih dulu');
SELECT is((SELECT count(*)::int FROM public.attendance WHERE logout_at IS NULL), 0, '36. Semua penolakan tidak membuat absen');
SELECT is(pg_temp.absen(-6.2003, 12, FALSE, NULL, '615283', '84000000-0000-0000-0000-000000000221',
  '84000000-0000-0000-0000-0000000000f1') ->> 'location_code', 'OK', '37. 33 m dari titik diterima');
SELECT is(pg_temp.absen(-6.3, 12, FALSE, NULL, '615283', '84000000-0000-0000-0000-000000000221',
  '84000000-0000-0000-0000-0000000000f1') ->> 'ok', 'true', '38. Kiriman ulang yang sama memberi hasil yang sama, bukan absen kedua');
SELECT throws_ok($$SELECT pg_temp.absen(-6.3)$$, 'P0001', 'ALREADY_CHECKED_IN', '39. Sudah masuk shift: tidak ada absen kedua');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE complex_id = :'cx' AND payload ->> 'type' = 'check_in_fake_gps'), 1,
  '40. Lokasi palsu dikabarkan ke pengurus sekali per shift');
SELECT pg_temp.ulang();

-- ===== Izin pengurus =====
SELECT pg_temp.as_user('t84_satpam_a');
SELECT pg_temp.absen(-6.2, 8, TRUE) ->> 'check_id' AS ck_fake \gset
SELECT throws_ok(format($$SELECT public.request_check_in_permit(%L, 'GPS saya error')$$, :'ck_fake'),
  'P0001', 'FAKE_GPS', '41. Izin tidak bisa diminta untuk lokasi palsu');
SELECT pg_temp.absen(NULL, NULL, NULL, 'GPS_ERROR') ->> 'check_id' AS ck \gset
SELECT throws_ok(format($$SELECT public.request_check_in_permit(%L, 'x')$$, :'ck'), 'P0001', 'INVALID_REASON', '42. Alasan wajib diisi');
SELECT public.request_check_in_permit(:'ck', 'GPS HP saya rusak') ->> 'id' AS pm \gset
SELECT is(public.request_check_in_permit(:'ck', 'GPS HP saya rusak total') ->> 'id', :'pm', '43. Minta ulang memperbarui permintaan yang sama');
SELECT is(pg_temp.absen(-6.3) ->> 'ok', 'false', '44. Izin yang belum disetujui tidak berlaku');
SELECT throws_ok(format($$SELECT public.decide_check_in_permit(%L, TRUE)$$, :'pm'), 'P0001', 'FORBIDDEN', '45. Satpam tidak bisa menyetujui izinnya sendiri');
RESET ROLE;
SELECT pg_temp.as_user('t84_satpam_b');
SELECT throws_ok(format($$SELECT public.request_check_in_permit(%L, 'atas nama orang lain')$$, :'ck'), 'P0001', 'NOT_FOUND', '46. Satpam lain tidak bisa memakai percobaan ini');
RESET ROLE;
SELECT pg_temp.as_user('t84_lain');
SELECT throws_ok(format($$SELECT public.decide_check_in_permit(%L, TRUE)$$, :'pm'), 'P0001', 'NOT_FOUND', '47. Pengurus komplek lain tidak bisa memutuskan');
RESET ROLE;
SELECT pg_temp.as_user('t84_ketua');
SELECT is((SELECT reason FROM public.list_check_in_permits()), 'GPS HP saya rusak total', '48. Permintaan tampil di pengurus');
SELECT is(public.decide_check_in_permit(:'pm', TRUE) ->> 'status', 'approved', '49. Pengurus mengizinkan');
SELECT throws_ok(format($$SELECT public.decide_check_in_permit(%L, FALSE)$$, :'pm'), 'P0001', 'ALREADY_DECIDED', '50. Keputusan tidak bisa dibalik diam-diam');
RESET ROLE;
SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(public.check_in_point_status('84000000-0000-0000-0000-000000000221') -> 'permit' ->> 'status', 'approved', '51. HP satpam melihat izinnya disetujui');
SELECT is(pg_temp.absen(-6.2, 8, TRUE) ->> 'code', 'FAKE_GPS', '52. Izin tidak berlaku untuk lokasi palsu');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_ERROR') ->> 'location_code', 'PERMIT', '53. Izin membuat absen diterima');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_ERROR') ->> 'ok', 'false', '54. Izin hanya sekali pakai');
RESET ROLE;
-- Izin yang sudah lewat 30 menit.
UPDATE app.check_in_permits SET status = 'approved', valid_until = NOW() - INTERVAL '1 minute' WHERE id = :'pm';
SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(-6.3) ->> 'ok', 'false', '55. Izin kedaluwarsa ditolak');
RESET ROLE;
UPDATE app.check_in_permits SET status = 'used' WHERE id = :'pm';

-- ===== Banyak titik, matikan, dan riwayat =====
SELECT pg_temp.as_user('t84_ketua');
SELECT public.save_check_in_point(NULL, 'Pos Belakang', 30, -6.21, 106.8, 5) ->> 'id' AS pt2 \gset
RESET ROLE;
SELECT pg_temp.as_user('t84_satpam_b');
SELECT is(pg_temp.absen(-6.21, 8, FALSE, NULL, '739204', '84000000-0000-0000-0000-000000000222', gen_random_uuid(), 'budi.jpg') ->> 'point_name',
  'Pos Belakang', '56. Absen di salah satu titik cukup');
RESET ROLE;
SELECT pg_temp.as_user('t84_ketua');
SELECT ok((SELECT count(*) FROM public.list_check_in_locations(100) WHERE code = 'PERMIT' AND permit_by = 'Ketua T84') = 1,
  '57. Riwayat menampilkan siapa yang memberi izin');
SELECT public.delete_check_in_point(:'pt'::uuid);
SELECT public.delete_check_in_point(:'pt2'::uuid);
RESET ROLE;
SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_OFF') ->> 'ok', 'true', '58. Semua titik dihapus: absen kembali tidak wajib di titik');
RESET ROLE;

-- ===== Tombol nyala/mati =====
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_satpam_a');
SELECT throws_ok($$SELECT public.set_check_in_rule('titik', FALSE)$$, 'P0001', 'FORBIDDEN', '59. Satpam tidak bisa mematikan aturan');
RESET ROLE; SELECT pg_temp.as_user('t84_ketua');
SELECT public.save_check_in_point(NULL, 'Pos Baru', 50, -6.2, 106.8, 5) ->> 'id' AS pt3 \gset
SELECT is(public.set_check_in_rule('titik', FALSE) ->> 'changed', 'true', '60. Pengurus mematikan aturan titik');
SELECT is(public.set_check_in_rule('titik', FALSE) ->> 'changed', 'false', '61. Menekan dua kali tidak mengirim kabar ganda');
SELECT is(jsonb_array_length(public.list_check_in_points() -> 'points'), 1, '62. Titiknya tetap tersimpan');
RESET ROLE; SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(public.check_in_point_status() ->> 'required', 'false', '63. HP satpam melihat aturan mati');
SELECT is(pg_temp.absen(NULL, NULL, NULL, 'GPS_OFF') ->> 'ok', 'true', '64. Aturan mati: GPS mati tidak menghalangi');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(-6.5, 900, TRUE) ->> 'ok', 'true', '65. Aturan mati: di luar titik dan salah deteksi fake GPS tidak menghalangi');
RESET ROLE; SELECT pg_temp.ulang(); SELECT pg_temp.as_user('t84_ketua');
SELECT is(public.set_check_in_rule('titik', TRUE) ->> 'enabled', 'true', '66. Aturan dinyalakan lagi');
SELECT throws_ok($$SELECT public.set_check_in_rule('lain', TRUE)$$, 'P0001', 'INVALID_INPUT', '67. Aturan yang tidak dikenal ditolak');
RESET ROLE; SELECT pg_temp.as_user('t84_satpam_a');
SELECT is(pg_temp.absen(-6.5) ->> 'code', 'OUTSIDE_CHECK_IN_POINT', '68. Sesudah dinyalakan, titik lama langsung wajib lagi');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.audit_logs WHERE complex_id = :'cx' AND target_table = 'check_in_rules'), 2, '69. Setiap perubahan tercatat sekali');

SELECT * FROM finish();
ROLLBACK;
