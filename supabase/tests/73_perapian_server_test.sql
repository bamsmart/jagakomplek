-- supabase/tests/73_perapian_server_test.sql
-- Perapian server (0111-0116): kasbon lunas lewat potong gaji, bayar tunai
-- saat ada bukti transfer tertunda, tarif naik bertahap, aksi satpam dari
-- HP Pos, keluhan yang sudah ditutup, pengingat iuran siang dan sinkron
-- perubahan.
BEGIN;
SELECT plan(19);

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
  INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
  VALUES ('payment-proofs', v_name, NULL, jsonb_build_object('eTag', md5(v_name), 'size', 1000));
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.proof(UUID, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t73_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T73', 'Ketua T73', '081273000101',
  'A', '01', 'occupied', 'BCA', '7312223334', 'Ketua T73',
  100000, 50000, 'op-t73-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't73_ketua' \gset

SELECT (date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date) - INTERVAL '2 months')::date AS m1,
       (date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date) - INTERVAL '1 month')::date AS m2 \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('73000000-0000-0000-0000-000000000101', :'cx', 't73_warga_a', 'Warga A', '081273000111', 'warga', TRUE),
  ('73000000-0000-0000-0000-000000000102', :'cx', 't73_warga_b', 'Warga B', '081273000112', 'warga', TRUE),
  ('73000000-0000-0000-0000-000000000103', :'cx', 't73_warga_c', 'Warga C', '081273000113', 'warga', TRUE),
  ('73000000-0000-0000-0000-000000000121', :'cx', 't73_satpam_a', 'Pak Anto', '081273000121', 'satpam', TRUE),
  ('73000000-0000-0000-0000-000000000122', :'cx', NULL, 'Pak Budi', '081273000122', 'satpam', TRUE),
  ('73000000-0000-0000-0000-000000000123', :'cx', NULL, 'Pak Cecep', '081273000123', 'satpam', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('73000000-0000-0000-0000-000000000001', :'cx', 'B', '1', 'Gang 1', 21, 'occupied'),
  ('73000000-0000-0000-0000-000000000002', :'cx', 'B', '2', 'Gang 1', 22, 'occupied'),
  ('73000000-0000-0000-0000-000000000003', :'cx', 'B', '3', 'Gang 1', 23, 'occupied');
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '73000000-0000-0000-0000-000000000001', '73000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '73000000-0000-0000-0000-000000000002', '73000000-0000-0000-0000-000000000102', 'owner'),
  (:'cx', '73000000-0000-0000-0000-000000000003', '73000000-0000-0000-0000-000000000103', 'owner');
INSERT INTO public.bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label, is_cash_register) VALUES
  ('73000000-0000-0000-0000-000000000301', :'cx', :'ketua_id', 'BCA', '****3334', 'Bendahara', 'Bendahara', FALSE),
  ('73000000-0000-0000-0000-000000000302', :'cx', :'ketua_id', 'Kas Tunai', '-', 'Ketua T73', 'Ketua', TRUE);
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('73000000-0000-0000-0000-000000000104', :'cx', 't73_bendahara', 'Bendahara T73', '081273000114', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '73000000-0000-0000-0000-000000000104', r.id, (NOW() AT TIME ZONE 'Asia/Jakarta')::date
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';
INSERT INTO public.fee_components (id, complex_id, name, is_routine)
VALUES ('73000000-0000-0000-0000-000000000401', :'cx', 'Iuran Uji T73', TRUE);
INSERT INTO public.bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
SELECT :'cx', h.id::uuid, '73000000-0000-0000-0000-000000000401', m.month, 'Iuran Uji T73', 150000, 0, 'unpaid'
FROM (VALUES ('73000000-0000-0000-0000-000000000001'), ('73000000-0000-0000-0000-000000000002')) AS h(id),
     (VALUES (:'m1'::date), (:'m2'::date)) AS m(month);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('73000000-0000-0000-0000-000000000221', :'cx', '73000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('739182', gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 365),
  ('73000000-0000-0000-0000-000000000222', :'cx', '73000000-0000-0000-0000-000000000122', 'permanent', 'post_shared', crypt('482915', gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 365),
  ('73000000-0000-0000-0000-000000000223', :'cx', '73000000-0000-0000-0000-000000000123', 'permanent', 'post_shared', crypt('615384', gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 365);

-- 1-4. Kasbon yang lunas lewat potong gaji tidak lagi menghalangi kasbon baru.
SELECT pg_temp.as_user('t73_satpam_a');
SELECT public.request_cash_advance('73000000-0000-0000-0000-000000000221', 300000, 'Keperluan sekolah', gen_random_uuid()) AS ca \gset
RESET ROLE;
SELECT pg_temp.as_user('t73_ketua');
SELECT public.approve_cash_advance(:'ca');
SELECT public.record_payroll_paid('73000000-0000-0000-0000-000000000221', :'m2', 2200000, 2500000, 30, 30, 0, 0, 300000);
RESET ROLE;
SELECT is(
  (SELECT status FROM public.cash_advances WHERE id = :'ca'),
  'settled',
  '1. Kasbon yang terpotong habis dari gaji tercatat lunas'
);
SELECT is(
  (SELECT remaining_idr FROM public.cash_advances WHERE id = :'ca'),
  0::bigint,
  '2. Sisa kasbon menjadi nol'
);
SELECT pg_temp.as_user('t73_satpam_a');
SELECT lives_ok(
  $$SELECT public.request_cash_advance('73000000-0000-0000-0000-000000000221', 100000, 'Ongkos', gen_random_uuid())$$,
  '3. Satpam bisa mengajukan kasbon baru setelah kasbon lama lunas'
);
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.cash_advances
   WHERE guard_id = '73000000-0000-0000-0000-000000000221' AND status = 'pending'),
  1,
  '4. Kasbon baru menunggu persetujuan'
);

-- 5-8. Bayar tunai saat warga sudah mengirim bukti transfer.
SELECT pg_temp.as_user('t73_warga_a');
SELECT public.submit_payment_idempotent('73000000-0000-0000-0000-00000000a001', '73000000-0000-0000-0000-000000000001',
  '73000000-0000-0000-0000-000000000301', ARRAY[:'m1'::date, :'m2'::date], 300000, 21, 300021,
  pg_temp.proof('73000000-0000-0000-0000-000000000001'::uuid, 'a001'));
RESET ROLE;
SELECT pg_temp.as_user('t73_warga_b');
SELECT public.submit_payment_idempotent('73000000-0000-0000-0000-00000000a002', '73000000-0000-0000-0000-000000000002',
  '73000000-0000-0000-0000-000000000301', ARRAY[:'m1'::date], 150000, 22, 150022,
  pg_temp.proof('73000000-0000-0000-0000-000000000002'::uuid, 'a002'));
RESET ROLE;
SELECT pg_temp.as_user('t73_ketua');
SELECT throws_ok(
  format('SELECT public.record_cash_payment(%L, %L)', '73000000-0000-0000-0000-000000000001', :'m1'),
  'P0001', 'PENDING_TRANSFER_OTHER_MONTHS',
  '5. Bayar tunai satu bulan ditolak bila bukti transfer tertunda mencakup bulan lain'
);
SELECT lives_ok(
  format('SELECT public.record_cash_payment(%L, %L)', '73000000-0000-0000-0000-000000000002', :'m1'),
  '6. Bayar tunai tetap bisa bila bukti tertunda hanya untuk bulan itu'
);
RESET ROLE;
SELECT isnt(
  (SELECT revision_limit_reset_at FROM public.payments
   WHERE house_id = '73000000-0000-0000-0000-000000000002' AND is_cash_payment = FALSE),
  NULL,
  '7. Bukti transfer yang digantikan tunai tidak menghabiskan jatah kirim ulang warga'
);
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE recipient_user_id = '73000000-0000-0000-0000-000000000102'
     AND payload->>'type' = 'payment_superseded_by_cash'),
  1,
  '8. Warga diberi tahu bahwa iurannya dicatat tunai'
);

-- 9-10. Tarif yang dinaikkan bertahap tetap dibandingkan dengan tarif berlaku.
SELECT fr.amount_idr AS rate
FROM public.fee_rates fr
WHERE fr.component_id = (SELECT id FROM public.fee_components WHERE complex_id = :'cx' AND is_routine AND id <> '73000000-0000-0000-0000-000000000401' ORDER BY created_at LIMIT 1)
ORDER BY fr.effective_month DESC LIMIT 1 \gset
SELECT id AS comp FROM public.fee_components WHERE complex_id = :'cx' AND is_routine AND id <> '73000000-0000-0000-0000-000000000401' ORDER BY created_at LIMIT 1 \gset
SELECT (date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::date) + INTERVAL '1 month')::date AS next_month \gset
SELECT pg_temp.as_user('t73_ketua');
SELECT is(
  public.set_fee_rate(:'comp', (:'rate'::bigint) * 2, :'next_month')->>'pending_approval',
  'false',
  '9. Kenaikan dua kali lipat langsung berlaku'
);
SELECT is(
  public.set_fee_rate(:'comp', (:'rate'::bigint) * 4, :'next_month')->>'pending_approval',
  'true',
  '10. Kenaikan berikutnya ke empat kali tarif berlaku tetap butuh persetujuan'
);
RESET ROLE;

-- 11-12. Ambil tawaran shift dari HP Pos hanya untuk satpam yang sedang masuk shift.
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't73_pos', 'Pos Depan', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('73000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id::uuid, :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date + v.d, s.id, v.g::uuid, FALSE, TRUE
FROM public.shifts s,
     (VALUES ('73000000-0000-0000-0000-000000000601', '73000000-0000-0000-0000-000000000222', 0),
             ('73000000-0000-0000-0000-000000000602', '73000000-0000-0000-0000-000000000221', 2)) AS v(id, g, d)
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES (:'cx', '73000000-0000-0000-0000-000000000601', '73000000-0000-0000-0000-000000000222',
        NOW() - INTERVAL '1 hour', NULL, 'selfies/t73b.jpg', 't73_pos');
INSERT INTO public.shift_offers (id, complex_id, assignment_id, reason)
VALUES ('73000000-0000-0000-0000-000000000701', :'cx', '73000000-0000-0000-0000-000000000602', 'Acara keluarga');
SELECT pg_temp.as_user('t73_pos');
SELECT throws_ok(
  $$SELECT public.claim_shift_offer_v2('73000000-0000-0000-0000-000000000701', '73000000-0000-0000-0000-000000000223')$$,
  'P0001', 'FORBIDDEN',
  '11. HP Pos tidak bisa mengambil tawaran shift atas nama satpam yang tidak sedang masuk'
);
SELECT lives_ok(
  $$SELECT public.claim_shift_offer_v2('73000000-0000-0000-0000-000000000701', '73000000-0000-0000-0000-000000000222')$$,
  '12. Satpam yang sedang masuk di HP Pos bisa mengambil tawaran shift'
);
RESET ROLE;

-- 13-14. Keluhan yang sudah ditutup.
INSERT INTO public.complaints (id, complex_id, house_id, reporter_user_id, category, description, status) VALUES
  ('73000000-0000-0000-0000-000000000801', :'cx', '73000000-0000-0000-0000-000000000003', '73000000-0000-0000-0000-000000000103', 'kebersihan', 'Sampah menumpuk', 'rejected'),
  ('73000000-0000-0000-0000-000000000802', :'cx', '73000000-0000-0000-0000-000000000003', '73000000-0000-0000-0000-000000000103', 'kebersihan', 'Selokan mampet', 'resolved');
SELECT pg_temp.as_user('t73_ketua');
SELECT throws_ok(
  format('SELECT public.resolve_complaint(%L, %L)', '73000000-0000-0000-0000-000000000801', :'cx' || '/after/t73.jpg'),
  'P0001', 'ALREADY_CLOSED',
  '13. Keluhan yang sudah ditolak tidak bisa langsung ditandai selesai'
);
SELECT is(
  public.resolve_complaint('73000000-0000-0000-0000-000000000802', :'cx' || '/after/t73.jpg')->>'already_resolved',
  'true',
  '14. Kiriman ulang untuk keluhan yang sudah selesai dianggap berhasil'
);
RESET ROLE;

-- 15. Pengingat iuran siang menghitung sisa tagihan, bukan nilai penuhnya.
INSERT INTO public.bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
VALUES (:'cx', '73000000-0000-0000-0000-000000000003', '73000000-0000-0000-0000-000000000401', :'m2', 'Iuran Uji T73', 150000, 100000, 'unpaid');
SELECT public.job_daily_unpaid_noon_reminder((NOW() AT TIME ZONE 'Asia/Jakarta')::date);
SELECT is(
  (SELECT (payload->>'total_unpaid_idr')::bigint FROM public.notification_outbox
   WHERE recipient_user_id = '73000000-0000-0000-0000-000000000103'
     AND payload->>'type' = 'bill_daily_noon_reminder'),
  50000::bigint,
  '15. Pengingat menyebut sisa Rp50.000 untuk tagihan yang sudah dibayar sebagian'
);

-- 16-19. Sinkron perubahan menandai bagian data yang dulu terlewat.
SELECT pg_temp.as_user('t73_ketua');
SELECT public.get_changes_since(NOW() - INTERVAL '1 minute') AS changes \gset
RESET ROLE;
SELECT ok(
  (:'changes'::jsonb)->'changed_slices' ? 'schedule',
  '16. Jadwal dan tawaran shift ikut terdeteksi'
);
SELECT ok(
  (:'changes'::jsonb)->'changed_slices' ? 'finance',
  '17. Tarif iuran dan kas ikut terdeteksi'
);
SELECT ok(
  (:'changes'::jsonb)->'changed_slices' ? 'community',
  '18. Keluhan ikut terdeteksi'
);
SELECT pg_temp.as_user('t73_ketua');
SELECT is(
  jsonb_array_length(public.get_changes_since(NOW() + INTERVAL '1 hour')->'changed_tables'),
  0,
  '19. Tidak ada perubahan setelah waktu yang diminta'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
