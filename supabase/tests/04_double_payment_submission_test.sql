-- supabase/tests/04_double_payment_submission_test.sql
-- Regresi untuk 0026_reject_double_payment_submission.sql: dua anggota rumah
-- yang mengirim bukti bayar untuk bulan yang sama dari HP berbeda tidak boleh
-- sama-sama tercatat. Kiriman ulang dari HP yang sama tetap idempotent.

BEGIN;
SELECT plan(9);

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

-- AB-06: bukti transfer wajib; buat objek bukti tiruan di storage untuk tes.
CREATE OR REPLACE FUNCTION pg_temp.proof(p_house UUID, p_tag TEXT)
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
    VALUES ('payment-proofs', v_name, NULL, jsonb_build_object('eTag', md5(v_name), 'size', 1000));
  END IF;
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.proof(UUID, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('dp_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Cempaka', 'Ketua C', '0812', 100000, 50000) \gset
RESET ROLE;

-- Rumah C-7 dihuni pemilik dan penyewa (dua HP), satu rekening, tagihan Desember.
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('20000000-0000-0000-0000-000000000001', :'cx', 'C', '7', 'C', 12, 'occupied');
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('20000000-0000-0000-0000-000000000101', :'cx', 'dp_pemilik', 'Pemilik C-7', '0816', 'warga', TRUE),
  ('20000000-0000-0000-0000-000000000102', :'cx', 'dp_penyewa', 'Penyewa C-7', '0817', 'warga', TRUE);
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '20000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '20000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000102', 'tenant');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('20000000-0000-0000-0000-000000000301', :'cx', '20000000-0000-0000-0000-000000000101', 'BCA', '****4821', 'Bendahara C', 'Bendahara');
INSERT INTO bills (complex_id, house_id, billing_month, item_label, amount_idr) VALUES
  (:'cx', '20000000-0000-0000-0000-000000000001', DATE '2026-12-01', 'Iuran keamanan', 150000),
  (:'cx', '20000000-0000-0000-0000-000000000001', DATE '2026-12-01', 'Iuran kebersihan', 50000),
  (:'cx', '20000000-0000-0000-0000-000000000001', DATE '2027-01-01', 'Iuran keamanan', 150000);

-- 1. Pemilik mengirim bukti Desember.
SELECT pg_temp.as_user('dp_pemilik');
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '20000000-0000-0000-0000-00000000a001', '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      200000, 12, 200012, pg_temp.proof('20000000-0000-0000-0000-000000000001'::uuid, 'pa001')
)$$,
  'kiriman pertama untuk Desember diterima'
);
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM bills
   WHERE house_id = '20000000-0000-0000-0000-000000000001'
     AND billing_month = DATE '2026-12-01' AND status = 'pending_verification'),
  2,
  'semua baris tagihan Desember jadi menunggu verifikasi'
);

-- 2. Penyewa mengirim bukti Desember dari HP lain: ditolak.
SELECT pg_temp.as_user('dp_penyewa');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '20000000-0000-0000-0000-00000000a002', '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      200000, 12, 200012, pg_temp.proof('20000000-0000-0000-0000-000000000001'::uuid, 'pa002')
)$$,
  'P0001', 'ALREADY_SUBMITTED',
  'kiriman kedua untuk bulan yang sama dari HP lain ditolak'
);
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM payments WHERE house_id = '20000000-0000-0000-0000-000000000001'),
  1,
  'hanya satu pembayaran tercatat untuk Desember'
);

-- 3. HP pemilik mengirim ulang operasi yang sama (antrean offline): idempotent.
SELECT pg_temp.as_user('dp_pemilik');
SELECT is(
  (submit_payment_idempotent(
      '20000000-0000-0000-0000-00000000a001', '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      200000, 12, 200012, pg_temp.proof('20000000-0000-0000-0000-000000000001'::uuid, 'pa001')
) ->> 'status'),
  'pending',
  'kiriman ulang dengan client_operation_id yang sama mengembalikan hasil pertama'
);
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM payments WHERE house_id = '20000000-0000-0000-0000-000000000001'),
  1,
  'kiriman ulang tidak membuat pembayaran baru'
);

-- 4. Desember + Januari: Januari masih belum dibayar, jadi tetap diterima.
SELECT pg_temp.as_user('dp_penyewa');
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '20000000-0000-0000-0000-00000000a003', '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01', DATE '2027-01-01'],
      350000, 12, 350012, pg_temp.proof('20000000-0000-0000-0000-000000000001'::uuid, 'pa003')
)$$,
  'kiriman yang masih memuat bulan belum dibayar tetap diterima'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM bills
   WHERE house_id = '20000000-0000-0000-0000-000000000001' AND billing_month = DATE '2027-01-01'),
  'pending_verification',
  'tagihan Januari ikut menunggu verifikasi'
);

-- 5. AB-06: bulan tanpa baris tagihan ditolak.
SELECT pg_temp.as_user('dp_pemilik');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '20000000-0000-0000-0000-00000000a004', '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-02-01'],
      150000, 12, 150012, pg_temp.proof('20000000-0000-0000-0000-000000000001'::uuid, 'pa004')
)$$,
  'P0001', 'MONTH_NOT_BILLED',
  'AB-06: bulan yang belum punya baris tagihan ditolak'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
