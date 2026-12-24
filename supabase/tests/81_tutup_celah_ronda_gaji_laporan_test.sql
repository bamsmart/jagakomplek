-- supabase/tests/81_tutup_celah_ronda_gaji_laporan_test.sql
-- pgTAP: ronde dinilai server, sanggahan, tukar shift, gaji, kasbon, tutup
-- buku, dan sanggahan pembayaran (0129).

BEGIN;
SELECT no_plan();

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

SELECT pg_temp.as_user('g81_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Ronda 81', 'Ketua 81', '0811000081', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua FROM users WHERE complex_id = :'cx' AND auth_uid = 'g81_ketua' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('81800000-0000-0000-0000-000000000101', :'cx', 'g81_warga', 'Warga 81', '08120081', 'warga', TRUE),
  ('81800000-0000-0000-0000-000000000102', :'cx', 'g81_satpam_a', 'Satpam A', '081300810001', 'satpam', TRUE),
  ('81800000-0000-0000-0000-000000000103', :'cx', 'g81_satpam_b', 'Satpam B', '081300810002', 'satpam', TRUE),
  ('81800000-0000-0000-0000-000000000104', :'cx', 'g81_satpam_c', 'Satpam C', '081300810003', 'satpam', TRUE),
  ('81800000-0000-0000-0000-000000000105', :'cx', 'g81_bendahara', 'Bendahara 81', '081300810005', 'warga', TRUE);
INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '81800000-0000-0000-0000-000000000105', id, CURRENT_DATE - 30
FROM committee_roles WHERE complex_id = :'cx' AND code = 'bendahara';

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date, is_active) VALUES
  ('81800000-0000-0000-0000-000000000201', :'cx', '81800000-0000-0000-0000-000000000102', 'permanent', 'personal', crypt('481516', gen_salt('bf')), DATE '2026-01-01', TRUE),
  ('81800000-0000-0000-0000-000000000202', :'cx', '81800000-0000-0000-0000-000000000103', 'permanent', 'personal', 'hash', DATE '2026-01-01', TRUE),
  ('81800000-0000-0000-0000-000000000203', :'cx', '81800000-0000-0000-0000-000000000104', 'reserve', 'personal', 'hash', DATE '2026-01-01', FALSE);

INSERT INTO configurations (complex_id, config_key, config_value)
VALUES (:'cx', 'complex_config', '{"patrolMinPhotosPerCheckpoint": 2, "patrolIntervalHours": 3, "expenseDualApprovalThresholdIdr": 500000, "maxExtraActivitiesPerDay": 1, "pointsPerExtraActivity": 7}'::jsonb)
ON CONFLICT (complex_id, config_key) DO UPDATE SET config_value = EXCLUDED.config_value;

-- Shift 24 jam supaya hasil tes tidak bergantung pada jam saat dijalankan.
DELETE FROM shifts WHERE complex_id = :'cx';
INSERT INTO shifts (id, complex_id, code, label, start_hour, end_hour) VALUES
  ('81800000-0000-0000-0000-000000000401', :'cx', 'pagi', 'Pagi', 0, 0),
  ('81800000-0000-0000-0000-000000000402', :'cx', 'siang', 'Siang', 12, 20);

INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_published) VALUES
  ('81800000-0000-0000-0000-000000000301', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date, '81800000-0000-0000-0000-000000000401', '81800000-0000-0000-0000-000000000201', TRUE),
  ('81800000-0000-0000-0000-000000000302', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 3, '81800000-0000-0000-0000-000000000401', '81800000-0000-0000-0000-000000000201', TRUE),
  ('81800000-0000-0000-0000-000000000303', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 4, '81800000-0000-0000-0000-000000000401', '81800000-0000-0000-0000-000000000201', TRUE),
  ('81800000-0000-0000-0000-000000000304', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 4, '81800000-0000-0000-0000-000000000402', '81800000-0000-0000-0000-000000000202', TRUE),
  ('81800000-0000-0000-0000-000000000305', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 1, '81800000-0000-0000-0000-000000000401', '81800000-0000-0000-0000-000000000202', TRUE);

INSERT INTO checkpoints (id, complex_id, name, latitude, longitude, radius_meters, sort_order, is_active) VALUES
  ('81800000-0000-0000-0000-000000000501', :'cx', 'Gerbang', -6.2, 106.8, 30, 1, TRUE),
  ('81800000-0000-0000-0000-000000000502', :'cx', 'Taman', -6.2, 106.8, 30, 2, TRUE);

INSERT INTO attendance (id, complex_id, assignment_id, guard_id, login_at, selfie_url) VALUES
  ('81800000-0000-0000-0000-000000000601', :'cx', '81800000-0000-0000-0000-000000000301', '81800000-0000-0000-0000-000000000201', NOW() - INTERVAL '5 minutes', 's.jpg');

-- Foto sudah ada di penyimpanan, masing-masing dengan isi berbeda.
INSERT INTO storage.objects (bucket_id, name, metadata)
SELECT 'patrol-photos', 'foto' || n || '.jpg', jsonb_build_object('eTag', 'etag81-' || n, 'size', 1000)
FROM generate_series(1, 30) n;

-- == Ronde ==
SELECT is((SELECT count(*)::int FROM app.patrol_windows('81800000-0000-0000-0000-000000000301')), 8,
  'shift 24 jam dengan jeda 3 jam punya 8 jendela ronde');
SELECT is(
  (SELECT window_end - window_start FROM app.patrol_windows('81800000-0000-0000-0000-000000000304') WHERE round_number = 3),
  INTERVAL '2 hours', 'jendela terakhir berhenti saat shift selesai');

CREATE OR REPLACE FUNCTION pg_temp.foto(p_n INT, p_cp UUID, p_assign UUID, p_round INT, p_mock BOOLEAN DEFAULT FALSE, p_guard UUID DEFAULT '81800000-0000-0000-0000-000000000201')
RETURNS JSONB LANGUAGE sql AS $$
  SELECT submit_patrol_photo_idempotent(
    ('81800000-0000-0000-0001-' || lpad(p_n::text, 12, '0'))::uuid, NULL, p_cp, p_guard,
    'foto' || p_n || '.jpg', 'sha' || p_n, 'dh' || p_n, -6.2, 106.8, 10, p_mock, 1000, NOW(), FALSE,
    p_assign, p_round);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.foto(INT, UUID, UUID, INT, BOOLEAN, UUID) TO PUBLIC;

SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(1, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 1);
SELECT pg_temp.foto(2, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 1);
SELECT pg_temp.foto(3, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 1);
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1),
  'open', 'ronde belum lengkap tetap terbuka');
SELECT is(
  (SELECT window_start FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1),
  (((NOW() AT TIME ZONE 'Asia/Jakarta')::date)::timestamp AT TIME ZONE 'Asia/Jakarta'),
  'jam ronde di server mengikuti jadwal shift');
-- Foto hanya dihitung pada jam rondenya (0135), jadi jam ronde digeser ke sekarang.
UPDATE patrol_rounds SET window_start = NOW() - INTERVAL '1 hour', window_end = NOW() + INTERVAL '1 hour', tolerance_end = NOW() + INTERVAL '75 minutes'
WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1;
SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(4, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 1);
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1),
  'valid', 'ronde dengan foto lengkap langsung sah');

-- Ronde 2: ada foto mencurigakan.
SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(5, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 2, TRUE);
SELECT pg_temp.foto(6, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 2);
SELECT pg_temp.foto(7, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 2);
RESET ROLE;
UPDATE patrol_rounds SET window_start = NOW() - INTERVAL '1 hour', window_end = NOW() + INTERVAL '1 hour', tolerance_end = NOW() + INTERVAL '75 minutes'
WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 2;
SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(8, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 2);
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 2),
  'flagged', 'ronde lengkap dengan foto mencurigakan ditandai');

-- Ronde 3 sudah telanjur terlewat, lalu foto dari antrean offline masuk.
SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(9, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 3);
RESET ROLE;
UPDATE patrol_rounds SET window_start = NOW() - INTERVAL '3 hours', window_end = NOW() - INTERVAL '20 minutes', tolerance_end = NOW() - INTERVAL '5 minutes'
WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number IN (1, 3);
SELECT job_check_patrol_and_late_guards();
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1),
  'valid', 'pemeriksaan berkala tidak mengubah ronde yang sah');
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 3),
  'missed', 'ronde yang tidak lengkap tercatat terlewat');
SELECT pg_temp.as_user('g81_satpam_a');
SELECT pg_temp.foto(10, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 3);
SELECT pg_temp.foto(11, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 3);
SELECT pg_temp.foto(12, '81800000-0000-0000-0000-000000000502', '81800000-0000-0000-0000-000000000301', 3);
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 3),
  'valid', 'foto offline yang terlambat masuk memulihkan ronde');

-- Shift kemarin yang tidak pernah dirondai: semua jendelanya tercatat terlewat.
INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url)
SELECT :'cx', '81800000-0000-0000-0000-000000000305', '81800000-0000-0000-0000-000000000202',
       min(window_start), max(window_end), 's.jpg'
FROM app.patrol_windows('81800000-0000-0000-0000-000000000305');
SELECT job_check_patrol_and_late_guards();
SELECT is((SELECT count(*)::int FROM patrol_rounds
           WHERE assignment_id = '81800000-0000-0000-0000-000000000305' AND status = 'missed'),
  (SELECT count(*)::int FROM app.patrol_windows('81800000-0000-0000-0000-000000000305') WHERE tolerance_end < NOW()),
  'ronde yang tidak pernah dimulai ikut tercatat terlewat');
SELECT is((SELECT count(*)::int FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000302'), 0,
  'shift yang belum dijaga tidak mendapat ronde terlewat');

-- Pengganti meneruskan ronde milik satpam lain.
UPDATE attendance SET logout_at = NOW() WHERE id = '81800000-0000-0000-0000-000000000601';
INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, selfie_url)
VALUES (:'cx', '81800000-0000-0000-0000-000000000301', '81800000-0000-0000-0000-000000000202', NOW() - INTERVAL '1 minute', 's.jpg');
INSERT INTO patrol_rounds (complex_id, assignment_id, guard_id, round_number, window_start, window_end, tolerance_end)
VALUES (:'cx', '81800000-0000-0000-0000-000000000301', '81800000-0000-0000-0000-000000000201', 5, NOW() - INTERVAL '1 hour', NOW() + INTERVAL '2 hours', NOW() + INTERVAL '3 hours');
SELECT pg_temp.as_user('g81_satpam_b');
SELECT lives_ok($$SELECT pg_temp.foto(20, '81800000-0000-0000-0000-000000000501', '81800000-0000-0000-0000-000000000301', 5, FALSE, '81800000-0000-0000-0000-000000000202')$$,
  'pengganti bisa meneruskan ronde satpam lain');
RESET ROLE;
SELECT is((SELECT guard_id FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 5),
  '81800000-0000-0000-0000-000000000202'::uuid, 'ronde itu menjadi milik pengganti');

-- == Sanggahan ronde ==
SELECT id AS r1 FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000305' AND round_number = 1 \gset
SELECT id AS r2 FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 2 \gset
SELECT id AS r3 FROM patrol_rounds WHERE assignment_id = '81800000-0000-0000-0000-000000000301' AND round_number = 1 \gset
SELECT pg_temp.as_user('g81_satpam_b');
SELECT submit_patrol_dispute(:'r1', '81800000-0000-0000-0000-000000000202', 'Hujan deras', 'Banjir di blok belakang') AS d1 \gset
SELECT throws_ok(format('SELECT submit_patrol_dispute(%L, %L, %L, %L)', :'r1', '81800000-0000-0000-0000-000000000202', 'Hujan', 'Kirim lagi'),
  'P0001', 'DUPLICATE_DISPUTE', 'satu ronde hanya bisa disanggah sekali');
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE id = :'r1'), 'disputed', 'ronde yang disanggah menunggu keputusan');
SELECT pg_temp.as_user('g81_satpam_a');
SELECT submit_patrol_dispute(:'r2', '81800000-0000-0000-0000-000000000201', 'GPS', 'Sinyal GPS lemah sekali') AS d2 \gset
SELECT throws_ok(format('SELECT submit_patrol_dispute(%L, %L, %L, %L)', :'r3', '81800000-0000-0000-0000-000000000201', 'GPS', 'Ronde sudah sah'),
  'P0001', 'INVALID_STATE', 'ronde yang sah tidak perlu disanggah');
RESET ROLE;
SELECT pg_temp.as_user('g81_ketua');
SELECT decide_patrol_dispute(:'d1', TRUE);
SELECT decide_patrol_dispute(:'d2', FALSE, 'Foto tidak jelas');
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE id = :'r1'), 'excused_weather', 'sanggahan cuaca diterima');
SELECT is((SELECT status FROM patrol_rounds WHERE id = :'r2'), 'flagged', 'sanggahan ditolak mengembalikan hasil fotonya');
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE recipient_user_id = '81800000-0000-0000-0000-000000000103' AND payload ->> 'type' = 'patrol_dispute_decided'),
  'satpam diberi tahu keputusan sanggahan');

-- == Pengumuman ==
INSERT INTO houses (id, complex_id, block, number, gang, status, unique_code)
VALUES ('81800000-0000-0000-0000-000000000701', :'cx', 'Z', '81', 'Gang Z', 'occupied', 81);
INSERT INTO house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx', '81800000-0000-0000-0000-000000000701', '81800000-0000-0000-0000-000000000101', 'owner', TRUE);
INSERT INTO announcements (id, complex_id, title, body, published_by)
VALUES ('81800000-0000-0000-0000-000000000801', :'cx', 'Kerja bakti', 'Minggu pagi', :'ketua');
SELECT pg_temp.as_user('g81_warga');
SELECT lives_ok($$SELECT mark_announcement_read('81800000-0000-0000-0000-000000000801')$$, 'warga bisa menandai pengumuman dibaca');
SELECT lives_ok($$SELECT mark_announcement_read('81800000-0000-0000-0000-000000000801')$$, 'menandai dua kali tidak gagal');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM announcement_reads WHERE announcement_id = '81800000-0000-0000-0000-000000000801'), 1,
  'tanda baca dihitung satu per rumah');

-- == Izin dan pengganti ==
SELECT pg_temp.as_user('g81_satpam_a');
SELECT request_leave_or_swap('81800000-0000-0000-0000-000000000201', '81800000-0000-0000-0000-000000000302', 'sakit', 'Demam') AS o1 \gset
SELECT throws_ok($$SELECT request_leave_or_swap('81800000-0000-0000-0000-000000000201', '81800000-0000-0000-0000-000000000302', 'sakit', 'Demam')$$,
  'P0001', 'LEAVE_EXISTS', 'izin yang sama tidak bisa diajukan dua kali');
SELECT throws_ok($$SELECT request_leave_or_swap('81800000-0000-0000-0000-000000000201', '81800000-0000-0000-0000-000000000301', 'izin', 'Telat')$$,
  'P0001', 'SHIFT_STARTED', 'shift yang sudah dimulai tidak bisa diizinkan');
SELECT request_leave_or_swap('81800000-0000-0000-0000-000000000201', '81800000-0000-0000-0000-000000000303', 'izin', 'Acara keluarga') AS o2 \gset
SELECT throws_ok(format('SELECT claim_shift_offer_v2(%L, %L)', :'o1', '81800000-0000-0000-0000-000000000201'),
  'P0001', 'SELF_CLAIM_FORBIDDEN', 'tidak bisa mengambil tawaran sendiri');
RESET ROLE;
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT claim_shift_offer_v2(%L, %L)', :'o1', '81800000-0000-0000-0000-000000000203'),
  'P0001', 'INVALID_GUARD', 'satpam nonaktif tidak bisa mengambil shift');
RESET ROLE;
SELECT pg_temp.as_user('g81_satpam_b');
SELECT throws_ok(format('SELECT claim_shift_offer_v2(%L, %L)', :'o2', '81800000-0000-0000-0000-000000000202'),
  'P0001', 'SHIFT_CONFLICT', 'tidak bisa mengambil shift yang bentrok jam');
SELECT claim_shift_offer_v2(:'o1', '81800000-0000-0000-0000-000000000202');
RESET ROLE;
SELECT pg_temp.as_user('g81_ketua');
SELECT approve_shift_offer(:'o1');
SELECT assign_shift_guard('81800000-0000-0000-0000-000000000303', '81800000-0000-0000-0000-000000000202');
RESET ROLE;
SELECT results_eq(
  $$SELECT guard_id, planned_guard_id FROM shift_assignments WHERE id = '81800000-0000-0000-0000-000000000302'$$,
  $$VALUES ('81800000-0000-0000-0000-000000000202'::uuid, '81800000-0000-0000-0000-000000000201'::uuid)$$,
  'shift pindah ke pengganti dan satpam semula tetap tercatat');
SELECT is((SELECT status FROM shift_offers WHERE id = :'o1'), 'approved', 'tawaran yang disetujui tidak ikut dibatalkan');
SELECT is((SELECT status FROM shift_offers WHERE id = :'o2'), 'cancelled', 'tawaran ditutup saat pengurus menunjuk satpam lain');
SELECT is((SELECT count(*)::int FROM leave_requests WHERE complex_id = :'cx' AND status = 'approved'), 2, 'izin satpam semula disetujui');

SELECT pg_temp.as_user('g81_ketua');
SELECT results_eq(
  format($$SELECT guard_name, planned, status FROM guard_schedule_analytics(%L::date)
    WHERE shift_date = %L::date ORDER BY guard_name$$,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 3, (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 3),
  $$VALUES ('Satpam A'::text, TRUE, 'izin'::text), ('Satpam B'::text, FALSE, 'akan_datang'::text)$$,
  'analitik menampilkan izin satpam semula dan penggantinya');
SELECT is(
  (SELECT rounds_expected FROM guard_schedule_analytics((NOW() AT TIME ZONE 'Asia/Jakarta')::date)
   WHERE shift_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date AND guard_name = 'Satpam A'),
  8, 'jumlah ronde wajib mengikuti pengaturan komplek');
RESET ROLE;

-- == Gaji dan kasbon ==
INSERT INTO bank_accounts (id, complex_id, bank_name, account_number_masked, holder_name, holder_user_id, holder_role_label, is_active)
VALUES ('81800000-0000-0000-0000-000000000901', :'cx', 'BCA', '**** 8181', 'Kas 81', :'ketua', 'Ketua', TRUE);
UPDATE bank_accounts SET is_active = FALSE WHERE complex_id = :'cx' AND id <> '81800000-0000-0000-0000-000000000901';
INSERT INTO cash_advances (id, complex_id, guard_id, amount_idr, remaining_idr, reason, status) VALUES
  ('81800000-0000-0000-0000-000000000a01', :'cx', '81800000-0000-0000-0000-000000000201', 400000, 400000, 'Sekolah', 'pending');
SELECT pg_temp.as_user('g81_ketua');
SELECT approve_cash_advance('81800000-0000-0000-0000-000000000a01');
SELECT record_payroll_paid('81800000-0000-0000-0000-000000000201', (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
  0, 2000000, 20, 5, 0, 200000, 300000, NULL) IS NOT NULL AS paid0 \gset
SELECT throws_like(format('SELECT record_payroll_paid(%L, %L::date, 0, 2000000, 20, 5, 0, 200000, 300000, NULL)',
  '81800000-0000-0000-0000-000000000201', (NOW() AT TIME ZONE 'Asia/Jakarta')::date),
  'ALREADY_PAID%', 'gaji bersih Rp0 tidak bisa dicatat dua kali');
SELECT throws_ok(format('SELECT record_payroll_paid(%L, %L::date, 100000, 2000000)',
  '81800000-0000-0000-0000-000000000202', ((NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '40 days')::date),
  'P0001', 'INVALID_MONTH', 'gaji bulan depan belum bisa dibayar');
RESET ROLE;
SELECT is((SELECT remaining_idr FROM cash_advances WHERE id = '81800000-0000-0000-0000-000000000a01'), 100000::bigint,
  'kasbon hanya dipotong sekali');
SELECT is((SELECT prorated_base_idr FROM payslips WHERE guard_id = '81800000-0000-0000-0000-000000000201'), 500000::bigint,
  'gaji pokok sesuai kehadiran tersimpan');
SELECT is((SELECT amount_idr FROM transactions WHERE complex_id = :'cx' AND category = 'Kasbon Satpam'), 400000::bigint,
  'kasbon yang disetujui tercatat keluar dari kas');

SELECT pg_temp.as_user('g81_ketua');
SELECT update_coordinator_rating('81800000-0000-0000-0000-000000000201', (NOW() AT TIME ZONE 'Asia/Jakarta')::date, 4.5);
RESET ROLE;
SELECT is((SELECT stars FROM ratings WHERE guard_id = '81800000-0000-0000-0000-000000000201'), 4.5, 'nilai setengah bintang tidak dibulatkan');

-- == Kasbon ditolak, gaji dan nilai terlihat oleh satpamnya ==
SELECT pg_temp.as_user('g81_satpam_b');
SELECT request_cash_advance('81800000-0000-0000-0000-000000000202', 100000, 'Beli obat') AS kasbon_b \gset
SELECT throws_like(format('SELECT reject_cash_advance(%L)', :'kasbon_b'), 'FORBIDDEN%', 'satpam tidak bisa menolak kasbon');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE recipient_user_id = :'ketua' AND payload ->> 'type' = 'cash_advance_requested'),
  'pengurus diberi tahu ada pengajuan kasbon');
SELECT pg_temp.as_user('g81_ketua');
SELECT reject_cash_advance(:'kasbon_b', 'Kas belum cukup');
SELECT throws_like(format('SELECT reject_cash_advance(%L)', :'kasbon_b'), 'ALREADY_DECIDED%', 'kasbon hanya diputus sekali');
SELECT set_guard_rate('81800000-0000-0000-0000-000000000201', 2000000, 0);
SELECT set_guard_rate('81800000-0000-0000-0000-000000000202', 2500000, 0);
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE payload ->> 'cash_advance_id' = :'kasbon_b' AND body = 'Kas belum cukup'),
  'satpam menerima alasan penolakan kasbon');
SELECT pg_temp.as_user('g81_satpam_b');
SELECT lives_ok($$SELECT request_cash_advance('81800000-0000-0000-0000-000000000202', 50000, 'Beli obat')$$,
  'satpam bisa mengajukan lagi setelah ditolak');
SELECT results_eq('SELECT base_salary_idr FROM guard_rates', ARRAY[2500000::bigint], 'satpam hanya melihat gajinya sendiri');
SELECT is_empty('SELECT * FROM list_my_guard_ratings()', 'nilai satpam lain tidak terlihat');
RESET ROLE;
SELECT pg_temp.as_user('g81_satpam_a');
SELECT results_eq('SELECT stars, is_coordinator_rating FROM list_my_guard_ratings()', 'VALUES (4.5::numeric, TRUE)', 'satpam melihat nilai koordinatornya');
RESET ROLE;

-- == Pengeluaran, tutup buku, laporan ==
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month')::date AS lalu \gset
INSERT INTO opening_balances (complex_id, bank_account_id, amount_idr, balance_date)
VALUES (:'cx', '81800000-0000-0000-0000-000000000901', 1000000, :'lalu'::date);
INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by) VALUES
  (:'cx', '81800000-0000-0000-0000-000000000901', 'income', 'Iuran warga', 700000, :'lalu'::date + 3, 'Iuran', :'ketua'),
  (:'cx', '81800000-0000-0000-0000-000000000901', 'income', 'Transfer Masuk', 50000, :'lalu'::date + 3, 'Pindah', :'ketua');
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT record_expense_idempotent(gen_random_uuid(), %L, %L, 10000, %L, %L::date)',
  '81800000-0000-0000-0000-000000000901', 'Listrik', 'Listrik pos', ((NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '3 days')::date),
  'P0001', 'INVALID_DATE', 'pengeluaran bertanggal masa depan ditolak');
SELECT record_expense_idempotent(gen_random_uuid(), '81800000-0000-0000-0000-000000000901', 'Taman', 600000, 'Perbaikan taman', :'lalu'::date + 5) ->> 'transaction_id' AS tx2 \gset
SELECT record_expense_idempotent(gen_random_uuid(), '81800000-0000-0000-0000-000000000901', 'Listrik', 500000, 'Listrik pos', :'lalu'::date + 5) ->> 'transaction_id' AS tx1 \gset
SELECT is((SELECT requires_second_approval FROM transactions WHERE id = :'tx2'), TRUE, 'di atas batas komplek butuh persetujuan kedua');
SELECT is((SELECT requires_second_approval FROM transactions WHERE id = :'tx1'), FALSE, 'tepat di batas tidak butuh persetujuan kedua');
SELECT throws_ok(format('SELECT close_monthly_book(%L::date)', :'lalu'), 'P0001', 'PENDING_APPROVALS',
  'buku tidak bisa ditutup selama ada pengeluaran yang menunggu');
SELECT throws_ok(format('SELECT close_monthly_book(%L::date)', (NOW() AT TIME ZONE 'Asia/Jakarta')::date), 'P0001', 'MONTH_NOT_ENDED',
  'bulan berjalan belum bisa ditutup');
RESET ROLE;
SELECT pg_temp.as_user('g81_bendahara');
SELECT approve_second_expense(:'tx2');
SELECT throws_ok(format('SELECT approve_second_expense(%L)', :'tx1'), 'P0001', NULL, 'pengeluaran biasa tidak perlu disetujui lagi');
SELECT close_monthly_book(:'lalu'::date, 'Laporan') AS rep \gset
RESET ROLE;
SELECT results_eq(
  format('SELECT total_income_idr, total_expense_idr, ending_balance_idr FROM published_reports WHERE id = %L', :'rep'),
  $$VALUES (700000::bigint, 1100000::bigint, 650000::bigint)$$,
  'laporan menyimpan masuk, keluar, dan saldo akhir tanpa menghitung pindah rekening');
SELECT pg_temp.as_user('g81_warga');
SELECT is((SELECT count(*)::int FROM published_reports), 1, 'warga bisa membaca laporan yang terbit');
RESET ROLE;
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT record_expense_idempotent(gen_random_uuid(), %L, %L, 1000, %L, %L::date)',
  '81800000-0000-0000-0000-000000000901', 'Listrik', 'Susulan', :'lalu'),
  'P0001', 'BOOK_CLOSED', 'bulan yang sudah ditutup tidak bisa ditambah transaksi');
SELECT mark_report_audited(:'rep');
SELECT close_monthly_book(:'lalu'::date, 'Catatan baru');
SELECT isnt((SELECT audited_by FROM published_reports WHERE id = :'rep'), NULL, 'terbit ulang dengan angka sama tidak menghapus pemeriksaan');
SELECT submit_reconciliation('81800000-0000-0000-0000-000000000901', 250000, NULL) AS rec \gset
SELECT is((SELECT app_balance_idr FROM reconciliations WHERE id = :'rec'),
  (SELECT balance_idr FROM get_account_balances() WHERE bank_account_id = '81800000-0000-0000-0000-000000000901'),
  'rekonsiliasi menyimpan saldo aplikasi saat itu');
SELECT throws_ok($$SELECT mark_report_audited(gen_random_uuid())$$, 'P0001', 'NOT_FOUND', 'menandai laporan yang tidak ada gagal jelas');
RESET ROLE;

-- == Sanggahan pembayaran ==
SELECT id AS comp FROM fee_components WHERE complex_id = :'cx' ORDER BY name LIMIT 1 \gset
INSERT INTO bills (id, complex_id, house_id, component_id, item_label, billing_month, amount_idr, status, created_at)
VALUES ('81800000-0000-0000-0000-000000000b01', :'cx', '81800000-0000-0000-0000-000000000701', :'comp', 'Iuran', :'lalu'::date, 150000, 'unpaid', NOW() - INTERVAL '2 days');
INSERT INTO payments (id, complex_id, house_id, submitted_by, bank_account_id, billing_months, base_amount_idr, total_transfer_idr, status, rejection_reason, created_at)
VALUES ('81800000-0000-0000-0000-000000000c01', :'cx', '81800000-0000-0000-0000-000000000701', '81800000-0000-0000-0000-000000000101',
        '81800000-0000-0000-0000-000000000901', ARRAY[:'lalu'::date], 150000, 150000, 'rejected', 'Buram', NOW() - INTERVAL '1 day');
SELECT pg_temp.as_user('g81_warga');
SELECT submit_payment_dispute('81800000-0000-0000-0000-000000000c01', 'Uang sudah masuk, cek mutasi') AS pd \gset
SELECT throws_ok(format('SELECT decide_payment_dispute(%L, TRUE)', :'pd'), 'P0001', 'FORBIDDEN', 'warga tidak bisa memutus sanggahannya');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE recipient_user_id = :'ketua' AND payload ->> 'type' = 'payment_dispute'),
  'pengurus diberi tahu ada sanggahan');
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT decide_payment_dispute(%L, FALSE)', :'pd'), 'P0001', 'EMPTY_REASON', 'menolak sanggahan wajib beri alasan');
SELECT decide_payment_dispute(:'pd', TRUE);
SELECT throws_ok(format('SELECT decide_payment_dispute(%L, TRUE)', :'pd'), 'P0001', 'ALREADY_DECIDED', 'sanggahan diputus sekali');
RESET ROLE;
SELECT is((SELECT status FROM payments WHERE id = '81800000-0000-0000-0000-000000000c01'), 'pending', 'bukti kembali ke antrean verifikasi');
SELECT is((SELECT status FROM bills WHERE id = '81800000-0000-0000-0000-000000000b01'), 'pending_verification', 'tagihan kembali menunggu verifikasi');

-- == Aktivitas tambahan ==
INSERT INTO storage.objects (bucket_id, name) VALUES
  ('patrol-photos', :'cx' || '/a.jpg'), ('patrol-photos', :'cx' || '/b.jpg');
SELECT pg_temp.as_user('g81_satpam_a');
SELECT throws_ok($$SELECT submit_extra_activity_idempotent(gen_random_uuid(), '81800000-0000-0000-0000-000000000201', 'Bersihkan pos', '', 'x.jpg', 'y.jpg')$$,
  'P0001', 'INVALID_PHOTO_PATH', 'foto kegiatan harus benar-benar terunggah');
SELECT submit_extra_activity_idempotent('81800000-0000-0000-0000-00000000e001', '81800000-0000-0000-0000-000000000201', 'Bersihkan pos', '', :'cx' || '/a.jpg', :'cx' || '/b.jpg') ->> 'activity_id' AS act \gset
SELECT is(submit_extra_activity_idempotent('81800000-0000-0000-0000-00000000e001', '81800000-0000-0000-0000-000000000201', 'Bersihkan pos', '', :'cx' || '/a.jpg', :'cx' || '/b.jpg', NOW() - INTERVAL '3 days') ->> 'activity_id',
  :'act', 'kiriman ulang yang sudah diterima tetap berhasil setelah 24 jam');
SELECT throws_like($$SELECT submit_extra_activity_idempotent(gen_random_uuid(), '81800000-0000-0000-0000-000000000201', 'Bersihkan pos', '', 'c.jpg', 'd.jpg')$$,
  'DAILY_LIMIT_REACHED%', 'batas harian mengikuti pengaturan komplek');
RESET ROLE;
SELECT is((SELECT points_awarded FROM extra_activities WHERE complex_id = :'cx'), 7, 'poin mengikuti pengaturan komplek');

-- == Sinkron perubahan ==
SELECT pg_temp.as_user('g81_ketua');
SELECT ok((get_changes_since(NOW() - INTERVAL '1 minute') -> 'changed_slices') @> '["finance", "patrol", "paymentsAndBills"]'::jsonb,
  'perubahan laporan, ronda, dan sanggahan terkirim ke aplikasi');
RESET ROLE;

-- == Foto bukti ==
GRANT SELECT ON storage.objects TO authenticated;
INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES
  ('payment-proofs', :'cx' || '/81800000-0000-0000-0000-000000000101/2026/12/op_2.jpg', 'g81_warga'),
  ('expense-receipts', :'cx' || '/2026/12/nota.jpg', 'g81_ketua'),
  ('expense-receipts', :'cx' || '/2026/12/saldo.jpg', 'g81_ketua'),
  ('patrol-photos', :'cx' || '/2026/12/house_watch_1.jpg', 'g81_satpam_a'),
  ('patrol-photos', :'cx' || '/2026/12/ronde.jpg', 'g81_satpam_a');
SELECT format('[{"path": "%s/81800000-0000-0000-0000-000000000101/2026/12/op_2.jpg", "sha256": "abc"}]', :'cx') AS struk \gset
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT attach_payment_proofs(%L, %L)', '81800000-0000-0000-0000-000000000c01', :'struk'),
  'P0001', 'PAYMENT_NOT_FOUND', 'hanya pengirim yang bisa menempel struk');
SELECT lives_ok(format('SELECT record_expense_idempotent(gen_random_uuid(), %L, %L, 1000, %L, (NOW() AT TIME ZONE ''Asia/Jakarta'')::date, %L)',
  '81800000-0000-0000-0000-000000000901', 'Operasional', 'Beli lampu', :'cx' || '/2026/12/nota.jpg'), 'pengeluaran dengan nota');
SELECT throws_ok(format('SELECT record_expense_idempotent(gen_random_uuid(), %L, %L, 1000, %L, (NOW() AT TIME ZONE ''Asia/Jakarta'')::date, %L)',
  '81800000-0000-0000-0000-000000000901', 'Operasional', 'Beli lampu', :'cx' || '/2026/12/tidak-ada.jpg'), 'P0001', 'INVALID_PHOTO_PATH', 'nota harus benar-benar terunggah');
SELECT submit_reconciliation('81800000-0000-0000-0000-000000000901', 250000, NULL, :'cx' || '/2026/12/saldo.jpg') AS rec_foto \gset
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM transactions WHERE complex_id = :'cx' AND proof_url LIKE '%/nota.jpg'), 'nota tersimpan di transaksi');
SELECT ok((SELECT photo_url LIKE '%/saldo.jpg' FROM reconciliations WHERE id = :'rec_foto'), 'foto saldo tersimpan di rekonsiliasi');
SELECT pg_temp.as_user('g81_warga');
SELECT lives_ok(format('SELECT attach_payment_proofs(%L, %L)', '81800000-0000-0000-0000-000000000c01', :'struk'), 'struk tambahan ditempel');
SELECT lives_ok(format('SELECT attach_payment_proofs(%L, %L)', '81800000-0000-0000-0000-000000000c01', :'struk'), 'kiriman ulang aman');
RESET ROLE;
SELECT is((SELECT cardinality(extra_proof_urls) FROM payments WHERE id = '81800000-0000-0000-0000-000000000c01'), 1, 'struk tidak dobel');
INSERT INTO house_watch_checks (complex_id, house_id, guard_id, photo_url)
VALUES (:'cx', '81800000-0000-0000-0000-000000000701', '81800000-0000-0000-0000-000000000201', :'cx' || '/2026/12/house_watch_1.jpg');
SELECT pg_temp.as_user('g81_warga');
SELECT is((SELECT array_agg(name) FROM storage.objects WHERE bucket_id = 'patrol-photos'), ARRAY[:'cx' || '/2026/12/house_watch_1.jpg'],
  'warga melihat foto cek rumahnya saja, bukan foto ronde');
RESET ROLE;

-- == Keluhan, darurat, nilai koordinator ==
INSERT INTO house_members (complex_id, house_id, user_id, is_active)
SELECT :'cx', '81800000-0000-0000-0000-000000000701', '81800000-0000-0000-0000-000000000101', TRUE
WHERE NOT EXISTS (SELECT 1 FROM house_members WHERE house_id = '81800000-0000-0000-0000-000000000701' AND user_id = '81800000-0000-0000-0000-000000000101');
INSERT INTO storage.objects (bucket_id, name) VALUES ('complaints', :'cx' || '/sesudah.jpg');
SELECT pg_temp.as_user('g81_warga');
SELECT submit_complaint('81800000-0000-0000-0000-000000000701', 'Keamanan', 'Satpam sering tidur saat jaga malam') ->> 'complaint_id' AS kel \gset
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE recipient_user_id = :'ketua' AND payload ->> 'type' = 'complaint_submitted'),
  'pengurus diberi tahu ada keluhan baru');
SELECT pg_temp.as_user('g81_ketua');
SELECT assign_complaint(:'kel', '81800000-0000-0000-0000-000000000201', NULL);
SELECT throws_ok($$SELECT update_coordinator_rating(gen_random_uuid(), CURRENT_DATE, 5)$$, 'P0001', 'NOT_FOUND', 'nilai hanya untuk satpam komplek sendiri');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE complex_id = :'cx' AND recipient_role = 'pos' AND payload ->> 'type' = 'complaint_assigned'),
  'satpam diberi tahu ada tugas keluhan');
SELECT pg_temp.as_user('g81_satpam_a');
SELECT throws_ok(format('SELECT resolve_complaint(%L, %L)', :'kel', :'cx' || '/sesudah.jpg'), 'P0001', 'FORBIDDEN',
  'satpam tidak bisa menutup keluhan keamanan');
RESET ROLE;
SELECT pg_temp.as_user('g81_ketua');
SELECT throws_ok(format('SELECT resolve_complaint(%L, %L)', :'kel', :'cx' || '/tidak-ada.jpg'), 'P0001', 'INVALID_PHOTO_PATH',
  'foto sesudah harus benar-benar terunggah');
SELECT resolve_complaint(:'kel', :'cx' || '/sesudah.jpg');
SELECT throws_ok(format('SELECT assign_complaint(%L, %L, NULL)', :'kel', '81800000-0000-0000-0000-000000000201'), 'P0001', 'ALREADY_CLOSED',
  'keluhan yang sudah ditutup tidak bisa ditugaskan');
RESET ROLE;
SELECT pg_temp.as_user('g81_warga');
SELECT reopen_complaint(:'kel', 'Masih sering tidur');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE recipient_user_id = :'ketua' AND payload ->> 'type' = 'complaint_reopened'),
  'pengurus diberi tahu keluhan dibuka lagi');
UPDATE attendance SET logout_at = NOW() WHERE complex_id = :'cx' AND logout_at IS NULL;
UPDATE attendance SET logout_at = NULL, login_at = NOW() - INTERVAL '3 days' WHERE id = '81800000-0000-0000-0000-000000000601';
SELECT pg_temp.as_user('g81_warga');
SELECT is(trigger_emergency_alert('81800000-0000-0000-0000-000000000701', 'maling') ->> 'status', 'sent',
  'absen lama yang lupa ditutup tidak dianggap satpam menuju lokasi');
RESET ROLE;

-- Catatan warga ikut tersimpan bersama bintangnya.
SELECT pg_temp.as_user('g81_warga');
RESET ROLE;
SELECT app.ab22_submit_guard_ratings(DATE '2031-01-01',
  '[{"guard_id":"81800000-0000-0000-0000-000000000202","stars":5,"comment":"  Ramah sekali "}]'::jsonb,
  TIMESTAMPTZ '2031-01-25 10:00+07');
SELECT is((SELECT comment FROM ratings WHERE complex_id = :'cx' AND period_month = DATE '2031-01-01'), 'Ramah sekali',
  'catatan warga untuk satpam tersimpan');

-- Satu komplek yang gagal tidak membatalkan tagihan komplek lain.
CREATE FUNCTION pg_temp.gagalkan() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.complex_id = current_setting('t81.gagal')::uuid AND NEW.billing_month = DATE '2060-05-01' THEN
    RAISE EXCEPTION 'sengaja gagal';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER t81_gagal BEFORE INSERT ON bills FOR EACH ROW EXECUTE FUNCTION pg_temp.gagalkan();
SELECT set_config('t81.gagal', :'cx', TRUE);
SELECT is(jsonb_array_length(job_generate_monthly_bills(DATE '2060-05-01') -> 'errors'), 1, 'kegagalan satu komplek dilaporkan');
SELECT is((SELECT status FROM job_runs WHERE job_name = 'generate_monthly_bills' AND summary ->> 'billing_month' = '2060-05-01'),
  'failed', 'tugas tagihan tercatat gagal, bukan batal seluruhnya');

SELECT * FROM finish();
ROLLBACK;
