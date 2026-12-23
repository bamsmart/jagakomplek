-- supabase/tests/82_fungsi_belum_teruji_test.sql
-- pgTAP: fungsi yang dipanggil aplikasi tetapi belum pernah dijalankan tes.

BEGIN;
SELECT no_plan();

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

SELECT pg_temp.as_user('g82_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Uji 82', 'Ketua 82', '0811000082', 100000, 50000) \gset
RESET ROLE;
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved, pending_phone, pending_phone_requested_at) VALUES
  ('82800000-0000-0000-0000-000000000101', :'cx', 'g82_warga', 'Warga 82', '08120082', 'warga', TRUE, '081299990082', NOW()),
  ('82800000-0000-0000-0000-000000000102', :'cx', 'g82_satpam', 'Satpam 82', '081300820001', 'satpam', TRUE, NULL, NULL);
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date, is_active) VALUES
  ('82800000-0000-0000-0000-000000000201', :'cx', '82800000-0000-0000-0000-000000000102', 'permanent', 'personal', 'hash', DATE '2026-01-01', TRUE);
INSERT INTO push_tokens (complex_id, user_id, auth_sub, token, platform)
VALUES (:'cx', '82800000-0000-0000-0000-000000000101', 'g82_warga', 'token82', 'android');
INSERT INTO links (id, complex_id, category, title, target_value)
VALUES ('82800000-0000-0000-0000-000000000301', :'cx', 'whatsapp', 'Grup', '0812');
INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_active, is_cash_register)
SELECT v.id::uuid, :'cx', (SELECT id FROM users WHERE complex_id = :'cx' AND auth_uid = 'g82_ketua'), v.bank, '111', 'Kas', 'Ketua', TRUE, FALSE
FROM (VALUES ('82800000-0000-0000-0000-000000000401', 'BCA'), ('82800000-0000-0000-0000-000000000402', 'BRI')) v(id, bank);

-- == Pengaturan komplek ==
SELECT pg_temp.as_user('g82_ketua');
SELECT is((SELECT count(*)::int FROM my_complexes() WHERE is_active_choice), 1, 'my_complexes menandai komplek aktif');
SELECT lives_ok(format('SELECT switch_active_complex(%L)', :'cx'), 'switch_active_complex');
SELECT is(rename_complex('Komplek Baru 82') ->> 'changed', 'true', 'rename_complex');
SELECT is(set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":6}]'), 2, 'set_shift_configs');
SELECT upsert_checkpoint(NULL, 'Gerbang', -6.2, 106.8, 10) AS cp \gset
SELECT is(upsert_checkpoint(:'cp', 'Gerbang Utama', -6.2, 106.8, 10), :'cp'::uuid, 'upsert_checkpoint mengubah titik yang sama');
SELECT lives_ok(format('SELECT deactivate_checkpoint(%L)', :'cp'), 'deactivate_checkpoint');
SELECT lives_ok($$SELECT set_setup_item_dismissed('impor_excel')$$, 'set_setup_item_dismissed');
SELECT lives_ok($$SELECT mark_resident_link_shared()$$, 'mark_resident_link_shared');
SELECT lives_ok($$SELECT delete_complex_link('82800000-0000-0000-0000-000000000301')$$, 'delete_complex_link');
SELECT lives_ok($$SELECT list_bank_account_changes()$$, 'list_bank_account_changes');
SELECT lives_ok($$SELECT deactivate_bank_account('82800000-0000-0000-0000-000000000402')$$, 'deactivate_bank_account');
SELECT lives_ok($$SELECT confirm_no_legacy_arrears()$$, 'confirm_no_legacy_arrears');

-- == Rumah, iuran, dan nomor WA ==
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '2 months')::date AS sampai \gset
SELECT is(set_my_house('B', '12') ->> 'result', 'linked', 'ketua pertama langsung tertaut ke rumahnya');
SELECT ok((set_dues_period(:'cx', (:'sampai')::date) ->> 'bills_created')::int >= 0, 'set_dues_period');
SELECT is((SELECT count(*)::int FROM list_phone_change_requests()), 1, 'list_phone_change_requests');
SELECT lives_ok($$SELECT review_phone_change('82800000-0000-0000-0000-000000000101', TRUE)$$, 'review_phone_change');
RESET ROLE;
SELECT is((SELECT phone FROM users WHERE id = '82800000-0000-0000-0000-000000000101'), '081299990082', 'nomor WA baru dipakai');
SELECT is((SELECT max(billing_month) FROM bills b JOIN houses h ON h.id = b.house_id WHERE h.complex_id = :'cx' AND h.block = 'B'), :'sampai'::date,
  'tagihan terbit sampai akhir masa berlaku');

-- == Buku ronde kertas ==
INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_published)
SELECT '82800000-0000-0000-0000-000000000501', :'cx', (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 2, id, '82800000-0000-0000-0000-000000000201', TRUE
FROM shifts WHERE complex_id = :'cx' AND code = 'pagi';
INSERT INTO patrol_rounds (id, complex_id, assignment_id, guard_id, round_number, window_start, window_end, tolerance_end, status)
VALUES ('82800000-0000-0000-0000-000000000601', :'cx', '82800000-0000-0000-0000-000000000501', '82800000-0000-0000-0000-000000000201', 1,
        NOW() - INTERVAL '50 hours', NOW() - INTERVAL '49 hours', NOW() - INTERVAL '48 hours', 'missed');
SELECT pg_temp.as_user('g82_ketua');
SELECT lives_ok($$SELECT record_paper_logbook_fallback('82800000-0000-0000-0000-000000000601', 'Tercatat di buku pos')$$, 'record_paper_logbook_fallback');
RESET ROLE;
SELECT is((SELECT status FROM patrol_rounds WHERE id = '82800000-0000-0000-0000-000000000601'), 'valid', 'ronde kertas dihitung lengkap');

-- == Notifikasi ==
SELECT pg_temp.as_user('g82_warga');
SELECT lives_ok($$SELECT delete_push_token('token82')$$, 'delete_push_token');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM push_tokens WHERE token = 'token82'), 0, 'token HP terhapus saat keluar');
SELECT ok((job_monthly_rating_reminder() ->> 'recipients')::int >= 1, 'pengingat penilaian terkirim ke warga');
SELECT lives_ok($$SELECT app.dispatch_pending_notifications()$$, 'dispatch_pending_notifications');

SELECT * FROM finish();
ROLLBACK;
