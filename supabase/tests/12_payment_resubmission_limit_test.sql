-- supabase/tests/12_payment_resubmission_limit_test.sql
-- Behavioral pgTAP tests for CI-01, K-03, and K-04:
-- 1) Rejecting a payment resets pending_verification bills back to unpaid (K-03).
-- 2) After 3 rejected revisions for a month, a 4th submission raises REVISION_LIMIT_REACHED (CI-01).
-- 3) Underpaid approval marks payment 'underpaid' and does not mark Rp150.000 bill paid (K-04).
-- 4) Self-approval (submitted_by = verifier) is forbidden (K-04).

BEGIN;
SELECT plan(6);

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

SELECT pg_temp.as_user('t12_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Anggrek', 'Ketua A', '0811', 100000, 50000) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't12_ketua' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('12000000-0000-0000-0000-000000000101', :'cx', 't12_warga', 'Warga A1', '0812', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('12000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'Gang 1', 15, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '12000000-0000-0000-0000-000000000001', '12000000-0000-0000-0000-000000000101', 'owner');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('12000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****5678', 'Bendahara A', 'Bendahara');

INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('12000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);

INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  ('12000000-0000-0000-0000-000000000501', :'cx', '12000000-0000-0000-0000-000000000001', '12000000-0000-0000-0000-000000000401', DATE '2026-12-01', 'Iuran Keamanan', 150000, 0, 'unpaid'),
  ('12000000-0000-0000-0000-000000000502', :'cx', '12000000-0000-0000-0000-000000000001', '12000000-0000-0000-0000-000000000401', DATE '2027-01-01', 'Iuran Keamanan', 150000, 0, 'unpaid');

-- 1-3: 3 cycles of submit + reject on 2026-12-01 -> bill returns to unpaid each time.
SELECT pg_temp.as_user('t12_warga');
SELECT (submit_payment_idempotent(
  '12000000-0000-0000-0000-00000000a001', '12000000-0000-0000-0000-000000000001',
  '12000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
  150000, 15, 150015, pg_temp.proof('12000000-0000-0000-0000-000000000001'::uuid, 'pa001')
)->>'payment_id')::uuid AS p1 \gset
RESET ROLE;
-- Panggilan internal (service role/job) tanpa sesi pengguna.
SELECT set_config('request.jwt.claims', '{}', TRUE);

SELECT ok(
  (SELECT success FROM verify_payment_atomic(:'p1', :'ketua_uid', FALSE, 'Kurang jelas #1')),
  'ketua dapat menolak pembayaran pertama'
);

SELECT is(
  (SELECT status FROM bills WHERE id = '12000000-0000-0000-0000-000000000501'),
  'unpaid',
  'K-03: tagihan yang ditolak kembali berstatus unpaid agar bisa dibayar ulang'
);

-- Rejections #2 and #3
SELECT pg_temp.as_user('t12_warga');
SELECT (submit_payment_idempotent(
  '12000000-0000-0000-0000-00000000a002', '12000000-0000-0000-0000-000000000001',
  '12000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
  150000, 15, 150015, pg_temp.proof('12000000-0000-0000-0000-000000000001'::uuid, 'pa002')
)->>'payment_id')::uuid AS p2 \gset
RESET ROLE;
-- Panggilan internal (service role/job) tanpa sesi pengguna.
SELECT set_config('request.jwt.claims', '{}', TRUE);
SELECT verify_payment_atomic(:'p2', :'ketua_uid', FALSE, 'Kurang jelas #2');

SELECT pg_temp.as_user('t12_warga');
SELECT (submit_payment_idempotent(
  '12000000-0000-0000-0000-00000000a003', '12000000-0000-0000-0000-000000000001',
  '12000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
  150000, 15, 150015, pg_temp.proof('12000000-0000-0000-0000-000000000001'::uuid, 'pa003')
)->>'payment_id')::uuid AS p3 \gset
RESET ROLE;
-- Panggilan internal (service role/job) tanpa sesi pengguna.
SELECT set_config('request.jwt.claims', '{}', TRUE);
SELECT verify_payment_atomic(:'p3', :'ketua_uid', FALSE, 'Kurang jelas #3');

-- 4th submission on 2026-12-01 must throw REVISION_LIMIT_REACHED.
SELECT pg_temp.as_user('t12_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '12000000-0000-0000-0000-00000000a004', '12000000-0000-0000-0000-000000000001',
      '12000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      150000, 15, 150015, pg_temp.proof('12000000-0000-0000-0000-000000000001'::uuid, 'pa004')
)$$,
  'P0001', 'REVISION_LIMIT_REACHED',
  'CI-01: kiriman ke-4 setelah 3x ditolak ditolak REVISION_LIMIT_REACHED'
);

-- K-04: Underpaid Rp1 on 2027-01-01 -> payment marked underpaid, bill NOT paid; self-approval rejected.
SELECT (submit_payment_idempotent(
  '12000000-0000-0000-0000-00000000a005', '12000000-0000-0000-0000-000000000001',
  '12000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
  1, 0, 1, pg_temp.proof('12000000-0000-0000-0000-000000000001'::uuid, 'pa005')
)->>'payment_id')::uuid AS p_under \gset
RESET ROLE;
-- Panggilan internal (service role/job) tanpa sesi pengguna.
SELECT set_config('request.jwt.claims', '{}', TRUE);

SELECT is(
  (SELECT success FROM verify_payment_atomic(:'p_under', '12000000-0000-0000-0000-000000000101', TRUE)),
  FALSE,
  'K-04: pengirim tidak bisa menyetujui pembayarannya sendiri'
);

SELECT verify_payment_atomic(:'p_under', :'ketua_uid', TRUE);
SELECT is(
  (SELECT status FROM payments WHERE id = :'p_under'),
  'underpaid',
  'K-04: transfer kurang bayar tercatat sebagai underpaid'
);
SELECT is(
  (SELECT status FROM bills WHERE id = '12000000-0000-0000-0000-000000000502'),
  'unpaid',
  'K-04: tagihan Rp150.000 tidak menjadi paid saat transfer hanya Rp1'
);

SELECT * FROM finish();
ROLLBACK;
