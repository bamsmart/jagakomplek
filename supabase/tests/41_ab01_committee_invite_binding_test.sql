-- supabase/tests/41_ab01_committee_invite_binding_test.sql
-- AB-01: undangan pengurus terikat ke satu akun, berlaku 24 jam, dibatasi,
-- dan tidak bisa dipakai akun anonim.
BEGIN;
SELECT plan(22);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT, p_verified BOOLEAN DEFAULT TRUE)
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
      'email_verified', p_verified,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT, BOOLEAN) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.as_anonymous(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'kind', 'user',
      'firebase', jsonb_build_object('sign_in_provider', 'anonymous')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_anonymous(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t41_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T41', 'Ketua T41', '081241000101',
  'A', '01', 'occupied', 'BCA', '4112223334', 'Ketua T41',
  100000, 50000, 'op-t41-create'
) \gset

-- 1-2. Undangan wajib punya tujuan dan email yang benar.
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('bendahara')$q$,
  'P0001', 'INVITE_TARGET_REQUIRED',
  '1. Undangan pengurus tanpa tujuan ditolak'
);
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('bendahara', 'bukan-email')$q$,
  'P0001', 'INVALID_TARGET_EMAIL',
  '2. Email tujuan yang tidak valid ditolak'
);

SELECT public.create_committee_invite('bendahara', 'T41_Bendahara@Example.com') AS inv_b \gset
RESET ROLE;

-- 3. Berlaku 24 jam.
SELECT ok(
  (SELECT expires_at BETWEEN NOW() + INTERVAL '23 hours' AND NOW() + INTERVAL '25 hours'
     FROM complex_invites WHERE code = :'inv_b'),
  '3. Undangan pengurus berlaku 24 jam'
);

-- 4-6. Akun anonim tidak bisa membuka atau menerima undangan.
SELECT pg_temp.as_anonymous('t41_anon');
SELECT throws_ok(
  format($q$SELECT public.preview_invite(%L)$q$, :'inv_b'),
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '4. Akun anonim tidak bisa membuka pratinjau undangan'
);
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Anon', '081299999999', 'Z', '9', 'occupied')$q$, :'inv_b'),
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '5. Akun anonim tidak bisa menerima undangan pengurus'
);
SELECT throws_ok(
  $q$SELECT public.accept_guard_invite('ABCDEFGH', '482916', 'fp-1')$q$,
  'P0001', 'ANONYMOUS_NOT_ALLOWED',
  '6. Akun anonim tidak bisa menerima undangan satpam'
);
RESET ROLE;

-- 7-8. Akun lain melihat bahwa link bukan untuknya, tanpa nama komplek.
SELECT pg_temp.as_user('t41_penyusup');
SELECT is(
  (public.preview_invite(:'inv_b')) ->> 'status',
  'not_for_you',
  '7. Pratinjau dari akun lain berstatus not_for_you'
);
SELECT ok(
  (public.preview_invite(:'inv_b')) ->> 'complex_name' IS NULL,
  '8. Pratinjau dari akun lain tidak menampilkan nama komplek'
);
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Penyusup', '081299999998', 'Z', '8', 'occupied')$q$, :'inv_b'),
  'P0001', 'INVITE_NOT_FOR_YOU',
  '9. Akun lain tidak bisa menerima undangan'
);
RESET ROLE;

-- 10. Email cocok tetapi belum terverifikasi ditolak.
SELECT pg_temp.as_user('t41_bendahara', FALSE);
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Bendahara T41', '081241000102', 'A', '02', 'occupied')$q$, :'inv_b'),
  'P0001', 'EMAIL_NOT_VERIFIED',
  '10. Email yang belum terverifikasi ditolak'
);
RESET ROLE;

-- 11-12. Akun yang dituju berhasil, dan pengurus lain diberi tahu.
SELECT pg_temp.as_user('t41_bendahara');
SELECT lives_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Bendahara T41', '081241000102', 'A', '02', 'occupied')$q$, :'inv_b'),
  '11. Akun yang diundang bisa menerima undangan'
);
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM notification_outbox o
    JOIN users u ON u.id = o.recipient_user_id
    WHERE o.complex_id = :'cx'::uuid AND u.auth_uid = 't41_ketua'
      AND o.title = 'Pengurus baru bergabung'
  ),
  '12. Ketua mendapat notifikasi saat pengurus baru bergabung'
);

-- 13. Undangan untuk warga terdaftar (target_user_id) diterima oleh warga itu.
INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('41000000-0000-0000-0000-000000000201', :'cx', 't41_warga', 'Warga T41', '081241000201', 'warga', TRUE);
SELECT pg_temp.as_user('t41_ketua');
SELECT public.create_committee_invite('sekretaris', NULL, '41000000-0000-0000-0000-000000000201') AS inv_s \gset
RESET ROLE;
SELECT pg_temp.as_user('t41_warga');
SELECT lives_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Warga T41', '081241000201', 'B', '01', 'occupied')$q$, :'inv_s'),
  '13. Warga yang dipilih bisa menerima undangan berdasarkan akunnya'
);
RESET ROLE;

-- 14-15. Masa tunggu 7 hari untuk pengurus selain ketua.
SELECT pg_temp.as_user('t41_bendahara');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('koordinator_keamanan', 't41_koord@example.com')$q$,
  'P0001', 'TOO_NEW',
  '14. Bendahara yang baru menjabat belum bisa mengundang pengurus'
);
RESET ROLE;
UPDATE committee_terms ct SET start_date = start_date - 8
FROM users u
WHERE u.id = ct.user_id AND u.auth_uid = 't41_bendahara';
SELECT pg_temp.as_user('t41_bendahara');
SELECT lives_ok(
  $q$SELECT public.create_committee_invite('koordinator_keamanan', 't41_koord@example.com')$q$,
  '15. Setelah 7 hari menjabat, bendahara bisa mengundang pengurus'
);
RESET ROLE;

-- 16-17. Maksimal 4 undangan aktif dan 6 undangan per hari per komplek.
SELECT pg_temp.as_user('t41_ketua');
SELECT public.create_committee_invite('pemeriksa_kas', 't41_a1@example.com');
SELECT public.create_committee_invite('pemeriksa_kas', 't41_a2@example.com');
SELECT public.create_committee_invite('pemeriksa_kas', 't41_a3@example.com') AS inv_a3 \gset
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('pemeriksa_kas', 't41_a4@example.com')$q$,
  'P0001', 'INVITE_LIMIT',
  '16. Undangan aktif kelima ditolak'
);
SELECT public.revoke_invite(:'inv_a3');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('pemeriksa_kas', 't41_a4@example.com')$q$,
  'P0001', 'RATE_LIMITED',
  '17. Undangan ketujuh dalam sehari ditolak'
);
RESET ROLE;

-- 18-19. RPC lama tidak bisa dipanggil akun biasa.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'accept_committee_invite'
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ),
  '18. accept_committee_invite versi lama tertutup'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'submit_registration_by_address'
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ),
  '19. submit_registration_by_address tertutup'
);

-- 20-21. Kode salah dihitung per IP lintas akun.
SELECT set_config('request.headers', '{"cf-connecting-ip": "203.0.113.41"}', TRUE);
DO $$
DECLARE
  i INTEGER;
BEGIN
  FOR i IN 1..30 LOOP
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
      'sub', 't41_tebak_' || (i % 3), 'role', 'authenticated',
      'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
    PERFORM public.preview_invite('ZZZZ' || lpad(i::text, 4, '0'));
  END LOOP;
END;
$$;
SELECT is(
  app.rate_budget_used('invite_miss_ip:203.0.113.41', INTERVAL '1 hour'),
  30,
  '20. Kode salah tercatat per IP'
);
SELECT pg_temp.as_user('t41_tebak_baru');
SELECT throws_ok(
  $q$SELECT public.preview_invite('ZZZZ9999')$q$,
  'P0001', 'TOO_MANY_ATTEMPTS',
  '21. Akun baru dari IP yang sama tetap dibatasi'
);
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'X', '081299999997', 'Z', '7', 'occupied')$q$, 'ZZZZ9998'),
  'P0001', 'TOO_MANY_ATTEMPTS',
  '22. Penerimaan undangan dari IP yang sama juga dibatasi'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
