-- supabase/tests/89_sakelar_notifikasi_test.sql
-- 0136: sakelar notifikasi warga dipakai saat server mengirim.
BEGIN;
SELECT plan(9);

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

SELECT pg_temp.as_user('t89_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T89', 'Ketua T89', '081289000101',
  'A', '01', 'occupied', 'BCA', '8912223334', 'Ketua T89',
  100000, 50000, 'op-t89-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('89000000-0000-0000-0000-000000000121', :'cx', 't89_a', 'Warga A', '081289000121', 'warga', TRUE),
  ('89000000-0000-0000-0000-000000000122', :'cx', 't89_b', 'Warga B', '081289000122', 'warga', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, status, unique_code) VALUES
  ('89000000-0000-0000-0000-000000000301', :'cx', 'B', '01', '-', 'occupied', 891),
  ('89000000-0000-0000-0000-000000000302', :'cx', 'B', '02', '-', 'occupied', 892);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx', '89000000-0000-0000-0000-000000000301', '89000000-0000-0000-0000-000000000121', 'owner', TRUE),
  (:'cx', '89000000-0000-0000-0000-000000000302', '89000000-0000-0000-0000-000000000122', 'owner', TRUE);
DELETE FROM public.bills WHERE complex_id = :'cx';
INSERT INTO public.bills (complex_id, house_id, item_label, billing_month, amount_idr, status)
SELECT :'cx'::uuid, h.id, 'Iuran keamanan',
  date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date, 100000, 'unpaid'
FROM public.houses h
WHERE h.id IN ('89000000-0000-0000-0000-000000000301', '89000000-0000-0000-0000-000000000302');

-- Warga A mematikan keduanya, warga B membiarkan bawaan.
SELECT pg_temp.as_user('t89_a');
SELECT is(public.get_my_session_profile() ->> 'announcement_push_enabled', 'true',
  '1. Bawaan: pengumuman dikirim ke HP');
SELECT public.set_announcement_push(FALSE);
SELECT public.update_notification_preferences(FALSE);
SELECT is(public.get_my_session_profile() ->> 'announcement_push_enabled', 'false',
  '2. Pilihan tersimpan dan ikut di profil sesi');
RESET ROLE;
SELECT ok((SELECT announcement_push_enabled FROM public.users WHERE id = '89000000-0000-0000-0000-000000000122'),
  '3. Pilihan warga lain tidak ikut berubah');

DELETE FROM public.notification_outbox WHERE complex_id = :'cx';
SELECT pg_temp.as_user('t89_ketua');
SELECT public.publish_announcement('Kerja bakti', 'Minggu pagi di taman.', FALSE);
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.notification_outbox
  WHERE recipient_user_id = '89000000-0000-0000-0000-000000000121' AND payload ->> 'type' = 'announcement'),
  0, '4. Warga yang mematikan pengumuman tidak dikirimi');
SELECT is((SELECT count(*)::int FROM public.notification_outbox
  WHERE recipient_user_id = '89000000-0000-0000-0000-000000000122' AND payload ->> 'type' = 'announcement'),
  1, '5. Warga lain tetap dikirimi');

SELECT public.job_daily_unpaid_noon_reminder();
SELECT is((SELECT count(*)::int FROM public.notification_outbox
  WHERE recipient_user_id = '89000000-0000-0000-0000-000000000121' AND payload ->> 'type' = 'bill_daily_noon_reminder'),
  0, '6. Warga yang mematikan pengingat iuran tidak diingatkan');
SELECT is((SELECT count(*)::int FROM public.notification_outbox
  WHERE recipient_user_id = '89000000-0000-0000-0000-000000000122' AND payload ->> 'type' = 'bill_daily_noon_reminder'),
  1, '7. Warga lain tetap diingatkan');

SELECT ok(NOT has_function_privilege('anon', 'public.set_announcement_push(boolean)', 'EXECUTE'),
  '8. Tanpa login tidak bisa mengubah pilihan');
SELECT pg_temp.as_user('t89_asing');
SELECT throws_ok($$SELECT public.set_announcement_push(FALSE)$$, NULL, NULL,
  '9. Akun tanpa komplek ditolak');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
