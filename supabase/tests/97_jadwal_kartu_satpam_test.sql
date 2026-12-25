-- supabase/tests/97_jadwal_kartu_satpam_test.sql
-- pgTAP: data kartu satpam di Beranda terbaca oleh warga kompleknya saja.

BEGIN;
SELECT plan(7);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('g97_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek 97', 'Ketua 97', '0811000196', 100000, 50000) \gset
SELECT pg_temp.as_user('g97_ketua_lain');
SELECT complex_id AS lain FROM create_complex('Komplek 97 Lain', 'Ketua Lain', '0811000197', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('97000000-0000-0000-0000-000000000101', :'cx', 'g97_warga', 'Warga 97', '08120197', 'warga', TRUE),
  ('97000000-0000-0000-0000-000000000102', :'cx', 'g97_satpam', 'Satpam 97', '081300970001', 'satpam', TRUE),
  ('97000000-0000-0000-0000-000000000103', :'lain', 'g97_warga_lain', 'Warga Lain', '08120198', 'warga', TRUE);
INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('97000000-0000-0000-0000-000000000201', :'cx', '97000000-0000-0000-0000-000000000102', 'permanent', 'personal', 'hash', CURRENT_DATE);
INSERT INTO shifts (complex_id, code, label, start_hour, end_hour)
VALUES (:'cx', 'pagi', 'Shift Uji', 0, 8) ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT v.id::uuid, :'cx'::uuid, CURRENT_DATE + v.n, s.id, '97000000-0000-0000-0000-000000000201', FALSE, TRUE
FROM shifts s, (VALUES ('97000000-0000-0000-0000-000000000301', -1), ('97000000-0000-0000-0000-000000000302', 0),
  ('97000000-0000-0000-0000-000000000303', 1)) v(id, n)
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO attendance (id, complex_id, assignment_id, guard_id, login_at, logout_at, selfie_url) VALUES
  ('97000000-0000-0000-0000-000000000401', :'cx', '97000000-0000-0000-0000-000000000301', '97000000-0000-0000-0000-000000000201',
   NOW() - INTERVAL '20 hours', NOW() - INTERVAL '12 hours', :'cx' || '/kemarin.jpg');

INSERT INTO storage.objects (bucket_id, name, owner_id, metadata) VALUES
  ('avatars', :'cx' || '/satpam.jpg', 'g97_ketua', '{"size": 1000, "eTag": "e97"}');
GRANT SELECT ON storage.objects TO authenticated;

-- Kolom sama persis dengan yang diminta aplikasi (SupabaseDataGateway).
SELECT pg_temp.as_user('g97_warga');
SELECT is((SELECT count(*)::int FROM (SELECT * FROM shift_assignments WHERE complex_id = :'cx') x), 3,
  'warga membaca jadwal kemarin, hari ini, dan besok');
SELECT is((SELECT count(*)::int FROM (SELECT * FROM shifts WHERE complex_id = :'cx' AND code = 'pagi') x), 1,
  'warga membaca jam shift');
SELECT is((SELECT count(*)::int FROM (SELECT * FROM attendance WHERE complex_id = :'cx' AND logout_at IS NOT NULL) x), 1,
  'warga membaca absen yang sudah selesai');
SELECT is((SELECT u.full_name FROM
    (SELECT id, complex_id, user_id, guard_type, phone_mode, failed_pin_attempts, pin_locked_until, join_date,
            end_date, is_active, pin_locked_at, pin_updated_at, photo_url FROM guards WHERE complex_id = :'cx') g
    JOIN (SELECT id, complex_id, full_name, primary_role, is_approved, is_active, whatsapp_reminder_enabled,
                 last_active_at, created_at FROM users) u ON u.id = g.user_id),
  'Satpam 97', 'warga membaca nama asli satpam');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE bucket_id = 'avatars'), 1,
  'warga membuka foto profil satpam');
SELECT pg_temp.as_user('g97_warga_lain');
SELECT is((SELECT count(*)::int FROM shift_assignments WHERE complex_id = :'cx'), 0,
  'warga komplek lain tidak membaca jadwal');
SELECT is((SELECT count(*)::int FROM attendance WHERE complex_id = :'cx'), 0,
  'warga komplek lain tidak membaca absen');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
