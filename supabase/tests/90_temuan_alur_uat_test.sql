-- supabase/tests/90_temuan_alur_uat_test.sql
-- 0137: penelusuran skenario UAT dari awal sampai akhir.
BEGIN;
SELECT plan(44);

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

SELECT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date AS bulan_ini \gset

SELECT pg_temp.as_user('t90_ketua');
SELECT complex_id AS cx, founder_user_id AS ketua, house_id AS rumah_ketua
FROM public.create_complex_v2(
  'Komplek T90', 'Ketua T90', '081290000101',
  'A', '1', 'occupied', 'BCA', '9012223334', 'Ketua T90',
  100000, 50000, 'op-t90-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('90000000-0000-0000-0000-000000000102', :'cx', 't90_bendahara', 'Bendahara T90', '081290000102', 'warga', TRUE),
  ('90000000-0000-0000-0000-000000000103', :'cx', 't90_pemilik', 'Pemilik T90', '081290000103', 'warga', TRUE),
  ('90000000-0000-0000-0000-000000000104', :'cx', 't90_tetangga', 'Tetangga T90', '081290000104', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date, is_active)
SELECT :'cx', '90000000-0000-0000-0000-000000000102', cr.id, CURRENT_DATE - 60, TRUE
FROM public.committee_roles cr WHERE cr.code = 'bendahara' AND (cr.complex_id = :'cx' OR cr.complex_id IS NULL) LIMIT 1;

SELECT pg_temp.as_user('t90_ketua');
SELECT public.import_houses('[{"block":"B","number":"1"},{"block":"B","number":"2"},{"block":"B","number":"3"}]'::jsonb);
RESET ROLE;
SELECT id AS b1 FROM public.houses WHERE complex_id = :'cx' AND block = 'B' AND number = '1' \gset
SELECT id AS b2 FROM public.houses WHERE complex_id = :'cx' AND block = 'B' AND number = '2' \gset
SELECT id AS b3 FROM public.houses WHERE complex_id = :'cx' AND block = 'B' AND number = '3' \gset
SELECT id AS bca FROM public.bank_accounts WHERE complex_id = :'cx' LIMIT 1 \gset
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_at) VALUES
  (:'cx', :'b1', '90000000-0000-0000-0000-000000000103', 'owner', NOW()),
  (:'cx', :'b2', '90000000-0000-0000-0000-000000000104', 'owner', NOW());

-- == 1. Tolak / batalkan pengeluaran besar ==
SELECT pg_temp.as_user('t90_ketua');
SELECT public.record_expense_idempotent(gen_random_uuid(), :'bca', 'Operasional', 1500000, 'Beli genset', :'bulan_ini')->>'transaction_id' AS tx1 \gset
SELECT public.record_expense_idempotent(gen_random_uuid(), :'bca', 'Operasional', 1600000, 'Salah ketik', :'bulan_ini')->>'transaction_id' AS tx2 \gset
SELECT lives_ok(format('SELECT public.reject_second_expense(%L, %L)', :'tx2', 'salah nominal'), '1. Pencatat bisa membatalkan pengeluarannya sendiri');
SELECT pg_temp.as_user('t90_pemilik');
SELECT throws_like(format('SELECT public.reject_second_expense(%L, %L)', :'tx1', 'iseng saja'), '%FORBIDDEN%', '2. Warga tidak bisa menolak pengeluaran');
SELECT pg_temp.as_user('t90_bendahara');
SELECT throws_like(format('SELECT public.reject_second_expense(%L, %L)', :'tx1', ' '), '%REASON_REQUIRED%', '3. Penolakan wajib beralasan');
SELECT lives_ok(format('SELECT public.reject_second_expense(%L, %L)', :'tx1', 'harga terlalu mahal'), '4. Pengurus lain menolak');
SELECT throws_like(format('SELECT public.reject_second_expense(%L, %L)', :'tx1', 'sekali lagi'), '%ALREADY_REJECTED%', '5. Ketuk dua kali ditolak rapi');
SELECT throws_like(format('SELECT public.approve_second_expense(%L)', :'tx1'), '%ALREADY_REJECTED%', '6. Yang sudah ditolak tidak bisa disetujui');
RESET ROLE;
SELECT is(app.bank_account_balance(:'bca'), 0::bigint, '7. Kas tidak berkurang');
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox WHERE recipient_user_id = :'ketua' AND payload ->> 'type' = 'expense_rejected'),
  '8. Pencatat diberi tahu');
-- Bulan lalu dengan pengeluaran yang ditolak tetap bisa ditutup.
INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by, requires_second_approval)
VALUES (:'cx', :'bca', 'expense', 'Ops', 2000000, :'bulan_ini'::date - 5, 'Bulan lalu', :'ketua', TRUE) RETURNING id AS tx3 \gset
SELECT pg_temp.as_user('t90_ketua');
SELECT throws_like(format('SELECT public.close_monthly_book(%L)', :'bulan_ini'::date - 5), '%PENDING_APPROVALS%', '9. Yang masih menunggu menahan tutup buku');
SELECT public.reject_second_expense(:'tx3', 'tidak jadi dibeli');
SELECT lives_ok(format('SELECT public.close_monthly_book(%L)', :'bulan_ini'::date - 5), '10. Setelah dibatalkan, buku bisa ditutup');
RESET ROLE;
UPDATE public.transactions SET updated_at = NOW() - INTERVAL '1 day' WHERE id = :'tx3';
SELECT ok((SELECT updated_at = NOW() FROM public.transactions WHERE id = :'tx3'), '11. Perubahan transaksi terbaca pembaruan berkala');

-- == 2. Rumah kosong ==
SELECT ok((SELECT count(*) FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini') > 0, '12. Tagihan bulan depan sudah terbit');
SELECT pg_temp.as_user('t90_ketua');
SELECT throws_like(format('SELECT public.update_house_details(%L, %L, %L, %L)', :'rumah_ketua', 'A', '1', 'vacant'),
  '%SELF_HOUSE%', '13. Ketua tidak bisa mengosongkan rumahnya sendiri lewat data rumah');
SELECT is(public.update_house_details(:'b3', 'B', '3', 'vacant', 'securityOnly') ->> 'pending_approval', 'true',
  '14. Mengosongkan rumah menunggu pengurus kedua');
RESET ROLE;
SELECT is((SELECT status FROM public.houses WHERE id = :'b3'), 'occupied', '15. Status belum berubah');
SELECT id AS ap FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'house_vacant' \gset
SELECT pg_temp.as_user('t90_bendahara');
SELECT public.decide_finance_approval(:'ap', TRUE);
RESET ROLE;
SELECT is((SELECT status || '/' || vacant_fee_mode FROM public.houses WHERE id = :'b3'), 'vacant/security_only', '16. Pilihan iuran ikut tersimpan');
SELECT is((SELECT string_agg(DISTINCT item_label, ',') FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini'),
  'Keamanan', '17. Bulan depan tinggal iuran keamanan');
SELECT is((SELECT count(*) FROM public.bills WHERE house_id = :'b3' AND billing_month = :'bulan_ini'), 2::bigint, '18. Tagihan bulan ini tetap');
SELECT pg_temp.as_user('t90_ketua');
SELECT is(public.update_house_details(:'b3', 'B', '3', 'vacant', 'exempt') ->> 'pending_approval', 'true', '19. Membebaskan iuran juga butuh pengurus kedua');
RESET ROLE;
SELECT id AS ap FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'house_vacant' AND status = 'pending' \gset
SELECT pg_temp.as_user('t90_bendahara');
SELECT public.decide_finance_approval(:'ap', TRUE);
RESET ROLE;
SELECT is((SELECT count(*) FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini'), 0::bigint, '20. Bebas iuran: tidak ada tagihan bulan depan');
SELECT public.job_generate_monthly_bills((:'bulan_ini'::date + INTERVAL '30 months')::date);
SELECT is((SELECT count(*) FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini'), 0::bigint, '21. Pembuat tagihan bulanan juga melewatinya');
SELECT pg_temp.as_user('t90_ketua');
SELECT is(public.update_house_details(:'b3', 'B', '3', 'occupied') ->> 'pending_approval', 'false', '22. Dihuni lagi langsung berlaku');
RESET ROLE;
SELECT ok((SELECT count(DISTINCT item_label) = 2 AND max(billing_month) >= (SELECT dues_issued_until FROM public.complexes WHERE id = :'cx')
  FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini'), '23. Tagihan bulan depan terbit lagi');
SELECT pg_temp.as_user('t90_ketua');
SELECT throws_like(format('SELECT public.update_house_details(%L, %L, %L)', :'b3', 'b', '01'), '%HOUSE_EXISTS%',
  '24. B-01 dan B-1 rumah yang sama');
-- Bulan depan yang sudah dibayar tidak ikut terhapus saat rumah digabung.
SELECT public.record_committee_payment(p_house_id => :'b3', p_billing_months => ARRAY[(:'bulan_ini'::date + INTERVAL '1 month')::date], p_payment_method => 'cash');
SELECT public.merge_houses(:'b3', :'b2');
RESET ROLE;
SELECT id AS ap FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'merge_houses' AND status = 'pending' \gset
SELECT pg_temp.as_user('t90_bendahara');
SELECT public.decide_finance_approval(:'ap', TRUE, FALSE);
RESET ROLE;
SELECT is((SELECT string_agg(DISTINCT status, ',') FROM public.bills WHERE house_id = :'b3' AND billing_month > :'bulan_ini'), 'paid',
  '25. Rumah yang digabung tidak lagi menunggak bulan depan');
SELECT is((SELECT count(*) FROM public.bills WHERE house_id = :'b3' AND billing_month = :'bulan_ini' AND status = 'unpaid'), 2::bigint,
  '26. Tagihan lama rumah asal tetap ada');

-- == 3. Penyewa yang diajukan pemilik ==
SELECT pg_temp.as_user('t90_pemilik');
SELECT public.register_tenant(:'b1', 'Penyewa T90', '081290000199', (:'bulan_ini'::date + 200)) AS req \gset
SELECT is(public.register_tenant(:'b1', 'Penyewa T90', '+6281290000199', (:'bulan_ini'::date + 200)), :'req'::uuid, '27. Ketuk dua kali tidak menggandakan pengajuan');
SELECT pg_temp.as_user('t90_ketua');
SELECT lives_ok(format('SELECT public.approve_registration(%L, TRUE)', :'req'), '28. Pengajuan penyewa bisa disetujui');
RESET ROLE;
SELECT is((SELECT status FROM public.houses WHERE id = :'b1'), 'rented', '29. Rumah tercatat disewa');
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox WHERE recipient_user_id = '90000000-0000-0000-0000-000000000103' AND title = 'Penyewa disetujui'),
  '30. Pemilik diberi tahu langkah berikutnya');
SELECT join_code AS kode FROM public.complexes WHERE id = :'cx' \gset
SELECT pg_temp.as_user('t90_penyewa');
SELECT public.submit_registration_v2(:'kode', 'Penyewa T90', '6281290000199', 'B', '1', 'tenant', 'rented') ->> 'request_id' AS req \gset
SELECT pg_temp.as_user('t90_ketua');
SELECT public.approve_registration(:'req', TRUE);
RESET ROLE;
SELECT is((SELECT hm.lease_end FROM public.house_members hm JOIN public.users u ON u.id = hm.user_id WHERE u.auth_uid = 't90_penyewa'),
  :'bulan_ini'::date + 200, '31. Masa sewa ikut dari pengajuan pemilik');
SELECT pg_temp.as_user('t90_pemilik');
SELECT public.register_tenant(:'b1', 'Penyewa Dua', '081290000188', (:'bulan_ini'::date + 200)) AS req \gset
SELECT pg_temp.as_user('t90_ketua');
SELECT lives_ok(format('SELECT public.approve_registration(%L, FALSE, %L)', :'req', 'data kurang'), '32. Pengajuan penyewa bisa ditolak');
RESET ROLE;

-- == 4. Sanggahan pembayaran ==
INSERT INTO public.payments (id, complex_id, house_id, submitted_by, bank_account_id, billing_months, base_amount_idr, unique_code_idr, total_transfer_idr, status)
VALUES ('90000000-0000-0000-0000-000000000901', :'cx', :'b1', '90000000-0000-0000-0000-000000000103', :'bca', ARRAY[:'bulan_ini'::date], 150000, 1, 150001, 'rejected');
SELECT pg_temp.as_user('t90_tetangga');
SELECT throws_like($$SELECT public.submit_payment_dispute('90000000-0000-0000-0000-000000000901', 'bukan rumah saya')$$, '%FORBIDDEN%',
  '33. Tetangga tidak bisa menyanggah');
SELECT pg_temp.as_user('t90_pemilik');
SELECT lives_ok($$SELECT public.submit_payment_dispute('90000000-0000-0000-0000-000000000901', 'sudah saya transfer')$$, '34. Pemilik bisa menyanggah');

-- == 5. Nonaktifkan rekening ==
RESET ROLE;
INSERT INTO public.bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('90000000-0000-0000-0000-000000000a02', :'cx', :'ketua', 'BRI', '****99', 'Ketua', 'Ketua');
SELECT pg_temp.as_user('t90_ketua');
SELECT throws_like(format('SELECT public.deactivate_bank_account(%L)', :'bca'), '%BALANCE_NOT_ZERO%', '35. Rekening bersaldo tidak bisa dinonaktifkan');
RESET ROLE;
INSERT INTO public.payments (complex_id, house_id, submitted_by, bank_account_id, billing_months, base_amount_idr, unique_code_idr, total_transfer_idr, status)
VALUES (:'cx', :'b1', '90000000-0000-0000-0000-000000000103', '90000000-0000-0000-0000-000000000a02', ARRAY[:'bulan_ini'::date], 150000, 1, 150001, 'pending');
SELECT pg_temp.as_user('t90_ketua');
SELECT throws_like($$SELECT public.deactivate_bank_account('90000000-0000-0000-0000-000000000a02')$$, '%ACCOUNT_IN_USE%', '36. Rekening dengan bukti menunggu tidak bisa dinonaktifkan');
RESET ROLE;
UPDATE public.payments SET status = 'rejected' WHERE bank_account_id = '90000000-0000-0000-0000-000000000a02';
SELECT pg_temp.as_user('t90_ketua');
SELECT lives_ok($$SELECT public.deactivate_bank_account('90000000-0000-0000-0000-000000000a02')$$, '37. Rekening kosong bisa dinonaktifkan');

RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.schema_migrations WHERE version = '0137'),
  '38. Migrasi 0137 tercatat, supaya backup dipulihkan dengan skema yang benar');

-- == 7. Ubah tarif ==
SELECT (:'bulan_ini'::date + INTERVAL '1 month')::date AS depan, (:'bulan_ini'::date + INTERVAL '2 months')::date AS lusa \gset
SELECT id AS keamanan FROM public.fee_components WHERE complex_id = :'cx' AND name ILIKE '%keamanan%' LIMIT 1 \gset
UPDATE public.houses SET status = 'occupied', merged_into_house_id = NULL WHERE id = :'b3';
SELECT app.sync_house_future_bills(:'b3');
-- Bayar di muka dua bulan, lalu rumahnya kosong bebas iuran.
UPDATE public.bills SET status = 'paid', paid_amount_idr = amount_idr
WHERE house_id = :'b3' AND component_id = :'keamanan' AND billing_month IN (:'depan', :'lusa');
UPDATE public.houses SET status = 'vacant', vacant_fee_mode = 'exempt' WHERE id = :'b3';
SELECT app.sync_house_future_bills(:'b3');
SELECT is((SELECT count(*)::int FROM public.bills WHERE house_id = :'b3' AND component_id = :'keamanan' AND billing_month > :'bulan_ini'), 2,
  '39. Bulan yang sudah dibayar di muka tetap tercatat');
SELECT pg_temp.as_user('t90_ketua');
SELECT public.set_fee_rate(:'keamanan', 150000, :'depan') \gset naik_
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.bills WHERE house_id = :'b3' AND is_rate_hike_diff), 0,
  '40. Rumah kosong bebas iuran tidak ditagih selisih kenaikan tarif');
UPDATE public.bills SET status = 'unpaid', paid_amount_idr = 0
WHERE house_id = :'b3' AND component_id = :'keamanan' AND billing_month = :'depan';
SET CONSTRAINTS ALL IMMEDIATE;
SELECT is((SELECT count(*)::int FROM public.bills WHERE house_id = :'b3' AND component_id = :'keamanan' AND billing_month = :'depan'), 0,
  '41. Bayar di muka yang dibatalkan tidak menghidupkan tagihan rumah kosong');
SELECT pg_temp.as_user('t90_ketua');
SELECT public.set_fee_rate(:'keamanan', 0, :'depan') \gset nol_
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.bills WHERE complex_id = :'cx' AND amount_idr = 0), 0,
  '42. Iuran yang dihentikan tidak menyisakan tagihan Rp0');
SELECT pg_temp.as_user('t90_ketua');
SELECT public.set_fee_rate(:'keamanan', 120000, :'lusa') \gset lagi_
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.bills WHERE house_id = :'b1' AND component_id = :'keamanan' AND billing_month = :'depan'), 0,
  '43. Bulan tanpa iuran tetap tanpa tagihan');
SELECT is((SELECT amount_idr FROM public.bills WHERE house_id = :'b1' AND component_id = :'keamanan' AND billing_month = :'lusa'), 120000::bigint,
  '44. Iuran yang berlaku lagi menerbitkan tagihannya');

SELECT * FROM finish();
ROLLBACK;
