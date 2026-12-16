-- pgTAP 0117: get_my_onboarding_state tidak gagal untuk akun tanpa pengajuan
-- pendaftaran (ketua pendiri komplek), dan tetap mengisi nama serta kode
-- komplek untuk akun yang punya pengajuan.

BEGIN;
SELECT plan(6);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', p_sub || '@example.com',
      'email_verified', TRUE,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

-- Ketua pendiri: tidak punya baris registration_requests.
SELECT pg_temp.as_user('t74_ketua');
SELECT complex_id AS cx, join_code AS jc
FROM public.create_complex_v2(
  'Komplek T74', 'Ketua T74', '081274000101',
  'A', '01', 'occupied', 'BCA', '4012227401', 'Ketua T74',
  100000, 50000, 'op-t74-create'
) \gset

SELECT lives_ok(
  $$SELECT public.get_my_onboarding_state()$$,
  'Ketua pendiri tanpa pengajuan bisa membaca status onboarding'
);
SELECT is(
  public.get_my_onboarding_state() -> 'registration',
  'null'::jsonb,
  'Ketua pendiri: registration kosong'
);
SELECT is(
  (public.get_my_onboarding_state() ->> 'is_approved')::boolean,
  TRUE,
  'Ketua pendiri: is_approved tetap terisi'
);
SELECT is(
  public.get_my_onboarding_state() ->> 'full_name',
  'Ketua T74',
  'Ketua pendiri: nama tetap terisi'
);
RESET ROLE;

-- Warga dengan pengajuan menunggu: nama dan kode komplek tetap ada.
SELECT pg_temp.as_user('t74_warga');
SELECT public.submit_registration_v2(:'jc', 'Warga T74', '081274000202', 'B', '07', 'owner', 'occupied');
SELECT is(
  public.get_my_onboarding_state() -> 'registration' ->> 'complex_name',
  'Komplek T74',
  'Pendaftar: nama komplek tetap terisi'
);
SELECT is(
  public.get_my_onboarding_state() -> 'registration' ->> 'join_code',
  :'jc',
  'Pendaftar: kode komplek tetap terisi'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
