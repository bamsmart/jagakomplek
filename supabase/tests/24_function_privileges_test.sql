-- supabase/tests/24_function_privileges_test.sql
-- SA-06 & KA-02: Regression lock for `public` and `app` function privileges.
-- Fails immediately if any unapproved function in `public` is executable by
-- `anon` or `authenticated`, or if internal/atomic functions become exposed.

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

CREATE OR REPLACE FUNCTION pg_temp.as_anon()
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', TRUE);
  EXECUTE 'SET LOCAL ROLE anon';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_anon() TO PUBLIC;

-- 1. No unapproved function in `public` is executable by `anon`.
SELECT is(
  COALESCE((
    SELECT array_agg(DISTINCT p.proname::text ORDER BY p.proname::text)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prokind IN ('f', 'p')
      AND NOT EXISTS (
        SELECT 1 FROM pg_depend d
        WHERE d.objid = p.oid AND d.deptype = 'e'
      )
      AND has_function_privilege('anon', p.oid, 'EXECUTE')
      AND p.proname <> ALL (ARRAY[
        'current_app_user_id',
        'current_user_complex_id',
        'get_min_app_build',
        'has_committee_role',
        'lookup_complex_server'
      ])
  ), ARRAY[]::TEXT[]),
  ARRAY[]::TEXT[],
  'SA-06: tidak ada fungsi public di luar allowlist yang dapat dieksekusi anon'
);

-- 2. No unapproved function in `public` is executable by `authenticated`.
SELECT is(
  COALESCE((
    SELECT array_agg(DISTINCT p.proname::text ORDER BY p.proname::text)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prokind IN ('f', 'p')
      AND NOT EXISTS (
        SELECT 1 FROM pg_depend d
        WHERE d.objid = p.oid AND d.deptype = 'e'
      )
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
      AND p.proname <> ALL (ARRAY[
        -- Context / RLS helpers
        'current_app_user_id',
        'current_pending_user_id',
        'current_user_complex_id',
        -- 0134: moderasi foto keluhan, lapor, blokir, syarat penggunaan
        'accept_terms',
        'block_complaint_author',
        'decide_content_report',
        'get_my_content_safety',
        'list_content_reports',
        'moderate_complaint_photo',
        'restore_complaint',
        'submit_content_report',
        'unblock_user',
        -- 0131: titik lokasi absen satpam
        -- 0132: tiket selfie absen
        'begin_check_in_selfie',
        'flag_check_in_selfie',
        'check_in_point_status',
        'decide_check_in_permit',
        'delete_check_in_point',
        'list_check_in_locations',
        'list_check_in_permits',
        'list_check_in_points',
        'request_check_in_permit',
        'save_check_in_point',
        'set_check_in_rule',
        'has_committee_role',
        -- Auth / Onboarding / Profile / Push / Diagnostics
        'accept_committee_invite_v2',
        'accept_guard_invite',
        'approve_registration',
        'cancel_my_registration',
        'check_cron_jobs_health',
        'complete_committee_handover',
        'cancel_bank_account_change',
        'create_committee_invite',
        'decide_bank_account_change',
        'decide_committee_join_request',
        'cancel_my_committee_join_request',
        'list_committee_join_requests',
        'list_shared_committee_houses',
        'list_bank_account_changes',
        'request_bank_account_change',
        'create_complex',
        'create_complex_v2',
        'delete_complex_link',
        'delete_push_token',
        'get_complex_readiness',
        'get_min_app_build',
        'get_changes_since',
        'get_my_onboarding_state',
        'get_my_session_profile',
        'get_system_capacity_metrics',
        'initiate_committee_handover',
        'list_committee_members',
        'list_committee_removal_requests',
        'list_invites',
        'list_phone_change_requests',
        'lock_initial_setup',
        'log_client_error',
        'lookup_complex_server',
        'mark_resident_link_shared',
        'my_complexes',
        'preview_invite',
        'request_account_deletion',
        'resubmit_registration',
        'review_phone_change',
        'revoke_invite',
        'rotate_join_code',
        'set_setup_item_dismissed',
        -- F-11: akses pengurus
        'set_auditor_can_manage',
        'request_committee_removal',
        'approve_committee_removal',
        'cancel_committee_removal',
        'resign_from_committee',
        -- Pergantian pengurus v2 (0078)
        'add_handover_successor_account',
        'cancel_committee_handover',
        'confirm_handover_balance',
        'explain_handover_variance',
        'initiate_committee_handover_v2',
        'list_handover_candidates',
        'list_my_handovers',
        'record_handover_balance_transfer',
        'respond_committee_handover',
        'submit_app_feedback',
        'submit_registration_v2',
        'switch_active_complex',
        'update_complex_config',
        'update_my_profile',
        'update_notification_preferences',
        'upsert_complex_link',
        'upsert_push_token',
        -- Houses / Vehicles / Tenants / House Watch
        'add_vehicle',
        'cancel_house_watch',
        'import_houses',
        'mark_entrusted_checked',
        'get_house_watch_contact',
        'list_active_house_watches',
        'list_pos_devices',
        'list_checkpoint_qr_codes',
        'list_finance_approvals',
        'decide_finance_approval',
        'request_payment_revision_reset',
        'get_contact',
        'list_contacts',
        'reset_payment_revision_limit',
        'renew_guard_invite',
        'list_guard_link_requests',
        'decide_guard_link',
        'rename_complex',
        'rename_pos_device',
        'touch_pos_device',
        'merge_houses',
        'register_tenant',
        'remove_vehicle',
        'remove_house_member',
        'set_my_house',
        -- 0136: hanya mengubah sakelar milik akun sendiri
        'set_announcement_push',
        'submit_house_watch',
        'reject_second_expense',
        'update_house_details',
        'update_house_status',
        -- Dues / Payments / Finance
        'approve_second_expense',
        'attach_payment_proofs',
        'close_monthly_book',
        'create_account_transfer',
        'create_ad_hoc_fee',
        'credit_overpayment_without_bill',
        'deactivate_bank_account',
        'get_account_balances',
        'mark_reconciliation_audited',
        'mark_report_audited',
        'record_cash_payment',
        'record_committee_payment',
        'record_expense_idempotent',
        'record_other_income',
        'reverse_cash_payment',
        'reverse_committee_payment',
        'set_dues_period',
        'set_fee_rate',
        'set_opening_balance',
        'submit_payment_dispute',
        'submit_payment_idempotent',
        'submit_reconciliation',
        'upsert_bank_account',
        'verify_payment_idempotent',
        -- ML-03..ML-07: Migrasi komplek lama & tunggakan lama
        'batch_save_legacy_arrears',
        'confirm_no_legacy_arrears',
        'decide_legacy_dispute',
        'exempt_or_adjust_legacy_bill',
        'get_yearly_house_status_matrix',
        'set_complex_cutoff_month',
        'submit_legacy_dispute',
        'upsert_house_legacy_bills',
        -- Guards / POS / Patrol / Shifts / Payroll / Gate / Residents
        'acknowledge_schedule_change',
        'add_guard',
        'add_guard_quick',
        'allow_guest_visit',
        'approve_cash_advance',
        'approve_shift_offer',
        'assign_complaint',
        'assign_shift_guard',
        'claim_shift_offer_v2',
        'confirm_guard_pin',
        'create_logbook_entry',
        'create_pos_pairing_code',
        'deactivate_checkpoint',
        'decide_extra_activity',
        'decide_patrol_dispute',
        'decide_payment_dispute',
        'list_my_guard_ratings',
        'reject_cash_advance',
        'guard_check_in',
        'guard_end_shift',
        'guard_schedule_analytics',
        'lock_monthly_guard_ratings',
        'mark_announcement_read',
        'list_announcement_reads',
        'mark_package_picked_up',
        'pair_pos_device',
        'approve_pos_device',
        'my_pos_pairing_status',
        'pos_pairing_code_status',
        'publish_announcement',
        'update_announcement',
        'delete_announcement',
        'publish_shift_schedule',
        'record_paper_logbook_fallback',
        'record_payroll_paid',
        'register_post_device',
        'reopen_complaint',
        'report_unauthorized_shift_checkin',
        'request_cash_advance',
        'request_leave_or_swap',
        'reset_guard_pin',
        'resolve_complaint',
        'resolve_emergency_alert',
        'revoke_pos_device',
        'set_guard_photo',
        'set_guard_rate',
        'update_guard_profile',
        'set_guard_active',
        'delete_guard',
        'set_shift_configs',
        'submit_complaint',
        'submit_extra_activity_idempotent',
        'submit_guard_ratings',
        'submit_offline_gate_event_idempotent',
        'submit_patrol_dispute',
        'submit_patrol_photo_idempotent',
        'trigger_emergency_alert',
        'update_coordinator_rating',
        'upsert_checkpoint'
      ])
  ), ARRAY[]::TEXT[]),
  ARRAY[]::TEXT[],
  'SA-06: tidak ada fungsi public di luar allowlist yang dapat dieksekusi authenticated'
);

-- 3. Internal functions must remain uncallable by `authenticated` and `anon`.
SELECT is(
  COALESCE((
    SELECT array_agg(DISTINCT p.proname::text ORDER BY p.proname::text)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = ANY (ARRAY[
        'verify_payment_atomic',
        'generate_monthly_bills',
        'claim_shift_offer',
        'execute_atomic_shift_swap',
        'issue_house_bills_single_month',
        'issue_house_bills_for_month',
        'fix_future_first_fee_rates',
        'ensure_realtime_complex_tables',
        'generate_join_code',
        'has_other_phone_reviewer',
        'job_generate_monthly_bills',
        'job_check_patrol_and_late_guards',
        'job_daily_maintenance',
        'job_monthly_rating_reminder',
        'job_daily_unpaid_noon_reminder',
        'job_health_report',
        'client_error_daily_report',
        'get_storage_usage_bytes',
        'get_system_capacity_metrics_service',
        'claim_pending_notifications',
        'log_audit_event',
        'prevent_audit_log_mutation',
        'prevent_transaction_delete',
        'trg_outbox_on_payment_submitted',
        'trg_outbox_on_emergency_alert',
        'trg_outbox_on_announcement',
        'trg_outbox_on_guard_shift_started'
      ])
      AND (
        has_function_privilege('anon', p.oid, 'EXECUTE')
        OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
      )
  ), ARRAY[]::TEXT[]),
  ARRAY[]::TEXT[],
  'KA-02: seluruh fungsi internal, trigger, dan cron tertutup bagi anon & authenticated'
);

-- 4. Private `app.*_impl` functions are closed to `anon` and `authenticated`.
SELECT is(
  COALESCE((
    SELECT array_agg(DISTINCT p.proname::text ORDER BY p.proname::text)
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'app'
      AND p.proname = ANY (ARRAY[
        'verify_payment_atomic_impl',
        'generate_monthly_bills_impl',
        'claim_shift_offer_impl',
        'execute_atomic_shift_swap_impl'
      ])
      AND (
        has_function_privilege('anon', p.oid, 'EXECUTE')
        OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
      )
  ), ARRAY[]::TEXT[]),
  ARRAY[]::TEXT[],
  'KA-02: fungsi implementasi di schema app tertutup bagi anon & authenticated'
);

-- 5–6. Direct calls to app.verify_payment_atomic_impl fail with 42501 for anon and authenticated.
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$SELECT * FROM app.verify_payment_atomic_impl(gen_random_uuid(), gen_random_uuid(), TRUE, NULL)$$,
  '42501', NULL,
  'KA-02: anon ditolak 42501 saat memanggil app.verify_payment_atomic_impl'
);
RESET ROLE;

SELECT pg_temp.as_user('t24_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Privilege', 'Ketua P', '0812000111', 100000, 50000) \gset
SELECT throws_ok(
  $$SELECT * FROM app.verify_payment_atomic_impl(gen_random_uuid(), gen_random_uuid(), TRUE, NULL)$$,
  '42501', NULL,
  'KA-02: authenticated ditolak 42501 saat memanggil app.verify_payment_atomic_impl'
);
RESET ROLE;

-- Setup resident, house, bank account, bill, and pending payment.
SELECT id AS ketua_uid FROM users WHERE auth_uid = 't24_ketua' \gset
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('24000000-0000-0000-0000-000000000101', :'cx', 't24_warga', 'Warga P', '0812000222', 'warga', TRUE);
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('24000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied');
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
VALUES (:'cx', '24000000-0000-0000-0000-000000000001', '24000000-0000-0000-0000-000000000101', 'owner');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('24000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****1', 'Ketua P', 'Ketua');
INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('24000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);
INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
VALUES ('24000000-0000-0000-0000-000000000501', :'cx', '24000000-0000-0000-0000-000000000001', '24000000-0000-0000-0000-000000000401', DATE '2026-12-01', 'Iuran Keamanan', 150000, 0, 'unpaid');

SELECT pg_temp.as_user('t24_warga');
SELECT (submit_payment_idempotent(
  '24000000-0000-0000-0000-00000000a001', '24000000-0000-0000-0000-000000000001',
  '24000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
  150000, 1, 150001, pg_temp.proof('24000000-0000-0000-0000-000000000001'::uuid, 'pa001')
)->>'payment_id')::uuid AS p_id \gset

-- 7. Resident cannot call verify_payment_idempotent.
SELECT throws_ok(
  format($$SELECT verify_payment_idempotent('%s', TRUE, NULL, gen_random_uuid())$$, :'p_id'),
  'P0001', 'FORBIDDEN',
  'KA-02: warga ditolak FORBIDDEN saat memanggil verify_payment_idempotent'
);
RESET ROLE;

-- 8. Defense-in-depth: even as service/postgres role, non-committee verifier is rejected inside impl.
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('24000000-0000-0000-0000-000000000102', :'cx', 't24_warga2', 'Warga Lain', '0812000333', 'warga', TRUE);

SELECT is(
  (SELECT success FROM app.verify_payment_atomic_impl(:'p_id', '24000000-0000-0000-0000-000000000102', TRUE, NULL)),
  FALSE,
  'KA-02: app.verify_payment_atomic_impl menolak p_verifier_user_id yang bukan pengurus aktif'
);

-- 9–10. Executive committee succeeds via verify_payment_idempotent and payment becomes approved.
SELECT pg_temp.as_user('t24_ketua');
SELECT is(
  (SELECT (verify_payment_idempotent(:'p_id', TRUE, NULL, '24000000-0000-0000-0000-00000000b001')->>'success')::boolean),
  TRUE,
  'KA-02: pengurus eksekutif dapat memverifikasi lewat verify_payment_idempotent'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM payments WHERE id = :'p_id'),
  'approved',
  'KA-02: pembayaran menjadi approved setelah verifikasi pengurus'
);

SELECT * FROM finish();
ROLLBACK;
