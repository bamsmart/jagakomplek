-- supabase/tests/02_multi_tenant_hardening_test.sql
-- Regresi untuk 0015_multi_tenant_hardening.sql: satu database dipakai banyak
-- komplek, jadi pengguna komplek B (atau tamu tanpa login) tidak boleh
-- menyentuh data komplek A, dan warga tidak boleh memakai RPC khusus satpam.

BEGIN;
SELECT plan(22);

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

CREATE OR REPLACE FUNCTION pg_temp.as_anon()
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', TRUE);
  EXECUTE 'SET LOCAL ROLE anon';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_anon() TO PUBLIC;

-- Dua komplek dibuat lewat RPC asli (juga membuktikan pgcrypto & ON CONFLICT jalan).
SELECT pg_temp.as_user('mt_ketua_A');
SELECT complex_id AS ca FROM create_complex('Komplek Anggrek', 'Ketua A', '0812', 100000, 50000) \gset
RESET ROLE;
SELECT pg_temp.as_user('mt_ketua_B');
SELECT complex_id AS cb FROM create_complex('Komplek Bougenvil', 'Ketua B', '0813', 100000, 50000) \gset
RESET ROLE;

-- Data komplek A: 1 rumah, 1 warga, 1 satpam, 1 tagihan, 1 pembayaran menunggu.
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('10000000-0000-0000-0000-000000000001', :'ca', 'A', '1', 'A', 1, 'occupied');
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('10000000-0000-0000-0000-000000000101', :'ca', 'mt_warga_A', 'Warga A', '0814', 'warga', TRUE),
  ('10000000-0000-0000-0000-000000000102', :'ca', 'mt_satpam_A', 'Satpam A', '0815', 'satpam', TRUE);
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'ca', '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000101', 'owner');
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('10000000-0000-0000-0000-000000000201', :'ca', '10000000-0000-0000-0000-000000000102',
   'permanent', 'personal', extensions.crypt('482913', extensions.gen_salt('bf')), CURRENT_DATE);
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('10000000-0000-0000-0000-000000000301', :'ca', '10000000-0000-0000-0000-000000000101', 'BCA', '****1', 'Ketua A', 'Ketua');
INSERT INTO payments (id, complex_id, house_id, submitted_by, bank_account_id, billing_months, base_amount_idr,
                      unique_code_idr, total_transfer_idr, status)
VALUES ('10000000-0000-0000-0000-000000000401', :'ca', '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000101',
        '10000000-0000-0000-0000-000000000301', ARRAY[date_trunc('month', CURRENT_DATE)::date],
        150000, 1, 150001, 'pending');
INSERT INTO emergency_alerts (id, complex_id, house_id, triggered_by, incident_type, status)
VALUES ('10000000-0000-0000-0000-000000000501', :'ca', '10000000-0000-0000-0000-000000000001',
        '10000000-0000-0000-0000-000000000102', 'maling', 'sent');

-- 1–4. Fungsi lama yang menerima ID pelaku dari parameter tertutup total.
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$SELECT * FROM verify_payment_atomic('10000000-0000-0000-0000-000000000401', NULL, TRUE, NULL)$$,
  '42501', NULL, 'Tanpa login tidak bisa menyetujui pembayaran lewat verify_payment_atomic'
);
RESET ROLE;
SELECT pg_temp.as_user('mt_ketua_B');
SELECT throws_ok(
  format($$SELECT * FROM verify_payment_atomic('10000000-0000-0000-0000-000000000401', '%s', TRUE, NULL)$$, gen_random_uuid()),
  '42501', NULL, 'Ketua komplek B tidak bisa menyetujui pembayaran komplek A'
);
SELECT throws_ok(
  format($$SELECT generate_monthly_bills('%s', CURRENT_DATE)$$, :'ca'),
  '42501', NULL, 'Ketua komplek B tidak bisa membuat tagihan di komplek A'
);
SELECT throws_ok(
  'SELECT job_generate_monthly_bills(CURRENT_DATE)',
  '42501', NULL, 'Pengguna login tidak bisa menjalankan job cron'
);
RESET ROLE;

-- 5. Pembayaran tetap menunggu.
SELECT is(
  (SELECT status FROM payments WHERE id = '10000000-0000-0000-0000-000000000401'),
  'pending', 'Pembayaran komplek A tidak tersentuh'
);

-- 6–8. Tanpa login: tidak bisa membaca tabel apa pun, termasuk direktori kode gabung.
SELECT pg_temp.as_anon();
SELECT throws_ok('SELECT count(*) FROM complex_directory', '42501', NULL,
  'Tanpa login tidak bisa mendaftar semua komplek & kode gabung');
SELECT throws_ok('SELECT count(*) FROM houses', '42501', NULL,
  'Tanpa login tidak bisa membaca tabel rumah');
SELECT throws_ok('SELECT count(*) FROM schema_migrations', '42501', NULL,
  'Tanpa login tidak bisa membaca schema_migrations');
RESET ROLE;

-- 9–12. Kolom rahasia & tulis langsung.
SELECT pg_temp.as_user('mt_warga_A');
SELECT throws_ok('SELECT pin_hash FROM guards', '42501', NULL,
  'Warga tidak bisa membaca hash PIN satpam');
SELECT is(
  (SELECT count(*)::int FROM (SELECT id, guard_type, is_active FROM guards) g),
  1, 'Warga tetap bisa membaca kolom satpam yang aman'
);
SELECT throws_ok('SELECT auth_uid FROM users', '42501', NULL,
  'Warga tidak bisa membaca UID login warga lain');
SELECT throws_ok(
  format($$INSERT INTO houses (complex_id, block, number, gang, unique_code, status) VALUES ('%s', 'Z', '9', 'Z', 99, 'occupied')$$, :'ca'),
  '42501', NULL, 'Tidak ada tulis langsung ke tabel; semua lewat RPC'
);

-- 13–16. RPC satpam ditolak untuk warga.
SELECT throws_ok(
  $$SELECT guard_check_in('10000000-0000-0000-0000-000000000201', '000000', 's.jpg', 0, 0, gen_random_uuid())$$,
  'P0001', 'FORBIDDEN', 'Warga tidak bisa mencoba PIN satpam (mencegah kunci PIN iseng)'
);
SELECT throws_ok(
  $$SELECT submit_patrol_photo_idempotent(gen_random_uuid(), NULL, NULL, '10000000-0000-0000-0000-000000000201',
      'x.jpg', 'sha', 'dh', 0, 0, 5, FALSE, 1000, NOW())$$,
  'P0001', 'FORBIDDEN', 'Warga tidak bisa mengirim foto patroli atas nama satpam'
);
SELECT throws_ok(
  $$SELECT submit_offline_gate_event_idempotent(gen_random_uuid(), 'extra_activity',
      '{"guardId":"10000000-0000-0000-0000-000000000201","pointsAwarded":999}'::jsonb)$$,
  'P0001', 'FORBIDDEN', 'Warga tidak bisa menambah poin aktivitas satpam'
);
SELECT throws_ok(
  $$SELECT resolve_emergency_alert('10000000-0000-0000-0000-000000000501', 'false_alarm_cancelled', NULL)$$,
  'P0001', 'FORBIDDEN', 'Warga tidak bisa menutup alarm darurat milik orang lain'
);
SELECT throws_ok('SELECT get_system_capacity_metrics()', 'P0001', 'FORBIDDEN',
  'Warga tidak bisa melihat metrik kapasitas server');
RESET ROLE;

-- 18–21. Satpam sendiri tetap bisa bekerja.
SELECT pg_temp.as_user('mt_satpam_A');
SELECT is(
  (SELECT guard_check_in('10000000-0000-0000-0000-000000000201', '12', 's.jpg', 0, 0, gen_random_uuid()) ->> 'code'),
  'INVALID_PIN', 'PIN bukan 6 angka ditolak tanpa menambah hitungan salah'
);
SELECT is(
  (SELECT submit_offline_gate_event_idempotent(gen_random_uuid(), 'extra_activity',
      '{"guardId":"10000000-0000-0000-0000-000000000201","pointsAwarded":999,"activityType":"Bersih got"}'::jsonb) ->> 'ok'),
  'true', 'Satpam bisa mencatat aktivitas tambahan'
);
SELECT is(
  (SELECT points_awarded FROM extra_activities WHERE complex_id = :'ca' LIMIT 1),
  20, 'Poin aktivitas dibatasi maksimal 20 dan menunggu persetujuan'
);
SELECT is(
  (SELECT resolve_emergency_alert('10000000-0000-0000-0000-000000000501', 'resolved', 'Aman') IS NOT NULL),
  TRUE, 'Satpam bisa menutup alarm darurat'
);
RESET ROLE;

-- 22. Ketua B melihat metrik hanya komplek sendiri.
SELECT pg_temp.as_user('mt_ketua_B');
SELECT is(
  (SELECT (get_system_capacity_metrics() ->> 'active_users_count')::int),
  1, 'Metrik kapasitas hanya menghitung pengguna komplek sendiri'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
