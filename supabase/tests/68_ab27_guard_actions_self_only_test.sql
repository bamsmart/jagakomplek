-- supabase/tests/68_ab27_guard_actions_self_only_test.sql
-- AB-27: satpam hanya bertindak untuk dirinya sendiri; HP Pos hanya untuk
-- satpam yang sedang masuk shift di situ, dengan PIN untuk kasbon, izin dan
-- akhiri shift; tanggal aktivitas tambahan dari jam server.
BEGIN;
SELECT plan(22);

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

SELECT pg_temp.as_user('t68_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T68', 'Ketua T68', '081268000101',
  'A', '01', 'occupied', 'BCA', '6812223334', 'Ketua T68',
  100000, 50000, 'op-t68-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't68_ketua' \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('68000000-0000-0000-0000-000000000121', :'cx', 't68_satpam_a', 'Pak Anto', '081268000121', 'satpam', TRUE),
  ('68000000-0000-0000-0000-000000000122', :'cx', NULL, 'Pak Budi', '081268000122', 'satpam', TRUE),
  ('68000000-0000-0000-0000-000000000123', :'cx', NULL, 'Pak Cecep', '081268000123', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('68000000-0000-0000-0000-000000000221', :'cx', '68000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('739182', gen_salt('bf')), CURRENT_DATE),
  ('68000000-0000-0000-0000-000000000222', :'cx', '68000000-0000-0000-0000-000000000122', 'permanent', 'post_shared', crypt('482915', gen_salt('bf')), CURRENT_DATE),
  ('68000000-0000-0000-0000-000000000223', :'cx', '68000000-0000-0000-0000-000000000123', 'permanent', 'post_shared', crypt('615384', gen_salt('bf')), CURRENT_DATE);
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't68_pos', 'Pos Depan', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('68000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id::uuid, :'cx'::uuid, CURRENT_DATE + v.d, s.id, v.g::uuid, FALSE, TRUE
FROM public.shifts s,
     (VALUES ('68000000-0000-0000-0000-000000000601', '68000000-0000-0000-0000-000000000222', 0),
             ('68000000-0000-0000-0000-000000000602', '68000000-0000-0000-0000-000000000222', 2),
             ('68000000-0000-0000-0000-000000000603', '68000000-0000-0000-0000-000000000221', 3)) AS v(id, g, d)
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
-- Pak Budi sedang masuk shift di HP Pos. Pak Cecep tidak.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES (:'cx', '68000000-0000-0000-0000-000000000601', '68000000-0000-0000-0000-000000000222',
        NOW() - INTERVAL '1 hour', NULL, 'selfies/t68b.jpg', 't68_pos');

-- 1-2. Akun pribadi satpam: untuk diri sendiri boleh, untuk orang lain tidak.
SELECT pg_temp.as_user('t68_satpam_a');
SELECT throws_ok(
  $$SELECT public.request_cash_advance('68000000-0000-0000-0000-000000000222', 200000, 'Pinjam', gen_random_uuid())$$,
  'P0001', 'FORBIDDEN',
  '1. Satpam A tidak bisa mengajukan kasbon atas nama satpam B'
);
SELECT lives_ok(
  $$SELECT public.request_cash_advance('68000000-0000-0000-0000-000000000221', 200000, 'Biaya sekolah', gen_random_uuid())$$,
  '2. Satpam A tetap bisa mengajukan kasbon untuk dirinya sendiri'
);

-- 3-4. Izin dan konfirmasi jadwal satpam lain ditolak.
SELECT throws_ok(
  $$SELECT public.request_leave_or_swap('68000000-0000-0000-0000-000000000222', '68000000-0000-0000-0000-000000000602', 'izin', 'Acara keluarga')$$,
  'P0001', 'FORBIDDEN',
  '3. Satpam A tidak bisa mengajukan izin untuk shift satpam B'
);
SELECT throws_ok(
  $$SELECT public.acknowledge_schedule_change('68000000-0000-0000-0000-000000000602')$$,
  'P0001', 'FORBIDDEN',
  '4. Satpam A tidak bisa mengonfirmasi jadwal satpam B'
);

-- 5. Satpam A tidak bisa mengakhiri shift satpam B.
SELECT throws_ok(
  $$SELECT public.guard_end_shift('68000000-0000-0000-0000-000000000222')$$,
  'P0001', 'FORBIDDEN',
  '5. Satpam A tidak bisa mengakhiri shift satpam B'
);

-- 6-8. Aktivitas tambahan: tanggal dari jam server dan hanya untuk diri sendiri.
SELECT throws_ok(
  $$SELECT public.submit_extra_activity_idempotent(gen_random_uuid(), '68000000-0000-0000-0000-000000000221', 'bersih_got', '',
      'patrol-photos/a1.jpg', 'patrol-photos/a2.jpg', NOW() - INTERVAL '3 days')$$,
  'P0001', 'INVALID_DATE',
  '6. Aktivitas dengan tanggal 3 hari lalu ditolak'
);
SELECT throws_ok(
  $$SELECT public.submit_extra_activity_idempotent(gen_random_uuid(), '68000000-0000-0000-0000-000000000222', 'bersih_got', '',
      'patrol-photos/a1.jpg', 'patrol-photos/a2.jpg', NOW())$$,
  'P0001', 'FORBIDDEN',
  '7. Satpam A tidak bisa mengirim aktivitas atas nama satpam B'
);
RESET ROLE;
INSERT INTO storage.objects (bucket_id, name) VALUES
  ('patrol-photos', :'cx' || '/a1.jpg'), ('patrol-photos', :'cx' || '/a2.jpg');
SELECT pg_temp.as_user('t68_satpam_a');
SELECT is(
  (public.submit_extra_activity_idempotent(gen_random_uuid(), '68000000-0000-0000-0000-000000000221', 'bersih_got', '',
      :'cx' || '/a1.jpg', :'cx' || '/a2.jpg', NOW() - INTERVAL '2 hours') ->> 'status'),
  'pending',
  '8. Aktivitas sendiri dari 2 jam lalu (antrean offline) tetap diterima'
);
RESET ROLE;

-- 9-18. HP Pos.
SELECT pg_temp.as_user('t68_pos');
SELECT throws_ok(
  $$SELECT public.request_cash_advance('68000000-0000-0000-0000-000000000223', 200000, 'Pinjam', gen_random_uuid())$$,
  'P0001', 'FORBIDDEN',
  '9. HP Pos tidak bisa mengajukan kasbon untuk satpam yang tidak masuk shift di situ'
);
SELECT throws_ok(
  $$SELECT public.request_cash_advance('68000000-0000-0000-0000-000000000222', 200000, 'Pinjam', gen_random_uuid())$$,
  'P0001', 'PIN_REQUIRED',
  '10. Kasbon dari HP Pos tanpa PIN ditolak'
);
SELECT is(
  public.confirm_guard_pin('68000000-0000-0000-0000-000000000222', '000000') ->> 'code',
  'INVALID_PIN',
  '11. PIN salah ditolak'
);
SELECT throws_ok(
  $$SELECT public.confirm_guard_pin('68000000-0000-0000-0000-000000000223', '615384')$$,
  'P0001', 'FORBIDDEN',
  '12. PIN satpam yang tidak masuk shift di HP ini tidak bisa diperiksa'
);
SELECT is(
  (public.confirm_guard_pin('68000000-0000-0000-0000-000000000222', '482915') ->> 'ok')::boolean,
  TRUE,
  '13. PIN benar diterima'
);
SELECT lives_ok(
  $$SELECT public.request_cash_advance('68000000-0000-0000-0000-000000000222', 200000, 'Biaya berobat', gen_random_uuid())$$,
  '14. Kasbon dari HP Pos dengan PIN berhasil'
);
SELECT throws_ok(
  $$SELECT public.request_leave_or_swap('68000000-0000-0000-0000-000000000222', '68000000-0000-0000-0000-000000000602', 'izin', 'Acara keluarga')$$,
  'P0001', 'PIN_REQUIRED',
  '15. PIN berlaku sekali: izin berikutnya perlu PIN lagi'
);
SELECT is(
  (public.confirm_guard_pin('68000000-0000-0000-0000-000000000222', '482915') ->> 'ok')::boolean,
  TRUE,
  '16. PIN benar diterima lagi'
);
SELECT lives_ok(
  $$SELECT public.request_leave_or_swap('68000000-0000-0000-0000-000000000222', '68000000-0000-0000-0000-000000000602', 'izin', 'Acara keluarga')$$,
  '17. Izin dari HP Pos dengan PIN berhasil'
);
SELECT lives_ok(
  $$SELECT public.acknowledge_schedule_change('68000000-0000-0000-0000-000000000602')$$,
  '18. HP Pos bisa mengonfirmasi jadwal satpam yang masuk shift di situ tanpa PIN'
);
SELECT throws_ok(
  $$SELECT public.guard_end_shift('68000000-0000-0000-0000-000000000222')$$,
  'P0001', 'PIN_REQUIRED',
  '19. HP Pos mengakhiri shift tanpa PIN ditolak'
);
RESET ROLE;

-- 20. PIN yang dikonfirmasi lebih dari 5 menit lalu tidak berlaku.
SELECT pg_temp.as_user('t68_pos');
SELECT public.confirm_guard_pin('68000000-0000-0000-0000-000000000222', '482915');
RESET ROLE;
SELECT set_config('request.jwt.claims', '', TRUE);
UPDATE app.guard_pin_confirmations SET confirmed_at = NOW() - INTERVAL '6 minutes'
WHERE guard_id = '68000000-0000-0000-0000-000000000222';
SELECT pg_temp.as_user('t68_pos');
SELECT throws_ok(
  $$SELECT public.guard_end_shift('68000000-0000-0000-0000-000000000222')$$,
  'P0001', 'PIN_REQUIRED',
  '20. PIN lebih dari 5 menit lalu harus dimasukkan ulang'
);
SELECT public.confirm_guard_pin('68000000-0000-0000-0000-000000000222', '482915');
SELECT is(
  public.guard_end_shift('68000000-0000-0000-0000-000000000222'),
  1,
  '21. HP Pos mengakhiri shift dengan PIN berhasil'
);
RESET ROLE;

-- 22. Pengurus inti tetap bisa mengakhiri shift tanpa PIN.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES (:'cx', '68000000-0000-0000-0000-000000000603', '68000000-0000-0000-0000-000000000221',
        NOW() - INTERVAL '1 hour', NULL, 'selfies/t68a.jpg', NULL);
SELECT pg_temp.as_user('t68_ketua');
SELECT is(
  public.guard_end_shift('68000000-0000-0000-0000-000000000221'),
  1,
  '22. Pengurus inti mengakhiri shift tanpa PIN'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
