-- supabase/tests/86_jadwal_habis_rating_tutup_buku_test.sql
-- 0133: peringatan jadwal satpam habis, penilaian koordinator, dan tutup buku.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT (NOW() AT TIME ZONE 'Asia/Jakarta')::date AS hari \gset
SELECT pg_temp.as_user('t86_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T86', 'Ketua T', '0812333860', 100000, 0) \gset
RESET ROLE;
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('86000000-0000-0000-0000-000000000101', :'cx', 't86_satpam', 'Satpam T', '0812333861', 'satpam', TRUE),
  ('86000000-0000-0000-0000-000000000102', :'cx', 't86_warga', 'Warga T', '0812333862', 'warga', TRUE);
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date, is_active) VALUES
  ('86000000-0000-0000-0000-0000000000c1', :'cx', '86000000-0000-0000-0000-000000000101', 'permanent', 'personal', 'hash', DATE '2026-01-01', TRUE);
INSERT INTO shifts (complex_id, code, label, start_hour, end_hour) VALUES (:'cx', 'pagi', 'Pagi', 6, 18)
  ON CONFLICT (complex_id, code) DO NOTHING;

CREATE OR REPLACE FUNCTION pg_temp.kirim() RETURNS INTEGER LANGUAGE sql AS $$
  SELECT app.job_remind_schedule_ending();
  SELECT count(*)::int FROM public.notification_outbox o JOIN public.users u ON u.id = o.recipient_user_id
  WHERE u.auth_uid = 't86_ketua' AND o.payload ->> 'type' = 'schedule_ending';
$$;

-- 1-6. Peringatan jadwal.
SELECT is(pg_temp.kirim(), 0, '1. Komplek tanpa jadwal tidak diingatkan (kartu persiapan yang menuntun)');
INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_published)
SELECT '86000000-0000-0000-0000-000000000601', :'cx', :'hari'::date + 4, id, '86000000-0000-0000-0000-0000000000c1', TRUE
FROM shifts WHERE complex_id = :'cx' AND code = 'pagi';
SELECT is(pg_temp.kirim(), 0, '2. Jadwal masih lebih dari tiga hari: belum diingatkan');
UPDATE shift_assignments SET shift_date = :'hari'::date + 3 WHERE complex_id = :'cx';
SELECT is(pg_temp.kirim(), 1, '3. Tiga hari sebelum habis ketua diingatkan');
SELECT is(pg_temp.kirim(), 1, '4. Sekali sehari walau job berjalan dua kali');
DELETE FROM notification_outbox WHERE payload ->> 'type' = 'schedule_ending';
UPDATE shift_assignments SET shift_date = :'hari'::date - 1 WHERE complex_id = :'cx';
SELECT is(pg_temp.kirim(), 1, '5. Tetap diingatkan sehari setelah habis');
SELECT ok(EXISTS (SELECT 1 FROM notification_outbox WHERE complex_id = :'cx' AND title = 'Jadwal satpam sudah habis'),
  '6. Judulnya menyebut jadwal sudah habis');

-- 7-9. Penilaian koordinator dan kunci bulan.
SELECT pg_temp.as_user('t86_ketua');
SELECT update_coordinator_rating('86000000-0000-0000-0000-0000000000c1', :'hari'::date, 4) \gset
SELECT update_coordinator_rating('86000000-0000-0000-0000-0000000000c1', :'hari'::date, 5) \gset
RESET ROLE;
SELECT is((SELECT array_agg(stars) FROM ratings WHERE complex_id = :'cx' AND is_coordinator_rating), ARRAY[5.0]::numeric(2,1)[],
  '7. Nilai koordinator hanya satu, yang terakhir');
SELECT pg_temp.as_user('t86_ketua');
SELECT lock_monthly_guard_ratings(DATE '2026-10-01') \gset
SELECT lock_monthly_guard_ratings(DATE '2026-11-01') \gset
RESET ROLE;
SELECT is((SELECT config_value FROM configurations WHERE complex_id = :'cx' AND config_key = 'locked_rating_months'),
  '{"2026-10": true, "2026-11": true}'::jsonb, '8. Mengunci bulan kedua tidak membuka bulan pertama');
SELECT ok((SELECT position('pg_advisory_xact_lock' IN prosrc) BETWEEN 1 AND position('DELETE FROM public.ratings' IN prosrc)
  FROM pg_proc WHERE proname = 'update_coordinator_rating'), '9. Penilaian dikunci sebelum nilai lama dihapus');

-- 10-12. Tutup buku.
SELECT '86000000-0000-0000-0000-0000000000b1' AS rek \gset
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register)
SELECT :'rek', :'cx', id, 'BCA', '-', 'Bendahara', 'Bendahara', FALSE FROM users WHERE auth_uid = 't86_ketua';
SELECT (date_trunc('month', :'hari'::date) - INTERVAL '1 day')::date AS lalu \gset
INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
SELECT :'cx', :'rek', 'income', 'Denda', 70000, :'lalu', 'Uji', id FROM users WHERE auth_uid = 't86_ketua';
SELECT pg_temp.as_user('t86_ketua');
SELECT close_monthly_book(:'lalu'::date) AS rep \gset
RESET ROLE;
SELECT is((SELECT total_income_idr FROM published_reports WHERE id = :'rep'), 70000::bigint, '10. Laporan memuat kas bulan itu');
SELECT throws_ok(format($$INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  SELECT %L, %L, 'income', 'Denda', 5000, %L, 'Telat', id FROM users WHERE auth_uid = 't86_ketua'$$, :'cx', :'rek', :'lalu'),
  'P0001', 'BOOK_CLOSED', '11. Kas bulan yang sudah ditutup ditolak');
SELECT is((SELECT count(*)::int FROM pg_proc WHERE proname IN ('close_monthly_book', 'trg_transactions_book_closed')
  AND prosrc ~ 'close_book:'), 2, '12. Tutup buku dan pencatatan kas memakai kunci yang sama');

SELECT * FROM finish();
ROLLBACK;
