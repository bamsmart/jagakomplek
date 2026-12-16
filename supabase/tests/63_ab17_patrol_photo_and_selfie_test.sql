-- supabase/tests/63_ab17_patrol_photo_and_selfie_test.sql
-- AB-17: foto patroli tidak bisa dipakai ulang, foto lama dan jauh ditandai,
-- selfie absen wajib file baru dari HP yang sama.
BEGIN;
SELECT plan(14);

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

-- Kirim foto patroli Pak Anto di titik Gerbang.
CREATE OR REPLACE FUNCTION pg_temp.patrol(p_op UUID, p_name TEXT, p_sha TEXT,
  p_lat DOUBLE PRECISION DEFAULT -6.2, p_lng DOUBLE PRECISION DEFAULT 106.8,
  p_acc DOUBLE PRECISION DEFAULT 5, p_at TIMESTAMPTZ DEFAULT NOW(), p_offline BOOLEAN DEFAULT FALSE)
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT public.submit_patrol_photo_idempotent(
    p_op, NULL, '63000000-0000-0000-0000-00000000c001', '63000000-0000-0000-0000-000000000221',
    public.current_user_complex_id()::text || '/2026/12/' || p_name, p_sha, 'dh',
    p_lat, p_lng, p_acc, FALSE, 100000, p_at, p_offline, NULL, NULL, NULL);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.patrol(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, TIMESTAMPTZ, BOOLEAN) TO PUBLIC;

SELECT pg_temp.as_user('t63_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T63', 'Ketua T63', '081263000101',
  'A', '01', 'occupied', 'BCA', '6312223334', 'Ketua T63',
  100000, 50000, 'op-t63-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('63000000-0000-0000-0000-000000000121', :'cx', 't63_satpam_a', 'Pak Anto', '081263000121', 'satpam', TRUE),
  ('63000000-0000-0000-0000-000000000122', :'cx', 't63_satpam_b', 'Pak Budi', '081263000122', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('63000000-0000-0000-0000-000000000221', :'cx', '63000000-0000-0000-0000-000000000121', 'permanent', 'personal', crypt('615283', gen_salt('bf')), CURRENT_DATE),
  ('63000000-0000-0000-0000-000000000222', :'cx', '63000000-0000-0000-0000-000000000122', 'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE);

-- Shift yang sedang berjalan sekarang (jam WIB).
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('63000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Shift Uji',
  EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::smallint,
  ((EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::int + 8) % 24)::smallint)
ON CONFLICT (complex_id, code) DO UPDATE
  SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour;
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('63000000-0000-0000-0000-000000000502', :'cx', 'malam', 'Shift Uji A', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id, :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date, s.id, v.guard_id, FALSE, TRUE
FROM (VALUES ('63000000-0000-0000-0000-000000000601'::uuid, '63000000-0000-0000-0000-000000000221'::uuid, 'malam'),
             ('63000000-0000-0000-0000-000000000602'::uuid, '63000000-0000-0000-0000-000000000222'::uuid, 'pagi')) AS v(id, guard_id, code)
JOIN public.shifts s ON s.complex_id = :'cx'::uuid AND s.code = v.code;
-- Pak Anto sudah masuk shift 4 jam lalu.
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub)
VALUES (:'cx', '63000000-0000-0000-0000-000000000601', '63000000-0000-0000-0000-000000000221',
        NOW() - INTERVAL '4 hours', 'x.jpg', 't63_satpam_a');

INSERT INTO public.checkpoints (id, complex_id, name, latitude, longitude, updated_at)
VALUES ('63000000-0000-0000-0000-00000000c001', :'cx', 'Gerbang', -6.2, 106.8, NOW() - INTERVAL '1 day');

INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('patrol-photos', :'cx' || '/2026/12/p1.jpg', 't63_satpam_a', '{"eTag": "\"etag-1\"", "size": 1000}'),
  ('patrol-photos', :'cx' || '/2026/12/p1_copy.jpg', 't63_satpam_a', '{"eTag": "\"etag-1\"", "size": 1000}'),
  ('patrol-photos', :'cx' || '/2026/12/p2.jpg', 't63_satpam_a', '{"eTag": "\"etag-2\"", "size": 1000}'),
  ('patrol-photos', :'cx' || '/2026/12/p3.jpg', 't63_satpam_a', '{"eTag": "\"etag-3\"", "size": 1000}'),
  ('patrol-photos', :'cx' || '/2026/12/p4.jpg', 't63_satpam_a', '{"eTag": "\"etag-4\"", "size": 1000}'),
  ('selfies', :'cx' || '/2026/12/budi_lain.jpg', 't63_satpam_a', '{"size": 1000}'),
  ('selfies', :'cx' || '/2026/12/budi_ok.jpg', 't63_satpam_b', '{"size": 1000}');
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata, created_at) VALUES
  ('selfies', :'cx' || '/2026/12/budi_lama.jpg', 't63_satpam_b', '{"size": 1000}', NOW() - INTERVAL '20 minutes');

SELECT pg_temp.as_user('t63_satpam_a');
-- 1. Foto normal di titik: diterima tanpa tanda.
SELECT is(pg_temp.patrol('63000000-0000-0000-0000-0000000000a1', 'p1.jpg', 's1') ->> 'is_flagged', 'false',
  '1. Foto baru di titik patroli diterima tanpa tanda');
-- 2. File lain dengan isi sama (eTag sama) ditolak walau hash dari aplikasi beda.
SELECT throws_ok($q$SELECT pg_temp.patrol(gen_random_uuid(), 'p1_copy.jpg', 's1-beda')$q$,
  'P0001', 'DUPLICATE_PATROL_PHOTO', '2. Foto yang sama tidak bisa dipakai ulang');
-- 3. Foto 500 m dari titik ditandai.
SELECT pg_temp.patrol('63000000-0000-0000-0000-0000000000a3', 'p2.jpg', 's2', -6.2045, 106.8) AS r3 \gset
SELECT is((:'r3'::jsonb) ->> 'is_flagged', 'true', '3. Foto 500 m dari titik ditandai');
SELECT ok((:'r3'::jsonb) ->> 'flag_reason' LIKE '%m dari titik patroli%', '4. Alasan jarak dicatat');
-- 5. GPS kurang akurat ditandai.
SELECT ok(pg_temp.patrol(gen_random_uuid(), 'p3.jpg', 's3', -6.2, 106.8, 150) ->> 'flag_reason' LIKE '%kurang akurat%',
  '5. Akurasi GPS lebih dari 100 m ditandai');
-- 6. Foto diambil 3 jam lalu (masih dalam shift) ditandai.
SELECT ok(pg_temp.patrol(gen_random_uuid(), 'p4.jpg', 's4', -6.2, 106.8, 5, NOW() - INTERVAL '3 hours') ->> 'flag_reason' LIKE '%2 jam%',
  '6. Foto lebih dari 2 jam ditandai');
-- 7. Foto yang tidak ada di server tidak ditolak, tetapi ditandai.
SELECT ok(pg_temp.patrol(gen_random_uuid(), 'tidak_ada.jpg', 's5') ->> 'flag_reason' LIKE '%tidak ditemukan%',
  '7. Foto yang tidak ada di server ditandai');
-- 8. Kiriman ulang dari antrean memberi hasil yang sama (dengan tanda).
SELECT is(pg_temp.patrol('63000000-0000-0000-0000-0000000000a3', 'p2.jpg', 's2', -6.2045, 106.8) ->> 'is_flagged', 'true',
  '8. Kiriman ulang memberi hasil yang sama');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.patrol_photos WHERE guard_id = '63000000-0000-0000-0000-000000000221' AND is_flagged),
  4, '9. Empat foto bertanda tersimpan di tabel');

-- 10-13. Selfie absen.
SELECT pg_temp.as_user('t63_satpam_b');
SELECT is(public.guard_check_in('63000000-0000-0000-0000-000000000222', '739204',
    :'cx' || '/2026/12/tidak_ada.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'code',
  'SELFIE_REQUIRED', '10. Selfie yang tidak ada di server ditolak');
SELECT ok(public.guard_check_in('63000000-0000-0000-0000-000000000222', '739204',
    :'cx' || '/2026/12/budi_lain.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'message' LIKE '%HP ini%',
  '11. Selfie dari HP lain ditolak');
SELECT ok(public.guard_check_in('63000000-0000-0000-0000-000000000222', '739204',
    :'cx' || '/2026/12/budi_lama.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'message' LIKE '%10 menit%',
  '12. Selfie lebih dari 10 menit ditolak');
SELECT is(public.guard_check_in('63000000-0000-0000-0000-000000000222', '739204',
    :'cx' || '/2026/12/budi_ok.jpg', -6.2, 106.8, gen_random_uuid()) ->> 'ok',
  'true', '13. Selfie baru dari HP sendiri diterima');
RESET ROLE;

-- 14. Rumus jarak: 1 derajat lintang kira-kira 111 km.
SELECT ok(abs(app.distance_meters(0, 0, 1, 0) - 111195) < 50, '14. Jarak GPS dihitung benar');

SELECT * FROM finish();
ROLLBACK;
