-- supabase/tests/51_ab28_patrol_needs_shift_and_qr_test.sql
-- AB-28: foto patroli hanya dari satpam yang bertugas, titik wajib, QR titik bila modul menyala.
BEGIN;
SELECT plan(12);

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

CREATE OR REPLACE FUNCTION pg_temp.patrol(p_guard UUID, p_cp UUID, p_sha TEXT,
  p_at TIMESTAMPTZ DEFAULT NOW(), p_qr TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.submit_patrol_photo_idempotent(
    gen_random_uuid(), NULL, p_cp, p_guard, 'patrol/t51/' || p_sha || '.jpg', p_sha, 'dh',
    -6.2, 106.8, 5, FALSE, 100000, p_at, FALSE, NULL, NULL, p_qr);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.patrol(UUID, UUID, TEXT, TIMESTAMPTZ, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t51_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T51', 'Ketua T51', '081251000101',
  'A', '01', 'occupied', 'BCA', '5112223334', 'Ketua T51',
  100000, 50000, 'op-t51-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't51_ketua' \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('51000000-0000-0000-0000-000000000121', :'cx', 't51_satpam_a', 'Pak Anto', '081251000121', 'satpam', TRUE),
  ('51000000-0000-0000-0000-000000000122', :'cx', 't51_satpam_b', 'Pak Budi', '081251000122', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES
  ('51000000-0000-0000-0000-000000000221', :'cx', '51000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('51000000-0000-0000-0000-000000000222', :'cx', '51000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't51_pos', 'Pos Depan', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES
  ('51000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji A', 0, 8),
  ('51000000-0000-0000-0000-000000000502', :'cx', 'malam', 'Shift Uji B', 8, 16)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '51000000-0000-0000-0000-000000000601', :'cx'::uuid, CURRENT_DATE, s.id,
       '51000000-0000-0000-0000-000000000221'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '51000000-0000-0000-0000-000000000602', :'cx'::uuid, CURRENT_DATE, s.id,
       '51000000-0000-0000-0000-000000000222'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'malam';
-- Pak Anto sedang shift di HP-nya sendiri. Pak Budi sudah keluar shift dua jam lalu.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES
  (:'cx', '51000000-0000-0000-0000-000000000601', '51000000-0000-0000-0000-000000000221',
   NOW() - INTERVAL '1 hour', NULL, 'selfies/t51a.jpg', 't51_satpam_a'),
  (:'cx', '51000000-0000-0000-0000-000000000602', '51000000-0000-0000-0000-000000000222',
   NOW() - INTERVAL '6 hours', NOW() - INTERVAL '2 hours', 'selfies/t51b.jpg', 't51_satpam_b');

INSERT INTO public.checkpoints (id, complex_id, name, latitude, longitude, qr_secret, updated_at)
VALUES ('51000000-0000-0000-0000-00000000c001', :'cx', 'Gerbang', -6.2, 106.8, 'rahasia-t51', NOW() - INTERVAL '1 day');
SELECT app.checkpoint_qr_token('51000000-0000-0000-0000-00000000c001', 'rahasia-t51') AS qr_token \gset

-- 1. Satpam yang sudah keluar shift tidak bisa mengirim foto patroli baru.
SELECT pg_temp.as_user('t51_satpam_b');
SELECT throws_ok($q$SELECT pg_temp.patrol('51000000-0000-0000-0000-000000000222', '51000000-0000-0000-0000-00000000c001', 'b1')$q$,
  'P0001', 'NO_ACTIVE_SHIFT', '1. Satpam yang tidak sedang shift ditolak');
-- 2. Foto antrean offline yang diambil saat shift tetap diterima.
SELECT ok(pg_temp.patrol('51000000-0000-0000-0000-000000000222', '51000000-0000-0000-0000-00000000c001', 'b2',
  NOW() - INTERVAL '3 hours') ? 'photo_id', '2. Foto offline dari dalam jam shift tetap diterima');
RESET ROLE;

-- 3. Titik patroli wajib setelah komplek punya titik.
SELECT pg_temp.as_user('t51_satpam_a');
SELECT throws_ok($q$SELECT pg_temp.patrol('51000000-0000-0000-0000-000000000221', NULL, 'a1')$q$,
  'P0001', 'CHECKPOINT_REQUIRED', '3. Foto tanpa titik ditolak bila komplek sudah punya titik');
-- 4. Modul QR mati: foto di titik diterima tanpa QR.
SELECT ok(pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'a2') ? 'photo_id',
  '4. Tanpa modul QR, foto di titik diterima');
RESET ROLE;

-- 5. HP Pos tidak bisa mengirim atas nama satpam yang absennya bukan di HP Pos itu.
SELECT pg_temp.as_user('t51_pos');
SELECT throws_ok($q$SELECT pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'p1')$q$,
  'P0001', 'NO_ACTIVE_SHIFT', '5. HP Pos tidak bisa mengirim patroli satpam yang tidak absen di HP itu');
RESET ROLE;

-- Nyalakan modul QR titik patroli.
UPDATE public.configurations
SET config_value = config_value || '{"qrCheckpoint": true}'::jsonb
WHERE complex_id = :'cx' AND config_key = 'feature_flags';
SELECT ok(app.feature_flag_on(:'cx', 'qrCheckpoint'), 'Modul QR menyala');

SELECT pg_temp.as_user('t51_satpam_a');
-- 7. Tanpa QR ditolak.
SELECT throws_ok($q$SELECT pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'a3')$q$,
  'P0001', 'QR_REQUIRED', '7. Modul QR menyala: foto tanpa QR ditolak');
-- 8. QR salah ditolak.
SELECT throws_ok($q$SELECT pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'a4', NOW(), 'abc123')$q$,
  'P0001', 'QR_INVALID', '8. QR yang salah ditolak');
-- 9. QR benar diterima.
SELECT ok(pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'a5', NOW(), :'qr_token') ? 'photo_id',
  '9. QR yang benar diterima');
-- 10. Isi QR lengkap juga diterima.
SELECT ok(pg_temp.patrol('51000000-0000-0000-0000-000000000221', '51000000-0000-0000-0000-00000000c001', 'a6', NOW(),
  'jagakomplek:cp:51000000-0000-0000-0000-00000000c001:' || :'qr_token') ? 'photo_id',
  '10. Isi QR lengkap diterima');
-- 11. Satpam tidak bisa mengambil daftar QR untuk dicetak.
SELECT throws_ok($q$SELECT * FROM public.list_checkpoint_qr_codes()$q$,
  'P0001', 'FORBIDDEN', '11. Hanya pengurus yang bisa mengambil QR titik');
RESET ROLE;

-- 12. Pengurus mendapat isi QR yang cocok untuk dicetak.
SELECT pg_temp.as_user('t51_ketua');
SELECT is((SELECT qr_payload FROM public.list_checkpoint_qr_codes()
           WHERE checkpoint_id = '51000000-0000-0000-0000-00000000c001'),
  'jagakomplek:cp:51000000-0000-0000-0000-00000000c001:' || :'qr_token',
  '12. Pengurus mendapat isi QR titik untuk dicetak');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
