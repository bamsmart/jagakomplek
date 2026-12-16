-- supabase/tests/56_ab08_revision_limit_and_overpayment_test.sql
-- AB-08: batas perbaikan bukti per pengirim, pengurus bisa membuka batas,
-- dan kelebihan transfer besar baru jadi saldo setelah pengurus kedua setuju.
BEGIN;
SELECT plan(13);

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

-- Kirim bukti untuk rumah A bulan September 2026.
CREATE OR REPLACE FUNCTION pg_temp.submit(p_op TEXT, p_house UUID, p_total BIGINT DEFAULT 150015)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
  v_code INTEGER;
BEGIN
  SELECT unique_code INTO v_code FROM public.houses WHERE id = p_house;
  RETURN (public.submit_payment_idempotent(
    p_op::uuid, p_house, '56000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-09-01'],
    p_total - v_code, v_code, p_total, pg_temp.proof(p_house, right(p_op, 4))
  )->>'payment_id')::uuid;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.submit(TEXT, UUID, BIGINT) TO PUBLIC;

SELECT pg_temp.as_user('t56_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T56', 'Ketua T56', '0811', 100000, 50000) \gset
RESET ROLE;
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't56_ketua' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('56000000-0000-0000-0000-000000000101', :'cx', 't56_pemilik', 'Pemilik A', '0812', 'warga', TRUE),
  ('56000000-0000-0000-0000-000000000102', :'cx', 't56_penyewa', 'Penyewa A', '0813', 'warga', TRUE),
  ('56000000-0000-0000-0000-000000000103', :'cx', 't56_wargab', 'Warga B', '0814', 'warga', TRUE),
  ('56000000-0000-0000-0000-000000000104', :'cx', 't56_bendahara', 'Bendahara T56', '0815', 'warga', TRUE);
INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '56000000-0000-0000-0000-000000000104', r.id, CURRENT_DATE
FROM committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('56000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'Gang 1', 15, 'occupied'),
  ('56000000-0000-0000-0000-000000000002', :'cx', 'B', '2', 'Gang 1', 16, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '56000000-0000-0000-0000-000000000001', '56000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '56000000-0000-0000-0000-000000000001', '56000000-0000-0000-0000-000000000102', 'tenant'),
  (:'cx', '56000000-0000-0000-0000-000000000002', '56000000-0000-0000-0000-000000000103', 'owner');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('56000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****5678', 'Bendahara', 'Bendahara');
INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('56000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);
INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  (:'cx', '56000000-0000-0000-0000-000000000001', '56000000-0000-0000-0000-000000000401', DATE '2026-09-01', 'Iuran Keamanan', 150000, 0, 'unpaid'),
  (:'cx', '56000000-0000-0000-0000-000000000002', '56000000-0000-0000-0000-000000000401', DATE '2026-09-01', 'Iuran Keamanan', 150000, 0, 'unpaid');

-- Penyewa mengirim 3 bukti sampah dan semuanya ditolak ketua.
DO $$
DECLARE
  v_pid UUID;
  i INTEGER;
BEGIN
  FOR i IN 1..3 LOOP
    PERFORM pg_temp.as_user('t56_penyewa');
    v_pid := pg_temp.submit('56000000-0000-0000-0000-00000000a00' || i, '56000000-0000-0000-0000-000000000001');
    RESET ROLE;
    PERFORM pg_temp.as_user('t56_ketua');
    PERFORM public.verify_payment_idempotent(v_pid, FALSE, 'Bukan bukti transfer');
    RESET ROLE;
  END LOOP;
END;
$$;

-- 1. Penyewa terkena batas.
SELECT pg_temp.as_user('t56_penyewa');
SELECT throws_ok(
  $$SELECT pg_temp.submit('56000000-0000-0000-0000-00000000a004', '56000000-0000-0000-0000-000000000001')$$,
  'P0001', 'REVISION_LIMIT_REACHED',
  'AB-08: pengirim yang sudah 3x ditolak terkena batas'
);
-- 2. Penyewa bisa meminta pengurus membuka batas.
SELECT is(
  (request_payment_revision_reset('56000000-0000-0000-0000-000000000001', DATE '2026-09-01')->>'requested')::boolean,
  TRUE,
  'AB-08: warga bisa meminta batas dibuka'
);
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM app.finance_approvals WHERE complex_id = :'cx' AND kind = 'revision_reset' AND status = 'pending'),
  1,
  'AB-08: permintaan buka batas masuk daftar persetujuan pengurus'
);

-- 4. Pemilik rumah tetap bisa mengirim bukti.
SELECT pg_temp.as_user('t56_pemilik');
SELECT lives_ok(
  $$SELECT pg_temp.submit('56000000-0000-0000-0000-00000000a005', '56000000-0000-0000-0000-000000000001')$$,
  'AB-08: pemilik rumah tidak ikut terkunci oleh penolakan bukti penyewa'
);
RESET ROLE;
SELECT id AS owner_pay FROM payments WHERE house_id = '56000000-0000-0000-0000-000000000001' AND status = 'pending' \gset
SELECT pg_temp.as_user('t56_ketua');
SELECT is((verify_payment_idempotent(:'owner_pay', FALSE, 'Nominal beda')->>'success')::boolean, TRUE,
  'ketua menolak bukti pemilik');
RESET ROLE;

-- 6. Warga biasa tidak bisa membuka batas sendiri.
SELECT pg_temp.as_user('t56_penyewa');
SELECT throws_ok(
  $$SELECT reset_payment_revision_limit('56000000-0000-0000-0000-000000000001', DATE '2026-09-01')$$,
  'P0001', 'FORBIDDEN',
  'AB-08: warga tidak bisa membuka batas sendiri'
);
RESET ROLE;

-- 7-8. Pengurus membuka batas; tercatat di audit; penyewa bisa kirim lagi.
SELECT pg_temp.as_user('t56_bendahara');
SELECT is(reset_payment_revision_limit('56000000-0000-0000-0000-000000000001', DATE '2026-09-01'), 4,
  'AB-08: pengurus membuka batas untuk 4 bukti yang ditolak');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM audit_logs WHERE complex_id = :'cx' AND action LIKE 'Buka batas perbaikan bukti%'),
  'AB-08: pembukaan batas tercatat di audit');
SELECT pg_temp.as_user('t56_penyewa');
SELECT lives_ok(
  $$SELECT pg_temp.submit('56000000-0000-0000-0000-00000000a006', '56000000-0000-0000-0000-000000000001')$$,
  'AB-08: setelah dibuka pengurus, penyewa bisa mengirim lagi'
);
RESET ROLE;

-- 10-13. Kelebihan Rp4,85 juta tidak langsung jadi saldo rumah.
SELECT pg_temp.as_user('t56_wargab');
SELECT pg_temp.submit('56000000-0000-0000-0000-00000000b001', '56000000-0000-0000-0000-000000000002', 5000016) AS big_pay \gset
RESET ROLE;
SELECT pg_temp.as_user('t56_ketua');
SELECT is((verify_payment_idempotent(:'big_pay', TRUE)->>'success')::boolean, TRUE,
  'ketua menerima pembayaran dengan kelebihan besar');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM house_credits WHERE source_payment_id = :'big_pay'), 0,
  'AB-08: kelebihan besar belum jadi saldo rumah sebelum pengurus kedua setuju');
SELECT id AS credit_req FROM app.finance_approvals
WHERE complex_id = :'cx' AND kind = 'overpayment_credit' AND target_key = :'big_pay' \gset
SELECT pg_temp.as_user('t56_bendahara');
SELECT is((decide_finance_approval(:'credit_req', TRUE)->>'approved')::boolean, TRUE,
  'bendahara menyetujui kelebihan bayar');
RESET ROLE;
SELECT is((SELECT amount_idr FROM house_credits WHERE source_payment_id = :'big_pay'), 4850000::bigint,
  'AB-08: setelah disetujui pengurus kedua, kelebihan jadi saldo rumah');

SELECT * FROM finish();
ROLLBACK;
