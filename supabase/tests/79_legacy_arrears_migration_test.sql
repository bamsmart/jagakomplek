-- supabase/tests/79_legacy_arrears_migration_test.sql
-- ML-01..ML-08: Migrasi komplek lama & tunggakan periode sebelumnya.
-- Pola studi kasus GU: tunggakan bolong-bolong, tarif lama berbeda, bayar di
-- muka tanpa kas ganda, pelunasan tunggakan lama masuk kas baru, sanggahan
-- warga (setuju/tolak/race), kunci data awal, koreksi AB-26, matriks tahunan.

BEGIN;
SELECT plan(50);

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

SELECT (NOW() AT TIME ZONE 'Asia/Jakarta')::date AS today_wib,
       date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date AS m_cur,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '5 months')::date AS m5,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '4 months')::date AS m4,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '3 months')::date AS m3,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '2 months')::date AS m2,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month')::date AS m1,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS p1,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '2 months')::date AS p2,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '5 months', 'YYYY-MM') AS s5,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '4 months', 'YYYY-MM') AS s4,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month', 'YYYY-MM') AS s1,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYY-MM') AS s_cur,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month', 'YYYY-MM') AS sp1,
       to_char(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '2 months', 'YYYY-MM') AS sp2,
       extract(year FROM date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '5 months')::int AS y5
\gset

-- =============================================================================
-- Setup: komplek utama (3 pengurus) & komplek 1 pengurus.
-- =============================================================================

SELECT pg_temp.as_user('t79_ketua');
SELECT complex_id AS cx, founder_user_id AS ketua_id, house_id AS h_ketua
FROM public.create_complex_v2(
  'Komplek T79', 'Ketua T79', '081279000101',
  'A', '01', 'occupied', 'BCA', '7911112222', 'Ketua T79',
  200000, 0, 'op-t79-create'
) \gset
RESET ROLE;
SELECT id AS bank_bca FROM public.bank_accounts
WHERE complex_id = :'cx' AND is_cash_register = FALSE ORDER BY created_at LIMIT 1 \gset

SELECT pg_temp.as_user('t79_solo');
SELECT complex_id AS cx_solo, house_id AS h_solo
FROM public.create_complex_v2(
  'Komplek Solo T79', 'Ketua Solo', '081279000201',
  'A', '01', 'occupied', 'Mandiri', '7922223333', 'Ketua Solo',
  200000, 0, 'op-t79-solo'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('79000000-0000-0000-0000-000000000102', :'cx', 't79_bendahara', 'Bendahara T79', '081279000102', 'warga', TRUE),
  ('79000000-0000-0000-0000-000000000103', :'cx', 't79_sekretaris', 'Sekretaris T79', '081279000103', 'warga', TRUE),
  ('79000000-0000-0000-0000-000000000111', :'cx', 't79_warga_b5', 'Warga B5', '081279000111', 'warga', TRUE),
  ('79000000-0000-0000-0000-000000000112', :'cx', 't79_warga_d1', 'Warga D1', '081279000112', 'warga', TRUE);

INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', u.id, r.id, :'today_wib'::date
FROM (VALUES ('79000000-0000-0000-0000-000000000102'::uuid, 'bendahara'),
             ('79000000-0000-0000-0000-000000000103'::uuid, 'sekretaris')) AS u(id, code)
JOIN public.committee_roles r ON r.complex_id = :'cx'::uuid AND r.code = u.code;

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('79000000-0000-0000-0000-0000000000b5', :'cx', 'B', '5', 'B', 795, 'occupied'),
  ('79000000-0000-0000-0000-0000000000c4', :'cx', 'C', '4', 'C', 796, 'occupied'),
  ('79000000-0000-0000-0000-0000000000d1', :'cx', 'D', '1', 'D', 797, 'occupied');

INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx', '79000000-0000-0000-0000-0000000000b5', '79000000-0000-0000-0000-000000000111', 'owner', TRUE),
  (:'cx', '79000000-0000-0000-0000-0000000000d1', '79000000-0000-0000-0000-000000000112', 'owner', TRUE);
-- C-04 sengaja belum punya akun warga (rumah impor, warga daftar belakangan).

SELECT count(*)::int AS tx_before FROM public.transactions WHERE complex_id = :'cx' \gset

-- =============================================================================
-- A. ML-01/ML-02: skema & kunci pengaturan
-- =============================================================================

SELECT has_column('public', 'bills', 'bill_origin', '1. ML-01: bills.bill_origin tersedia');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'legacy_bill_disputes' AND rowsecurity),
  '2. ML-01: tabel legacy_bill_disputes ber-RLS'
);
SELECT is(app.config_key_rule('app_start_month')->>'type', 'reserved',
  '3. ML-02: app_start_month hanya lewat RPC khusus (AB-30 reserved)');
SELECT is(app.config_key_rule('legacy_default_rate_idr')->>'type', 'int',
  '4. ML-02: legacy_default_rate_idr terdaftar sebagai angka');

-- =============================================================================
-- B. ML-03: cut-off & simpan tunggakan lama
-- =============================================================================

SELECT pg_temp.as_user('t79_ketua');
SELECT throws_ok(
  format('SELECT public.set_complex_cutoff_month(%L::date)', (:'m_cur'::date + INTERVAL '5 years')::date),
  'P0001', 'INVALID_MONTH', '5. ML-03: bulan mulai terlalu jauh ditolak'
);
SELECT (public.set_complex_cutoff_month(:'m_cur'::date, 150000, NULL)->>'app_start_month') AS cut_res \gset
SELECT is(:'cut_res'::text, :'s_cur'::text, '6. ML-03: bulan mulai aplikasi tersimpan');

-- Pola GU: B5 ❌ m5 m4 m1 (bolong), C4 ❌ m1 (lewat blok/nomor), E7 rumah baru ❌ m1.
SELECT public.batch_save_legacy_arrears(
  jsonb_build_array(
    jsonb_build_object('house_id', '79000000-0000-0000-0000-0000000000b5', 'items', jsonb_build_array(
      jsonb_build_object('kind', 'arrears', 'month', :'s5'::text, 'amount_idr', 150000),
      jsonb_build_object('kind', 'arrears', 'month', :'s4'::text, 'amount_idr', 150000),
      jsonb_build_object('kind', 'arrears', 'month', :'s1'::text, 'amount_idr', 150000))),
    jsonb_build_object('block', 'c', 'number', '04', 'items', jsonb_build_array(
      jsonb_build_object('kind', 'arrears', 'month', :'s1'::text, 'amount_idr', 150000, 'paid_amount_idr', 50000,
                         'note', 'Sisa kurang bayar'))),
    jsonb_build_object('block', 'E', 'number', '7', 'items', jsonb_build_array(
      jsonb_build_object('kind', 'arrears', 'month', :'s1'::text, 'amount_idr', 150000)))
  ),
  'skip_existing',
  '79000000-0000-0000-0000-00000000a001'::uuid
) AS batch1 \gset
RESET ROLE;

SELECT ok(
  (:'batch1'::jsonb->>'inserted')::int = 5 AND (:'batch1'::jsonb->>'houses_created')::int = 1,
  '7. ML-03: batch menyimpan 5 bulan & membuat rumah E-7 yang belum ada'
);
SELECT is(
  (SELECT array_agg(to_char(billing_month, 'YYYY-MM') ORDER BY billing_month) FROM public.bills
   WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND bill_origin = 'legacy_arrears'),
  ARRAY[:'s5', :'s4', :'s1']::text[],
  '8. ML-03: tunggakan bolong-bolong tersimpan persis per bulan'
);
SELECT is(
  (SELECT amount_idr FROM public.bills
   WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'m5'::date),
  150000::bigint,
  '9. ML-03: nominal tarif lama (Rp150rb) tersimpan, bukan tarif berjalan'
);
SELECT is(
  (SELECT count(*)::int FROM public.transactions WHERE complex_id = :'cx'),
  :'tx_before'::int,
  '10. ML-03: simpan tunggakan lama tidak membuat transaksi kas'
);

SELECT pg_temp.as_user('t79_ketua');
SELECT is(
  public.batch_save_legacy_arrears('[{"house_id":"00000000-0000-0000-0000-000000000000","items":[]}]'::jsonb,
    'skip_existing', '79000000-0000-0000-0000-00000000a001'::uuid),
  :'batch1'::jsonb,
  '11. ML-03: idempoten dengan client_operation_id yang sama'
);
SELECT is(
  (public.batch_save_legacy_arrears(
    jsonb_build_array(jsonb_build_object('house_id', '79000000-0000-0000-0000-0000000000b5', 'items', jsonb_build_array(
      jsonb_build_object('kind', 'arrears', 'month', :'s5'::text, 'amount_idr', 150000),
      jsonb_build_object('kind', 'arrears', 'month', :'s4'::text, 'amount_idr', 150000)))),
    'skip_existing', NULL)->>'skipped')::int,
  2,
  '12. ML-03: impor ulang tidak menggandakan bulan yang sama'
);
SELECT throws_ok(
  format($q$SELECT public.upsert_house_legacy_bills('79000000-0000-0000-0000-0000000000d1'::uuid,
    '[{"kind":"arrears","month":"%s","amount_idr":200000}]'::jsonb)$q$, :'s_cur'),
  'P0001', 'LEGACY_MONTH_NOT_PAST', '13. ML-03: tunggakan lama di bulan aplikasi berjalan ditolak'
);
SELECT throws_ok(
  format($q$SELECT public.upsert_house_legacy_bills('79000000-0000-0000-0000-0000000000d1'::uuid,
    '[{"kind":"prepaid","month":"%s","amount_idr":200000}]'::jsonb)$q$, :'s1'),
  'P0001', 'PREPAID_MONTH_PAST', '14. ML-03: bayar di muka untuk bulan pra-aplikasi ditolak'
);
SELECT throws_ok(
  format($q$SELECT public.upsert_house_legacy_bills(%L::uuid,
    '[{"kind":"prepaid","month":"%s","amount_idr":200000}]'::jsonb)$q$, :'h_ketua', :'sp1'),
  'P0001', 'SELF_HOUSE', '15. ML-03: pengurus tidak boleh menandai lunas di muka rumahnya sendiri'
);
SELECT throws_ok(
  $q$SELECT public.upsert_house_legacy_bills('79000000-0000-0000-0000-0000000000d1'::uuid,
    '[{"kind":"arrears","month":"2020-13","amount_idr":200000}]'::jsonb)$q$,
  'P0001', 'INVALID_MONTH', '16. ML-03: format bulan salah ditolak'
);
RESET ROLE;

-- Bendahara mencatat A-01 (rumah ketua) lunas di muka p1 & p2.
SELECT pg_temp.as_user('t79_bendahara');
SELECT public.upsert_house_legacy_bills(
  :'h_ketua'::uuid,
  jsonb_build_array(
    jsonb_build_object('kind', 'prepaid', 'month', :'sp1'::text, 'amount_idr', 200000),
    jsonb_build_object('kind', 'prepaid', 'month', :'sp2'::text, 'amount_idr', 200000)),
  FALSE, NULL) AS prepaid_res \gset
RESET ROLE;

SELECT is(
  (SELECT array_agg(bill_origin || ':' || status ORDER BY bill_origin) FROM public.bills
   WHERE house_id = :'h_ketua' AND billing_month = :'p1'::date),
  ARRAY['legacy_prepaid:paid'],
  '17. ML-03: bulan lunas di muka menggantikan tagihan rutin otomatis'
);
SELECT is(
  (SELECT count(*)::int FROM public.transactions WHERE complex_id = :'cx'),
  :'tx_before'::int,
  '18. ML-03: lunas di muka tidak menambah kas (tanpa double counting)'
);

-- =============================================================================
-- C. ML-06: ketiga generator tagihan melewati bulan prepaid & pra-aplikasi
-- =============================================================================

SELECT public.issue_house_bills_for_month(:'h_ketua'::uuid, :'m_cur'::date) AS issued_a \gset
SELECT public.generate_monthly_bills(:'cx'::uuid, :'p1'::date) AS gen_p1 \gset
SELECT public.job_generate_monthly_bills(:'p2'::date) AS job_p2 \gset
SELECT is(
  (SELECT count(*)::int FROM public.bills
   WHERE house_id = :'h_ketua' AND billing_month IN (:'p1'::date, :'p2'::date) AND bill_origin = 'routine'),
  0,
  '19. ML-06: issue_house_bills, generate_monthly_bills, & job_generate_monthly_bills tidak menagih bulan prepaid'
);
SELECT ok(
  (SELECT count(*) FROM public.bills
   WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'p1'::date AND bill_origin = 'routine') = 1,
  '20. ML-06: rumah lain tetap ditagih rutin di bulan tersebut'
);

-- Catatan lunas di muka yang dihapus mengembalikan tagihan rutin bulan itu.
SELECT pg_temp.as_user('t79_bendahara');
SELECT public.upsert_house_legacy_bills('79000000-0000-0000-0000-0000000000d1'::uuid,
  jsonb_build_array(jsonb_build_object('kind', 'prepaid', 'month', :'s_cur'::text, 'amount_idr', 200000)),
  FALSE, NULL) AS d1_pre \gset
RESET ROLE;
SELECT id AS d1_pre_id FROM public.bills
WHERE house_id = '79000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_cur'::date
  AND bill_origin = 'legacy_prepaid' \gset
SELECT pg_temp.as_user('t79_bendahara');
SELECT public.exempt_or_adjust_legacy_bill(:'d1_pre_id'::uuid, 'delete', NULL, 'Salah input') AS d1_del \gset
RESET ROLE;
SELECT is(
  (SELECT array_agg(DISTINCT bill_origin) FROM public.bills
   WHERE house_id = '79000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_cur'::date),
  ARRAY['routine'],
  '49. ML-03: hapus lunas di muka menerbitkan ulang tagihan rutin bulan itu'
);
SELECT public.generate_monthly_bills(:'cx'::uuid, :'m2'::date) AS gen_m2 \gset
SELECT is(
  (SELECT count(*)::int FROM public.bills
   WHERE complex_id = :'cx' AND billing_month = :'m2'::date AND bill_origin = 'routine'),
  0,
  '21. ML-06: tagihan rutin tidak diterbitkan untuk bulan sebelum bulan mulai aplikasi'
);
SELECT public.issue_house_bills_for_month('79000000-0000-0000-0000-0000000000c4'::uuid, :'m_cur'::date) AS issued_c4 \gset
SELECT is(
  (SELECT count(*)::int FROM public.bills
   WHERE house_id = '79000000-0000-0000-0000-0000000000c4' AND bill_origin = 'legacy_arrears'),
  1,
  '22. ML-06: rumah yang mendaftar belakangan mewarisi tunggakan lamanya utuh'
);

-- =============================================================================
-- D. ML-04/ML-07: sanggahan warga & pelunasan tunggakan lama
-- =============================================================================

SELECT id AS bill_b5_m5 FROM public.bills WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'m5'::date \gset
SELECT id AS bill_b5_m4 FROM public.bills WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'m4'::date \gset
SELECT id AS bill_b5_m1 FROM public.bills WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'m1'::date AND bill_origin = 'legacy_arrears' \gset
SELECT id AS bill_b5_routine FROM public.bills WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'p1'::date AND bill_origin = 'routine' \gset
SELECT id AS bill_c4_m1 FROM public.bills WHERE house_id = '79000000-0000-0000-0000-0000000000c4' AND billing_month = :'m1'::date \gset

SELECT pg_temp.as_user('t79_warga_b5');
SELECT (public.submit_legacy_dispute(:'bill_b5_m5'::uuid, 'Sudah transfer ke rekening lama', NULL)->>'dispute_id') AS disp_m5 \gset
SELECT ok(:'disp_m5' IS NOT NULL, '23. ML-04: warga mengajukan sanggahan data awal');
SELECT throws_ok(
  format('SELECT public.submit_legacy_dispute(%L::uuid, %L, NULL)', :'bill_b5_m5', 'Kirim ulang sanggahan'),
  'P0001', 'DISPUTE_ALREADY_PENDING', '24. ML-04: sanggahan ganda untuk bulan yang sama ditolak'
);
SELECT throws_ok(
  format('SELECT public.submit_legacy_dispute(%L::uuid, %L, NULL)', :'bill_b5_routine', 'Tagihan rutin bukan data lama'),
  'P0001', 'NOT_LEGACY_BILL', '25. ML-04: tagihan rutin tidak bisa disanggah sebagai data awal'
);
SELECT (public.submit_legacy_dispute(:'bill_b5_m4'::uuid, 'Sudah bayar tunai ke pengurus lama', NULL)->>'dispute_id') AS disp_m4 \gset
RESET ROLE;

SELECT pg_temp.as_user('t79_warga_d1');
SELECT throws_ok(
  format('SELECT public.submit_legacy_dispute(%L::uuid, %L, NULL)', :'bill_b5_m1', 'Bukan rumah saya'),
  'P0001', 'FORBIDDEN', '26. ML-04: warga lain tidak bisa menyanggah tagihan rumah orang'
);
SELECT is(
  (SELECT count(*)::int FROM public.legacy_bill_disputes),
  0,
  '27. ML-01: RLS menyembunyikan sanggahan rumah lain'
);
RESET ROLE;

SELECT pg_temp.as_user('t79_ketua');
SELECT throws_ok(
  'SELECT public.lock_initial_setup()',
  'P0001', 'PENDING_LEGACY_DISPUTES', '28. ML-05: kunci data awal ditolak saat masih ada sanggahan'
);
SELECT throws_ok(
  format('SELECT public.decide_legacy_dispute(%L::uuid, FALSE, NULL)', :'disp_m5'),
  'P0001', 'REASON_REQUIRED', '29. ML-04: penolakan sanggahan wajib alasan'
);
SELECT public.decide_legacy_dispute(:'disp_m5'::uuid, TRUE, 'Cocok dengan mutasi lama') AS dec1 \gset
RESET ROLE;

SELECT is(
  (SELECT status FROM public.bills WHERE id = :'bill_b5_m5'),
  'exempt',
  '30. ML-04: sanggahan disetujui membebaskan bulan tersebut'
);
SELECT is(
  (SELECT count(*)::int FROM public.transactions WHERE complex_id = :'cx'),
  :'tx_before'::int,
  '31. ML-04: sanggahan disetujui tidak menambah kas'
);

-- Race: m4 masih disanggah, lalu warga keburu melunasi lewat pencatatan pengurus.
SELECT pg_temp.as_user('t79_bendahara');
SELECT public.record_committee_payment(
  '79000000-0000-0000-0000-0000000000b5'::uuid, ARRAY[:'m4'::date], 'transfer',
  :'bank_bca'::uuid, 150000, :'today_wib'::date,
  NULL, NULL, NULL, 'REF-T79-0001', 'Warga B5', NULL, 'Pelunasan tunggakan lama',
  '79000000-0000-0000-0000-00000000a010'::uuid
) AS pay_m4 \gset
RESET ROLE;

SELECT is(
  (SELECT status FROM public.bills WHERE id = :'bill_b5_m4'),
  'paid',
  '32. ML-08: tunggakan lama dilunasi pada periode aplikasi'
);
SELECT is(
  (SELECT count(*)::int FROM public.transactions WHERE complex_id = :'cx'),
  :'tx_before'::int + 1,
  '33. ML-08: pelunasan tunggakan lama masuk kas rekening aktif'
);
SELECT is(
  (SELECT status FROM public.legacy_bill_disputes WHERE id = :'disp_m4'),
  'rejected',
  '34. ML-07: sanggahan pending tertutup otomatis saat tagihan dilunasi'
);

SELECT pg_temp.as_user('t79_ketua');
SELECT throws_ok(
  format('SELECT public.decide_legacy_dispute(%L::uuid, TRUE, NULL)', :'disp_m4'),
  'P0001', 'REQUEST_NOT_FOUND', '35. ML-04: sanggahan yang sudah tertutup tidak bisa diputus lagi'
);
RESET ROLE;

SELECT pg_temp.as_user('t79_warga_b5');
SELECT throws_ok(
  format('SELECT public.submit_legacy_dispute(%L::uuid, %L, NULL)', :'bill_b5_m5', 'Sanggah bulan yang sudah bebas'),
  'P0001', 'BILL_NOT_UNPAID', '36. ML-04: tagihan yang tidak lagi belum bayar tidak bisa disanggah'
);

-- Matriks tahunan dibaca warga: tanpa kolom Rupiah, status akurat.
SELECT ok(
  pg_get_function_result('public.get_yearly_house_status_matrix(integer)'::regprocedure) !~* '(idr|amount|rupiah)',
  '37. ML-07: matriks tahunan tidak punya kolom nominal'
);
SELECT is(
  (SELECT aggregate_status FROM public.get_yearly_house_status_matrix(:'y5')
   WHERE house_id = '79000000-0000-0000-0000-0000000000b5' AND billing_month = :'m5'::date),
  'exempt',
  '38. ML-07: matriks menampilkan bulan yang dibebaskan'
);
RESET ROLE;
SELECT pg_temp.as_user('t79_warga_d1');
SELECT is(
  (SELECT aggregate_status FROM public.get_yearly_house_status_matrix(extract(year FROM :'m1'::date)::int)
   WHERE house_id = '79000000-0000-0000-0000-0000000000c4' AND billing_month = :'m1'::date),
  'underpaid',
  '39. ML-07: warga lain melihat status (bukan nominal) kurang bayar rumah tetangga'
);
RESET ROLE;

-- =============================================================================
-- E. ML-04 koreksi pra-kunci, ML-05 kunci, koreksi pasca-kunci AB-26
-- =============================================================================

SELECT pg_temp.as_user('t79_bendahara');
SELECT public.upsert_house_legacy_bills(:'h_ketua'::uuid,
  jsonb_build_array(jsonb_build_object('kind', 'arrears', 'month', :'s1'::text, 'amount_idr', 150000)), FALSE, NULL) AS ketua_arrears \gset
RESET ROLE;
SELECT id AS bill_ketua_m1 FROM public.bills WHERE house_id = :'h_ketua' AND billing_month = :'m1'::date AND bill_origin = 'legacy_arrears' \gset

SELECT pg_temp.as_user('t79_ketua');
SELECT throws_ok(
  format('SELECT public.exempt_or_adjust_legacy_bill(%L::uuid, %L, NULL, %L)', :'bill_ketua_m1', 'exempt', 'Salah catat'),
  'P0001', 'SELF_HOUSE', '40. ML-04: pengurus tidak bisa membebaskan tunggakan rumahnya sendiri'
);
SELECT (public.exempt_or_adjust_legacy_bill(:'bill_c4_m1'::uuid, 'adjust', 120000, 'Tarif lama Rp120rb')->>'applied') AS adj_applied \gset
SELECT ok(
  :'adj_applied'::boolean AND (SELECT amount_idr FROM public.bills WHERE id = :'bill_c4_m1') = 120000,
  '41. ML-04: koreksi nominal sebelum dikunci langsung berlaku'
);
SELECT ok(
  (public.get_complex_readiness()->>'tunggakan_lama')::boolean,
  '42. ML-05: kesiapan tunggakan_lama selesai setelah ada data lama'
);
SELECT public.lock_initial_setup();
SELECT throws_ok(
  format($q$SELECT public.upsert_house_legacy_bills('79000000-0000-0000-0000-0000000000d1'::uuid,
    '[{"kind":"arrears","month":"%s","amount_idr":150000}]'::jsonb)$q$, :'s1'),
  'P0001', 'LEGACY_LOCKED', '43. ML-05: setelah dikunci, tambah tunggakan lama langsung ditolak'
);
SELECT (public.exempt_or_adjust_legacy_bill(:'bill_b5_m1'::uuid, 'exempt', NULL, 'Bukti transfer ditemukan')->>'pending_approval') AS adj_pending \gset
RESET ROLE;

SELECT ok(
  (SELECT bool_and(is_locked) FROM public.opening_balances WHERE complex_id = :'cx') IS NOT FALSE
  AND app.legacy_is_locked(:'cx'::uuid),
  '44. ML-05: kunci data awal mengunci saldo awal & data migrasi'
);
SELECT ok(
  :'adj_pending'::boolean
  AND (SELECT status FROM public.bills WHERE id = :'bill_b5_m1') = 'unpaid'
  AND EXISTS (SELECT 1 FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'legacy_bill_adjust' AND status = 'pending'),
  '45. ML-02: koreksi pasca-kunci menjadi usulan legacy_bill_adjust (AB-26)'
);

SELECT id AS appr_id FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'legacy_bill_adjust' AND status = 'pending' \gset
SELECT pg_temp.as_user('t79_sekretaris');
SELECT public.decide_finance_approval(:'appr_id'::uuid, TRUE, FALSE) AS appr_res \gset
RESET ROLE;
SELECT is(
  (SELECT status FROM public.bills WHERE id = :'bill_b5_m1'),
  'exempt',
  '46. ML-02: pengurus kedua menyetujui koreksi pasca-kunci'
);

-- Bulan mulai dimundurkan: bulan di antaranya diterbitkan tagihan rutin.
INSERT INTO public.fee_rates (complex_id, component_id, amount_idr, effective_month)
SELECT fc.complex_id, fc.id, 200000, :'m5'::date FROM public.fee_components fc
WHERE fc.complex_id = :'cx_solo' AND fc.is_routine = TRUE
ON CONFLICT DO NOTHING;
SELECT pg_temp.as_user('t79_solo');
SELECT public.set_complex_cutoff_month(:'m2'::date, NULL, NULL) AS solo_back \gset
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM public.bills WHERE house_id = :'h_solo' AND billing_month = :'m2'::date AND bill_origin = 'routine')
  AND EXISTS (SELECT 1 FROM public.bills WHERE house_id = :'h_solo' AND billing_month = :'m1'::date AND bill_origin = 'routine')
  AND (:'solo_back'::jsonb->>'issued_routine_bills')::int >= 2,
  '50. ML-03: bulan mulai dimundurkan menerbitkan tagihan rutin bulan di antaranya'
);

-- Komplek 1 pengurus: koreksi pasca-kunci butuh pengurus kedua.
SELECT pg_temp.as_user('t79_solo');
SELECT public.set_complex_cutoff_month(:'m_cur'::date, NULL, NULL) AS solo_cut \gset
SELECT public.batch_save_legacy_arrears(jsonb_build_array(jsonb_build_object(
  'block', 'Z', 'number', '9', 'items', jsonb_build_array(
    jsonb_build_object('kind', 'lumpsum', 'amount_idr', 450000, 'note', 'Kurang bayar sebelum aplikasi')))),
  'skip_existing', NULL) AS solo_batch \gset
SELECT public.lock_initial_setup();
SELECT id AS bill_solo_lump FROM public.bills WHERE complex_id = :'cx_solo' AND bill_origin = 'legacy_lumpsum' \gset
SELECT throws_ok(
  format('SELECT public.exempt_or_adjust_legacy_bill(%L::uuid, %L, NULL, %L)', :'bill_solo_lump', 'exempt', 'Dibebaskan rapat'),
  'P0001', 'SECOND_OFFICER_REQUIRED', '47. ML-04: koreksi pasca-kunci pada komplek 1 pengurus ditolak'
);
RESET ROLE;
SELECT is(
  (SELECT to_char(billing_month, 'YYYY-MM') FROM public.bills WHERE id = :'bill_solo_lump'),
  :'s1'::text,
  '48. ML-03: tunggakan gelondongan tercatat di bulan sebelum bulan mulai aplikasi'
);

SELECT * FROM finish();
ROLLBACK;
