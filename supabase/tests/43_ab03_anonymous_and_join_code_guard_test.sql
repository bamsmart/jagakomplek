-- supabase/tests/43_ab03_anonymous_and_join_code_guard_test.sql
-- AB-03: akun anonim tidak bisa mendaftar sebagai warga, dan kode komplek
-- salah dihitung bersama di pencarian dan pendaftaran.
BEGIN;
SELECT plan(13);

CREATE OR REPLACE FUNCTION pg_temp.as_claims(p_claims JSONB)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_claims(JSONB) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE sql
AS $$
  SELECT pg_temp.as_claims(jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com')));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t43_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T43', 'Ketua T43', '081243000101',
  'A', '01', 'occupied', 'BCA', '4312223334', 'Ketua T43',
  100000, 50000, 'op-t43-create'
) \gset
RESET ROLE;
SELECT join_code AS jcode FROM public.complexes WHERE id = :'cx'::uuid \gset

-- 1-3. Akun anonim dan HP Pos tidak bisa mendaftar sebagai warga.
SELECT pg_temp.as_claims('{"sub":"t43_anon","role":"authenticated","firebase":{"sign_in_provider":"anonymous"}}');
SELECT throws_ok(
  format($q$SELECT public.submit_registration_v2(%L, 'Anon', '081243000999', 'B', '1', 'owner', 'occupied')$q$, :'jcode'),
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '1. Akun anonim tidak bisa mendaftar warga'
);
SELECT throws_ok(
  $q$SELECT public.resubmit_registration('Anon', '081243000999', 'B', '1', 'owner', 'occupied')$q$,
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '2. Akun anonim tidak bisa mengirim ulang pendaftaran'
);
RESET ROLE;
SELECT pg_temp.as_claims('{"sub":"t43_pos","role":"authenticated","kind":"pos"}');
SELECT throws_ok(
  format($q$SELECT public.submit_registration_v2(%L, 'Pos', '081243000998', 'B', '2', 'owner', 'occupied')$q$, :'jcode'),
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '3. Sesi HP Pos tidak bisa mendaftar warga'
);
RESET ROLE;

-- 4-5. Kode salah dijawab tanpa RAISE dan tercatat.
SELECT pg_temp.as_user('t43_warga');
SELECT is(
  (public.submit_registration_v2('QQQQQQ', 'Warga T43', '081243000201', 'B', '3', 'owner', 'occupied')) ->> 'error',
  'COMPLEX_NOT_FOUND',
  '4. Kode salah dijawab COMPLEX_NOT_FOUND'
);
RESET ROLE;
SELECT is(
  app.rate_budget_used('lookup_miss:t43_warga', INTERVAL '1 hour'),
  1,
  '5. Kode salah dari pendaftaran ikut dihitung'
);

-- 6. Akun Google tetap bisa mendaftar dengan kode benar.
SELECT pg_temp.as_user('t43_warga');
SELECT ok(
  (public.submit_registration_v2(:'jcode', 'Warga T43', '081243000201', 'B', '3', 'owner', 'occupied')) ? 'request_id',
  '6. Akun Google tetap bisa mendaftar dengan kode benar'
);
RESET ROLE;

-- 7-9. Setelah 10 kode salah, kode benar pun tidak dijawab.
SELECT pg_temp.as_user('t43_penebak');
DO $$
DECLARE i INTEGER;
BEGIN
  FOR i IN 1..5 LOOP
    PERFORM public.submit_registration_v2('ZZ' || lpad(i::text, 4, '0'), 'Penebak', '081243000301', 'C', '1', 'owner', 'occupied');
    PERFORM public.lookup_complex_server('YY' || lpad(i::text, 4, '0'));
  END LOOP;
END;
$$;
SELECT throws_ok(
  format('SELECT public.lookup_complex_server(%L)', :'jcode'),
  'P0001', 'RATE_LIMITED',
  '7. Setelah 10 kode salah, lookup_complex_server tidak menjawab kode benar'
);
SELECT throws_ok(
  format($q$SELECT public.submit_registration_v2(%L, 'Penebak', '081243000301', 'C', '1', 'owner', 'occupied')$q$, :'jcode'),
  'P0001', 'RATE_LIMITED',
  '8. Setelah 10 kode salah, pendaftaran juga dibatasi'
);
RESET ROLE;

-- 9. Batas per IP berlaku lintas akun.
SELECT set_config('request.headers', '{"cf-connecting-ip": "198.51.100.43"}', TRUE);
DO $$
DECLARE i INTEGER;
BEGIN
  FOR i IN 1..30 LOOP
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
      'sub', 't43_ip_' || (i % 3), 'role', 'authenticated',
      'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
    PERFORM public.lookup_complex_server('XX' || lpad(i::text, 4, '0'));
  END LOOP;
END;
$$;
SELECT pg_temp.as_user('t43_ip_baru');
SELECT throws_ok(
  format('SELECT public.lookup_complex_server(%L)', :'jcode'),
  'P0001', 'RATE_LIMITED',
  '9. Akun baru dari IP yang sama tetap dibatasi'
);
RESET ROLE;
SELECT set_config('request.headers', '{}', TRUE);

-- 10-13. Batas firebase-set-claims.
SELECT ok(
  NOT has_function_privilege('authenticated', 'public.claims_rate_check(text, text, boolean)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.claims_rate_check(text, text, boolean)', 'EXECUTE'),
  '10. claims_rate_check hanya untuk service role'
);
SELECT ok(
  public.claims_rate_check('t43_uid_1', '192.0.2.10', FALSE),
  '11. Permintaan klaim biasa diizinkan'
);
SELECT is(
  (SELECT count(*)::int FROM generate_series(1, 12) g
   WHERE public.claims_rate_check('t43_anon_' || g, '192.0.2.11', TRUE)),
  10,
  '12. Akun anonim baru dari satu IP dibatasi 10 per jam'
);
SELECT is(
  (SELECT count(*)::int FROM generate_series(1, 22) g
   WHERE public.claims_rate_check('t43_uid_sama', NULL, FALSE)),
  20,
  '13. Satu akun dibatasi 20 permintaan klaim per jam'
);

SELECT * FROM finish();
ROLLBACK;
