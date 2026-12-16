-- supabase/tests/66_ab20_complex_creation_limits_test.sql
-- AB-20: batas komplek baru per jaringan dan per hari, komplek tidur.
BEGIN;
SELECT plan(11);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT, p_ip TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  PERFORM set_config('request.headers',
    CASE WHEN p_ip IS NULL THEN '{}' ELSE jsonb_build_object('cf-connecting-ip', p_ip)::text END, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT, TEXT) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.make(p_sub TEXT)
RETURNS UUID
LANGUAGE sql
AS $$
  SELECT complex_id FROM public.create_complex_v2(
    'Komplek ' || p_sub, 'Ketua ' || p_sub, '081266000101',
    'A', '01', 'occupied', 'BCA', '6612223334', 'Ketua ' || p_sub,
    100000, 50000, 'op-' || p_sub);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.make(TEXT) TO PUBLIC;

-- 1-3. Batas per jaringan.
SELECT pg_temp.as_user('t66_a', '203.0.113.7');
SELECT lives_ok($$SELECT pg_temp.make('t66_a')$$, '1. Komplek pertama dari jaringan ini boleh');
SELECT pg_temp.as_user('t66_b', '203.0.113.7');
SELECT pg_temp.make('t66_b');
SELECT pg_temp.as_user('t66_c', '203.0.113.7');
SELECT pg_temp.make('t66_c');
SELECT pg_temp.as_user('t66_d', '203.0.113.7');
SELECT throws_ok($$SELECT pg_temp.make('t66_d')$$, 'P0001', 'RATE_LIMITED',
  '2. Komplek keempat dari jaringan yang sama hari ini ditolak');
SELECT pg_temp.as_user('t66_e', '198.51.100.9');
SELECT lives_ok($$SELECT pg_temp.make('t66_e')$$, '3. Jaringan lain masih boleh');

-- 4. Formulir salah tidak menghabiskan jatah.
SELECT pg_temp.as_user('t66_f', '192.0.2.44');
SELECT throws_ok($$SELECT complex_id FROM public.create_complex_v2('Komplek F', 'Ketua F', '1', 'A', '01',
  'occupied', 'BCA', '6612223334', 'Ketua F', 100000, 50000, 'op-f1')$$,
  'P0001', 'INVALID_PHONE', '4. Nomor WA salah ditolak');
SELECT pg_temp.make('t66_f');
SELECT pg_temp.as_user('t66_g', '192.0.2.44');
SELECT pg_temp.make('t66_g');
SELECT pg_temp.as_user('t66_h', '192.0.2.44');
SELECT lives_ok($$SELECT pg_temp.make('t66_h')$$,
  '5. Percobaan yang gagal karena formulir salah tidak dihitung');
RESET ROLE;

-- 5. Batas seluruh server.
SELECT set_config('request.jwt.claims', '', TRUE), set_config('request.headers', '', TRUE);
INSERT INTO public.complexes (name, join_code, created_by_auth_uid)
SELECT 'Isi ' || g, 'Z6' || lpad(g::text, 4, '0'), 'filler_' || g
FROM generate_series(1, 50) g;
SELECT pg_temp.as_user('t66_i', '198.51.100.20');
SELECT throws_ok($$SELECT pg_temp.make('t66_i')$$, 'P0001', 'RATE_LIMITED',
  '6. Setelah 50 komplek baru sehari, komplek berikutnya ditolak');
RESET ROLE;
DELETE FROM public.complexes WHERE created_by_auth_uid LIKE 'filler_%';

-- 6-10. Komplek tidur.
SELECT id AS old_cx FROM public.complexes WHERE created_by_auth_uid = 't66_a' \gset
SELECT id AS busy_cx FROM public.complexes WHERE created_by_auth_uid = 't66_b' \gset
UPDATE public.complexes SET created_at = NOW() - INTERVAL '31 days' WHERE id IN (:'old_cx', :'busy_cx');
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES (gen_random_uuid(), :'busy_cx', 't66_warga', 'Warga B', '081266000999', 'warga', TRUE);
SELECT app.job_mark_dormant_complexes();
SELECT isnt((SELECT dormant_at FROM public.complexes WHERE id = :'old_cx'), NULL,
  '7. Komplek 31 hari tanpa warga lain ditandai tidur');
SELECT is((SELECT dormant_at FROM public.complexes WHERE id = :'busy_cx'), NULL,
  '8. Komplek yang punya warga tidak ditandai tidur');
SELECT is((SELECT dormant_at FROM public.complexes WHERE created_by_auth_uid = 't66_c'), NULL,
  '9. Komplek baru tidak ditandai tidur');

DELETE FROM public.bills WHERE complex_id IN (:'old_cx', :'busy_cx');
SELECT public.job_generate_monthly_bills(date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date);
SELECT is((SELECT count(*)::int FROM public.bills WHERE complex_id = :'old_cx'), 0,
  '10. Cron tagihan melewati komplek tidur');

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES (gen_random_uuid(), :'old_cx', 't66_warga2', 'Warga A', '081266000998', 'warga', TRUE);
SELECT app.job_mark_dormant_complexes();
SELECT is((SELECT dormant_at FROM public.complexes WHERE id = :'old_cx'), NULL,
  '11. Komplek bangun lagi setelah ada warga');

SELECT * FROM finish();
ROLLBACK;
