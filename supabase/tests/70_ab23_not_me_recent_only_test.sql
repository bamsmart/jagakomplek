-- supabase/tests/70_ab23_not_me_recent_only_test.sql
-- AB-23: "Bukan saya" hanya untuk absen baru, sekali per absen, kunci 24 jam.
BEGIN;
SELECT plan(10);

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

SELECT pg_temp.as_user('t70_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T70', 'Ketua T70', '081270000101',
  'A', '01', 'occupied', 'BCA', '7012223334', 'Ketua T70',
  100000, 50000, 'op-t70-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('70000000-0000-0000-0000-000000000121', :'cx', 't70_satpam', 'Pak Anto', '081270000121', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('70000000-0000-0000-0000-000000000221', :'cx', '70000000-0000-0000-0000-000000000121',
   'permanent', 'personal', crypt('739182', gen_salt('bf')), CURRENT_DATE - 30);
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('70000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id::uuid, :'cx'::uuid, CURRENT_DATE - v.d, s.id, '70000000-0000-0000-0000-000000000221', FALSE, TRUE
FROM public.shifts s,
     (VALUES ('70000000-0000-0000-0000-000000000601', 3),
             ('70000000-0000-0000-0000-000000000602', 0)) AS v(id, d)
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
-- Absen lama (3 hari lalu, sudah selesai) dan absen yang sedang berjalan.
INSERT INTO public.attendance (id, complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url) VALUES
  ('70000000-0000-0000-0000-000000000701', :'cx', '70000000-0000-0000-0000-000000000601',
   '70000000-0000-0000-0000-000000000221', NOW() - INTERVAL '3 days', NOW() - INTERVAL '3 days' + INTERVAL '8 hours', 'selfies/t70a.jpg'),
  ('70000000-0000-0000-0000-000000000702', :'cx', '70000000-0000-0000-0000-000000000602',
   '70000000-0000-0000-0000-000000000221', NOW() - INTERVAL '1 hour', NULL, 'selfies/t70b.jpg');

SELECT pg_temp.as_user('t70_satpam');
SELECT throws_ok(
  $$SELECT public.report_unauthorized_shift_checkin('70000000-0000-0000-0000-000000000701')$$,
  'P0001', 'ATTENDANCE_TOO_OLD', '1. Absen 3 hari lalu tidak bisa disanggah');
RESET ROLE;
SELECT is((SELECT hijack_reported_at FROM public.attendance WHERE id = '70000000-0000-0000-0000-000000000701'),
  NULL, '2. Absen lama tidak ditandai');
SELECT is((SELECT pin_locked_until FROM public.guards WHERE id = '70000000-0000-0000-0000-000000000221'),
  NULL, '3. PIN tidak terkunci karena sanggahan yang ditolak');

SELECT pg_temp.as_user('t70_satpam');
SELECT ok((public.report_unauthorized_shift_checkin('70000000-0000-0000-0000-000000000702') ->> 'pin_locked')::boolean,
  '4. Absen yang sedang berjalan bisa disanggah');
RESET ROLE;
SELECT ok(
  (SELECT pin_locked_until BETWEEN NOW() + INTERVAL '23 hours' AND NOW() + INTERVAL '25 hours'
   FROM public.guards WHERE id = '70000000-0000-0000-0000-000000000221'),
  '5. PIN dikunci sekitar 24 jam, bukan 365 hari');
SELECT isnt((SELECT logout_at FROM public.attendance WHERE id = '70000000-0000-0000-0000-000000000702'),
  NULL, '6. Shift yang disanggah langsung diakhiri');
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE complex_id = :'cx' AND payload ->> 'type' = 'shift_hijack_reported'),
  2, '7. Koordinator keamanan dan ketua diberi tahu');

SELECT pg_temp.as_user('t70_satpam');
SELECT ok((public.report_unauthorized_shift_checkin('70000000-0000-0000-0000-000000000702') ->> 'already_reported')::boolean,
  '8. Tekan ulang pada absen yang sama tidak diproses lagi');
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE complex_id = :'cx' AND payload ->> 'type' = 'shift_hijack_reported'),
  2, '9. Tekan ulang tidak mengirim peringatan baru');

-- 10. Absen yang selesai 5 jam lalu masih bisa disanggah.
UPDATE public.attendance SET logout_at = NOW() - INTERVAL '5 hours', login_at = NOW() - INTERVAL '13 hours'
WHERE id = '70000000-0000-0000-0000-000000000701';
UPDATE public.attendance SET login_at = NOW() - INTERVAL '30 hours'
WHERE id = '70000000-0000-0000-0000-000000000702';
SELECT pg_temp.as_user('t70_satpam');
SELECT lives_ok($$SELECT public.report_unauthorized_shift_checkin('70000000-0000-0000-0000-000000000701')$$,
  '10. Absen yang selesai kurang dari 12 jam lalu masih bisa disanggah');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
