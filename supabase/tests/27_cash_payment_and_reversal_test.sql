-- supabase/tests/27_cash_payment_and_reversal_test.sql
-- KA-05: Idempotent `record_cash_payment` with explicit nominal/date/receiver/notes,
-- partial cash payment, surplus -> house_credits, 24h `reverse_cash_payment`
-- restoring bills & cash balance, and rejection after 24h.

BEGIN;
SELECT plan(14);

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

SELECT pg_temp.as_user('t27_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Tunai', 'Ketua T', '0812333111', 100000, 0) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't27_ketua' \gset
SELECT id AS comp_sec FROM fee_components WHERE complex_id = :'cx' AND lower(name) LIKE '%keamanan%' LIMIT 1 \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('27000000-0000-0000-0000-000000000101', :'cx', 't27_warga', 'Warga Tunai', '0812333112', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('27000000-0000-0000-0000-000000000001', :'cx', 'A', '12', 'A', 12, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '27000000-0000-0000-0000-000000000001', '27000000-0000-0000-0000-000000000101', 'owner');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register)
VALUES ('27000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'Kas Tunai', '-', 'Bendahara T', 'Bendahara', TRUE);

INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  ('27000000-0000-0000-0000-000000000501', :'cx', '27000000-0000-0000-0000-000000000001', :'comp_sec', DATE '2027-01-01', 'Iuran Keamanan', 150000, 0, 'unpaid'),
  ('27000000-0000-0000-0000-000000000502', :'cx', '27000000-0000-0000-0000-000000000001', :'comp_sec', DATE '2027-02-01', 'Iuran Keamanan', 150000, 0, 'unpaid');

-- 1–2. Resident is forbidden; future date is rejected.
SELECT pg_temp.as_user('t27_warga');
SELECT throws_ok(
  $$SELECT record_cash_payment('27000000-0000-0000-0000-000000000001', DATE '2027-01-01')$$,
  'P0001', 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat bayar tunai.',
  'KA-05: warga ditolak mencatat bayar tunai'
);
RESET ROLE;

SELECT pg_temp.as_user('t27_ketua');
SELECT throws_ok(
  $$SELECT record_cash_payment(
    '27000000-0000-0000-0000-000000000001', DATE '2027-01-01', 150000,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 5), 'Pak Budi', 'Titip di pos',
    '27000000-0000-0000-0000-00000000a001'
  )$$,
  'P0001', 'INVALID_DATE: Tanggal terima bayar tunai tidak boleh di masa depan.',
  'KA-05: tanggal terima di masa depan ditolak'
);

-- 3–5. Idempotent partial cash payment Rp100.000 of Rp150.000 bill.
SELECT record_cash_payment(
  '27000000-0000-0000-0000-000000000001', DATE '2027-01-01', 100000,
  (NOW() AT TIME ZONE 'Asia/Jakarta')::date, 'Bendahara T', 'Cicilan pertama',
  '27000000-0000-0000-0000-00000000a002'
) AS pay_partial \gset

SELECT is(
  record_cash_payment(
    '27000000-0000-0000-0000-000000000001', DATE '2027-01-01', 100000,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::date, 'Bendahara T', 'Cicilan pertama',
    '27000000-0000-0000-0000-00000000a002'
  ),
  :'pay_partial'::uuid,
  'KA-05: record_cash_payment idempoten dengan client_operation_id yang sama'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM bills WHERE id = '27000000-0000-0000-0000-000000000501'),
  'unpaid',
  'KA-05: bayar tunai sebagian Rp100.000 menyisakan tagihan unpaid'
);
SELECT is(
  (SELECT paid_amount_idr FROM bills WHERE id = '27000000-0000-0000-0000-000000000501'),
  100000::bigint,
  'KA-05: paid_amount_idr naik menjadi 100.000'
);

-- 6–10. Reverse partial cash payment within 24h -> bill back to 0/unpaid, balance back to 0, audit log written.
SELECT pg_temp.as_user('t27_ketua');
SELECT is(
  (reverse_cash_payment(:'pay_partial', 'Salah pilih rumah', '27000000-0000-0000-0000-00000000b001')->>'status'),
  'reversed',
  'KA-05: reverse_cash_payment dalam 24 jam menandai payment reversed'
);
-- Idempotent reversal call
SELECT is(
  (reverse_cash_payment(:'pay_partial', 'Salah pilih rumah', '27000000-0000-0000-0000-00000000b001')->>'reversed_amount_idr')::bigint,
  100000::bigint,
  'KA-05: reverse_cash_payment idempoten dengan client_operation_id yang sama'
);
SELECT is(
  (SELECT balance_idr FROM get_account_balances() WHERE bank_account_id = '27000000-0000-0000-0000-000000000301'),
  0::bigint,
  'KA-05: saldo kas kembali Rp0 setelah transaksi pembalik'
);
RESET ROLE;

SELECT is(
  (SELECT paid_amount_idr FROM bills WHERE id = '27000000-0000-0000-0000-000000000501'),
  0::bigint,
  'KA-05: paid_amount_idr tagihan kembali ke Rp0 setelah pembatalan'
);
SELECT is(
  (SELECT count(*)::int FROM audit_logs WHERE complex_id = :'cx' AND target_id = :'pay_partial' AND action = 'Batalkan pencatatan bayar tunai'),
  1,
  'KA-05: pembatalan tercatat di audit_logs'
);

-- 11–12. Overpay cash Rp200.000 for Rp150.000 Feb bill -> bill paid + Rp50.000 house_credits.
SELECT pg_temp.as_user('t27_ketua');
SELECT record_cash_payment(
  '27000000-0000-0000-0000-000000000001', DATE '2027-02-01', 200000,
  (NOW() AT TIME ZONE 'Asia/Jakarta')::date, 'Ketua T', 'Bayar lebih',
  '27000000-0000-0000-0000-00000000a003'
) AS pay_over \gset
RESET ROLE;

SELECT is(
  (SELECT status FROM bills WHERE id = '27000000-0000-0000-0000-000000000502'),
  'paid',
  'KA-05: pembayaran tunai lebih melunasi tagihan'
);
SELECT is(
  (SELECT amount_idr - remaining_idr FROM house_credits WHERE source_payment_id = :'pay_over'),
  50000::bigint,
  'KA-05: kelebihan bayar tunai Rp50.000 jadi saldo rumah dan langsung memotong sisa tagihan Januari'
);

-- 13–14. After 24 hours, reversal is rejected.
UPDATE payments SET created_at = NOW() - INTERVAL '25 hours' WHERE id = :'pay_over';

SELECT pg_temp.as_user('t27_ketua');
SELECT throws_ok(
  format($$SELECT reverse_cash_payment('%s', 'Telat batalkan', '27000000-0000-0000-0000-00000000b002')$$, :'pay_over'),
  'P0001', 'REVERSAL_WINDOW_EXPIRED: Pembatalan pencatatan tunai hanya diperbolehkan dalam 24 jam setelah dicatat.',
  'KA-05: pembatalan lewat dari 24 jam ditolak'
);
SELECT is(
  (SELECT status FROM payments WHERE id = :'pay_over'),
  'approved',
  'KA-05: status pembayaran tetap approved saat pembatalan ditolak'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
