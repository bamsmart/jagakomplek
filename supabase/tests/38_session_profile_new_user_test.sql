-- pgTAP tests for Migration 0076: get_my_session_profile() untuk pengguna
-- yang sudah login tetapi belum punya data pengguna maupun komplek tidak
-- boleh gagal dengan `record "v_reg" is not assigned yet`.

BEGIN;
SELECT plan(4);

SELECT set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', 't38_brand_new',
    'role', 'authenticated',
    'email', 't38_brand_new@example.com',
    'firebase', jsonb_build_object('sign_in_provider', 'google.com')
  )::text,
  TRUE
);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $$ SELECT public.get_my_session_profile() $$,
  '0076: get_my_session_profile tidak error untuk pengguna baru tanpa data'
);

SELECT is(
  (SELECT public.get_my_session_profile() ->> 'has_active_complex')::boolean,
  FALSE,
  '0076: pengguna baru belum punya komplek aktif'
);

SELECT is(
  (SELECT public.get_my_session_profile() ->> 'registration_status'),
  'none',
  '0076: pengguna baru berstatus registrasi none'
);

SELECT is(
  (SELECT public.get_my_session_profile() ->> 'full_name'),
  'Warga',
  '0076: nama bawaan Warga untuk pengguna baru'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
