-- supabase/tests/77_peringatan_rumah_ganda_pengurus_test.sql
-- 0120: dasbor pengurus inti melihat rumah yang dipakai dua pengurus, tanpa
-- ada data yang diubah. Lihat docs/usecase/Onboarding.md (K4).
BEGIN;
SELECT plan(12);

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

CREATE OR REPLACE FUNCTION pg_temp.error_of(p_sql TEXT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'ok';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLERRM;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.error_of(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t77_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T77', 'Ketua T77', '081200000771',
  'A', '01', 'occupied', 'BCA', '4112227777', 'Ketua T77',
  100000, 50000, 'op-t77-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081200000772') AS inv_b \gset
RESET ROLE;

SELECT pg_temp.as_user('t77_bendahara');
SELECT public.accept_committee_invite_v2(:'inv_b', 'Bendahara T77', '081200000772', 'B', '02', 'occupied');
RESET ROLE;
SELECT r.id AS req_b FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_b' \gset
SELECT pg_temp.as_user('t77_ketua');
SELECT public.decide_committee_join_request(:'req_b', TRUE);
RESET ROLE;
SELECT id AS bendahara_id FROM users WHERE auth_uid = 't77_bendahara' \gset

-- 1. Tanpa rumah ganda, daftarnya kosong.
SELECT pg_temp.as_user('t77_ketua');
SELECT is(jsonb_array_length(public.list_shared_committee_houses()), 0,
  '1. Tanpa rumah ganda, ketua tidak melihat peringatan');
RESET ROLE;

-- 2. Warga biasa yang serumah dengan ketua tidak dihitung.
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('77000000-0000-4000-8000-000000000001', :'cx', 't77_warga', 'Warga Serumah', '081200000773',
        'warga', TRUE);
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
SELECT :'cx', h.id, '77000000-0000-4000-8000-000000000001', 'family'
FROM houses h WHERE h.complex_id = :'cx' AND h.block = 'A' AND h.number = '01';
SELECT pg_temp.as_user('t77_ketua');
SELECT is(jsonb_array_length(public.list_shared_committee_houses()), 0,
  '2. Warga biasa yang serumah dengan pengurus tidak dihitung');
RESET ROLE;

-- 3-8. Data lama: bendahara juga tercatat di rumah ketua (sebelum aturan 0118).
INSERT INTO house_members (complex_id, house_id, user_id, member_type)
SELECT :'cx', h.id, :'bendahara_id', 'family'
FROM houses h WHERE h.complex_id = :'cx' AND h.block = 'A' AND h.number = '01';

SELECT count(*) AS terms_before FROM committee_terms WHERE complex_id = :'cx' AND is_active \gset
SELECT count(*) AS members_before FROM house_members WHERE complex_id = :'cx' AND is_active \gset

SELECT pg_temp.as_user('t77_ketua');
SELECT public.list_shared_committee_houses() AS shared \gset
RESET ROLE;
SELECT is(jsonb_array_length(:'shared'::jsonb), 1,
  '3. Ketua melihat satu rumah yang dipakai dua pengurus');
SELECT is(:'shared'::jsonb -> 0 ->> 'house_label', 'A-01',
  '4. Rumahnya ditulis sebagai A-01');
SELECT is(jsonb_array_length(:'shared'::jsonb -> 0 -> 'officers'), 2,
  '5. Kedua pengurus disebut');
SELECT is(:'shared'::jsonb -> 0 -> 'officers' -> 0 ->> 'full_name', 'Ketua T77',
  '6. Ketua disebut lebih dulu');
SELECT is(:'shared'::jsonb -> 0 -> 'officers' -> 1 ->> 'full_name', 'Bendahara T77',
  '7. Bendahara disebut dengan namanya');
SELECT ok(
  (SELECT count(*) FROM committee_terms WHERE complex_id = :'cx' AND is_active) = :terms_before
  AND (SELECT count(*) FROM house_members WHERE complex_id = :'cx' AND is_active) = :members_before,
  '8. Melihat peringatan tidak mengubah jabatan atau anggota rumah'
);

-- 9. Pengurus inti lain juga melihatnya.
SELECT pg_temp.as_user('t77_bendahara');
SELECT is(jsonb_array_length(public.list_shared_committee_houses()), 1,
  '9. Bendahara (pengurus inti) juga melihat peringatan');
RESET ROLE;

-- 10. Warga biasa tidak boleh membaca daftar ini.
SELECT pg_temp.as_user('t77_warga');
SELECT ok(pg_temp.error_of('SELECT public.list_shared_committee_houses()') LIKE 'FORBIDDEN%',
  '10. Warga biasa ditolak');
RESET ROLE;

-- 11. Anon tidak bisa memanggil fungsi ini.
SELECT ok(NOT has_function_privilege('anon', 'public.list_shared_committee_houses()', 'EXECUTE'),
  '11. Anon tidak punya akses');

-- 12. Setelah jabatan bendahara berakhir, peringatan hilang.
UPDATE committee_terms SET is_active = FALSE
WHERE complex_id = :'cx' AND user_id = :'bendahara_id';
SELECT pg_temp.as_user('t77_ketua');
SELECT is(jsonb_array_length(public.list_shared_committee_houses()), 0,
  '12. Peringatan hilang setelah salah satu pengurus tidak menjabat lagi');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
