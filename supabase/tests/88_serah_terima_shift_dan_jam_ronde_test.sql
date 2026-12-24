-- supabase/tests/88_serah_terima_shift_dan_jam_ronde_test.sql
-- 0135: absen lebih awal tidak memotong shift rekan, dan ronde hanya selesai
-- oleh foto yang diambil pada jam ronde itu.
BEGIN;
SELECT plan(16);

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

CREATE OR REPLACE FUNCTION pg_temp.absen(p_guard UUID, p_pin TEXT, p_foto TEXT)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  v_name TEXT := public.current_user_complex_id()::text || '/2026/12/' || p_foto || '.jpg';
BEGIN
  PERFORM pg_temp.unggah(v_name, p_foto);
  RETURN public.guard_check_in(p_guard, p_pin, v_name, -6.2, 106.8, gen_random_uuid(), 8, FALSE);
END;
$$;
CREATE OR REPLACE FUNCTION pg_temp.unggah(p_nama TEXT, p_isi TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
AS $$
  INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
  VALUES ('selfies', p_nama, app.current_sub(), jsonb_build_object('size', 1000, 'eTag', '"' || p_isi || '"'));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.unggah(TEXT, TEXT), pg_temp.absen(UUID, TEXT, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t88_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T88', 'Ketua T88', '081288000101',
  'A', '01', 'occupied', 'BCA', '8812223334', 'Ketua T88',
  100000, 50000, 'op-t88-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('88000000-0000-0000-0000-000000000121', :'cx', 't88_a', 'Pak Anto', '081288000121', 'satpam', TRUE),
  ('88000000-0000-0000-0000-000000000122', :'cx', 't88_b', 'Pak Budi', '081288000122', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('88000000-0000-0000-0000-000000000221', :'cx', '88000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('88000000-0000-0000-0000-000000000222', :'cx', '88000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);

-- Dua shift yang tumpang tindih meniru masa serah terima: shift A masih
-- berjalan ketika satpam B absen untuk shift berikutnya.
INSERT INTO public.shifts (complex_id, code, label, start_hour, end_hour)
SELECT :'cx'::uuid, v.code, 'Shift Uji ' || v.code,
  EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::smallint,
  ((EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::int + 8) % 24)::smallint
FROM (VALUES ('pagi'), ('malam')) AS v(code)
ON CONFLICT (complex_id, code) DO UPDATE
  SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id, :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date - v.mundur, s.id, v.guard_id, FALSE, TRUE
FROM (VALUES
  ('88000000-0000-0000-0000-000000000601'::uuid, '88000000-0000-0000-0000-000000000221'::uuid, 'pagi', 0),
  ('88000000-0000-0000-0000-000000000602'::uuid, '88000000-0000-0000-0000-000000000222'::uuid, 'malam', 0),
  ('88000000-0000-0000-0000-000000000603'::uuid, '88000000-0000-0000-0000-000000000221'::uuid, 'malam', 2),
  ('88000000-0000-0000-0000-000000000604'::uuid, '88000000-0000-0000-0000-000000000222'::uuid, 'pagi', 2)
) AS v(id, guard_id, code, mundur)
JOIN public.shifts s ON s.complex_id = :'cx'::uuid AND s.code = v.code;

-- Sesi dua hari lalu yang lupa diakhiri.
INSERT INTO public.attendance (id, complex_id, assignment_id, guard_id, login_at, selfie_url) VALUES
  ('88000000-0000-0000-0000-000000000701', :'cx', '88000000-0000-0000-0000-000000000604', '88000000-0000-0000-0000-000000000222', NOW() - INTERVAL '2 days', 's.jpg');

-- == Serah terima ==
SELECT public.job_check_patrol_and_late_guards();
SELECT ok((SELECT logout_at IS NULL FROM attendance WHERE id = '88000000-0000-0000-0000-000000000701'),
  '1. Sesi tanpa penerus tidak ditutup oleh pemeriksaan berkala');
SELECT pg_temp.as_user('t88_a');
SELECT is(pg_temp.absen('88000000-0000-0000-0000-000000000221', '615283', 'a1') ->> 'ok', 'true', '2. Satpam A masuk shift');
RESET ROLE;
SELECT is(
  (SELECT logout_at FROM attendance WHERE id = '88000000-0000-0000-0000-000000000701'),
  (SELECT app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id
   WHERE sa.id = '88000000-0000-0000-0000-000000000604'),
  '3. Sesi lama yang lupa diakhiri ditutup pada jam selesai shift-nya');
UPDATE attendance SET login_at = NOW() - INTERVAL '3 hours' WHERE assignment_id = '88000000-0000-0000-0000-000000000601';
SELECT pg_temp.as_user('t88_b');
SELECT is(pg_temp.absen('88000000-0000-0000-0000-000000000222', '739204', 'b1') ->> 'ok', 'true', '4. Satpam B absen untuk shift berikutnya');
RESET ROLE;
SELECT ok((SELECT logout_at IS NULL FROM attendance WHERE assignment_id = '88000000-0000-0000-0000-000000000601'),
  '5. Satpam A tetap bertugas sampai shift-nya selesai');
SELECT ok((SELECT logout_at IS NULL FROM attendance WHERE assignment_id = '88000000-0000-0000-0000-000000000602'),
  '6. Satpam B juga bertugas');
SELECT public.job_check_patrol_and_late_guards();
SELECT ok((SELECT logout_at IS NULL FROM attendance WHERE assignment_id = '88000000-0000-0000-0000-000000000601'),
  '7. Pemeriksaan berkala tidak menutup shift yang masih berjalan');
-- Shift A selesai tanpa ditutup.
UPDATE shift_assignments SET shift_date = shift_date - 3 WHERE id = '88000000-0000-0000-0000-000000000601';
SELECT public.job_check_patrol_and_late_guards();
SELECT ok((SELECT logout_at IS NOT NULL FROM attendance WHERE assignment_id = '88000000-0000-0000-0000-000000000601'),
  '8. Setelah jam selesai, sesi A ditutup otomatis karena sudah ada penerus');
SELECT ok((SELECT logout_at IS NULL FROM attendance WHERE assignment_id = '88000000-0000-0000-0000-000000000602'),
  '9. Sesi penerus tetap terbuka');
SELECT ok(NOT has_function_privilege('authenticated', 'app.close_finished_attendance(uuid)', 'EXECUTE'),
  '10. Penutupan otomatis tidak bisa dipanggil dari aplikasi');

-- == Jam ronde ==
INSERT INTO checkpoints (id, complex_id, name, latitude, longitude, radius_meters, sort_order, is_active)
VALUES ('88000000-0000-0000-0000-000000000501', :'cx', 'Gerbang', -6.2, 106.8, 30, 1, TRUE);
INSERT INTO configurations (complex_id, config_key, config_value)
VALUES (:'cx', 'complex_config', '{"patrolMinPhotosPerCheckpoint": 1}'::jsonb)
ON CONFLICT (complex_id, config_key) DO UPDATE SET config_value = EXCLUDED.config_value;
INSERT INTO patrol_rounds (id, complex_id, assignment_id, guard_id, round_number, window_start, window_end, tolerance_end, status) VALUES
  ('88000000-0000-0000-0000-000000000801', :'cx', '88000000-0000-0000-0000-000000000602', '88000000-0000-0000-0000-000000000222', 11, NOW() - INTERVAL '1 hour', NOW() + INTERVAL '2 hours', NOW() + INTERVAL '135 minutes', 'open'),
  ('88000000-0000-0000-0000-000000000802', :'cx', '88000000-0000-0000-0000-000000000602', '88000000-0000-0000-0000-000000000222', 12, NOW() + INTERVAL '2 hours', NOW() + INTERVAL '5 hours', NOW() + INTERVAL '315 minutes', 'open'),
  ('88000000-0000-0000-0000-000000000803', :'cx', '88000000-0000-0000-0000-000000000602', '88000000-0000-0000-0000-000000000222', 10, NOW() - INTERVAL '4 hours', NOW() - INTERVAL '1 hour', NOW() - INTERVAL '45 minutes', 'missed');

CREATE OR REPLACE FUNCTION pg_temp.foto(p_n INT, p_round UUID, p_jam TIMESTAMPTZ)
RETURNS VOID LANGUAGE sql AS $$
  INSERT INTO patrol_photos (complex_id, round_id, checkpoint_id, guard_id, client_operation_id, photo_url, photo_sha256, photo_dhash,
    latitude, longitude, gps_accuracy_meters, is_mock_location, device_uptime_ms, client_captured_at, server_received_at, is_offline_queued, is_flagged)
  SELECT complex_id, id, '88000000-0000-0000-0000-000000000501', guard_id, gen_random_uuid(), 'f' || p_n, 'sha' || p_n, 'd' || p_n,
    -6.2, 106.8, 8, FALSE, 1000, p_jam, NOW(), FALSE, FALSE
  FROM patrol_rounds WHERE id = p_round;
$$;
CREATE OR REPLACE FUNCTION pg_temp.st(p_round UUID) RETURNS TEXT LANGUAGE sql AS $$ SELECT status FROM patrol_rounds WHERE id = p_round $$;

SELECT pg_temp.foto(1, '88000000-0000-0000-0000-000000000801', NOW());
SELECT is(pg_temp.st('88000000-0000-0000-0000-000000000801'), 'valid', '11. Foto pada jam ronde menyelesaikan ronde');
SELECT pg_temp.foto(2, '88000000-0000-0000-0000-000000000802', NOW());
SELECT is(pg_temp.st('88000000-0000-0000-0000-000000000802'), 'open', '12. Ronde nanti tidak bisa diisi dari sekarang');
SELECT pg_temp.foto(3, '88000000-0000-0000-0000-000000000803', NOW());
SELECT is(pg_temp.st('88000000-0000-0000-0000-000000000803'), 'missed', '13. Ronde terlewat tidak bisa ditebus dengan foto sesudahnya');
SELECT is((SELECT count(*)::int FROM patrol_photos WHERE round_id = '88000000-0000-0000-0000-000000000803'), 1,
  '14. Foto di luar jam tetap tersimpan sebagai catatan');
SELECT pg_temp.foto(4, '88000000-0000-0000-0000-000000000803', NOW() - INTERVAL '2 hours');
SELECT is(pg_temp.st('88000000-0000-0000-0000-000000000803'), 'valid', '15. Foto offline yang diambil pada jamnya memulihkan ronde');
SELECT ok(EXISTS (SELECT 1 FROM schema_migrations WHERE version = '0135'), '16. Migrasi 0135 tercatat');

SELECT * FROM finish();
ROLLBACK;
