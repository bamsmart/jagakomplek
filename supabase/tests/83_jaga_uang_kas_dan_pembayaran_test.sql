-- supabase/tests/83_jaga_uang_kas_dan_pembayaran_test.sql
-- 0130: uang tidak boleh dobel, hilang, atau berbeda antara tagihan dan kas.

BEGIN;
SELECT plan(27);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date AS m0,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS m1,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '2 months')::date AS m2 \gset

SELECT pg_temp.as_user('t83_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Uang', 'Ketua U', '0812333830', 100000, 0) \gset
RESET ROLE;
SELECT id AS ketua FROM users WHERE auth_uid = 't83_ketua' \gset
SELECT id AS comp FROM fee_components WHERE complex_id = :'cx' AND lower(name) LIKE '%keamanan%' LIMIT 1 \gset
UPDATE bank_accounts SET is_active = FALSE WHERE complex_id = :'cx';

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('83000000-0000-0000-0000-000000000101', :'cx', 't83_warga', 'Warga U', '0812333831', 'warga', TRUE),
  ('83000000-0000-0000-0000-000000000102', :'cx', 't83_satpam', 'Satpam U', '0812333832', 'satpam', TRUE);
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('83000000-0000-0000-0000-0000000000a1', :'cx', 'U', '1', 'U', 1, 'occupied'),
  ('83000000-0000-0000-0000-0000000000a2', :'cx', 'U', '2', 'U', 2, 'occupied'),
  ('83000000-0000-0000-0000-0000000000a3', :'cx', 'U', '3', 'U', 3, 'occupied');
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date, is_active) VALUES
  ('83000000-0000-0000-0000-0000000000c1', :'cx', '83000000-0000-0000-0000-000000000102', 'permanent', 'personal', 'hash', DATE '2026-01-01', TRUE);

-- 1-3. Kasbon tanpa rekening tidak boleh aktif diam-diam.
INSERT INTO cash_advances (id, complex_id, guard_id, amount_idr, remaining_idr, reason, status) VALUES
  ('83000000-0000-0000-0000-0000000000d1', :'cx', '83000000-0000-0000-0000-0000000000c1', 200000, 200000, 'Berobat', 'pending');
SELECT pg_temp.as_user('t83_ketua');
SELECT throws_ok($$SELECT approve_cash_advance('83000000-0000-0000-0000-0000000000d1')$$,
  'P0001', 'ACCOUNT_NOT_FOUND', '1. Kasbon ditolak bila belum ada rekening atau kas');
RESET ROLE;
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register) VALUES
  ('83000000-0000-0000-0000-0000000000b1', :'cx', :'ketua', 'BCA', '-', 'Bendahara', 'Bendahara', FALSE),
  ('83000000-0000-0000-0000-0000000000b2', :'cx', :'ketua', 'Kas Tunai', '-', 'Bendahara', 'Bendahara', TRUE);
SELECT pg_temp.as_user('t83_ketua');
SELECT lives_ok($$SELECT approve_cash_advance('83000000-0000-0000-0000-0000000000d1')$$, '2. Kasbon disetujui setelah ada rekening');
RESET ROLE;
SELECT is(app.bank_account_balance('83000000-0000-0000-0000-0000000000b1'), -200000::bigint, '3. Uang kasbon keluar dari kas satu kali');

-- 4-6. Saldo awal = saldo hari ini, transaksi yang sudah tercatat tidak ditambah lagi.
SELECT pg_temp.as_user('t83_ketua');
SELECT set_opening_balance('83000000-0000-0000-0000-0000000000b1', 5000000) AS ob \gset
RESET ROLE;
SELECT is(app.bank_account_balance('83000000-0000-0000-0000-0000000000b1'), 5000000::bigint, '4. Saldo sama persis dengan yang diisi');
SELECT pg_temp.as_user('t83_ketua');
SELECT set_opening_balance('83000000-0000-0000-0000-0000000000b1', 5100000) AS ob \gset
RESET ROLE;
SELECT is(app.bank_account_balance('83000000-0000-0000-0000-0000000000b1'), 5100000::bigint, '5. Koreksi saldo awal juga tidak dobel');
SELECT pg_temp.as_user('t83_ketua');
SELECT record_other_income('83000000-0000-0000-0000-0000000000b1', 'Denda', 50000, 'Denda parkir', '83000000-0000-0000-0000-00000000e001') AS i1 \gset
SELECT record_other_income('83000000-0000-0000-0000-0000000000b1', 'Denda', 50000, 'Denda parkir', '83000000-0000-0000-0000-00000000e001') AS i2 \gset
RESET ROLE;
SELECT ok(:'i1' = :'i2' AND app.bank_account_balance('83000000-0000-0000-0000-0000000000b1') = 5150000,
  '6. Kirim ulang pemasukan memberi hasil yang sama dan kas bertambah sekali');

-- 7. Fungsi uang mengunci nomor operasi sebelum memeriksa kiriman lama.
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN ('record_other_income', 'create_account_transfer', 'record_expense_idempotent', 'record_committee_payment')
    AND position('app.lock_operation' IN p.prosrc) > 0
    AND position('app.lock_operation' IN p.prosrc) < position('sync_queue_receipts' IN p.prosrc)), 4,
  '7. Empat fungsi uang mengunci nomor operasi lebih dulu');

-- 8-9. Potongan kasbon tidak boleh melebihi sisa kasbon.
SELECT pg_temp.as_user('t83_ketua');
SELECT throws_ok(format($$SELECT record_payroll_paid('83000000-0000-0000-0000-0000000000c1', %L, 1500000, 2000000, 10, 10, 0, 0, 500000)$$, :'m0'),
  'P0001', 'ADVANCE_DEDUCTION_TOO_HIGH', '8. Potongan di atas sisa kasbon ditolak');
SELECT lives_ok(format($$SELECT record_payroll_paid('83000000-0000-0000-0000-0000000000c1', %L, 1800000, 2000000, 10, 10, 0, 0, 200000)$$, :'m0'),
  '9. Potongan sesuai sisa kasbon diterima');
RESET ROLE;
SELECT ok((SELECT status = 'settled' AND remaining_idr = 0 FROM cash_advances WHERE id = '83000000-0000-0000-0000-0000000000d1')
  AND app.bank_account_balance('83000000-0000-0000-0000-0000000000b1') = 3350000, '10. Kasbon lunas dan kas berkurang sebesar gaji bersih');

-- 11-12. Rumah lunas pra-aplikasi tidak ditagih lagi.
INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, paid_amount_idr, status, bill_origin)
VALUES (:'cx', '83000000-0000-0000-0000-0000000000a3', :'m1', NULL, 'Lunas pra-aplikasi', 100000, 100000, 'paid', 'legacy_prepaid');
SELECT job_generate_monthly_bills(:'m1'::date) AS j \gset
SELECT app.generate_monthly_bills_impl(:'cx', :'m1'::date) AS g \gset
SELECT is((SELECT count(*)::int FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a3' AND billing_month = :'m1'), 1,
  '11. Rumah lunas di muka tidak dibuatkan tagihan kedua');
SELECT is((SELECT count(*)::int FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a1' AND billing_month = :'m1' AND component_id = :'comp'), 1,
  '12. Rumah lain tetap ditagih satu kali');
-- 13. Nama komponen berubah tidak membuat tagihan kedua.
UPDATE fee_components SET name = 'Iuran Keamanan Baru' WHERE id = :'comp';
SELECT app.generate_monthly_bills_impl(:'cx', :'m1'::date) AS g \gset
SELECT is((SELECT count(*)::int FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a1' AND billing_month = :'m1' AND component_id = :'comp'), 1,
  '13. Ganti nama iuran tidak menagih dua kali');

DELETE FROM bills WHERE house_id IN ('83000000-0000-0000-0000-0000000000a1', '83000000-0000-0000-0000-0000000000a2');
INSERT INTO bills (id, complex_id, house_id, billing_month, component_id, item_label, amount_idr) VALUES
  ('83000000-0000-0000-0000-0000000000f0', :'cx', '83000000-0000-0000-0000-0000000000a1', :'m0', :'comp', 'Iuran', 100000),
  ('83000000-0000-0000-0000-0000000000f1', :'cx', '83000000-0000-0000-0000-0000000000a1', :'m1', :'comp', 'Iuran', 100000);

-- 14-18. Kelebihan bayar langsung memotong tagihan lain, dan ditarik lagi saat dibatalkan.
SELECT pg_temp.as_user('t83_ketua');
SELECT record_cash_payment('83000000-0000-0000-0000-0000000000a1', :'m0'::date, 250000, NULL, 'Ketua', 'Bayar lebih', '83000000-0000-0000-0000-00000000e010') AS pay \gset
RESET ROLE;
SELECT is((SELECT string_agg(status, ',' ORDER BY billing_month) FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a1'), 'paid,paid',
  '14. Kelebihan bayar melunasi tagihan bulan berikutnya yang sudah terbit');
SELECT is((SELECT remaining_idr FROM house_credits WHERE source_payment_id = :'pay'), 50000::bigint, '15. Sisa saldo rumah tepat Rp50.000');
SELECT is((SELECT sum(paid_amount_idr)::bigint FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a1')
  + (SELECT sum(remaining_idr)::bigint FROM house_credits WHERE house_id = '83000000-0000-0000-0000-0000000000a1'), 250000::bigint,
  '16. Uang diterima = tagihan terbayar + saldo rumah');
INSERT INTO bills (id, complex_id, house_id, billing_month, component_id, item_label, amount_idr) VALUES
  ('83000000-0000-0000-0000-0000000000f2', :'cx', '83000000-0000-0000-0000-0000000000a1', :'m0', NULL, 'Iuran tambahan', 80000);
SELECT is((SELECT paid_amount_idr FROM bills WHERE id = '83000000-0000-0000-0000-0000000000f2'), 50000::bigint,
  '17. Iuran tambahan yang baru terbit ikut dipotong saldo rumah');
SELECT pg_temp.as_user('t83_ketua');
SELECT reverse_cash_payment(:'pay', 'Salah ketik nominal', '83000000-0000-0000-0000-00000000e011') AS rev \gset
RESET ROLE;
SELECT ok((SELECT bool_and(status = 'unpaid' AND paid_amount_idr = 0) FROM bills WHERE house_id = '83000000-0000-0000-0000-0000000000a1')
  AND (SELECT remaining_idr = 0 FROM house_credits WHERE source_payment_id = :'pay')
  AND NOT EXISTS (SELECT 1 FROM house_credit_usages WHERE house_id = '83000000-0000-0000-0000-0000000000a1')
  AND app.bank_account_balance('83000000-0000-0000-0000-0000000000b2') = 0,
  '18. Pembatalan mengembalikan semua tagihan, saldo rumah, dan kas');

-- 19-22. Bukti yang menunggu tetap melunasi tagihan yang sempat kembali unpaid.
INSERT INTO bills (id, complex_id, house_id, billing_month, component_id, item_label, amount_idr, status) VALUES
  ('83000000-0000-0000-0000-0000000000f5', :'cx', '83000000-0000-0000-0000-0000000000a2', :'m0', :'comp', 'Iuran', 100000, 'unpaid');
INSERT INTO payments (id, complex_id, house_id, submitted_by, bank_account_id, billing_months, base_amount_idr, unique_code_idr, total_transfer_idr, status) VALUES
  ('83000000-0000-0000-0000-000000000901', :'cx', '83000000-0000-0000-0000-0000000000a2', '83000000-0000-0000-0000-000000000101',
   '83000000-0000-0000-0000-0000000000b1', ARRAY[:'m0'::date], 100000, 0, 100000, 'pending');
SELECT pg_temp.as_user('t83_ketua');
SELECT throws_ok($$SELECT credit_overpayment_without_bill('83000000-0000-0000-0000-000000000901', '83000000-0000-0000-0000-00000000e020')$$,
  'P0001', 'HAS_PENDING_BILLS', '19. Bukti tidak bisa jadi saldo selagi tagihannya masih terbuka');
SELECT is((verify_payment_idempotent('83000000-0000-0000-0000-000000000901', TRUE, NULL, '83000000-0000-0000-0000-00000000e021')->>'success')::boolean, TRUE,
  '20. Bukti diterima');
SELECT is((verify_payment_idempotent('83000000-0000-0000-0000-000000000901', TRUE, NULL, '83000000-0000-0000-0000-00000000e022')->>'success')::boolean, FALSE,
  '21. Verifikasi kedua untuk bukti yang sama ditolak');
RESET ROLE;
SELECT ok((SELECT status = 'paid' FROM bills WHERE id = '83000000-0000-0000-0000-0000000000f5')
  AND app.bank_account_balance('83000000-0000-0000-0000-0000000000b1') = 3450000, '22. Tagihan lunas dan kas bertambah satu kali');
SELECT is((SELECT length(receipt_number) FROM payments WHERE id = '83000000-0000-0000-0000-000000000901'), 23,
  '23. Nomor kuitansi memakai 12 angka supaya tidak kembar');

-- 24-25. Transfer antar rekening tidak mengubah total kas dan tidak bisa lebih dari saldo.
SELECT pg_temp.as_user('t83_ketua');
SELECT create_account_transfer('83000000-0000-0000-0000-0000000000b1', '83000000-0000-0000-0000-0000000000b2', 450000, 'Isi kas', '83000000-0000-0000-0000-00000000e030');
SELECT create_account_transfer('83000000-0000-0000-0000-0000000000b1', '83000000-0000-0000-0000-0000000000b2', 450000, 'Isi kas', '83000000-0000-0000-0000-00000000e030');
SELECT throws_like($$SELECT create_account_transfer('83000000-0000-0000-0000-0000000000b1', '83000000-0000-0000-0000-0000000000b2', 3000001, 'Lebih', '83000000-0000-0000-0000-00000000e031')$$,
  'INSUFFICIENT_BALANCE%', '24. Transfer melebihi saldo ditolak');
RESET ROLE;
SELECT ok(app.bank_account_balance('83000000-0000-0000-0000-0000000000b1') = 3000000
  AND app.bank_account_balance('83000000-0000-0000-0000-0000000000b2') = 450000, '25. Transfer yang dikirim ulang hanya sekali, total kas tetap');

-- 26-27. Laporan bulan ini sama dengan saldo rekening.
SELECT is((SELECT ending_balance_idr FROM app.month_cash_totals(:'cx', :'m0'::date)),
  (SELECT sum(app.bank_account_balance(id))::bigint FROM bank_accounts WHERE complex_id = :'cx'), '26. Saldo akhir laporan = jumlah saldo semua rekening');
SELECT is((SELECT (income_idr - expense_idr)::bigint FROM app.month_cash_totals(:'cx', :'m0'::date))
  + (SELECT sum(amount_idr)::bigint FROM opening_balances WHERE complex_id = :'cx'),
  3450000::bigint, '27. Saldo awal + masuk - keluar = saldo akhir');

SELECT * FROM finish();
ROLLBACK;
