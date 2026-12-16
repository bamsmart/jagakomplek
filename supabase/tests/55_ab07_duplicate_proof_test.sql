-- supabase/tests/55_ab07_duplicate_proof_test.sql
-- AB-07: satu file bukti / satu nomor referensi hanya untuk satu pembayaran aktif;
-- bukti mirip bukti lama wajib disetujui dengan alasan.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

-- Objek bukti tiruan dengan eTag yang ditentukan tes.
CREATE OR REPLACE FUNCTION pg_temp.proof(p_house UUID, p_tag TEXT, p_etag TEXT)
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
    VALUES ('payment-proofs', v_name, NULL, jsonb_build_object('eTag', '"' || p_etag || '"', 'size', 2048));
  END IF;
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.proof(UUID, TEXT, TEXT) TO PUBLIC;

-- Komplek 1
SELECT pg_temp.as_user('t55_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T55', 'Ketua T55', '0811', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't55_ketua' \gset
-- Komplek 2 (penghuni di dua komplek / bukti lintas komplek)
SELECT pg_temp.as_user('t55_ketua2');
SELECT complex_id AS cx2 FROM create_complex('Komplek T55B', 'Ketua T55B', '0813', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua2_uid FROM users WHERE auth_uid = 't55_ketua2' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('55000000-0000-0000-0000-000000000101', :'cx', 't55_warga', 'Warga T55', '0812', 'warga', TRUE),
  ('55000000-0000-0000-0000-000000000102', :'cx2', 't55_warga2', 'Warga T55B', '0814', 'warga', TRUE);
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('55000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'Gang 1', 15, 'occupied'),
  ('55000000-0000-0000-0000-000000000002', :'cx2', 'B', '2', 'Gang 2', 16, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '55000000-0000-0000-0000-000000000001', '55000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx2', '55000000-0000-0000-0000-000000000002', '55000000-0000-0000-0000-000000000102', 'owner');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label) VALUES
  ('55000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****5678', 'Bendahara', 'Bendahara'),
  ('55000000-0000-0000-0000-000000000302', :'cx2', :'ketua2_uid', 'BCA', '****9999', 'Bendahara', 'Bendahara');
INSERT INTO fee_components (id, complex_id, name, is_routine) VALUES
  ('55000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE),
  ('55000000-0000-0000-0000-000000000402', :'cx2', 'Iuran Keamanan', TRUE);
INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
SELECT :'cx', '55000000-0000-0000-0000-000000000001', '55000000-0000-0000-0000-000000000401',
       (DATE '2026-09-01' + make_interval(months => g))::date, 'Iuran Keamanan', 150000, 0, 'unpaid'
FROM generate_series(0, 5) AS g;
INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
VALUES (:'cx2', '55000000-0000-0000-0000-000000000002', '55000000-0000-0000-0000-000000000402',
        DATE '2026-09-01', 'Iuran Keamanan', 150000, 0, 'unpaid');

-- 1. Bukti pertama diterima dan eTag dari server penyimpanan tersimpan.
SELECT pg_temp.as_user('t55_warga');
SELECT (submit_payment_idempotent(
  '55000000-0000-0000-0000-00000000a001', '55000000-0000-0000-0000-000000000001',
  '55000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
  150000, 15, 150015, pg_temp.proof('55000000-0000-0000-0000-000000000001'::uuid, 'a001', 'etag-sama'),
  'sha-dari-aplikasi-1', 'ffffffffffffffff', 'Ref 1234-5678'
)->>'payment_id')::uuid AS p1 \gset
RESET ROLE;
SELECT is((SELECT proof_etag FROM payments WHERE id = :'p1'), 'etag-sama',
  'AB-07: tanda file diambil dari server penyimpanan');

-- 2. File dengan isi sama (eTag sama) untuk bulan lain ditolak, walau hash aplikasi beda.
SELECT pg_temp.as_user('t55_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
    '55000000-0000-0000-0000-00000000a002', '55000000-0000-0000-0000-000000000001',
    '55000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-10-01'],
    150000, 15, 150015, pg_temp.proof('55000000-0000-0000-0000-000000000001'::uuid, 'a002', 'etag-sama'),
    'sha-palsu-lain')$$,
  'P0001', 'DUPLICATE_PROOF',
  'AB-07: bukti dengan isi file sama ditolak walau hash dari aplikasi berbeda'
);
RESET ROLE;

-- 3. Bukti yang sama dari komplek lain juga ditolak.
SELECT pg_temp.as_user('t55_warga2');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
    '55000000-0000-0000-0000-00000000a003', '55000000-0000-0000-0000-000000000002',
    '55000000-0000-0000-0000-000000000302', ARRAY[DATE '2026-09-01'],
    150000, 16, 150016, pg_temp.proof('55000000-0000-0000-0000-000000000002'::uuid, 'a003', 'etag-sama'))$$,
  'P0001', 'DUPLICATE_PROOF',
  'AB-07: bukti yang sama dari komplek lain ditolak'
);
RESET ROLE;

-- 4. Nomor referensi sama ke rekening sama (beda spasi/huruf) ditolak.
SELECT pg_temp.as_user('t55_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
    '55000000-0000-0000-0000-00000000a004', '55000000-0000-0000-0000-000000000001',
    '55000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-10-01'],
    150000, 15, 150015, pg_temp.proof('55000000-0000-0000-0000-000000000001'::uuid, 'a004', 'etag-4'),
    NULL, NULL, 'ref12345678')$$,
  'P0001', 'DUPLICATE_BANK_REFERENCE',
  'AB-07: nomor referensi bank yang sama ke rekening yang sama ditolak'
);
RESET ROLE;

-- 5. Setelah bukti pertama ditolak, file yang sama boleh dikirim ulang.
SELECT pg_temp.as_user('t55_ketua');
SELECT is((verify_payment_idempotent(:'p1', FALSE, 'Buram')->>'success')::boolean, TRUE,
  'ketua menolak bukti pertama');
RESET ROLE;
SELECT pg_temp.as_user('t55_warga');
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
    '55000000-0000-0000-0000-00000000a005', '55000000-0000-0000-0000-000000000001',
    '55000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
    150000, 15, 150015, pg_temp.proof('55000000-0000-0000-0000-000000000001'::uuid, 'a005', 'etag-sama'),
    NULL, 'ffffffffffffffff', 'Ref 1234-5678')$$,
  'AB-07: bukti yang ditolak boleh dikirim ulang'
);

-- 7. Bukti yang mirip bukti lama ditandai untuk dicek.
SELECT (submit_payment_idempotent(
  '55000000-0000-0000-0000-00000000a006', '55000000-0000-0000-0000-000000000001',
  '55000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-11-01'],
  150000, 15, 150015, pg_temp.proof('55000000-0000-0000-0000-000000000001'::uuid, 'a006', 'etag-6'),
  NULL, 'fffffffffffffff0'
)->>'payment_id')::uuid AS p6 \gset
RESET ROLE;
SELECT ok((SELECT duplicate_review_note IS NOT NULL AND duplicate_of_payment_id IS NOT NULL FROM payments WHERE id = :'p6'),
  'AB-07: bukti mirip bukti lama ditandai beserta bukti lamanya');

-- 8. Menyetujui tanpa alasan gagal.
SELECT pg_temp.as_user('t55_ketua');
SELECT throws_ok(
  format($$SELECT verify_payment_idempotent('%s', TRUE)$$, :'p6'),
  'P0001', 'DUPLICATE_REVIEW_REQUIRED',
  'AB-07: menyetujui bukti mirip tanpa alasan ditolak'
);
-- 9-10. Dengan alasan berhasil dan tercatat di audit.
SELECT is(
  (verify_payment_idempotent(:'p6', TRUE, NULL, gen_random_uuid(), 'Sudah cek mutasi, transfer berbeda')->>'success')::boolean,
  TRUE,
  'AB-07: menyetujui bukti mirip dengan alasan berhasil'
);
RESET ROLE;
SELECT is((SELECT duplicate_override_reason FROM payments WHERE id = :'p6'), 'Sudah cek mutasi, transfer berbeda',
  'alasan pemverifikasi tersimpan');
SELECT ok(EXISTS (
  SELECT 1 FROM audit_logs WHERE target_id = :'p6' AND action = 'Setujui bukti yang mirip bukti lama'),
  'AB-07: persetujuan bukti mirip tercatat di audit');

-- 12. Referensi pendek/umum tidak dianggap nomor referensi.
SELECT is(app.normalize_bank_reference('Berhasil'), NULL::text,
  'AB-07: teks tanpa angka tidak dipakai sebagai nomor referensi');

SELECT * FROM finish();
ROLLBACK;
