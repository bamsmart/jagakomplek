-- supabase/tests/54_ab06_payment_submission_limits_test.sql
-- AB-06: kiriman bukti bayar hanya untuk bulan bertagihan, bukti wajib,
-- jumlah bulan/nominal dibatasi, maksimal 3 menunggu per rumah, rate limit,
-- dan pemberitahuan bendahara digabung per rumah.
BEGIN;
SELECT plan(11);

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

SELECT pg_temp.as_user('t54_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T54', 'Ketua T54', '0811', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't54_ketua' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('54000000-0000-0000-0000-000000000101', :'cx', 't54_warga', 'Warga T54', '0812', 'warga', TRUE);
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('54000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'Gang 1', 15, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '54000000-0000-0000-0000-000000000001', '54000000-0000-0000-0000-000000000101', 'owner');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('54000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****5678', 'Bendahara', 'Bendahara');
INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('54000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);
INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
SELECT :'cx', '54000000-0000-0000-0000-000000000001', '54000000-0000-0000-0000-000000000401',
       (DATE '2026-09-01' + make_interval(months => g))::date, 'Iuran Keamanan', 150000, 0, 'unpaid'
FROM generate_series(0, 4) AS g;

SELECT pg_temp.as_user('t54_warga');

-- 1. Bulan tanpa tagihan ditolak.
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a001', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2031-01-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a001'))$$,
  'P0001', 'MONTH_NOT_BILLED',
  'AB-06: bulan tanpa tagihan ditolak'
);

-- 2. Campuran bulan bertagihan dan bulan fiktif juga ditolak.
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a002', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01', DATE '2031-01-01'],
      300000, 15, 300015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a002'))$$,
  'P0001', 'MONTH_NOT_BILLED',
  'AB-06: satu bulan fiktif di antara bulan bertagihan tetap ditolak'
);

-- 3. Tanpa bukti ditolak.
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a003', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
      150000, 15, 150015)$$,
  'P0001', 'PROOF_REQUIRED',
  'AB-06: kiriman tanpa foto bukti ditolak'
);

-- 4. Lebih dari 24 bulan ditolak.
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a004', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301',
      ARRAY(SELECT (DATE '2026-09-01' + make_interval(months => g))::date FROM generate_series(0, 24) g),
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a004'))$$,
  'P0001', 'TOO_MANY_MONTHS',
  'AB-06: lebih dari 24 bulan dalam satu kiriman ditolak'
);

-- 5. Nominal di atas 50x tagihan ditolak.
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a005', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
      999999999, 15, 999999999, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a005'))$$,
  'P0001', 'AMOUNT_OUT_OF_RANGE',
  'AB-06: nominal jauh di atas tagihan ditolak'
);

-- 6-8. Tiga kiriman sah diterima; pemberitahuan bendahara hanya satu.
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a006', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a006'))$$,
  'AB-06: kiriman sah pertama diterima'
);
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a007', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-10-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a007'))$$,
  'AB-06: kiriman sah kedua diterima'
);
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a008', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-11-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a008'))$$,
  'AB-06: kiriman sah ketiga diterima'
);
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM notification_outbox
   WHERE complex_id = :'cx' AND payload->>'type' = 'payment_submitted'
     AND payload->>'house_id' = '54000000-0000-0000-0000-000000000001'),
  1,
  'AB-06: tiga kiriman dalam 30 menit hanya menghasilkan satu pemberitahuan bendahara'
);

-- 10. Kiriman ke-4 saat 3 masih menunggu ditolak.
SELECT pg_temp.as_user('t54_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a009', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a009'))$$,
  'P0001', 'TOO_MANY_PENDING',
  'AB-06: bukti ke-4 saat 3 masih menunggu ditolak'
);
RESET ROLE;

-- 11. Rate limit 10 kiriman per jam per akun.
DELETE FROM payments WHERE house_id = '54000000-0000-0000-0000-000000000001';
UPDATE bills SET status = 'unpaid' WHERE house_id = '54000000-0000-0000-0000-000000000001';
UPDATE rpc_rate_limits SET request_count = 10, window_started_at = now()
WHERE bucket_key = 'submit_payment:54000000-0000-0000-0000-000000000101';
SELECT pg_temp.as_user('t54_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '54000000-0000-0000-0000-00000000a010', '54000000-0000-0000-0000-000000000001',
      '54000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
      150000, 15, 150015, pg_temp.proof('54000000-0000-0000-0000-000000000001'::uuid, 'a010'))$$,
  'P0001', 'RATE_LIMITED',
  'AB-06: kiriman ke-11 dalam satu jam ditolak'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
