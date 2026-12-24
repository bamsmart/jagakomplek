-- supabase/tests/53_ab26_finance_second_approval_test.sql
-- AB-26: rumah sendiri, persetujuan pengurus kedua, batas kasbon, dan ringkasan mingguan.
BEGIN;
SELECT plan(26);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t53_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T53', 'Ketua T53', '081253000101',
  'A', '01', 'occupied', 'BCA', '5312223334', 'Ketua T53',
  100000, 50000, 'op-t53-create'
) \gset
SELECT guard_id AS gid FROM public.add_guard_quick('Pak Udin', '081253000121', 'personal', 'permanent', NULL) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't53_ketua' \gset

-- Bendahara tinggal di B-02. C-03 dan D-04 rumah warga lain.
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('53000000-0000-0000-0000-000000000002', :'cx', 't53_bendahara', 'Bendahara T53', '081253000102', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '53000000-0000-0000-0000-000000000002', r.id, (NOW() AT TIME ZONE 'Asia/Jakarta')::date
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('53000000-0000-0000-0000-0000000000b2', :'cx', 'B', '02', 'B', 532, 'occupied'),
  ('53000000-0000-0000-0000-0000000000c3', :'cx', 'C', '03', 'C', 533, 'occupied'),
  ('53000000-0000-0000-0000-0000000000d4', :'cx', 'D', '04', 'D', 534, 'occupied');
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx', '53000000-0000-0000-0000-0000000000b2', '53000000-0000-0000-0000-000000000002', 'owner', TRUE);
INSERT INTO public.bills (complex_id, house_id, billing_month, item_label, amount_idr, status) VALUES
  (:'cx', '53000000-0000-0000-0000-0000000000b2', date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date, 'IPL', 150000, 'unpaid'),
  (:'cx', '53000000-0000-0000-0000-0000000000c3', date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date, 'IPL', 150000, 'unpaid');
INSERT INTO public.guard_rates (complex_id, guard_id, base_salary_idr, effective_month, proposed_by)
VALUES (:'cx', :'gid', 2000000, date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date, :'ketua_id');

-- 1-2. Rumah sendiri ditolak.
SELECT pg_temp.as_user('t53_bendahara');
SELECT throws_ok(
  $q$SELECT public.record_cash_payment('53000000-0000-0000-0000-0000000000b2', date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date)$q$,
  'P0001', 'SELF_HOUSE', '1. Bendahara tidak bisa mencatat bayar tunai untuk rumahnya sendiri');
SELECT throws_ok(
  $q$SELECT public.update_house_status('53000000-0000-0000-0000-0000000000b2', 'vacant')$q$,
  'P0001', 'SELF_HOUSE', '2. Bendahara tidak bisa mengubah status rumahnya sendiri');
SELECT throws_ok(
  $q$SELECT public.merge_houses('53000000-0000-0000-0000-0000000000b2', '53000000-0000-0000-0000-0000000000d4')$q$,
  'P0001', 'SELF_HOUSE', '3. Bendahara tidak bisa menggabungkan rumahnya sendiri');

-- 4-6. Gabung rumah menunggu pengurus kedua dan tagihan tetap ada.
SELECT ok((public.merge_houses('53000000-0000-0000-0000-0000000000c3', '53000000-0000-0000-0000-0000000000d4')->>'pending_approval')::boolean,
  '4. Gabung rumah menunggu persetujuan pengurus lain');
RESET ROLE;
SELECT is((SELECT merged_into_house_id FROM public.houses WHERE id = '53000000-0000-0000-0000-0000000000c3'), NULL,
  '5. Rumah belum digabung sebelum disetujui');
SELECT is((SELECT status FROM public.bills WHERE house_id = '53000000-0000-0000-0000-0000000000c3'), 'unpaid',
  '6. Tagihan rumah itu masih belum lunas');
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'ketua_id' AND payload->>'type' = 'finance_approval'),
  '7. Pengurus lain diberi tahu ada yang perlu disetujui');

SELECT pg_temp.as_user('t53_bendahara');
SELECT approval_id AS merge_req FROM public.list_finance_approvals() WHERE kind = 'merge_houses' \gset
SELECT throws_ok(format($q$SELECT public.decide_finance_approval(%L, TRUE)$q$, :'merge_req'),
  'P0001', 'SELF_APPROVAL', '8. Yang mengajukan tidak bisa menyetujui sendiri');
RESET ROLE;

SELECT pg_temp.as_user('t53_ketua');
SELECT ok((SELECT can_decide FROM public.list_finance_approvals() WHERE approval_id = :'merge_req'),
  '9. Pengurus lain bisa memutuskan');
SELECT is((SELECT unpaid_idr FROM public.list_finance_approvals() WHERE approval_id = :'merge_req'), 150000::bigint,
  '10. Pengurus lain melihat sisa tagihan rumah yang digabung');
SELECT ok((public.decide_finance_approval(:'merge_req', TRUE, FALSE)->>'approved')::boolean,
  '11. Pengurus lain menyetujui tanpa menghapus tagihan');
RESET ROLE;
SELECT is((SELECT merged_into_house_id::text FROM public.houses WHERE id = '53000000-0000-0000-0000-0000000000c3'),
  '53000000-0000-0000-0000-0000000000d4', '12. Rumah sudah digabung');
SELECT is((SELECT status FROM public.bills WHERE house_id = '53000000-0000-0000-0000-0000000000c3'), 'unpaid',
  '13. Tagihan lama tidak dihapus otomatis');

-- 14-15. Status kosong perlu persetujuan, status lain langsung.
SELECT pg_temp.as_user('t53_bendahara');
SELECT ok((public.update_house_status('53000000-0000-0000-0000-0000000000d4', 'vacant')->>'pending_approval')::boolean,
  '14. Mengubah rumah jadi kosong menunggu persetujuan');
SELECT ok(NOT (public.update_house_status('53000000-0000-0000-0000-0000000000d4', 'rented')->>'pending_approval')::boolean,
  '15. Mengubah rumah jadi disewa langsung berlaku');
RESET ROLE;

-- 16-18. Tarif dan iuran tambahan.
SELECT fc.id AS comp, (SELECT amount_idr FROM public.fee_rates fr WHERE fr.component_id = fc.id ORDER BY effective_month DESC LIMIT 1) AS rate
FROM public.fee_components fc WHERE fc.complex_id = :'cx' AND fc.is_routine ORDER BY fc.created_at LIMIT 1 \gset
SELECT pg_temp.as_user('t53_bendahara');
SELECT ok((public.set_fee_rate(:'comp', (:'rate'::bigint) * 3, (date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date) + INTERVAL '1 month')::date)->>'pending_approval')::boolean,
  '16. Tarif naik lebih dari 2x menunggu persetujuan');
SELECT ok(NOT (public.set_fee_rate(:'comp', (:'rate'::bigint) + 10000, (date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date) + INTERVAL '2 month')::date)->>'pending_approval')::boolean,
  '17. Kenaikan kecil langsung berlaku');
SELECT ok((public.create_ad_hoc_fee('Iuran Besar', 5000000, date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date, 1, ARRAY['occupied'])->>'pending_approval')::boolean,
  '18. Iuran tambahan yang sangat besar menunggu persetujuan');
SELECT ok((public.create_ad_hoc_fee('Iuran 17-an', 20000, date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date)::date, 1, ARRAY['occupied'])->>'component_id') IS NOT NULL,
  '19. Iuran tambahan biasa langsung dibuat');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.announcements WHERE complex_id = :'cx'
  AND (title LIKE 'Tarif % naik' OR title = 'Iuran tambahan: Iuran 17-an')), 2,
  '20. Warga diberi pengumuman kenaikan tarif dan iuran tambahan');

-- 21-24. Kasbon.
SELECT pg_temp.as_user('t53_bendahara');
SELECT throws_ok(format($q$SELECT public.request_cash_advance(%L, 1500000, 'Keperluan keluarga')$q$, :'gid'),
  'P0001', 'AMOUNT_TOO_HIGH', '21. Kasbon lebih dari setengah gaji ditolak');
SELECT public.request_cash_advance(:'gid', 500000, 'Keperluan keluarga') AS adv \gset
SELECT throws_ok(format($q$SELECT public.request_cash_advance(%L, 100000, 'Tambahan')$q$, :'gid'),
  'P0001', 'ADVANCE_ALREADY_ACTIVE', '22. Hanya satu kasbon berjalan per satpam');
SELECT throws_ok(format($q$SELECT public.approve_cash_advance(%L)$q$, :'adv'),
  'P0001', 'SELF_APPROVAL', '23. Yang mengajukan kasbon tidak bisa menyetujuinya');
RESET ROLE;
SELECT pg_temp.as_user('t53_ketua');
SELECT lives_ok(format($q$SELECT public.approve_cash_advance(%L)$q$, :'adv'),
  '24. Pengurus lain bisa menyetujui kasbon');
RESET ROLE;

-- 25. Saldo awal diberitahukan.
SELECT id AS acc FROM public.bank_accounts WHERE complex_id = :'cx' ORDER BY created_at LIMIT 1 \gset
SELECT pg_temp.as_user('t53_bendahara');
SELECT public.set_opening_balance(:'acc', 1234000) IS NOT NULL AS ignored \gset
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'ketua_id' AND payload->>'type' = 'opening_balance_changed'),
  '25. Pengurus lain diberi tahu saldo awal diubah');

-- 26. Ringkasan mingguan.
SELECT app.send_weekly_finance_summary() AS sent \gset
SELECT ok(EXISTS (SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'ketua_id' AND payload->>'type' = 'weekly_finance_summary'),
  '26. Semua pengurus menerima ringkasan mingguan');

SELECT * FROM finish();
ROLLBACK;
