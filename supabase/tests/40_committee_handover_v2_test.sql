-- pgTAP pergantian pengurus v2 (migrasi 0078, docs/usecase/Pergantian_pengurus.md).
--   A. Validasi: jabatan, penerus, konflik pemeriksa kas, jabatan ganda
--   B. Bendahara: terima -> rekening penerus -> pindah saldo -> selisih -> selesai
--   C. Jabatan tanpa uang selesai saat diterima; pemeriksa kas penerus berakhir (K2)
--   D. Tolak, kedaluwarsa, batal
--   E. Ketua berganti; ketua terakhir tidak bisa mundur
--   F. Komplek dengan satu pengurus
--   G. RLS: penerus hanya melihat serah terimanya sendiri

BEGIN;
SELECT plan(65);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', p_sub || '@example.com',
      'email_verified', TRUE,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.approve_join(p_code TEXT, p_approver TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
  v_id UUID;
BEGIN
  SELECT r.id INTO v_id
  FROM public.committee_join_requests r
  JOIN public.complex_invites ci ON ci.id = r.invite_id
  WHERE ci.code = p_code;
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_approver, 'role', 'authenticated', 'email', p_approver || '@example.com',
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.decide_committee_join_request(v_id, TRUE);
  EXECUTE 'RESET ROLE';
END;
$$;

-- ---------------------------------------------------------------------------
-- Data: komplek dengan ketua, bendahara, sekretaris, pemeriksa kas, 3 warga
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t40_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T40', 'Ketua T40', '081240000101',
  'A', '01', 'occupied', 'BCA', '4012223334', 'Ketua T40',
  100000, 50000, 'op-t40-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081240000001') AS inv_b \gset
SELECT public.create_committee_invite('sekretaris', '081240000002') AS inv_s \gset
SELECT public.create_committee_invite('pemeriksa_kas', '081240000003') AS inv_a \gset
RESET ROLE;

SELECT pg_temp.as_user('t40_bendahara');
SELECT public.accept_committee_invite_v2(:'inv_b', 'Bendahara T40', '081240000102', 'A', '02', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_b', 't40_ketua');
SELECT pg_temp.as_user('t40_bendahara');
SELECT public.upsert_bank_account(NULL, 'BRI', '4055566677', 'Bendahara T40', 'Bendahara') AS acc_b;
RESET ROLE;
-- AB-02: rekening baru perlu persetujuan pengurus lain lalu masa tunggu 24 jam.
SELECT pg_temp.as_user('t40_ketua');
SELECT public.decide_bank_account_change(
  (SELECT id FROM public.bank_account_changes WHERE new_account_number = '4055566677'), TRUE);
RESET ROLE;
UPDATE public.bank_account_changes SET effective_at = NOW() - INTERVAL '1 minute'
WHERE new_account_number = '4055566677';
SELECT app.apply_due_bank_account_changes();
SELECT pg_temp.as_user('t40_sekre');
SELECT public.accept_committee_invite_v2(:'inv_s', 'Sekretaris T40', '081240000104', 'A', '04', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_s', 't40_ketua');
SELECT pg_temp.as_user('t40_sekre');
RESET ROLE;
SELECT pg_temp.as_user('t40_auditor');
SELECT public.accept_committee_invite_v2(:'inv_a', 'Pemeriksa T40', '081240000105', 'A', '05', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_a', 't40_ketua');
SELECT pg_temp.as_user('t40_auditor');
RESET ROLE;

SELECT id AS uid_ketua FROM public.users WHERE auth_uid = 't40_ketua' \gset
SELECT id AS uid_bendahara FROM public.users WHERE auth_uid = 't40_bendahara' \gset
SELECT id AS uid_sekre FROM public.users WHERE auth_uid = 't40_sekre' \gset
SELECT id AS uid_auditor FROM public.users WHERE auth_uid = 't40_auditor' \gset
SELECT id AS acc_bank FROM public.bank_accounts
WHERE complex_id = :'cx'::uuid AND holder_user_id = :'uid_bendahara'::uuid AND NOT is_cash_register \gset
SELECT id AS acc_ketua FROM public.bank_accounts
WHERE complex_id = :'cx'::uuid AND holder_user_id = :'uid_ketua'::uuid AND NOT is_cash_register \gset

-- Kas tunai dipegang bendahara.
INSERT INTO public.bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register)
VALUES ('40400000-0000-0000-0000-0000000000c1'::uuid, :'cx'::uuid, :'uid_bendahara'::uuid, 'KAS', 'TUNAI', 'Bendahara T40', 'Bendahara', TRUE);
INSERT INTO public.opening_balances (complex_id, bank_account_id, balance_date, amount_idr)
VALUES (:'cx'::uuid, :'acc_bank'::uuid, CURRENT_DATE - 30, 1000000),
       (:'cx'::uuid, '40400000-0000-0000-0000-0000000000c1'::uuid, CURRENT_DATE - 30, 200000);

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('40400000-0000-0000-0000-000000000011'::uuid, :'cx'::uuid, 'C', '11', 'C', 411, 'occupied'),
  ('40400000-0000-0000-0000-000000000012'::uuid, :'cx'::uuid, 'C', '12', 'C', 412, 'occupied'),
  ('40400000-0000-0000-0000-000000000013'::uuid, :'cx'::uuid, 'C', '13', 'C', 413, 'occupied');
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('40400000-0000-0000-0000-000000000111'::uuid, :'cx'::uuid, 't40_w1', 'Warga Satu', '081240000201', 'warga', TRUE),
  ('40400000-0000-0000-0000-000000000112'::uuid, :'cx'::uuid, 't40_w2', 'Warga Dua', '081240000202', 'warga', TRUE),
  ('40400000-0000-0000-0000-000000000113'::uuid, :'cx'::uuid, 't40_w3', 'Warga Tiga', '081240000203', 'warga', TRUE),
  ('40400000-0000-0000-0000-000000000114'::uuid, :'cx'::uuid, 't40_satpam', 'Satpam T40', '081240000204', 'satpam', TRUE);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx'::uuid, '40400000-0000-0000-0000-000000000011'::uuid, '40400000-0000-0000-0000-000000000111'::uuid, 'owner', TRUE),
  (:'cx'::uuid, '40400000-0000-0000-0000-000000000012'::uuid, '40400000-0000-0000-0000-000000000112'::uuid, 'owner', TRUE),
  (:'cx'::uuid, '40400000-0000-0000-0000-000000000013'::uuid, '40400000-0000-0000-0000-000000000113'::uuid, 'owner', TRUE);
\set uid_w1 '40400000-0000-0000-0000-000000000111'
\set uid_w2 '40400000-0000-0000-0000-000000000112'
\set uid_w3 '40400000-0000-0000-0000-000000000113'
\set uid_satpam '40400000-0000-0000-0000-000000000114'
\set acc_cash '40400000-0000-0000-0000-0000000000c1'

-- Komplek lain dengan satu ketua dan satu warga (dipakai juga di bagian F).
SELECT pg_temp.as_user('t40_lain_ketua');
SELECT complex_id AS cx2
FROM public.create_complex_v2(
  'Komplek T40 Lain', 'Ketua Lain', '081240000301',
  'B', '01', 'occupied', 'MANDIRI', '4098887776', 'Ketua Lain',
  100000, 50000, 'op-t40-create-2'
) \gset
RESET ROLE;
SELECT id AS uid_lain_ketua FROM public.users WHERE auth_uid = 't40_lain_ketua' \gset
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('40400000-0000-0000-0000-000000000021'::uuid, :'cx2'::uuid, 'B', '02', 'B', 421, 'occupied');
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('40400000-0000-0000-0000-000000000121'::uuid, :'cx2'::uuid, 't40_lain_w', 'Warga Lain', '081240000302', 'warga', TRUE);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx2'::uuid, '40400000-0000-0000-0000-000000000021'::uuid, '40400000-0000-0000-0000-000000000121'::uuid, 'owner', TRUE);
\set uid_lain_w '40400000-0000-0000-0000-000000000121'

-- ===========================================================================
-- A. Validasi
-- ===========================================================================
SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  $q$SELECT public.list_handover_candidates('ketua')$q$,
  'P0001', 'INVALID_ROLE', 'A1. Tidak bisa menyerahkan jabatan yang tidak dipegang'
);
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'bendahara', :'uid_bendahara'),
  'P0001', 'INVALID_SUCCESSOR', 'A2. Penerus tidak boleh diri sendiri'
);
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'bendahara', :'uid_lain_w'),
  'P0001', 'INVALID_SUCCESSOR', 'A3. Penerus harus warga komplek yang sama'
);
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'bendahara', :'uid_satpam'),
  'P0001', 'INVALID_SUCCESSOR', 'A4. Satpam tidak bisa menjadi penerus'
);
SELECT ok(
  (SELECT bool_and((c ->> 'user_id')::uuid NOT IN (:'uid_bendahara'::uuid, :'uid_satpam'::uuid, :'uid_lain_w'::uuid))
   FROM jsonb_array_elements(public.list_handover_candidates('bendahara')) c),
  'A5. Calon penerus: bukan diri sendiri, bukan satpam, bukan warga komplek lain'
);
SELECT is(
  (SELECT (c ->> 'will_end_auditor')::boolean
   FROM jsonb_array_elements(public.list_handover_candidates('bendahara')) c
   WHERE (c ->> 'user_id')::uuid = :'uid_auditor'::uuid),
  TRUE,
  'A6. Calon yang kini pemeriksa kas ditandai: jabatan pemeriksa kasnya akan berakhir'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_auditor');
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'pemeriksa_kas', :'uid_sekre'),
  'P0001', 'AUDITOR_CONFLICT', 'A7. Pengurus pengelola tidak bisa menerima jabatan pemeriksa kas'
);
RESET ROLE;

-- W3 kebetulan juga sekretaris (data lama): tidak bisa menerima jabatan yang sama.
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date, is_active)
SELECT :'cx'::uuid, :'uid_w3'::uuid, id, CURRENT_DATE, TRUE
FROM public.committee_roles WHERE complex_id = :'cx'::uuid AND code = 'sekretaris';
SELECT pg_temp.as_user('t40_sekre');
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'sekretaris', :'uid_w3'),
  'P0001', 'ALREADY_HOLDS_ROLE', 'A8. Penerus yang sudah memegang jabatan yang sama ditolak'
);
RESET ROLE;
UPDATE public.committee_terms SET is_active = FALSE
WHERE complex_id = :'cx'::uuid AND user_id = :'uid_w3'::uuid;

-- ===========================================================================
-- B. Bendahara: alur lengkap dengan rekening dan kas tunai
-- ===========================================================================
SELECT pg_temp.as_user('t40_bendahara');
SELECT (public.initiate_committee_handover_v2('bendahara', :'uid_w1'::uuid, 'Pindah tugas')) AS ho_b_json \gset
RESET ROLE;
SELECT (:'ho_b_json'::jsonb ->> 'handover_id') AS ho_b \gset

SELECT is(:'ho_b_json'::jsonb ->> 'status', 'menunggu_penerus', 'B1. Serah terima dimulai, menunggu penerus');
SELECT is(
  (SELECT count(*)::int FROM public.committee_handover_accounts WHERE handover_id = :'ho_b'::uuid),
  2, 'B2. Rekening bank dan kas tunai bendahara ikut diserahkan'
);
SELECT is(
  (SELECT app_balance_idr FROM public.committee_handover_accounts
   WHERE handover_id = :'ho_b'::uuid AND from_account_id = :'acc_bank'::uuid),
  1000000::bigint, 'B3. Saldo aplikasi rekening tercatat di laporan'
);
SELECT ok(
  (SELECT report_snapshot ? 'pending_payments_count' FROM public.committee_handovers WHERE id = :'ho_b'::uuid),
  'B4. Laporan serah terima dibuat'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.notification_outbox
          WHERE recipient_user_id = :'uid_w1'::uuid AND payload ->> 'type' = 'committee_handover_offer'),
  'B5. Penerus mendapat notifikasi tawaran'
);

SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  format('SELECT public.initiate_committee_handover_v2(%L, %L::uuid)', 'bendahara', :'uid_w2'),
  'P0001', 'HANDOVER_IN_PROGRESS', 'B6. Satu serah terima aktif per jabatan'
);
SELECT throws_ok(
  $q$SELECT public.resign_from_committee('Mau mundur saja')$q$,
  'P0001', 'HANDOVER_IN_PROGRESS', 'B7. Tidak bisa mundur selagi saldo masih dalam serah terima'
);
SELECT throws_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho_b'),
  'P0001', 'SAME_OFFICER', 'B8. Yang menyerahkan tidak bisa menyelesaikan sendiri'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_ketua');
SELECT throws_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho_b'),
  'P0001', 'NOT_ACCEPTED', 'B9. Belum bisa selesai sebelum penerus menerima'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w2');
SELECT throws_ok(
  format('SELECT public.respond_committee_handover(%L::uuid, TRUE)', :'ho_b'),
  'P0001', 'FORBIDDEN', 'B10. Warga lain tidak bisa menjawab tawaran'
);
SELECT is(
  (SELECT count(*)::int FROM public.committee_handovers WHERE id = :'ho_b'::uuid),
  0, 'B11. RLS: warga lain tidak melihat serah terima ini'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w1');
SELECT is(
  (SELECT count(*)::int FROM public.committee_handover_accounts WHERE handover_id = :'ho_b'::uuid),
  2, 'B12. RLS: penerus melihat serah terima dan rekeningnya'
);
SELECT is(
  public.respond_committee_handover(:'ho_b'::uuid, TRUE) ->> 'status',
  'menunggu_saldo', 'B13. Penerus menerima; menunggu pemindahan saldo'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  format(
    'SELECT public.record_handover_balance_transfer(%L::uuid, %L::uuid, %L::uuid, 1000000, %L)',
    :'ho_b', :'acc_bank', :'acc_ketua', :'cx' || '/handover/bukti.jpg'
  ),
  'P0001', 'INVALID_TARGET_ACCOUNT', 'B14. Tujuan transfer harus rekening milik penerus'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w1');
SELECT public.add_handover_successor_account(:'ho_b'::uuid, 'bni', '4077788899', 'Warga Satu') ->> 'bank_account_id' AS acc_w1 \gset
RESET ROLE;
SELECT ok(:'acc_w1' IS NOT NULL, 'B15. Penerus mendaftarkan rekening barunya');

SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  format(
    'SELECT public.record_handover_balance_transfer(%L::uuid, %L::uuid, %L::uuid, 1000000, %L)',
    :'ho_b', :'acc_bank', :'acc_w1', :'cx2' || '/handover/bukti.jpg'
  ),
  'P0001', 'INVALID_PROOF_PATH', 'B16. Bukti harus disimpan di folder komplek sendiri'
);
SELECT throws_ok(
  format(
    'SELECT public.record_handover_balance_transfer(%L::uuid, %L::uuid, %L::uuid, 2000000, %L)',
    :'ho_b', :'acc_bank', :'acc_w1', :'cx' || '/handover/bukti.jpg'
  ),
  'P0001', 'INSUFFICIENT_BALANCE', 'B17. Nominal tidak boleh melebihi saldo aplikasi'
);
SELECT lives_ok(
  format(
    'SELECT public.record_handover_balance_transfer(%L::uuid, %L::uuid, %L::uuid, 1000000, %L)',
    :'ho_b', :'acc_bank', :'acc_w1', :'cx' || '/handover/bukti.jpg'
  ),
  'B18. Pengurus lama mencatat transfer rekening + bukti'
);
SELECT is(
  public.record_handover_balance_transfer(:'ho_b'::uuid, :'acc_cash'::uuid, NULL, 200000, :'cx' || '/handover/hitung-kas.jpg') ->> 'status',
  'menunggu_konfirmasi_saldo', 'B19. Kas tunai dicatat; menunggu konfirmasi penerus'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w1');
SELECT is(
  public.confirm_handover_balance(:'ho_b'::uuid, :'acc_bank'::uuid, 995000) ->> 'status',
  'menunggu_konfirmasi_saldo', 'B20. Rekening dikonfirmasi (selisih Rp5.000), kas masih menunggu'
);
SELECT throws_ok(
  format('SELECT public.confirm_handover_balance(%L::uuid, %L::uuid, 995000)', :'ho_b', :'acc_bank'),
  'P0001', 'ALREADY_CONFIRMED', 'B21. Konfirmasi tidak bisa diulang'
);
SELECT is(
  public.confirm_handover_balance(:'ho_b'::uuid, :'acc_cash'::uuid, 150000) ->> 'status',
  'menunggu_penjelasan', 'B22. Kas kurang Rp50.000 (di atas toleransi): perlu penjelasan'
);
RESET ROLE;

SELECT is(
  (SELECT needs_explanation FROM public.committee_handover_accounts
   WHERE handover_id = :'ho_b'::uuid AND from_account_id = :'acc_bank'::uuid),
  FALSE, 'B23. Selisih Rp5.000 di bawah toleransi tidak perlu dijelaskan (K5)'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.account_transfers WHERE from_account_id = :'acc_bank'::uuid
          AND to_account_id = :'acc_w1'::uuid AND amount_idr = 995000),
  'B24. Pemindahan saldo tercatat sebagai transfer antar rekening'
);

SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  format('SELECT public.cancel_committee_handover(%L::uuid, NULL)', :'ho_b'),
  'P0001', 'BALANCE_MOVED', 'B25. Tidak bisa dibatalkan setelah saldo dipindahkan'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w1');
SELECT throws_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho_b'),
  'P0001', 'VARIANCE_UNEXPLAINED', 'B26. Belum bisa selesai sebelum selisih dijelaskan'
);
SELECT throws_ok(
  format('SELECT public.explain_handover_variance(%L::uuid, %L::uuid, %L)', :'ho_b', :'acc_cash', 'Uang dipakai beli lampu'),
  'P0001', 'FORBIDDEN', 'B27. Selisih dijelaskan oleh pengurus lama, bukan penerus'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_bendahara');
SELECT is(
  public.explain_handover_variance(:'ho_b'::uuid, :'acc_cash'::uuid, 'Dipakai beli lampu pos, nota hilang') ->> 'status',
  'siap_selesai', 'B28. Selisih dijelaskan; siap diselesaikan'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_w1');
SELECT lives_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho_b'),
  'B29. Penerus menyelesaikan serah terima'
);
SELECT lives_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho_b'),
  'B30. Panggilan kedua tidak berbuat apa-apa (idempoten)'
);
SELECT lives_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BSI', '4011122233', 'Warga Satu', 'Bendahara')$q$,
  'B31. Penerus langsung punya hak pengurus'
);
RESET ROLE;

SELECT is((SELECT status FROM public.committee_handovers WHERE id = :'ho_b'::uuid), 'selesai', 'B32. Status selesai');
SELECT is(
  (SELECT count(*)::int FROM public.committee_terms ct JOIN public.committee_roles cr ON cr.id = ct.role_id
   WHERE ct.complex_id = :'cx'::uuid AND cr.code = 'bendahara' AND ct.is_active AND ct.user_id = :'uid_w1'::uuid),
  1, 'B33. Penerus memegang satu masa jabatan bendahara'
);
SELECT is(
  (SELECT count(*)::int FROM public.committee_terms
   WHERE complex_id = :'cx'::uuid AND user_id = :'uid_bendahara'::uuid AND is_active),
  0, 'B34. Masa jabatan bendahara lama berakhir'
);
SELECT is(
  (SELECT is_active FROM public.bank_accounts WHERE id = :'acc_bank'::uuid),
  FALSE, 'B35. Rekening lama dinonaktifkan untuk pembayaran baru'
);
SELECT is(
  (SELECT holder_user_id FROM public.bank_accounts WHERE id = :'acc_cash'::uuid),
  :'uid_w1'::uuid, 'B36. Kas tunai pindah ke penerus'
);
SELECT is(app.bank_account_balance(:'acc_bank'::uuid), 0::bigint, 'B37. Saldo rekening lama habis (termasuk biaya bank Rp5.000)');
SELECT is(app.bank_account_balance(:'acc_w1'::uuid), 995000::bigint, 'B38. Rekening penerus menerima Rp995.000');
SELECT is(app.bank_account_balance(:'acc_cash'::uuid), 150000::bigint, 'B39. Kas tunai sesuai hitungan fisik');
SELECT ok(
  EXISTS (SELECT 1 FROM public.transactions WHERE bank_account_id = :'acc_bank'::uuid AND category = 'Biaya Bank' AND amount_idr = 5000)
  AND EXISTS (SELECT 1 FROM public.transactions WHERE bank_account_id = :'acc_cash'::uuid AND category = 'Selisih Serah Terima' AND amount_idr = 50000),
  'B40. Selisih dibukukan: biaya bank (K5) dan selisih serah terima'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.announcements a JOIN public.committee_handovers h ON h.announcement_id = a.id
          WHERE h.id = :'ho_b'::uuid AND a.title = 'Bendahara berganti' AND a.body LIKE '%Rp1.200.000%'),
  'B41. Pengumuman otomatis ke warga (K4)'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.audit_logs WHERE target_id = :'ho_b'::uuid AND action = 'Serah terima Bendahara selesai'),
  'B42. Serah terima tercatat di audit log'
);

SELECT pg_temp.as_user('t40_bendahara');
SELECT throws_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BCA', '4099911122', 'Bendahara T40', 'Bendahara')$q$,
  'P0001', 'FORBIDDEN', 'B43. Bendahara lama tidak lagi punya hak pengurus'
);
RESET ROLE;

-- ===========================================================================
-- C. Jabatan tanpa uang; pemeriksa kas penerus berakhir otomatis (K2)
-- ===========================================================================
SELECT pg_temp.as_user('t40_sekre');
SELECT public.initiate_committee_handover_v2('sekretaris', :'uid_auditor'::uuid) ->> 'handover_id' AS ho_s \gset
RESET ROLE;
SELECT pg_temp.as_user('t40_auditor');
SELECT is(
  public.respond_committee_handover(:'ho_s'::uuid, TRUE) ->> 'status',
  'selesai', 'C1. Jabatan tanpa rekening langsung selesai saat diterima'
);
RESET ROLE;
SELECT is(
  (SELECT array_agg(cr.code ORDER BY cr.code) FROM public.committee_terms ct JOIN public.committee_roles cr ON cr.id = ct.role_id
   WHERE ct.complex_id = :'cx'::uuid AND ct.user_id = :'uid_auditor'::uuid AND ct.is_active),
  ARRAY['sekretaris'], 'C2. Penerus jadi sekretaris dan jabatan pemeriksa kasnya berakhir (K2)'
);

-- ===========================================================================
-- D. Tolak, kedaluwarsa, batal
-- ===========================================================================
SELECT pg_temp.as_user('t40_ketua');
SELECT public.initiate_committee_handover_v2('ketua', :'uid_w2'::uuid) ->> 'handover_id' AS ho_k1 \gset
RESET ROLE;
SELECT pg_temp.as_user('t40_w2');
SELECT is(
  public.respond_committee_handover(:'ho_k1'::uuid, FALSE, 'Belum siap') ->> 'status',
  'ditolak', 'D1. Penerus menolak'
);
SELECT throws_ok(
  format('SELECT public.respond_committee_handover(%L::uuid, TRUE)', :'ho_k1'),
  'P0001', 'NOT_PENDING', 'D2. Tawaran yang sudah ditolak tidak bisa diterima'
);
RESET ROLE;

SELECT pg_temp.as_user('t40_ketua');
SELECT public.initiate_committee_handover_v2('ketua', :'uid_w2'::uuid) ->> 'handover_id' AS ho_k2 \gset
RESET ROLE;
UPDATE public.committee_handovers SET expires_at = NOW() - INTERVAL '1 minute' WHERE id = :'ho_k2'::uuid;
SELECT pg_temp.as_user('t40_w2');
SELECT throws_ok(
  format('SELECT public.respond_committee_handover(%L::uuid, TRUE)', :'ho_k2'),
  'P0001', 'HANDOVER_EXPIRED', 'D3. Tawaran lewat 7 hari tidak bisa diterima'
);
RESET ROLE;
SELECT pg_temp.as_user('t40_ketua');
SELECT is(
  (SELECT h ->> 'status' FROM jsonb_array_elements(public.list_my_handovers()) h WHERE h ->> 'id' = :'ho_k2'),
  'kedaluwarsa', 'D4. Tawaran lama ditandai kedaluwarsa'
);
SELECT public.initiate_committee_handover_v2('ketua', :'uid_w2'::uuid) ->> 'handover_id' AS ho_k3 \gset
SELECT lives_ok(
  format('SELECT public.cancel_committee_handover(%L::uuid, %L)', :'ho_k3', 'Salah pilih'),
  'D5. Pengurus membatalkan serah terima yang belum memindahkan saldo'
);
RESET ROLE;
SELECT is((SELECT status FROM public.committee_handovers WHERE id = :'ho_k3'::uuid), 'dibatalkan', 'D6. Status dibatalkan');

-- ===========================================================================
-- E. Ketua berganti
-- ===========================================================================
SELECT pg_temp.as_user('t40_ketua');
SELECT throws_ok(
  $q$SELECT public.resign_from_committee('Pindah kota')$q$,
  'P0001', 'LAST_KETUA', 'E1. Ketua satu-satunya tidak bisa mundur'
);
SELECT public.initiate_committee_handover_v2('ketua', :'uid_w2'::uuid) ->> 'handover_id' AS ho_k \gset
RESET ROLE;
SELECT pg_temp.as_user('t40_w2');
SELECT is(
  public.respond_committee_handover(:'ho_k'::uuid, TRUE) ->> 'status',
  'menunggu_saldo', 'E2. Rekening ketua (saldo 0) tetap butuh rekening penerus'
);
SELECT is(
  public.add_handover_successor_account(:'ho_k'::uuid, 'BCA', '4066655544', 'Warga Dua') ->> 'status',
  'selesai', 'E3. Setelah rekening penerus ada, serah terima selesai'
);
RESET ROLE;
SELECT ok(
  app.active_term_id(:'cx'::uuid, :'uid_w2'::uuid, 'ketua') IS NOT NULL
  AND app.active_term_id(:'cx'::uuid, :'uid_ketua'::uuid, 'ketua') IS NULL,
  'E4. Jabatan ketua berpindah'
);

-- ===========================================================================
-- F. Komplek dengan satu pengurus
-- ===========================================================================
SELECT id AS acc_lain FROM public.bank_accounts WHERE complex_id = :'cx2'::uuid AND NOT is_cash_register \gset
INSERT INTO public.opening_balances (complex_id, bank_account_id, balance_date, amount_idr)
VALUES (:'cx2'::uuid, :'acc_lain'::uuid, CURRENT_DATE - 30, 300000);
SELECT pg_temp.as_user('t40_lain_ketua');
SELECT public.initiate_committee_handover_v2('ketua', :'uid_lain_w'::uuid) ->> 'handover_id' AS ho_f \gset
RESET ROLE;
SELECT pg_temp.as_user('t40_lain_w');
SELECT public.respond_committee_handover(:'ho_f'::uuid, TRUE);
SELECT public.add_handover_successor_account(:'ho_f'::uuid, 'BRI', '4033344455', 'Warga Lain') ->> 'bank_account_id' AS acc_lain_w \gset
RESET ROLE;
SELECT pg_temp.as_user('t40_lain_ketua');
SELECT public.record_handover_balance_transfer(:'ho_f'::uuid, :'acc_lain'::uuid, :'acc_lain_w'::uuid, 300000, :'cx2' || '/handover/b.jpg');
RESET ROLE;
SELECT pg_temp.as_user('t40_lain_w');
SELECT is(
  public.confirm_handover_balance(:'ho_f'::uuid, :'acc_lain'::uuid, 300000) ->> 'status',
  'selesai', 'F1. Komplek satu pengurus: serah terima ketua selesai saat saldo dikonfirmasi'
);
RESET ROLE;
SELECT ok(
  app.active_term_id(:'cx2'::uuid, :'uid_lain_w'::uuid, 'ketua') IS NOT NULL
  AND cardinality(app.user_role_codes(:'cx2'::uuid, :'uid_lain_ketua'::uuid)) = 0,
  'F2. Ketua baru aktif, ketua lama tidak lagi pengurus'
);

SELECT * FROM finish();
ROLLBACK;
