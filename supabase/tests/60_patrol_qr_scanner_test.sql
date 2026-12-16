-- supabase/tests/60_patrol_qr_scanner_test.sql
-- Pemindai QR patroli: kode cadangan 8 huruf dan rahasia QR untuk semua titik.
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

CREATE OR REPLACE FUNCTION pg_temp.patrol(p_guard UUID, p_cp UUID, p_sha TEXT,
  p_at TIMESTAMPTZ DEFAULT NOW(), p_qr TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.submit_patrol_photo_idempotent(
    gen_random_uuid(), NULL, p_cp, p_guard, 'patrol/t60/' || p_sha || '.jpg', p_sha, 'dh',
    -6.2, 106.8, 5, FALSE, 100000, p_at, FALSE, NULL, NULL, p_qr);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.patrol(UUID, UUID, TEXT, TIMESTAMPTZ, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t60_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T60', 'Ketua T60', '081260000101',
  'A', '01', 'occupied', 'BCA', '6012223334', 'Ketua T60',
  100000, 50000, 'op-t60-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't60_ketua' \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('60000000-0000-0000-0000-000000000121', :'cx', 't60_satpam_a', 'Pak Anto', '081260000121', 'satpam', TRUE),
  ('60000000-0000-0000-0000-000000000122', :'cx', 't60_satpam_b', 'Pak Budi', '081260000122', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES
  ('60000000-0000-0000-0000-000000000221', :'cx', '60000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('60000000-0000-0000-0000-000000000222', :'cx', '60000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx', 't60_pos', 'Pos Depan', :'ketua_id');
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES
  ('60000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji A', 0, 8),
  ('60000000-0000-0000-0000-000000000502', :'cx', 'malam', 'Shift Uji B', 8, 16)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '60000000-0000-0000-0000-000000000601', :'cx'::uuid, CURRENT_DATE, s.id,
       '60000000-0000-0000-0000-000000000221'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '60000000-0000-0000-0000-000000000602', :'cx'::uuid, CURRENT_DATE, s.id,
       '60000000-0000-0000-0000-000000000222'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'malam';
-- Pak Anto sedang shift di HP-nya sendiri. Pak Budi sudah keluar shift dua jam lalu.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url, session_sub)
VALUES
  (:'cx', '60000000-0000-0000-0000-000000000601', '60000000-0000-0000-0000-000000000221',
   NOW() - INTERVAL '1 hour', NULL, 'selfies/t60a.jpg', 't60_satpam_a'),
  (:'cx', '60000000-0000-0000-0000-000000000602', '60000000-0000-0000-0000-000000000222',
   NOW() - INTERVAL '6 hours', NOW() - INTERVAL '2 hours', 'selfies/t60b.jpg', 't60_satpam_b');

INSERT INTO public.checkpoints (id, complex_id, name, latitude, longitude, qr_secret, updated_at)
VALUES ('60000000-0000-0000-0000-00000000c001', :'cx', 'Gerbang', -6.2, 106.8, 'rahasia-t60', NOW() - INTERVAL '1 day');
SELECT app.checkpoint_qr_token('60000000-0000-0000-0000-00000000c001', 'rahasia-t60') AS qr_token \gset


-- Titik baru dari pengurus selalu punya rahasia QR.
INSERT INTO public.checkpoints (id, complex_id, name, latitude, longitude, updated_at)
VALUES ('60000000-0000-0000-0000-00000000c002', :'cx', 'Taman', -6.2, 106.8, NOW() - INTERVAL '1 day');
SELECT app.checkpoint_manual_code('60000000-0000-0000-0000-00000000c001', 'rahasia-t60') AS manual_code \gset

UPDATE public.configurations
SET config_value = config_value || '{"qrCheckpoint": true}'::jsonb
WHERE complex_id = :'cx' AND config_key = 'feature_flags';

-- 1. Titik tanpa rahasia yang diisi manual tetap mendapat rahasia QR.
SELECT ok((SELECT length(qr_secret) >= 32 FROM public.checkpoints
           WHERE id = '60000000-0000-0000-0000-00000000c002'),
  '1. Titik baru otomatis punya rahasia QR');
-- 2. Kode cadangan berupa 8 huruf besar.
SELECT ok(:'manual_code' ~ '^[0-9A-F]{8}$', '2. Kode cadangan 8 huruf');

SELECT pg_temp.as_user('t60_satpam_a');
-- 3. Kode cadangan yang diketik diterima.
SELECT ok(pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c001', 'm1', NOW(),
  :'manual_code') ? 'photo_id', '3. Kode cadangan diterima');
-- 4. Huruf kecil, spasi dan tanda hubung tidak masalah.
SELECT ok(pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c001', 'm2', NOW(),
  ' ' || lower(substr(:'manual_code', 1, 4)) || '-' || lower(substr(:'manual_code', 5, 4)) || ' ') ? 'photo_id',
  '4. Kode cadangan dengan huruf kecil dan tanda hubung diterima');
-- 5. Kode cadangan titik lain ditolak.
SELECT throws_ok(format($q$SELECT pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c002', 'm3', NOW(), %L)$q$, :'manual_code'),
  'P0001', 'QR_INVALID', '5. Kode cadangan titik lain ditolak');
-- 6. Kode yang terlalu pendek ditolak.
SELECT throws_ok(format($q$SELECT pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c001', 'm4', NOW(), %L)$q$, substr(:'manual_code', 1, 7)),
  'P0001', 'QR_INVALID', '6. Kode cadangan yang kurang hurufnya ditolak');
-- 7. Isi QR titik lain ditolak walau tokennya benar untuk titik itu.
SELECT throws_ok(format($q$SELECT pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c002', 'm5', NOW(), %L)$q$,
  'jagakomplek:cp:60000000-0000-0000-0000-00000000c001:' || :'qr_token'),
  'P0001', 'QR_INVALID', '7. QR titik lain ditolak');
-- 8. Isi QR lengkap titik ini diterima.
SELECT ok(pg_temp.patrol('60000000-0000-0000-0000-000000000221', '60000000-0000-0000-0000-00000000c001', 'm6', NOW(),
  'jagakomplek:cp:60000000-0000-0000-0000-00000000c001:' || :'qr_token') ? 'photo_id',
  '8. Isi QR lengkap tetap diterima');
-- 9. Satpam tidak bisa mengambil daftar QR maupun kode cadangan.
SELECT throws_ok($q$SELECT * FROM public.list_checkpoint_qr_codes()$q$,
  'P0001', 'FORBIDDEN', '9. Satpam tidak bisa mengambil daftar QR');
RESET ROLE;

-- 10. Pengurus mendapat kode cadangan untuk dicetak.
SELECT pg_temp.as_user('t60_ketua');
SELECT is((SELECT manual_code FROM public.list_checkpoint_qr_codes()
           WHERE checkpoint_id = '60000000-0000-0000-0000-00000000c001'),
  :'manual_code', '10. Daftar QR membawa kode cadangan');
RESET ROLE;

-- 11. Fungsi pembantu QR tidak bisa dipanggil langsung dari aplikasi.
SELECT ok(NOT has_function_privilege('authenticated', 'app.checkpoint_qr_matches(uuid, text, text)', 'EXECUTE'),
  '11. Pencocok QR tertutup untuk aplikasi');

SELECT * FROM finish();
ROLLBACK;
