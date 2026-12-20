-- supabase/tests/78_committee_recorded_payments_test.sql
-- CI-01..CI-06: Pencatatan pembayaran iuran oleh pengurus (transfer WA & tunai),
-- Storage RLS & kuota per_committee_daily = 300, auto-tagihan impor & tarif pertama,
-- underpaid/overpaid/AB-08, rumah tanpa akun warga, pagar penolakan, dan reversal 24j/AB-26.

BEGIN;
SELECT plan(38);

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

CREATE OR REPLACE FUNCTION pg_temp.proof_owned(
  p_house UUID,
  p_tag TEXT,
  p_owner TEXT,
  p_etag TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_name TEXT;
BEGIN
  SELECT complex_id::text || '/' || id::text || '/' || p_tag || '.jpg' INTO v_name
  FROM public.houses WHERE id = p_house;
  IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'payment-proofs' AND name = v_name) THEN
    INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
    VALUES (
      'payment-proofs',
      v_name,
      p_owner,
      jsonb_build_object('eTag', '"' || COALESCE(p_etag, md5(v_name)) || '"', 'size', 2048)
    );
  END IF;
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.proof_owned(UUID, TEXT, TEXT, TEXT) TO PUBLIC;

GRANT SELECT, INSERT ON storage.objects TO authenticated;

-- Hitung tanggal WIB konsisten dengan server.
SELECT (NOW() AT TIME ZONE 'Asia/Jakarta')::date AS today_wib,
       date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date AS m_cur,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '2 months')::date AS m1,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month')::date AS m2,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS m_next \gset

-- =============================================================================
-- Setup Komplek Utama (`cx`: 3 pengurus eksekutif), Komplek 1 Pengurus (`cx_solo`),
-- dan Komplek Lain (`cx_other`) untuk uji lintas komplek.
-- =============================================================================

SELECT pg_temp.as_user('t78_ketua');
SELECT complex_id AS cx, founder_user_id AS ketua_id, house_id AS h_ketua
FROM public.create_complex_v2(
  'Komplek T78', 'Ketua T78', '081278000101',
  'A', '01', 'occupied', 'BCA', '7811112222', 'Ketua T78',
  100000, 50000, 'op-t78-create'
) \gset
RESET ROLE;

SELECT id AS bank_bca FROM public.bank_accounts WHERE complex_id = :'cx' AND is_cash_register = FALSE ORDER BY created_at ASC LIMIT 1 \gset

-- Komplek 1 pengurus (tarif awal dihapus sebelum impor rumah untuk uji CI-05 & SECOND_OFFICER_REQUIRED).
SELECT pg_temp.as_user('t78_solo_ketua');
SELECT complex_id AS cx_solo
FROM public.create_complex_v2(
  'Komplek Solo T78', 'Ketua Solo', '081278000201',
  'A', '01', 'occupied', 'Mandiri', '7822223333', 'Ketua Solo',
  100000, 0, 'op-t78-solo'
) \gset
RESET ROLE;
DELETE FROM public.fee_rates WHERE complex_id = :'cx_solo';
SELECT id AS bank_solo FROM public.bank_accounts WHERE complex_id = :'cx_solo' AND is_cash_register = FALSE LIMIT 1 \gset

-- Komplek lain untuk uji isolasi lintas komplek.
SELECT pg_temp.as_user('t78_other_ketua');
SELECT complex_id AS cx_other
FROM public.create_complex_v2(
  'Komplek Lain T78', 'Ketua Lain', '081278000301',
  'A', '01', 'occupied', 'BRI', '7833334444', 'Ketua Lain',
  100000, 50000, 'op-t78-other'
) \gset
RESET ROLE;

-- Tambahkan Bendahara (tinggal di B-02), Sekretaris (tinggal di C-03), dan 2 warga (D-01, D-02).
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('78000000-0000-0000-0000-000000000102', :'cx', 't78_bendahara', 'Bendahara T78', '081278000102', 'warga', TRUE),
  ('78000000-0000-0000-0000-000000000103', :'cx', 't78_sekretaris', 'Sekretaris T78', '081278000103', 'warga', TRUE),
  ('78000000-0000-0000-0000-000000000111', :'cx', 't78_warga1', 'Warga D1', '081278000111', 'warga', TRUE),
  ('78000000-0000-0000-0000-000000000112', :'cx', 't78_warga2', 'Warga D2', '081278000112', 'warga', TRUE),
  ('78000000-0000-0000-0000-000000000113', :'cx', 't78_late_warga', 'Warga Baru D3', '081278000113', 'warga', TRUE);

INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '78000000-0000-0000-0000-000000000102', r.id, :'today_wib'::date
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';

INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '78000000-0000-0000-0000-000000000103', r.id, :'today_wib'::date
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'sekretaris';

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('78000000-0000-0000-0000-0000000000b2', :'cx', 'B', '2', 'B', 782, 'occupied'),
  ('78000000-0000-0000-0000-0000000000c3', :'cx', 'C', '3', 'C', 783, 'occupied'),
  ('78000000-0000-0000-0000-0000000000d1', :'cx', 'D', '1', 'D', 784, 'occupied'),
  ('78000000-0000-0000-0000-0000000000d2', :'cx', 'D', '2', 'D', 785, 'occupied'),
  ('78000000-0000-0000-0000-0000000000d3', :'cx', 'D', '3', 'D', 786, 'occupied');

INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx', '78000000-0000-0000-0000-0000000000b2', '78000000-0000-0000-0000-000000000102', 'owner', TRUE),
  (:'cx', '78000000-0000-0000-0000-0000000000c3', '78000000-0000-0000-0000-000000000103', 'owner', TRUE),
  (:'cx', '78000000-0000-0000-0000-0000000000d1', '78000000-0000-0000-0000-000000000111', 'owner', TRUE),
  (:'cx', '78000000-0000-0000-0000-0000000000d2', '78000000-0000-0000-0000-000000000112', 'owner', TRUE);
-- Catatan: D-03 sengaja belum punya baris `house_members` (uji warga daftar belakangan).

INSERT INTO public.bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register) VALUES
  ('78000000-0000-0000-0000-000000000301', :'cx', '78000000-0000-0000-0000-000000000102', 'Mandiri', '****7801', 'Bendahara T78', 'Bendahara', FALSE),
  ('78000000-0000-0000-0000-000000000302', :'cx', '78000000-0000-0000-0000-000000000102', 'Kas Tunai', '-', 'Bendahara T78', 'Bendahara', TRUE);

-- Tagihan untuk D-01 (m1, m2, m_cur, m_next), D-02 (m1, m2, m_cur), D-03 (m_cur), B-02 (m_cur).
INSERT INTO public.bills (complex_id, house_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  (:'cx', '78000000-0000-0000-0000-0000000000d1', :'m1'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d1', :'m2'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d1', :'m_cur'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d1', :'m_next'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d2', :'m1'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d2', :'m2'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d2', :'m_cur'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000d3', :'m_cur'::date, 'IPL Gabungan', 150000, 0, 'unpaid'),
  (:'cx', '78000000-0000-0000-0000-0000000000b2', :'m_cur'::date, 'IPL Gabungan', 150000, 0, 'unpaid');

-- =============================================================================
-- Group A: CI-05 — Auto-materialisasi tagihan saat impor rumah & tarif pertama
-- =============================================================================

SELECT pg_temp.as_user('t78_bendahara');
SELECT public.import_houses('[
  {"block":"E","number":"1","gang":"E","status":"occupied"},
  {"block":"E","number":"2","gang":"E","status":"vacant"}
]'::jsonb) AS imported_cnt \gset
RESET ROLE;

SELECT id AS h_imp_occ FROM public.houses WHERE complex_id = :'cx' AND block = 'E' AND number = '1' \gset
SELECT id AS h_imp_vac FROM public.houses WHERE complex_id = :'cx' AND block = 'E' AND number = '2' \gset

-- 1-2. Rumah terisi hasil impor langsung punya tagihan bulan berjalan; rumah kosong tidak.
SELECT is(
  (SELECT COALESCE(SUM(amount_idr), 0)::bigint FROM public.bills
   WHERE house_id = :'h_imp_occ' AND billing_month = :'m_cur'::date AND status = 'unpaid'),
  150000::bigint,
  '1. CI-05: import_houses langsung menerbitkan tagihan bulan berjalan untuk rumah terisi'
);
SELECT is(
  (SELECT count(*)::int FROM public.bills WHERE house_id = :'h_imp_vac'),
  0,
  '2. CI-05: import_houses tidak menerbitkan tagihan rutin untuk rumah kosong'
);

-- 3. Komplek belum bertarif -> impor rumah dulu -> simpan tarif pertama -> tagihan otomatis terbit.
SELECT pg_temp.as_user('t78_solo_ketua');
SELECT public.import_houses('[{"block":"S","number":"1","gang":"S","status":"occupied"}]'::jsonb) AS solo_imp \gset
RESET ROLE;
SELECT id AS h_solo_s1 FROM public.houses WHERE complex_id = :'cx_solo' AND block = 'S' AND number = '1' \gset
INSERT INTO public.fee_rates (complex_id, component_id, amount_idr, effective_month)
SELECT :'cx_solo', fc.id, 100000, :'m_cur'::date
FROM public.fee_components fc
WHERE fc.complex_id = :'cx_solo' AND fc.is_routine
ORDER BY fc.created_at LIMIT 1;

SELECT is(
  (SELECT COALESCE(SUM(amount_idr), 0)::bigint FROM public.bills
   WHERE house_id = :'h_solo_s1' AND billing_month = :'m_cur'::date AND status = 'unpaid'),
  100000::bigint,
  '3. CI-05: menyimpan tarif rutin aktif pertama otomatis menerbitkan tagihan bulan berjalan rumah impor'
);

-- 4. On-demand materialisasi di record_committee_payment bila rumah impor belum punya baris bills bulan berjalan.
DELETE FROM public.bills WHERE house_id = :'h_imp_occ' AND billing_month = :'m_cur'::date;
SELECT pg_temp.as_user('t78_bendahara');
SELECT (public.record_committee_payment(
  :'h_imp_occ'::uuid,
  ARRAY[:'m_cur'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  150000,
  :'today_wib'::date,
  NULL, NULL, NULL, 'REF-IMP-00001', 'Pemilik E1', NULL, 'Bayar rumah impor',
  '78000000-0000-0000-0000-00000000a001'::uuid
)->>'status') AS imp_pay_status \gset
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM public.bills WHERE house_id = :'h_imp_occ' AND billing_month = :'m_cur'::date AND status = 'paid'),
  2,
  '4. CI-03/05: record_committee_payment menerbitkan tagihan bulan berjalan on-demand dan melunasinya'
);

-- =============================================================================
-- Group B: CI-02 — Storage RLS pengurus & kuota `per_committee_daily = 300`
-- =============================================================================

-- 5. Pengurus eksekutif dapat mengunggah bukti transfer ke folder rumah warga di kompleknya.
SELECT pg_temp.as_user('t78_bendahara');
SELECT lives_ok(
  format(
    $q$INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
       VALUES ('payment-proofs', '%s/78000000-0000-0000-0000-0000000000d1/wa_m1.jpg', 't78_bendahara',
               '{"eTag":"\"etag-wa-d1-m1\"","size":2048}'::jsonb)$q$,
    :'cx'
  ),
  '5. CI-02: pengurus eksekutif diizinkan INSERT bukti ke folder rumah warga di kompleknya'
);
RESET ROLE;

-- 6-7. Warga pemilik D-01 bisa SELECT bukti tsb; warga D-02 ditolak SELECT.
SELECT pg_temp.as_user('t78_warga1');
SELECT is(
  (SELECT count(*)::int FROM storage.objects
   WHERE bucket_id = 'payment-proofs'
     AND name = :'cx' || '/78000000-0000-0000-0000-0000000000d1/wa_m1.jpg'),
  1,
  '6. CI-02: warga pemilik rumah D-01 dapat membaca bukti transfer yang diunggah pengurus'
);
RESET ROLE;

SELECT pg_temp.as_user('t78_warga2');
SELECT is(
  (SELECT count(*)::int FROM storage.objects
   WHERE bucket_id = 'payment-proofs'
     AND name = :'cx' || '/78000000-0000-0000-0000-0000000000d1/wa_m1.jpg'),
  0,
  '7. CI-02: warga rumah lain (D-02) tidak dapat membaca bukti rumah D-01'
);
RESET ROLE;

-- 8. Pengurus komplek lain ditolak RLS saat mencoba INSERT ke komplek ini.
SELECT pg_temp.as_user('t78_other_ketua');
SELECT throws_ok(
  format(
    $q$INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
       VALUES ('payment-proofs', '%s/78000000-0000-0000-0000-0000000000d1/cross.jpg', 't78_other_ketua',
               '{"eTag":"\"etag-cross\"","size":1024}'::jsonb)$q$,
    :'cx'
  ),
  '42501', NULL,
  '8. CI-02: pengurus komplek lain ditolak RLS saat mengunggah ke komplek ini'
);
RESET ROLE;

-- 9. Warga biasa tetap tertahan di kuota 30 unggahan per 24 jam.
INSERT INTO storage.objects (bucket_id, name, owner_id)
SELECT 'payment-proofs', format('%s/78000000-0000-0000-0000-0000000000d2/q%s.jpg', :'cx', g), 't78_warga2'
FROM generate_series(1, 30) g;

SELECT pg_temp.as_user('t78_warga2');
SELECT throws_ok(
  format(
    $q$INSERT INTO storage.objects (bucket_id, name, owner_id)
       VALUES ('payment-proofs', '%s/78000000-0000-0000-0000-0000000000d2/q31.jpg', 't78_warga2')$q$,
    :'cx'
  ),
  'P0001', 'STORAGE_QUOTA',
  '9. CI-02: warga tetap dibatasi 30 unggahan per 24 jam (AB-04)'
);
RESET ROLE;

-- 10. Pengurus eksekutif melewati unggahan ke-31 ke folder rumah warga (batas per_committee_daily = 300).
INSERT INTO storage.objects (bucket_id, name, owner_id)
SELECT 'payment-proofs', format('%s/78000000-0000-0000-0000-0000000000d1/bulk%s.jpg', :'cx', g), 't78_bendahara'
FROM generate_series(1, 30) g;

SELECT pg_temp.as_user('t78_bendahara');
SELECT lives_ok(
  format(
    $q$INSERT INTO storage.objects (bucket_id, name, owner_id)
       VALUES ('payment-proofs', '%s/78000000-0000-0000-0000-0000000000d1/bulk31.jpg', 't78_bendahara')$q$,
    :'cx'
  ),
  '10. CI-02: pengurus eksekutif lolos unggahan ke-31 ke folder rumah warga (kuota 300/hari)'
);
RESET ROLE;

-- 11. Cek skema CI-01: kolom baru payments & RLS payment_allocations aktif.
SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'payments'
      AND column_name IN ('payment_channel', 'recorded_by_committee', 'sender_name')
    GROUP BY table_name HAVING count(*) = 3
  ) AND EXISTS (
    SELECT 1 FROM pg_tables
    WHERE schemaname = 'public' AND tablename = 'payment_allocations' AND rowsecurity = TRUE
  ),
  '11. CI-01: kolom baru payments & tabel payment_allocations (dengan RLS) terpasang'
);

-- =============================================================================
-- Group C: CI-03 — Transfer WA multi-bulan, saldo bank, idempotensi, & KP-1/KP-2
-- =============================================================================

SELECT pg_temp.as_user('t78_bendahara');
SELECT public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid,
  ARRAY[:'m1'::date, :'m2'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  300000,
  :'today_wib'::date,
  :'cx' || '/78000000-0000-0000-0000-0000000000d1/wa_m1.jpg',
  'sha256-wa-d1-m1',
  '1234567890abcdef',
  'BCA-78001122',
  'Istri Warga D1',
  NULL,
  'Transfer via WA 2 bulan sekaligus',
  '78000000-0000-0000-0000-00000000a010'::uuid
) AS res_multi \gset

SELECT (:'res_multi'::jsonb->>'payment_id')::uuid AS pay_multi \gset

-- 12. Status approved, channel committee_transfer, recorded_by_committee = TRUE.
SELECT ok(
  (:'res_multi'::jsonb->>'status') = 'approved'
  AND (:'res_multi'::jsonb->>'payment_channel') = 'committee_transfer',
  '12. CI-03: transfer WA 2 bulan tercatat sebagai approved dengan channel committee_transfer'
);

-- 13. Idempotensi via p_client_operation_id mengembalikan payment_id yang sama.
SELECT is(
  (public.record_committee_payment(
    '78000000-0000-0000-0000-0000000000d1'::uuid,
    ARRAY[:'m1'::date, :'m2'::date],
    'transfer',
    '78000000-0000-0000-0000-000000000301'::uuid,
    300000,
    :'today_wib'::date,
    :'cx' || '/78000000-0000-0000-0000-0000000000d1/wa_m1.jpg',
    'sha256-wa-d1-m1',
    '1234567890abcdef',
    'BCA-78001122',
    'Istri Warga D1',
    NULL,
    'Transfer via WA 2 bulan sekaligus',
    '78000000-0000-0000-0000-00000000a010'::uuid
  )->>'payment_id')::uuid,
  :'pay_multi'::uuid,
  '13. CI-03: record_committee_payment idempoten dengan client_operation_id yang sama'
);

-- 14. Tagihan m1 & m2 lunas dan dana masuk rekening Mandiri (bukan Kas Tunai).
SELECT ok(
  (SELECT count(*)::int FROM public.bills
   WHERE house_id = '78000000-0000-0000-0000-0000000000d1'
     AND billing_month IN (:'m1'::date, :'m2'::date) AND status = 'paid') = 2
  AND (SELECT balance_idr FROM public.get_account_balances()
       WHERE bank_account_id = '78000000-0000-0000-0000-000000000301') = 450000::bigint
  AND (SELECT balance_idr FROM public.get_account_balances()
       WHERE bank_account_id = '78000000-0000-0000-0000-000000000302') = 0::bigint,
  '14. CI-03: kedua bulan lunas dan saldo masuk rekening bank Mandiri (Rp150rb E1 + Rp300rb D1), Kas Tunai tetap Rp0'
);
RESET ROLE;

-- 15. Warga D-01 menerima notifikasi KP-2 dan trigger payment_submitted tidak ikut menembak.
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.notification_outbox
    WHERE recipient_user_id = '78000000-0000-0000-0000-000000000111'
      AND payload->>'type' = 'committee_payment_recorded'
      AND payload->>'payment_id' = :'pay_multi'::text
  ) AND NOT EXISTS (
    SELECT 1 FROM public.notification_outbox
    WHERE payload->>'type' = 'payment_submitted'
      AND payload->>'payment_id' = :'pay_multi'::text
  ),
  '15. CI-03/KP-2: warga menerima notifikasi pencatatan pengurus tanpa notifikasi palsu menunggu verifikasi'
);

-- 16-17. KP-1: transfer tanpa foto namun dengan nomor referensi diterima; tanpa keduanya ditolak.
SELECT pg_temp.as_user('t78_bendahara');
SELECT lives_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d2'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      NULL, NULL, NULL, 'MANDIRI-99887766', 'Warga D2', NULL, 'Cek mutasi m-banking',
      '78000000-0000-0000-0000-00000000a011'::uuid
    )$q$,
    :'m_cur', :'today_wib'
  ),
  '16. CI-03/KP-1: transfer bank dengan nomor referensi mutasi tanpa foto diterima'
);

SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      NULL, NULL, NULL, NULL, 'Warga D1', NULL, 'Tanpa bukti dan ref',
      '78000000-0000-0000-0000-00000000a012'::uuid
    )$q$,
    :'m_cur', :'today_wib'
  ),
  'P0001', 'PROOF_OR_REF_REQUIRED',
  '17. CI-03/KP-1: transfer bank tanpa foto bukti dan tanpa referensi ditolak PROOF_OR_REF_REQUIRED'
);

-- =============================================================================
-- Group D: Kurang bayar, lebih bayar biasa, & AB-08 lebih bayar besar + reverse
-- =============================================================================

-- 18. Kurang bayar (underpaid) Rp100.000 dari tagihan Rp150.000 bulan berjalan D-01.
SELECT public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid,
  ARRAY[:'m_cur'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  100000,
  :'today_wib'::date,
  NULL, NULL, NULL, 'REF-UNDER-0001', 'Warga D1', NULL, 'Cicilan pertama',
  '78000000-0000-0000-0000-00000000a020'::uuid
) AS res_under \gset
RESET ROLE;

SELECT ok(
  (:'res_under'::jsonb->>'status') = 'underpaid'
  AND (SELECT paid_amount_idr FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_cur'::date) = 100000::bigint
  AND (SELECT status FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_cur'::date) = 'unpaid',
  '18. CI-03: bayar kurang mencatat underpaid & paid_amount_idr parsial'
);

-- 19. Pelunasan sisa Rp50.000 dengan bayar Rp150.000 -> lebih bayar biasa Rp100.000 langsung masuk house_credits.
SELECT pg_temp.as_user('t78_bendahara');
SELECT public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid,
  ARRAY[:'m_cur'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  150000,
  :'today_wib'::date,
  NULL, NULL, NULL, 'REF-OVER-SMALL-01', 'Warga D1', NULL, 'Pelunasan + titip saldo',
  '78000000-0000-0000-0000-00000000a021'::uuid
) AS res_over_sm \gset
RESET ROLE;

SELECT ok(
  (:'res_over_sm'::jsonb->>'credit_status') = 'applied'
  AND (SELECT status FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_cur'::date) = 'paid'
  AND (SELECT remaining_idr FROM public.house_credits
       WHERE source_payment_id = (:'res_over_sm'::jsonb->>'payment_id')::uuid) = 100000::bigint,
  '19. CI-03: kelebihan bayar wajar (Rp100rb) langsung menjadi saldo rumah di house_credits'
);

-- 20. Kelebihan bayar besar (AB-08: Rp2.000.000 untuk tagihan Rp150.000) tertahan pending_approval.
SELECT pg_temp.as_user('t78_bendahara');
SELECT public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid,
  ARRAY[:'m_next'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  2000000,
  :'today_wib'::date,
  NULL, NULL, NULL, 'REF-OVER-BIG-001', 'Warga D1', NULL, 'Salah ketik nol kelebihan',
  '78000000-0000-0000-0000-00000000a022'::uuid
) AS res_over_big \gset
SELECT (:'res_over_big'::jsonb->>'payment_id')::uuid AS pay_over_big \gset
RESET ROLE;

SELECT ok(
  (:'res_over_big'::jsonb->>'credit_status') = 'pending_approval'
  AND NOT EXISTS (SELECT 1 FROM public.house_credits WHERE source_payment_id = :'pay_over_big')
  AND EXISTS (
    SELECT 1 FROM app.finance_approvals
    WHERE kind = 'overpayment_credit' AND target_key = :'pay_over_big'::text AND status = 'pending'
  ),
  '20. CI-03/AB-08: kelebihan bayar besar (>Rp1jt) ditahan di finance_approvals sebelum jadi saldo'
);

-- 21. Saat payment kelebihan besar di-reverse (<24 jam), tagihan kembali unpaid & usulan kredit ikut dibatalkan.
SELECT pg_temp.as_user('t78_bendahara');
SELECT public.reverse_committee_payment(
  :'pay_over_big'::uuid, 'Salah input nominal kelebihan', '78000000-0000-0000-0000-00000000b022'::uuid
) AS res_rev_big \gset
RESET ROLE;

SELECT ok(
  (:'res_rev_big'::jsonb->>'status') = 'reversed'
  AND (SELECT status FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_next'::date) = 'unpaid'
  AND (SELECT status FROM app.finance_approvals
       WHERE kind = 'overpayment_credit' AND target_key = :'pay_over_big'::text) = 'rejected',
  '21. CI-04: reversal payment otomatis menolak usulan overpayment_credit yang masih pending'
);

-- =============================================================================
-- Group E: Rumah tanpa akun warga -> warga mendaftar belakangan
-- =============================================================================

SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d3'::uuid, 'wa_d3', 't78_bendahara', 'etag-wa-d3'
) AS proof_d3 \gset

SELECT pg_temp.as_user('t78_bendahara');
SELECT public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d3'::uuid,
  ARRAY[:'m_cur'::date],
  'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid,
  150000,
  :'today_wib'::date,
  :'proof_d3',
  'sha256-wa-d3',
  'fedcba0987654321',
  'REF-NOACCT-0001',
  'Warga D3',
  NULL,
  'Mode pengurus dulu sebelum warga daftar',
  '78000000-0000-0000-0000-00000000a030'::uuid
) AS res_noacct \gset
RESET ROLE;

-- 22. Pencatatan untuk rumah tanpa akun warga berhasil & tagihan lunas.
SELECT ok(
  (:'res_noacct'::jsonb->>'status') = 'approved'
  AND (SELECT status FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d3' AND billing_month = :'m_cur'::date) = 'paid',
  '22. CI-03: rumah tanpa akun warga dapat dicatat lunas di mode pengurus dulu'
);

-- Warga D-03 mendaftar & disetujui belakangan.
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx', '78000000-0000-0000-0000-0000000000d3', '78000000-0000-0000-0000-000000000113', 'owner', TRUE);

-- 23-24. Warga baru langsung melihat tagihan paid, baris payments, & bukti transfer di storage.
SELECT pg_temp.as_user('t78_late_warga');
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.bills
    WHERE house_id = '78000000-0000-0000-0000-0000000000d3' AND status = 'paid'
  ) AND EXISTS (
    SELECT 1 FROM public.payments
    WHERE id = (:'res_noacct'::jsonb->>'payment_id')::uuid
      AND recorded_by_committee = TRUE AND payment_channel = 'committee_transfer'
  ),
  '23. CI-03: warga yang baru mendaftar belakangan langsung melihat bills paid & baris payments pengurus'
);
SELECT is(
  (SELECT count(*)::int FROM storage.objects
   WHERE bucket_id = 'payment-proofs' AND name = :'proof_d3'),
  1,
  '24. CI-02: warga yang baru mendaftar belakangan langsung dapat membuka foto bukti transfer WA'
);
RESET ROLE;

-- =============================================================================
-- Group F: Pagar penolakan (SELF_HOUSE, DATE_BEFORE_OPENING_BALANCE, BOOK_CLOSED,
-- DUPLICATE_PROOF lintas jalur + re-upload pasca reversed, PENDING_TRANSFER_OTHER_MONTHS,
-- DUPLICATE_BANK_REFERENCE)
-- =============================================================================

-- 25. SELF_HOUSE (pencatat).
SELECT pg_temp.as_user('t78_bendahara');
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000b2'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      NULL, NULL, NULL, 'REF-SELF-0001', 'Bendahara', NULL, NULL,
      '78000000-0000-0000-0000-00000000a040'::uuid
    )$q$,
    :'m_cur', :'today_wib'
  ),
  'P0001', 'SELF_HOUSE',
  '25. CI-03: pengurus dilarang mencatat pembayaran untuk rumahnya sendiri (SELF_HOUSE)'
);
RESET ROLE;

-- 26. DATE_BEFORE_OPENING_BALANCE pada rekening Mandiri.
INSERT INTO public.opening_balances (complex_id, bank_account_id, balance_date, amount_idr)
VALUES (:'cx', '78000000-0000-0000-0000-000000000301', :'today_wib'::date, 5000000)
ON CONFLICT (bank_account_id) DO UPDATE SET balance_date = EXCLUDED.balance_date;

SELECT pg_temp.as_user('t78_bendahara');
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, (%L::date - 2),
      NULL, NULL, NULL, 'REF-OLD-OB-01', 'Warga D1', NULL, NULL,
      '78000000-0000-0000-0000-00000000a041'::uuid
    )$q$,
    :'m_next', :'today_wib'
  ),
  'P0001', 'DATE_BEFORE_OPENING_BALANCE',
  '26. CI-03: tanggal mutasi sebelum tanggal Saldo Awal ditolak DATE_BEFORE_OPENING_BALANCE'
);

-- 27. BOOK_CLOSED pada bulan lalu yang bukunya sudah ditutup (pakai rekening BCA tanpa saldo awal).
SELECT public.close_monthly_book(:'m2'::date, 'Tutup buku bulan lalu') IS NOT NULL AS closed_ok \gset
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[%L::date], 'transfer',
      %L::uuid, 150000, (%L::date + 5),
      NULL, NULL, NULL, 'REF-CLOSED-001', 'Warga D1', NULL, NULL,
      '78000000-0000-0000-0000-00000000a042'::uuid
    )$q$,
    :'m_next', :'bank_bca', :'m2'
  ),
  'P0001', 'BOOK_CLOSED',
  '27. CI-03: tanggal mutasi pada bulan tutup buku ditolak BOOK_CLOSED'
);
RESET ROLE;

-- 28. DUPLICATE_PROOF lintas jalur: warga mencoba submit bukti dengan eTag yang sudah dicatat pengurus.
SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d2'::uuid, 'dup_cross_flow', 't78_warga2', 'etag-wa-d1-m1'
) AS proof_dup_warga \gset

SELECT pg_temp.as_user('t78_warga2');
SELECT throws_ok(
  format(
    $q$SELECT public.submit_payment_idempotent(
      '78000000-0000-0000-0000-00000000a043'::uuid,
      '78000000-0000-0000-0000-0000000000d2'::uuid,
      %L::uuid, ARRAY[%L::date], 150000, 785, 150785, %L
    )$q$,
    :'bank_bca', :'m1', :'proof_dup_warga'
  ),
  'P0001', 'DUPLICATE_PROOF',
  '28. CI-03/AB-07: warga ditolak DUPLICATE_PROOF saat memakai ulang bukti WA yang sudah dicatat pengurus'
);
RESET ROLE;

-- 29. DUPLICATE_PROOF kemiripan dHash (hamming <= 6 dari '1234567890abcdef').
SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d1'::uuid, 'wa_similar', 't78_bendahara', 'etag-similar-d1'
) AS proof_sim \gset

SELECT pg_temp.as_user('t78_bendahara');
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      %L, 'sha256-lain', '1234567890abcdee', 'REF-SIM-0001', 'Warga D1', NULL, NULL,
      '78000000-0000-0000-0000-00000000a044'::uuid
    )$q$,
    :'m_next', :'today_wib', :'proof_sim'
  ),
  'P0001', 'DUPLICATE_PROOF',
  '29. CI-03/AB-07: bukti dengan dHash mirip bukti aktif lain ditolak DUPLICATE_PROOF'
);

-- 30. Re-upload bukti ke rumah benar pasca pembatalan (reversed) berhasil.
SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d1'::uuid, 'wa_wrong_house', 't78_bendahara', 'etag-reusable'
) AS proof_wrong \gset
SELECT (public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[:'m_next'::date], 'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid, 150000, :'today_wib'::date,
  :'proof_wrong', 'sha256-reusable', 'aaaa1111bbbb2222', 'REF-REUSE-0001', 'Warga D2', NULL, 'Salah rumah',
  '78000000-0000-0000-0000-00000000a045'::uuid
)->>'payment_id')::uuid AS pay_wrong \gset

SELECT public.reverse_committee_payment(
  :'pay_wrong'::uuid, 'Salah rumah, seharusnya D-02', '78000000-0000-0000-0000-00000000b045'::uuid
) IS NOT NULL AS rev_wrong_ok \gset
RESET ROLE;

SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d2'::uuid, 'wa_right_house', 't78_bendahara', 'etag-reusable'
) AS proof_right \gset

SELECT pg_temp.as_user('t78_bendahara');
SELECT lives_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d2'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      %L, 'sha256-reusable', 'aaaa1111bbbb2222', 'REF-REUSE-0001', 'Warga D2', NULL, 'Rumah benar D-02',
      '78000000-0000-0000-0000-00000000a046'::uuid
    )$q$,
    :'m1', :'today_wib', :'proof_right'
  ),
  '30. CI-03/04: pasca reversal salah rumah, eTag & referensi bebas dipakai ulang di folder rumah yang benar'
);
RESET ROLE;

-- 31. PENDING_TRANSFER_OTHER_MONTHS: warga D-02 punya kiriman pending 2 bulan (m2 + m_next).
INSERT INTO public.bills (complex_id, house_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
VALUES (:'cx', '78000000-0000-0000-0000-0000000000d2', :'m_next'::date, 'IPL Gabungan', 150000, 0, 'unpaid');
SELECT pg_temp.proof_owned(
  '78000000-0000-0000-0000-0000000000d2'::uuid, 'w2_pending_2m', 't78_warga2', 'etag-w2-pending-2m'
) AS proof_w2_pend \gset

SELECT pg_temp.as_user('t78_warga2');
SELECT public.submit_payment_idempotent(
  '78000000-0000-0000-0000-00000000a047'::uuid,
  '78000000-0000-0000-0000-0000000000d2'::uuid,
  :'bank_bca'::uuid, ARRAY[:'m2'::date, :'m_next'::date], 300000, 785, 300785, :'proof_w2_pend'
) IS NOT NULL AS pend_ok \gset
RESET ROLE;

SELECT pg_temp.as_user('t78_bendahara');
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d2'::uuid, ARRAY[%L::date], 'cash',
      NULL, 150000, %L::date, NULL, NULL, NULL, NULL, NULL, 'Bendahara', NULL,
      '78000000-0000-0000-0000-00000000a048'::uuid
    )$q$,
    :'m2', :'today_wib'
  ),
  'P0001', 'PENDING_TRANSFER_OTHER_MONTHS',
  '31. CI-03: pencatatan 1 bulan ditolak PENDING_TRANSFER_OTHER_MONTHS bila ada kiriman warga pending multi-bulan'
);

-- 32. DUPLICATE_BANK_REFERENCE pada rekening yang sama.
SELECT throws_ok(
  format(
    $q$SELECT public.record_committee_payment(
      '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[%L::date], 'transfer',
      '78000000-0000-0000-0000-000000000301'::uuid, 150000, %L::date,
      NULL, NULL, NULL, 'BCA-78001122', 'Warga D1', NULL, 'Ref ganda',
      '78000000-0000-0000-0000-00000000a049'::uuid
    )$q$,
    :'m_next', :'today_wib'
  ),
  'P0001', 'DUPLICATE_BANK_REFERENCE',
  '32. CI-03/AB-07: nomor referensi mutasi yang sama pada rekening sama ditolak DUPLICATE_BANK_REFERENCE'
);

-- =============================================================================
-- Group G: Pembatalan <24j (tunai), >24j (AB-26, SELF_HOUSE penyetuju,
-- SECOND_OFFICER_REQUIRED), & ringkasan mingguan
-- =============================================================================

-- 33. Pembatalan tunai <24 jam lewat reverse_committee_payment mengembalikan tagihan & saldo kas.
SELECT (public.record_committee_payment(
  '78000000-0000-0000-0000-0000000000d1'::uuid, ARRAY[:'m_next'::date], 'cash',
  NULL, 150000, :'today_wib'::date, NULL, NULL, NULL, NULL, NULL, 'Bendahara', 'Bayar tunai D1',
  '78000000-0000-0000-0000-00000000a050'::uuid
)->>'payment_id')::uuid AS pay_cash_d1 \gset

SELECT public.reverse_committee_payment(
  :'pay_cash_d1'::uuid, 'Batal tunai salah bulan', '78000000-0000-0000-0000-00000000b050'::uuid
) AS rev_cash_res \gset

SELECT ok(
  (:'rev_cash_res'::jsonb->>'status') = 'reversed'
  AND (SELECT status FROM public.bills
       WHERE house_id = '78000000-0000-0000-0000-0000000000d1' AND billing_month = :'m_next'::date) = 'unpaid'
  AND (SELECT balance_idr FROM public.get_account_balances()
       WHERE bank_account_id = '78000000-0000-0000-0000-000000000302') = 0::bigint,
  '33. CI-04: pembatalan tunai <24 jam mengembalikan status tagihan dan saldo Kas Tunai ke Rp0'
);
RESET ROLE;

-- 34. Pembatalan >24 jam di komplek 1 pengurus ditolak SECOND_OFFICER_REQUIRED.
SELECT pg_temp.as_user('t78_solo_ketua');
SELECT (public.record_committee_payment(
  :'h_solo_s1'::uuid, ARRAY[:'m_cur'::date], 'transfer',
  :'bank_solo'::uuid, 100000, :'today_wib'::date,
  NULL, NULL, NULL, 'SOLO-REF-0001', 'Warga S1', NULL, 'Transfer S1',
  '78000000-0000-0000-0000-00000000a051'::uuid
)->>'payment_id')::uuid AS pay_solo \gset
RESET ROLE;

UPDATE public.payments SET created_at = NOW() - INTERVAL '26 hours' WHERE id = :'pay_solo';

SELECT pg_temp.as_user('t78_solo_ketua');
SELECT throws_ok(
  format(
    $q$SELECT public.reverse_committee_payment(%L::uuid, 'Telat batalkan', '78000000-0000-0000-0000-00000000b051'::uuid)$q$,
    :'pay_solo'
  ),
  'P0001', 'SECOND_OFFICER_REQUIRED',
  '34. CI-04: pembatalan >24 jam pada komplek 1 pengurus ditolak SECOND_OFFICER_REQUIRED'
);
RESET ROLE;

-- 35-37. Pembatalan >24 jam pada rumah Ketua (A-01) diajukan Bendahara -> masuk AB-26 ->
-- Ketua (pemilik A-01) diblokir SELF_HOUSE -> Sekretaris menyetujui -> payment reversed.
SELECT pg_temp.as_user('t78_bendahara');
SELECT (public.record_committee_payment(
  :'h_ketua'::uuid, ARRAY[:'m_cur'::date], 'transfer',
  '78000000-0000-0000-0000-000000000301'::uuid, 150000, :'today_wib'::date,
  NULL, NULL, NULL, 'REF-A01-00001', 'Ketua T78', NULL, 'Transfer WA Ketua',
  '78000000-0000-0000-0000-00000000a052'::uuid
)->>'payment_id')::uuid AS pay_a01 \gset
RESET ROLE;

UPDATE public.payments SET created_at = NOW() - INTERVAL '26 hours' WHERE id = :'pay_a01';

SELECT pg_temp.as_user('t78_bendahara');
SELECT public.reverse_committee_payment(
  :'pay_a01'::uuid, 'Nominal mutasi keliru setelah cek koran', '78000000-0000-0000-0000-00000000b052'::uuid
) AS rev_a01_req \gset
SELECT (:'rev_a01_req'::jsonb->>'approval_id')::uuid AS rev_a01_app_id \gset
RESET ROLE;

SELECT ok(
  (:'rev_a01_req'::jsonb->>'pending_approval')::boolean = TRUE
  AND (SELECT status FROM public.payments WHERE id = :'pay_a01') = 'approved'
  AND EXISTS (
    SELECT 1 FROM app.finance_approvals
    WHERE id = :'rev_a01_app_id' AND kind = 'reverse_committee_payment' AND status = 'pending'
  ),
  '35. CI-04/KP-4: pembatalan >24 jam pada komplek >=2 pengurus masuk antrean AB-26 reverse_committee_payment'
);

-- 36. Penyetuju tidak boleh memproses pembatalan rumahnya sendiri (SELF_HOUSE).
SELECT pg_temp.as_user('t78_ketua');
SELECT ok(
  (SELECT can_decide FROM public.list_finance_approvals() WHERE approval_id = :'rev_a01_app_id') = FALSE,
  '36. CI-04: list_finance_approvals menandai can_decide = FALSE untuk rumah milik penyetuju sendiri'
);
SELECT throws_ok(
  format($q$SELECT public.decide_finance_approval(%L::uuid, TRUE)$q$, :'rev_a01_app_id'),
  'P0001', 'SELF_HOUSE',
  '37. CI-04: decide_finance_approval menolak SELF_HOUSE bila penyetuju adalah penghuni rumah terkait'
);
RESET ROLE;

-- Sekretaris (bukan penghuni A-01) menyetujui pembatalan, lalu cek ringkasan mingguan.
SELECT pg_temp.as_user('t78_sekretaris');
SELECT public.decide_finance_approval(:'rev_a01_app_id'::uuid, TRUE) IS NOT NULL AS sec_decided \gset
RESET ROLE;

SELECT app.send_weekly_finance_summary() AS summary_sent \gset

SELECT ok(
  (SELECT status FROM public.payments WHERE id = :'pay_a01') = 'reversed'
  AND (SELECT count(*)::int FROM public.bills
       WHERE house_id = :'h_ketua' AND billing_month = :'m_cur'::date AND status = 'unpaid') = 2
  AND EXISTS (
    SELECT 1 FROM public.notification_outbox
    WHERE complex_id = :'cx'
      AND payload->>'type' = 'weekly_finance_summary'
      AND body LIKE '%catat transfer warga%'
      AND body LIKE '%pencatatan pembayaran dibatalkan%'
  ),
  '38. CI-04: persetujuan pengurus ketiga membalikkan payment & tagihan, serta ringkasan mingguan mencatat transfer & pembatalan'
);

SELECT * FROM finish();
ROLLBACK;
