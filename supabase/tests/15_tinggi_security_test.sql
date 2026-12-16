-- supabase/tests/15_tinggi_security_test.sql
-- Behavioral pgTAP tests for T-01, T-02, and T-03.

BEGIN;
SELECT plan(8);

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

SELECT pg_temp.as_user('t15_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Mawar', 'Ketua M', '0811', 100000, 50000) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't15_ketua' \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('15000000-0000-0000-0000-000000000101', :'cx', 't15_warga_a', 'Warga A', '0812', 'warga', TRUE),
  ('15000000-0000-0000-0000-000000000102', :'cx', 't15_warga_b', 'Warga B', '0813', 'warga', TRUE),
  ('15000000-0000-0000-0000-000000000103', :'cx', 't15_guard1', 'Satpam M', '0814', 'satpam', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('15000000-0000-0000-0000-000000000001', :'cx', 'M', '1', 'Gang 1', 11, 'occupied'),
  ('15000000-0000-0000-0000-000000000002', :'cx', 'M', '2', 'Gang 1', 12, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '15000000-0000-0000-0000-000000000001', '15000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '15000000-0000-0000-0000-000000000002', '15000000-0000-0000-0000-000000000102', 'owner');

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('15000000-0000-0000-0000-000000000201', :'cx', '15000000-0000-0000-0000-000000000103', 'permanent', 'personal', 'h1', DATE '2026-01-01');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register)
VALUES ('15000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'Kas Tunai', '-', 'Bendahara', 'Bendahara', TRUE);

INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('15000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);

INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  ('15000000-0000-0000-0000-000000000501', :'cx', '15000000-0000-0000-0000-000000000001', '15000000-0000-0000-0000-000000000401', DATE '2026-12-01', 'Iuran Keamanan', 100000, 0, 'unpaid'),
  ('15000000-0000-0000-0000-000000000502', :'cx', '15000000-0000-0000-0000-000000000002', '15000000-0000-0000-0000-000000000401', DATE '2026-12-01', 'Iuran Keamanan', 100000, 0, 'unpaid');

-- T-01: Warga A submits pending transfer, then Ketua records cash payment -> pending transfer superseded (rejected), only 1 income tx.
SELECT pg_temp.as_user('t15_warga_a');
SELECT (submit_payment_idempotent(
  '15000000-0000-0000-0000-00000000a001', '15000000-0000-0000-0000-000000000001',
  '15000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
  100000, 11, 100011, pg_temp.proof('15000000-0000-0000-0000-000000000001'::uuid, 'pa001')
)->>'payment_id')::uuid AS pending_pay \gset
RESET ROLE;

SELECT pg_temp.as_user('t15_ketua');
SELECT record_cash_payment('15000000-0000-0000-0000-000000000001', DATE '2026-12-01');
SELECT lives_ok(
  $$SELECT record_cash_payment('15000000-0000-0000-0000-000000000002', DATE '2026-12-01')$$,
  'T-01: dua pembayaran tunai di detik sama tidak bentrok receipt_number'
);
RESET ROLE;

SELECT is((SELECT status FROM payments WHERE id = :'pending_pay'), 'rejected', 'T-01: transfer pending otomatis dibatalkan saat bayar tunai');
SELECT is((SELECT count(*) FROM transactions WHERE complex_id = :'cx' AND tx_type = 'income'), 2::bigint, 'T-01: tidak ada pemasukan ganda untuk rumah A');

-- T-02: Anonymous complaint hides changed_by in complaint_history & neighbor cannot exhaust quota.
SELECT pg_temp.as_user('t15_warga_a');
SELECT (submit_complaint('15000000-0000-0000-0000-000000000001', 'keamanan', 'Lampu jalan mati sejak kemarin malam', TRUE)->>'complaint_id')::uuid AS comp_a \gset
RESET ROLE;

SELECT is(
  (SELECT changed_by FROM complaint_history WHERE complaint_id = :'comp_a' LIMIT 1),
  NULL::uuid,
  'T-02: complaint_history.changed_by NULL untuk aduan anonim'
);

SELECT pg_temp.as_user('t15_warga_b');
SELECT throws_ok(
  $$SELECT submit_complaint('15000000-0000-0000-0000-000000000001', 'keamanan', 'Warga B tidak boleh melapor atas rumah A', TRUE)$$,
  'P0001', 'HOUSE_ACCESS_DENIED',
  'T-02: warga B tidak bisa mengirim aduan memakai rumah A'
);

-- T-03: Warga B cannot call guard/logbook/house-watch or neighbor guest RPCs.
RESET ROLE;
INSERT INTO guest_visits (id, complex_id, target_house_id, guest_name, status, expires_at)
VALUES ('15000000-0000-0000-0000-000000000601', :'cx', '15000000-0000-0000-0000-000000000001', 'Tamu A', 'pending_resident', NOW() + INTERVAL '30 minutes');

SELECT pg_temp.as_user('t15_warga_b');

SELECT throws_ok(
  $$SELECT allow_guest_visit('15000000-0000-0000-0000-000000000601')$$,
  'P0001', 'FORBIDDEN: Tidak berhak mengizinkan tamu untuk rumah ini.',
  'T-03: warga B dilarang mengizinkan tamu untuk rumah A'
);
SELECT throws_ok(
  $$SELECT mark_entrusted_checked('15000000-0000-0000-0000-000000000001', 'Cek palsu')$$,
  'P0001', 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mencatat cek rumah kosong.',
  'T-03: warga biasa dilarang memanggil mark_entrusted_checked'
);
SELECT throws_ok(
  $$SELECT create_logbook_entry('15000000-0000-0000-0000-000000000201', 'Logbook palsu', '')$$,
  'P0001', 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mengisi logbook pos.',
  'T-03: warga biasa dilarang mengisi logbook pos'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
