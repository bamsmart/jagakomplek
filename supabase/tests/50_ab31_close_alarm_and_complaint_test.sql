-- supabase/tests/50_ab31_close_alarm_and_complaint_test.sql
-- AB-31: alarm darurat dan keluhan hanya ditutup oleh yang berhak, pelapor diberi tahu.
BEGIN;
SELECT plan(11);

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

SELECT pg_temp.as_user('t50_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T50', 'Ketua T50', '081250000101',
  'A', '01', 'occupied', 'BCA', '5012223334', 'Ketua T50',
  100000, 50000, 'op-t50-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't50_ketua' \gset

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('50000000-0000-0000-0000-000000000011', :'cx', 'B', '01', 'B', 501, 'occupied');
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('50000000-0000-0000-0000-000000000111', :'cx', 't50_warga', 'Warga T50', '081250000111', 'warga', TRUE),
  ('50000000-0000-0000-0000-000000000121', :'cx', 't50_satpam_a', 'Pak Anto', '081250000121', 'satpam', TRUE),
  ('50000000-0000-0000-0000-000000000122', :'cx', 't50_satpam_b', 'Pak Budi', '081250000122', 'satpam', TRUE);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx', '50000000-0000-0000-0000-000000000011', '50000000-0000-0000-0000-000000000111', 'owner', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES
  ('50000000-0000-0000-0000-000000000221', :'cx', '50000000-0000-0000-0000-000000000121', 'permanent', 'post_shared', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('50000000-0000-0000-0000-000000000222', :'cx', '50000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't50_pos_a', 'Pos Depan', :'ketua_id'), (:'cx', 't50_pos_b', 'Pos Belakang', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('50000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '50000000-0000-0000-0000-000000000601', :'cx'::uuid, CURRENT_DATE, s.id,
       '50000000-0000-0000-0000-000000000221'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
-- Pak Anto masuk shift di Pos Depan. Pak Budi tidak sedang shift.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub)
VALUES (:'cx', '50000000-0000-0000-0000-000000000601', '50000000-0000-0000-0000-000000000221',
        NOW(), 'selfies/t50.jpg', 't50_pos_a');

INSERT INTO public.emergency_alerts (id, complex_id, house_id, triggered_by, incident_type, status)
VALUES
  ('50000000-0000-0000-0000-00000000e001', :'cx', '50000000-0000-0000-0000-000000000011', '50000000-0000-0000-0000-000000000111', 'maling', 'sent'),
  ('50000000-0000-0000-0000-00000000e002', :'cx', '50000000-0000-0000-0000-000000000011', '50000000-0000-0000-0000-000000000111', 'maling', 'sent');

-- 1. HP Pos tanpa satpam bertugas tidak bisa menutup alarm.
SELECT pg_temp.as_user('t50_pos_b');
SELECT throws_ok($q$SELECT public.resolve_emergency_alert('50000000-0000-0000-0000-00000000e001', 'resolved')$q$,
  'P0001', 'NO_ACTIVE_SHIFT', '1. HP Pos tanpa satpam bertugas tidak bisa menutup alarm');
RESET ROLE;

-- 2. Satpam tidak bisa menandai salah tekan.
SELECT pg_temp.as_user('t50_pos_a');
SELECT throws_ok($q$SELECT public.resolve_emergency_alert('50000000-0000-0000-0000-00000000e001', 'false_alarm_cancelled')$q$,
  'P0001', 'FORBIDDEN', '2. Satpam tidak bisa menandai alarm sebagai salah tekan');
-- 3. Satpam yang bertugas bisa menandai selesai ditangani.
SELECT is(public.resolve_emergency_alert('50000000-0000-0000-0000-00000000e001', 'resolved', 'Aman')->>'status',
  'resolved', '3. Satpam yang bertugas bisa menandai alarm selesai');
RESET ROLE;

-- 4. Pelapor diberi tahu siapa yang menutup.
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = '50000000-0000-0000-0000-000000000111'
    AND payload->>'type' = 'emergency_closed' AND body LIKE '%Pak Anto%'
), '4. Pelapor diberi tahu alarm ditutup oleh siapa');
-- 5. Pengurus juga diberi tahu.
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = :'ketua_id' AND payload->>'type' = 'emergency_closed'
), '5. Pengurus diberi tahu alarm ditutup');

-- 6. Satpam dengan akun pribadi yang tidak sedang shift tidak bisa menutup alarm.
SELECT pg_temp.as_user('t50_satpam_b');
SELECT throws_ok($q$SELECT public.resolve_emergency_alert('50000000-0000-0000-0000-00000000e002', 'resolved')$q$,
  'P0001', 'NO_ACTIVE_SHIFT', '6. Satpam yang tidak sedang shift tidak bisa menutup alarm');
RESET ROLE;

-- 7. Pelapor tetap bisa membatalkan salah tekan.
SELECT pg_temp.as_user('t50_warga');
SELECT is(public.resolve_emergency_alert('50000000-0000-0000-0000-00000000e002', 'false_alarm_cancelled')->>'status',
  'false_alarm_cancelled', '7. Pelapor bisa membatalkan alarm salah tekan');
RESET ROLE;

-- Keluhan.
INSERT INTO public.complaints (id, complex_id, house_id, reporter_user_id, category, description, status, assigned_to)
VALUES
  ('50000000-0000-0000-0000-00000000c001', :'cx', '50000000-0000-0000-0000-000000000011', '50000000-0000-0000-0000-000000000111',
   'sampah', 'Sampah menumpuk', 'in_progress', '50000000-0000-0000-0000-000000000121'),
  ('50000000-0000-0000-0000-00000000c002', :'cx', '50000000-0000-0000-0000-000000000011', '50000000-0000-0000-0000-000000000111',
   'Keamanan', 'Satpam tidur saat jaga', 'in_progress', '50000000-0000-0000-0000-000000000121');

INSERT INTO storage.objects (bucket_id, name) VALUES ('complaints', :'cx' || '/after.jpg');

-- 8. Satpam lain tidak bisa menutup keluhan yang bukan tugasnya.
SELECT pg_temp.as_user('t50_satpam_b');
SELECT throws_ok(format($q$SELECT public.resolve_complaint('50000000-0000-0000-0000-00000000c001', %L)$q$, :'cx' || '/after.jpg'),
  'P0001', 'FORBIDDEN', '8. Satpam B tidak bisa menutup keluhan yang ditugaskan ke satpam A');
RESET ROLE;

-- 9. Satpam yang ditugaskan (lewat HP Pos tempat ia bertugas) bisa menutup; pelapor diberi tahu.
SELECT pg_temp.as_user('t50_pos_a');
SELECT public.resolve_complaint('50000000-0000-0000-0000-00000000c001', :'cx' || '/after.jpg');
-- 10. Keluhan keamanan tidak bisa ditutup satpam.
SELECT throws_ok(format($q$SELECT public.resolve_complaint('50000000-0000-0000-0000-00000000c002', %L)$q$, :'cx' || '/after.jpg'),
  'P0001', 'FORBIDDEN', '10. Keluhan keamanan tidak bisa ditutup satpam');
RESET ROLE;
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = '50000000-0000-0000-0000-000000000111'
    AND payload->>'type' = 'complaint_resolved'
    AND payload->>'complaint_id' = '50000000-0000-0000-0000-00000000c001'
), '9. Satpam yang ditugaskan menutup keluhan dan pelapor diberi tahu');

-- 11. Pengurus bisa menutup keluhan keamanan.
SELECT pg_temp.as_user('t50_ketua');
SELECT is(public.resolve_complaint('50000000-0000-0000-0000-00000000c002', :'cx' || '/after.jpg')->>'status',
  'resolved', '11. Pengurus bisa menutup keluhan keamanan');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
