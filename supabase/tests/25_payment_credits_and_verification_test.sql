-- supabase/tests/25_payment_credits_and_verification_test.sql
-- KA-03: Verify all four payment scenarios (exact, overpaid -> house_credits,
-- underpaid -> partial allocation staying 'unpaid', zero-expected ->
-- NOTHING_TO_PAY + explicit credit_overpayment_without_bill), double-verify
-- idempotency, and FIFO credit consumption when generating new monthly bills.

BEGIN;
SELECT plan(19);

-- Bulan depan dan dua bulan sesudahnya, supaya tes tetap benar di tahun apa pun.
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS bln1,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '2 months')::date AS bln2,
       (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '3 months')::date AS bln3 \gset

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

-- Setup complex, ketua, 2 residents (exact/overpay & underpay), bank account, and fee component.
SELECT pg_temp.as_user('t25_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Kredit', 'Ketua K', '0812111111', 100000, 0) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't25_ketua' \gset
SELECT id AS comp_sec FROM fee_components WHERE complex_id = :'cx' AND lower(name) LIKE '%keamanan%' LIMIT 1 \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('25000000-0000-0000-0000-000000000101', :'cx', 't25_warga1', 'Warga Satu', '0812111112', 'warga', TRUE),
  ('25000000-0000-0000-0000-000000000102', :'cx', 't25_warga2', 'Warga Dua', '0812111113', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('25000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied'),
  ('25000000-0000-0000-0000-000000000002', :'cx', 'A', '2', 'A', 2, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '25000000-0000-0000-0000-000000000001', '25000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '25000000-0000-0000-0000-000000000002', '25000000-0000-0000-0000-000000000102', 'owner');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('25000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****1', 'Ketua K', 'Ketua');

-- Create Jan 2027 bills for both houses (Rp100.000 each).
INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  ('25000000-0000-0000-0000-000000000501', :'cx', '25000000-0000-0000-0000-000000000001', :'comp_sec', :'bln1'::date, 'Iuran Keamanan', 100000, 0, 'unpaid'),
  ('25000000-0000-0000-0000-000000000502', :'cx', '25000000-0000-0000-0000-000000000002', :'comp_sec', :'bln1'::date, 'Iuran Keamanan', 100000, 0, 'unpaid');

-- ---------------------------------------------------------------------------
-- Scenario 1: Exact payment (Rp100.000 + unique 1 = Rp100.001) on House 2
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t25_warga2');
SELECT (submit_payment_idempotent(
  '25000000-0000-0000-0000-00000000a001', '25000000-0000-0000-0000-000000000002',
  '25000000-0000-0000-0000-000000000301', ARRAY[:'bln1'::date],
  100000, 1, 100001, pg_temp.proof('25000000-0000-0000-0000-000000000002'::uuid, 'pa001')
)->>'payment_id')::uuid AS p_exact \gset
RESET ROLE;

SELECT pg_temp.as_user('t25_ketua');
SELECT verify_payment_idempotent(:'p_exact', TRUE, NULL, '25000000-0000-0000-0000-00000000b001') AS r_exact \gset
-- Verify idempotency (second call with same op id AND second call with new op id)
SELECT verify_payment_idempotent(:'p_exact', TRUE, NULL, '25000000-0000-0000-0000-00000000b001');
SELECT is(
  (verify_payment_idempotent(:'p_exact', TRUE, NULL, '25000000-0000-0000-0000-00000000b002')->>'success')::boolean,
  FALSE,
  'KA-03: verifikasi ulang pembayaran yang sudah approved tidak menggandakan transaksi'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM bills WHERE id = '25000000-0000-0000-0000-000000000502'),
  'paid',
  'KA-03: pembayaran pas melunasi tagihan'
);
SELECT is(
  (SELECT count(*)::int FROM transactions WHERE complex_id = :'cx'),
  1,
  'KA-03: hanya 1 transaksi kas tercatat untuk pembayaran pas meski diverifikasi dua kali'
);
SELECT is(
  (SELECT COALESCE(SUM(remaining_idr), 0)::bigint FROM house_credits WHERE house_id = '25000000-0000-0000-0000-000000000002'),
  0::bigint,
  'KA-03: pembayaran pas tidak membuat saldo kredit'
);

-- ---------------------------------------------------------------------------
-- Scenario 2: Overpayment (Rp250.000 + unique 2 = Rp250.002 for Rp100.000 bill) on House 1
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t25_warga1');
SELECT (submit_payment_idempotent(
  '25000000-0000-0000-0000-00000000a002', '25000000-0000-0000-0000-000000000001',
  '25000000-0000-0000-0000-000000000301', ARRAY[:'bln1'::date],
  250000, 2, 250002, pg_temp.proof('25000000-0000-0000-0000-000000000001'::uuid, 'pa002')
)->>'payment_id')::uuid AS p_over \gset
RESET ROLE;

SELECT pg_temp.as_user('t25_ketua');
SELECT is(
  (verify_payment_idempotent(:'p_over', TRUE, NULL, '25000000-0000-0000-0000-00000000b003')->>'success')::boolean,
  TRUE,
  'KA-03: pembayaran berlebih berhasil disetujui'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM bills WHERE id = '25000000-0000-0000-0000-000000000501'),
  'paid',
  'KA-03: tagihan Rp100.000 lunas oleh pembayaran berlebih'
);
SELECT is(
  (SELECT remaining_idr FROM house_credits WHERE source_payment_id = :'p_over'),
  150000::bigint,
  'KA-03: kelebihan Rp150.000 masuk ke house_credits'
);

-- Next month (2027-02-01, Rp100.000) generated via job_generate_monthly_bills consumes Rp100.000 credit -> bill auto-paid, Rp50.000 remains!
SELECT job_generate_monthly_bills(:'bln2'::date);
SELECT is(
  (SELECT status FROM bills WHERE house_id = '25000000-0000-0000-0000-000000000001' AND billing_month = :'bln2'::date AND component_id = :'comp_sec'),
  'paid',
  'KA-03: tagihan bulan berikutnya otomatis lunas memakai saldo house_credits'
);
SELECT is(
  (SELECT remaining_idr FROM house_credits WHERE source_payment_id = :'p_over'),
  50000::bigint,
  'KA-03: sisa saldo kredit berkurang dari Rp150.000 menjadi Rp50.000'
);

-- Month after (2027-03-01, Rp100.000) generated via issue_house_bills_single_month consumes remaining Rp50.000 -> unpaid with paid_amount_idr = 50000!
SELECT issue_house_bills_single_month('25000000-0000-0000-0000-000000000001', :'bln3'::date);
SELECT is(
  (SELECT paid_amount_idr FROM bills WHERE house_id = '25000000-0000-0000-0000-000000000001' AND billing_month = :'bln3'::date AND component_id = :'comp_sec'),
  50000::bigint,
  'KA-03: sisa saldo kredit Rp50.000 memotong tagihan Maret menjadi paid_amount_idr=50000'
);
SELECT is(
  (SELECT status FROM bills WHERE house_id = '25000000-0000-0000-0000-000000000001' AND billing_month = :'bln3'::date AND component_id = :'comp_sec'),
  'unpaid',
  'KA-03: tagihan yang baru terpotong sebagian tetap berstatus unpaid'
);

-- ---------------------------------------------------------------------------
-- Scenario 3: Underpayment (Rp20.000 for remaining Rp50.000 bill on 2027-03-01)
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t25_warga1');
SELECT (submit_payment_idempotent(
  '25000000-0000-0000-0000-00000000a003', '25000000-0000-0000-0000-000000000001',
  '25000000-0000-0000-0000-000000000301', ARRAY[:'bln3'::date],
  20000, 0, 20000, pg_temp.proof('25000000-0000-0000-0000-000000000001'::uuid, 'pa003')
)->>'payment_id')::uuid AS p_under \gset
RESET ROLE;

SELECT pg_temp.as_user('t25_ketua');
SELECT verify_payment_idempotent(:'p_under', TRUE, NULL, '25000000-0000-0000-0000-00000000b004');
RESET ROLE;

SELECT is(
  (SELECT status FROM payments WHERE id = :'p_under'),
  'underpaid',
  'KA-03: kurang bayar menandai payment sebagai underpaid'
);
SELECT is(
  (SELECT paid_amount_idr FROM bills WHERE house_id = '25000000-0000-0000-0000-000000000001' AND billing_month = :'bln3'::date AND component_id = :'comp_sec'),
  70000::bigint,
  'KA-03: kurang bayar menambah paid_amount_idr dari 50.000 menjadi 70.000'
);
SELECT is(
  (SELECT status FROM bills WHERE house_id = '25000000-0000-0000-0000-000000000001' AND billing_month = :'bln3'::date AND component_id = :'comp_sec'),
  'unpaid',
  'KA-03: tagihan kurang bayar tetap unpaid hingga lunas penuh'
);

-- ---------------------------------------------------------------------------
-- Scenario 4: Zero expected total -> NOTHING_TO_PAY on verify, then explicit credit_overpayment_without_bill
-- ---------------------------------------------------------------------------
INSERT INTO payments (
  id, complex_id, house_id, submitted_by, bank_account_id, billing_months,
  base_amount_idr, unique_code_idr, total_transfer_idr, status
) VALUES (
  '25000000-0000-0000-0000-00000000c001', :'cx', '25000000-0000-0000-0000-000000000002',
  '25000000-0000-0000-0000-000000000102', '25000000-0000-0000-0000-000000000301',
  ARRAY[:'bln1'::date], 100000, 2, 100002, 'pending'
);

SELECT pg_temp.as_user('t25_ketua');
SELECT verify_payment_idempotent('25000000-0000-0000-0000-00000000c001', TRUE, NULL, '25000000-0000-0000-0000-00000000b005') AS r_zero \gset
SELECT is(
  (:'r_zero'::jsonb ->> 'success')::boolean,
  FALSE,
  'KA-03: verifikasi normal ditolak ketika tagihan sudah Rp0'
);
SELECT ok(
  (:'r_zero'::jsonb ->> 'message') LIKE 'NOTHING_TO_PAY%',
  'KA-03: pesan penolakan memuat kode NOTHING_TO_PAY'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM payments WHERE id = '25000000-0000-0000-0000-00000000c001'),
  'pending',
  'KA-03: pembayaran NOTHING_TO_PAY tetap pending (tidak mencatat kas fiktif)'
);

-- Committee explicitly chooses to store it as house credit.
SELECT pg_temp.as_user('t25_ketua');
SELECT is(
  (credit_overpayment_without_bill('25000000-0000-0000-0000-00000000c001', '25000000-0000-0000-0000-00000000b006') ->> 'credit_amount_idr')::bigint,
  100000::bigint,
  'KA-03: credit_overpayment_without_bill menyimpan saldo kredit rumah Rp100.000'
);
RESET ROLE;

SELECT pg_temp.as_user('t25_ketua');
SELECT is(
  (SELECT balance_idr FROM get_account_balances() WHERE bank_account_id = '25000000-0000-0000-0000-000000000301'),
  (100001 + 250002 + 20000 + 100002)::bigint,
  'KA-03: total saldo kas sama persis dengan uang riil yang masuk (470.025)'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
