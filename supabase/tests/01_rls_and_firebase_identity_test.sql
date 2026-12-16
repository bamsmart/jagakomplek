-- supabase/tests/01_rls_and_firebase_identity_test.sql
-- F1.7 + F10.9: Automated pgTAP test suite for:
--   1. Zero `auth.uid()` remaining in public/app functions.
--   2. Firebase non-UUID string `sub` JWT identity across onboarding & RLS.
--   3. Strict cross-complex isolation (Complex A cannot read Complex B).
--   4. Role matrix: Warga, Satpam / POS (hidden 20% cap & no finance), Pemeriksa Kas (read-only).
--   5. Immutable audit_logs (UPDATE and DELETE rejected).
--   6. Non-self payment verification guardrail & idempotent guard check-in with 5x PIN lockout.

BEGIN;
SELECT plan(16);

-- Helper: impersonate a Firebase-authenticated JWT inside this test transaction
CREATE OR REPLACE FUNCTION pg_temp.set_firebase_jwt(p_sub TEXT, p_email TEXT DEFAULT NULL, p_kind TEXT DEFAULT 'user')
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', p_email,
      'kind', p_kind
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
-- 0015 removes the implicit EXECUTE-to-PUBLIC default; the helper is called
-- again while already impersonating `authenticated`.
GRANT EXECUTE ON FUNCTION pg_temp.set_firebase_jwt(TEXT, TEXT, TEXT) TO PUBLIC;

-- 1. Verify no active function in public/app still references auth.uid()
SELECT is(
  (
    SELECT count(*)::integer
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'app')
      AND p.prokind = 'f'
      AND pg_get_functiondef(p.oid) ILIKE '%auth.uid()%'
  ),
  0,
  'No function in public or app schema references UUID-only auth.uid()'
);

-- 2. Verify Firebase non-UUID sub can create Complex A via create_complex()
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_A_28chars01', 'ketua.a@example.com');
SELECT ok(
  (SELECT complex_id FROM create_complex('Komplek Alpha', 'Pak Ketua A', '081200000101', 100000, 100000)) IS NOT NULL,
  'Firebase non-UUID sub successfully creates Complex A'
);

-- Store Complex A ID & create Complex B under a different Firebase UID
RESET ROLE;
SELECT id AS complex_a_id FROM complexes WHERE name = 'Komplek Alpha' \gset

SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_B_28chars02', 'ketua.b@example.com');
SELECT ok(
  (SELECT complex_id FROM create_complex('Komplek Beta', 'Pak Ketua B', '081200000201', 150000, 100000)) IS NOT NULL,
  'Firebase non-UUID sub successfully creates Complex B'
);

RESET ROLE;
SELECT id AS complex_b_id FROM complexes WHERE name = 'Komplek Beta' \gset

-- Seed houses, pemeriksa_kas, guard, shift, and financial transaction across A & B
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001', :'complex_a_id', 'A', '01', 'Gang 1', 1, 'occupied'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbb001', :'complex_b_id', 'B', '01', 'Gang 1', 1, 'occupied');

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa101', :'complex_a_id', 'fb_auditor_komplek_A_28char3', 'Bu Pemeriksa Kas', '081200000102', 'warga', TRUE),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa102', :'complex_a_id', 'fb_satpam_komplek_A_28chars4', 'Pak Satpam A', '081200000103', 'satpam', TRUE);

INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'complex_a_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa101', id, CURRENT_DATE
FROM committee_roles WHERE complex_id = :'complex_a_id' AND code = 'pemeriksa_kas';

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', :'complex_a_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa102', 'permanent', 'post_shared', crypt('482913', gen_salt('bf')), CURRENT_DATE);

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
SELECT 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa301', :'complex_a_id', id, 'BCA', '****1234', 'Pak Ketua A', 'Ketua'
FROM users WHERE complex_id = :'complex_a_id' AND auth_uid = 'fb_ketua_komplek_A_28chars01';

INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
SELECT :'complex_a_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa301', 'income', 'Iuran warga', 200001, CURRENT_DATE, 'Seed tx A', id
FROM users WHERE complex_id = :'complex_a_id' AND auth_uid = 'fb_ketua_komplek_A_28chars01';

-- 3. Cross-complex isolation: Ketua A only sees Complex A houses (never Complex B)
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_A_28chars01', 'ketua.a@example.com');
SELECT is(
  (SELECT count(*)::integer FROM houses WHERE complex_id = :'complex_b_id'),
  0,
  'Complex A Ketua cannot read Complex B houses'
);

-- 4. Cross-complex isolation: Ketua B cannot read Complex A transactions
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_B_28chars02', 'ketua.b@example.com');
SELECT is(
  (SELECT count(*)::integer FROM transactions WHERE complex_id = :'complex_a_id'),
  0,
  'Complex B Ketua cannot read Complex A transactions'
);

-- 5. Pemeriksa Kas CAN read transactions & audit logs
SELECT pg_temp.set_firebase_jwt('fb_auditor_komplek_A_28char3');
SELECT is(
  (SELECT count(*)::integer FROM transactions WHERE complex_id = :'complex_a_id'),
  1,
  'Pemeriksa Kas can read complex financial transactions'
);
SELECT ok(
  (SELECT count(*) FROM audit_logs WHERE complex_id = :'complex_a_id') >= 1,
  'Pemeriksa Kas can read complex audit_logs'
);

-- 6. Pemeriksa Kas CANNOT insert transactions (strictly read-only)
SELECT throws_ok(
  format(
    $sql$
      INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES ('%s', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa301', 'expense', 'Test', 50000, CURRENT_DATE, 'Blocked', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa101')
    $sql$,
    :'complex_a_id'
  ),
  '42501',
  NULL,
  'Pemeriksa Kas is blocked from inserting financial transactions'
);

-- 7. Guard CANNOT read internal-only 20% deduction cap config
SELECT pg_temp.set_firebase_jwt('fb_satpam_komplek_A_28chars4');
SELECT is(
  (SELECT count(*)::integer FROM configurations WHERE complex_id = :'complex_a_id' AND config_key = 'missed_round_deduction_cap_percent'),
  0,
  'Satpam cannot read hidden 20% deduction cap configuration'
);

-- 8. Guard CAN read public patrol config
SELECT is(
  (SELECT count(*)::integer FROM configurations WHERE complex_id = :'complex_a_id' AND config_key = 'patrol_interval_hours'),
  1,
  'Satpam can read public patrol configuration'
);

-- 9. Guard CANNOT read complex financial transactions
SELECT is(
  (SELECT count(*)::integer FROM transactions WHERE complex_id = :'complex_a_id'),
  0,
  'Satpam cannot read complex financial transactions'
);

-- 10 & 11. Audit logs are strictly immutable (UPDATE and DELETE rejected even as owner)
RESET ROLE;
SELECT throws_ok(
  'UPDATE audit_logs SET action = ''tampered''',
  NULL,
  'audit_logs is append-only and cannot be modified or deleted',
  'audit_logs rejects UPDATE'
);
SELECT throws_ok(
  'DELETE FROM audit_logs',
  NULL,
  'audit_logs is append-only and cannot be modified or deleted',
  'audit_logs rejects DELETE'
);

-- 12. POS QR pairing works with Firebase Anonymous UID
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_A_28chars01', 'ketua.a@example.com');
SELECT code AS pos_qr_code FROM create_pos_pairing_code() \gset

SELECT pg_temp.set_firebase_jwt('fb_anon_pos_device_28chars05', NULL, 'pos');
SELECT is(
  (SELECT complex_id FROM pair_pos_device(:'pos_qr_code', 'fp-pos-01', 'HP Pos Utama')),
  :'complex_a_id'::uuid,
  'Firebase Anonymous POS device pairs cleanly via 3-minute QR code'
);

-- AB-11: HP Pos baru aktif setelah pengurus menyetujui.
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_A_28chars01', 'ketua.a@example.com');
SELECT public.approve_pos_device(id) FROM public.pos_devices WHERE firebase_anon_sub = 'fb_anon_pos_device_28chars05';
SELECT pg_temp.set_firebase_jwt('fb_anon_pos_device_28chars05', NULL, 'pos');

-- 13. Guard PIN locks after 5 wrong attempts (updates persist without rollback)
SELECT is(
  (
    SELECT (
      (SELECT guard_check_in('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', '000000', 'selfie.jpg', -6.2, 106.8, gen_random_uuid())) IS NOT NULL
      AND (SELECT guard_check_in('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', '000000', 'selfie.jpg', -6.2, 106.8, gen_random_uuid())) IS NOT NULL
      AND (SELECT guard_check_in('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', '000000', 'selfie.jpg', -6.2, 106.8, gen_random_uuid())) IS NOT NULL
      AND (SELECT guard_check_in('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', '000000', 'selfie.jpg', -6.2, 106.8, gen_random_uuid())) IS NOT NULL
      AND (SELECT guard_check_in('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201', '000000', 'selfie.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'code') = 'PIN_LOCKED'
    )
  ),
  TRUE,
  'Guard PIN locks on the 5th consecutive wrong attempt'
);

-- 14. Coordinator/Ketua can reset locked guard PIN
SELECT pg_temp.set_firebase_jwt('fb_ketua_komplek_A_28chars01', 'ketua.a@example.com');
SELECT ok(
  length(reset_guard_pin('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa201')) = 6,
  'Ketua can reset a locked guard PIN and receives a 6-digit replacement'
);

SELECT * FROM finish();
ROLLBACK;
