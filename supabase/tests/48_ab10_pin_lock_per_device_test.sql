-- supabase/tests/48_ab10_pin_lock_per_device_test.sql
-- AB-10: kunci PIN satpam per HP dan batas PIN salah per HP.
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

-- AB-17: selfie wajib file baru di storage milik sesi ini; buat objek tiruan untuk tes.
CREATE OR REPLACE FUNCTION pg_temp.selfie(p_tag TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_name TEXT := public.current_user_complex_id()::text || '/2026/12/' || p_tag || '_' || gen_random_uuid()::text || '.jpg';
BEGIN
  INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
  VALUES ('selfies', v_name, app.current_sub(), '{"size": 1000}'::jsonb);
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.selfie(TEXT) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.check_in(p_guard UUID, p_pin TEXT)
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.guard_check_in(p_guard, p_pin, pg_temp.selfie('t48'), -6.2, 106.8, gen_random_uuid());
$$;
GRANT EXECUTE ON FUNCTION pg_temp.check_in(UUID, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t48_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T48', 'Ketua T48', '081248000101',
  'A', '01', 'occupied', 'BCA', '4812223334', 'Ketua T48',
  100000, 50000, 'op-t48-create'
) \gset
SELECT guard_id AS g1 FROM public.add_guard_quick('Pak Satu T48', '081248000201', 'post_shared', 'permanent', '739204') \gset
SELECT guard_id AS g2 FROM public.add_guard_quick('Pak Dua T48', '081248000202', 'post_shared', 'permanent', '482916') \gset
SELECT guard_id AS g3 FROM public.add_guard_quick('Pak Tiga T48', '081248000203', 'post_shared', 'permanent', '927461') \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't48_ketua' \gset

INSERT INTO public.shifts (complex_id, code, label, start_hour, end_hour)
SELECT :'cx'::uuid, c, 'Shift Uji ' || c,
  EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::smallint,
  ((EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::int + 8) % 24)::smallint
FROM (VALUES ('pagi'), ('malam')) AS v(c)
ON CONFLICT (complex_id, code) DO UPDATE SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour;
INSERT INTO public.shift_assignments (complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date, s.id, g.id, FALSE, TRUE
FROM public.shifts s
JOIN (VALUES ('pagi', :'g1'::uuid), ('malam', :'g2'::uuid)) AS g(code, id) ON g.code = s.code
WHERE s.complex_id = :'cx'::uuid;

INSERT INTO public.pos_devices (id, complex_id, firebase_anon_sub, label, paired_by, last_seen_at)
VALUES
  ('48000000-0000-0000-0000-00000000a001', :'cx', 't48_pos_a', 'Pos Depan', :'ketua_id', NOW()),
  ('48000000-0000-0000-0000-00000000b001', :'cx', 't48_pos_b', 'Pos Belakang', :'ketua_id', NOW()),
  ('48000000-0000-0000-0000-00000000c001', :'cx', 't48_pos_c', 'Pos Samping', :'ketua_id', NOW());

-- 1. Tujuh PIN salah dari HP Pos A mengunci satpam di HP Pos A.
SELECT pg_temp.as_user('t48_pos_a');
SELECT pg_temp.check_in(:'g1', '583920') FROM generate_series(1, 6);
SELECT is(pg_temp.check_in(:'g1', '583920')->>'code', 'PIN_LOCKED', '1. Tujuh PIN salah mengunci satpam di HP Pos A');
-- 2. PIN benar di HP Pos A tetap terkunci.
SELECT is(pg_temp.check_in(:'g1', '739204')->>'code', 'PIN_LOCKED', '2. Di HP Pos A satpam tetap terkunci');
RESET ROLE;

-- 3. Satpam yang sama tetap bisa masuk dari HP Pos B.
SELECT pg_temp.as_user('t48_pos_b');
SELECT is((pg_temp.check_in(:'g1', '739204')->>'ok')::boolean, TRUE, '3. Satpam tetap bisa masuk shift dari HP Pos B');
RESET ROLE;

-- 4. Absen mencatat HP Pos tempat masuk.
SELECT is(
  (SELECT session_sub || '|' || pos_device_id::text FROM public.attendance WHERE guard_id = :'g1' AND logout_at IS NULL),
  't48_pos_b|48000000-0000-0000-0000-00000000b001',
  '4. Absen mencatat sesi dan HP Pos'
);

-- 5. Kunci tidak berlaku untuk semua perangkat.
SELECT ok((SELECT pin_locked_until IS NULL FROM public.guards WHERE id = :'g1'), '5. Kunci global satpam tidak terpasang');

-- 6. Lebih dari 10 PIN salah dalam satu jam dari HP Pos A menahan HP itu.
SELECT pg_temp.as_user('t48_pos_a');
SELECT pg_temp.check_in(:'g2', '583920') FROM generate_series(1, 4);
SELECT pg_temp.check_in(:'g3', '583920') FROM generate_series(1, 2);
SELECT is(pg_temp.check_in(:'g2', '482916')->>'code', 'POS_THROTTLED', '6. HP Pos A ditahan setelah lebih dari 10 PIN salah');
RESET ROLE;

-- 7. Pengurus diberi tahu.
SELECT ok(
  EXISTS (SELECT 1 FROM public.notification_outbox
          WHERE complex_id = :'cx' AND recipient_user_id = :'ketua_id'
            AND payload->>'type' = 'pin_throttled' AND body LIKE '%Pos Depan%'),
  '7. Pengurus diberi tahu dengan nama HP Pos'
);

-- 8. Hitungan salah turun setelah 24 jam tanpa salah.
INSERT INTO app.guard_pin_failures (guard_id, session_key, complex_id, failed_attempts, last_failed_at)
VALUES (:'g2', 't48_pos_c', :'cx', 6, NOW() - INTERVAL '25 hours');
SELECT pg_temp.as_user('t48_pos_c');
SELECT is((pg_temp.check_in(:'g2', '583920')->>'attempts')::int, 1, '8. Hitungan salah mulai dari 1 lagi setelah 24 jam');
RESET ROLE;

-- 9. Reset PIN oleh pengurus membuka kunci di semua HP.
SELECT pg_temp.as_user('t48_ketua');
SELECT public.reset_guard_pin(:'g1', '615283');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM app.guard_pin_failures WHERE guard_id = :'g1'), 0, '9. Reset PIN membuka kunci di semua HP');

SELECT * FROM finish();
ROLLBACK;
