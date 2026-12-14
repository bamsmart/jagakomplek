-- supabase/tests/28_rls_initplan_and_indexes_test.sql
-- TA-01: Verify STABLE helper functions, InitPlan RLS wrappers, required indexes,
-- EXPLAIN InitPlan generation on bills, and strict multi-tenant isolation.

BEGIN;
SELECT plan(10);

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

-- 1. All RLS helper functions are STABLE ('s')
SELECT is(
  (
    SELECT count(*)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE (
      (n.nspname = 'public' AND p.proname IN (
        'current_user_complex_id', 'current_app_user_id', 'current_pending_user_id', 'has_committee_role'
      ))
      OR (n.nspname = 'app' AND p.proname IN (
        'current_sub', 'current_email', 'jwt_kind', 'is_pos_device', 'is_guard_session',
        'is_approved_resident', 'is_revoked_pos_device', 'current_guard_id',
        'is_executive_committee', 'is_any_committee', 'has_other_executive_committee',
        'current_registration_complex_id', 'current_identity_user_id'
      ))
    )
    AND p.provolatile <> 's'
  ),
  0::bigint,
  'TA-01: Semua fungsi helper RLS bertanda STABLE'
);

-- 2. Required composite & partial indexes exist
SELECT is(
  (
    SELECT count(*)
    FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN (
        'committee_terms_user_complex_active_idx',
        'house_members_user_idx',
        'idx_bills_complex_status_month',
        'idx_payments_complex_created',
        'idx_transactions_complex_type_date',
        'idx_attendance_complex_login',
        'idx_patrol_rounds_complex_window',
        'idx_complaints_complex_status_created',
        'idx_notification_outbox_complex_created',
        'idx_house_watch_checks_complex_checked'
      )
  ),
  10::bigint,
  'TA-01: Semua indeks kunci performa RLS & kueri tersedia'
);

-- 3. Active RLS policies wrap helper calls in (SELECT ...) instead of per-row complex_id arg
SELECT is(
  (
    SELECT count(*)
    FROM pg_policies
    WHERE schemaname = 'public'
      AND qual ~ 'app\.(is_any_committee|is_executive_committee|is_guard_session|is_pos_device|is_approved_resident)\(\s*complex_id'
  ),
  0::bigint,
  'TA-01: Tidak ada policy public yang memanggil helper RLS dengan kolom complex_id per baris'
);

-- Setup two complexes to test EXPLAIN InitPlan & isolation
SELECT pg_temp.as_user('t28_ketua_a');
SELECT complex_id AS cx_a FROM create_complex('Komplek Alpha', 'Ketua A', '08128880001', 100000, 50000) \gset
RESET ROLE;

SELECT pg_temp.as_user('t28_ketua_b');
SELECT complex_id AS cx_b FROM create_complex('Komplek Beta', 'Ketua B', '08128880002', 100000, 50000) \gset
RESET ROLE;

-- create_complex (versi singkat) tidak membuat rumah & rekening; siapkan manual.
SELECT id AS ketua_a_uid FROM users WHERE auth_uid = 't28_ketua_a' \gset
INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
VALUES (:'cx_a', 'A', '1', 'Gang 1', 101, 'occupied');
INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES (:'cx_a', :'ketua_a_uid', 'BCA', '****0001', 'Ketua A', 'Ketua');
SELECT id AS house_a FROM houses WHERE complex_id = :'cx_a' LIMIT 1 \gset
SELECT id AS comp_a FROM fee_components WHERE complex_id = :'cx_a' LIMIT 1 \gset
SELECT id AS bank_a FROM bank_accounts WHERE complex_id = :'cx_a' LIMIT 1 \gset
SELECT id AS ketua_a_uid FROM users WHERE auth_uid = 't28_ketua_a' \gset

INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
SELECT :'cx_a', :'house_a', :'comp_a', DATE '2028-01-01' + (g || ' months')::interval, 'Iuran Test ' || g, 100000, 0, 'unpaid'
FROM generate_series(1, 20) AS g
ON CONFLICT DO NOTHING;

INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
VALUES (:'cx_a', :'bank_a', 'income', 'Iuran', 100000, DATE '2028-01-10', 'Transaksi Alpha', :'ketua_a_uid');

-- 4. EXPLAIN on bills as authenticated produces InitPlan
CREATE OR REPLACE FUNCTION pg_temp.explain_bills_text(p_complex_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
  v_line TEXT;
  v_out TEXT := '';
BEGIN
  FOR v_line IN EXECUTE 'EXPLAIN SELECT id FROM public.bills WHERE complex_id = $1' USING p_complex_id LOOP
    v_out := v_out || v_line || E'\n';
  END LOOP;
  RETURN v_out;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.explain_bills_text(UUID) TO PUBLIC;

SELECT pg_temp.as_user('t28_ketua_a');
SELECT ok(
  pg_temp.explain_bills_text(:'cx_a'::uuid) ~ 'InitPlan',
  'TA-01: EXPLAIN SELECT bills menghasilkan InitPlan'
);
SELECT ok(
  (SELECT count(*) FROM public.bills WHERE complex_id = :'cx_a') > 0,
  'TA-01: Ketua Alpha tetap dapat membaca tagihan kompleksnya'
);
RESET ROLE;

-- 5–9. Multi-tenant & role isolation preserved
SELECT pg_temp.as_user('t28_ketua_b');
SELECT is((SELECT count(*) FROM public.bills WHERE complex_id = :'cx_a'), 0::bigint, 'TA-01: Komplek lain tidak bisa baca bills');
SELECT is((SELECT count(*) FROM public.transactions WHERE complex_id = :'cx_a'), 0::bigint, 'TA-01: Komplek lain tidak bisa baca transactions');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE complex_id = :'cx_a'), 0::bigint, 'TA-01: Komplek lain tidak bisa baca audit_logs');
SELECT is((SELECT count(*) FROM public.house_watches WHERE complex_id = :'cx_a'), 0::bigint, 'TA-01: Komplek lain tidak bisa baca house_watches');
RESET ROLE;

-- Guard session isolation on transactions
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('28000000-0000-0000-0000-000000000101', :'cx_a', 't28_satpam_a', 'Satpam A', '08128880003', 'satpam', TRUE);

SELECT pg_temp.as_user('t28_satpam_a');
SELECT is((SELECT count(*) FROM public.transactions WHERE complex_id = :'cx_a'), 0::bigint, 'TA-01: Satpam tetap terisolasi dari transactions');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
