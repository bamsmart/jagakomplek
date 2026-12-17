-- supabase/tests/41_ab01_committee_invite_approval_test.sql
-- AB-01 / 0123: undangan pengurus (nomor WhatsApp opsional), berlaku 10 menit,
-- sekali pakai, dan baru memberi akses setelah disetujui pengurus inti.
BEGIN;
SELECT plan(25);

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

-- 1-2. Undangan bisa dibuat tanpa nomor WhatsApp (0123), tetap menolak format salah jika diisi.
SELECT public.create_committee_invite('bendahara') AS inv_no_phone \gset
SELECT ok(
  length(:'inv_no_phone') >= 6,
  '1a. Undangan pengurus bisa dibuat tanpa nomor WhatsApp'
);
SELECT public.revoke_invite(:'inv_no_phone');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('bendahara', '123')$q$,
  'P0001', 'INVALID_TARGET_PHONE',
  '1b. Jika nomor WhatsApp diisi tetapi tidak valid tetap ditolak'
);
SELECT public.create_committee_invite('bendahara', '0812-4100-0102') AS inv_b \gset
RESET ROLE;
SELECT is(
  (SELECT target_phone FROM complex_invites WHERE code = :'inv_b'),
  '6281241000102',
  '2. Nomor WhatsApp disimpan dalam format 62 saat diisi'
);

-- 3. Berlaku 10 menit.
SELECT ok(
  (SELECT expires_at BETWEEN NOW() + INTERVAL '9 minutes' AND NOW() + INTERVAL '11 minutes'
     FROM complex_invites WHERE code = :'inv_b'),
  '3. Undangan pengurus berlaku 10 menit'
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

-- 7-10. Membuka link membuat permintaan, belum ada akses pengurus.
SELECT pg_temp.as_user('t41_bendahara');
SELECT is(
  (public.accept_committee_invite_v2(:'inv_b', 'Bendahara T41', '081241000102', 'A', '02', 'occupied')) ->> 'status',
  'pending_approval',
  '7. Membuka link menghasilkan status menunggu persetujuan'
);
RESET ROLE;
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM committee_terms ct JOIN users u ON u.id = ct.user_id
    WHERE u.auth_uid = 't41_bendahara'
  ),
  '8. Sebelum disetujui belum ada jabatan pengurus'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM notification_outbox o
    JOIN users u ON u.id = o.recipient_user_id
    WHERE o.complex_id = :'cx'::uuid AND u.auth_uid = 't41_ketua'
      AND o.title = 'Setujui pengurus baru?'
  ),
  '9. Ketua mendapat notifikasi permintaan persetujuan'
);
SELECT pg_temp.as_user('t41_bendahara');
SELECT is(
  (public.preview_invite(:'inv_b')) ->> 'status',
  'pending_approval',
  '10. Pembuka link melihat status menunggu persetujuan'
);
RESET ROLE;

-- 11. Sekali pakai: akun lain tidak bisa memakai link yang sama.
SELECT pg_temp.as_user('t41_penyusup');
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Penyusup', '081299999998', 'Z', '8', 'occupied')$q$, :'inv_b'),
  'P0001', 'INVITE_USED',
  '11. Link yang sudah dibuka tidak bisa dipakai akun lain'
);
RESET ROLE;

-- 12. Pembuka link tidak bisa menyetujui dirinya sendiri.
SELECT r.id AS req_b FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_b' \gset
SELECT pg_temp.as_user('t41_bendahara');
SELECT throws_ok(
  format($q$SELECT public.decide_committee_join_request(%L, TRUE)$q$, :'req_b'),
  'P0001', 'NOT_FOUND',
  '12. Pembuka link tidak bisa menyetujui permintaannya sendiri'
);
RESET ROLE;

-- 13-14. Ketua menyetujui: jabatan dibuat dan pengurus lain diberi tahu.
SELECT pg_temp.as_user('t41_ketua');
SELECT is(
  (public.decide_committee_join_request(:'req_b', TRUE)) ->> 'status',
  'disetujui',
  '13. Ketua bisa menyetujui permintaan'
);
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM committee_terms ct
    JOIN users u ON u.id = ct.user_id
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE u.auth_uid = 't41_bendahara' AND cr.code = 'bendahara' AND ct.is_active
  ),
  '14. Setelah disetujui, jabatan bendahara aktif'
);

-- 15. Link kedaluwarsa ditolak oleh server.
SELECT pg_temp.as_user('t41_ketua');
SELECT public.create_committee_invite('sekretaris', '081241000201') AS inv_old \gset
RESET ROLE;
UPDATE complex_invites SET expires_at = NOW() - INTERVAL '1 second' WHERE code = :'inv_old';
SELECT pg_temp.as_user('t41_telat');
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'Telat T41', '081241000202', 'B', '02', 'occupied')$q$, :'inv_old'),
  'P0001', 'INVITE_EXPIRED',
  '15. Link yang lewat 10 menit ditolak'
);
RESET ROLE;

-- 16. Permintaan yang ditolak tidak memberi akses.
SELECT pg_temp.as_user('t41_ketua');
SELECT public.create_committee_invite('sekretaris', '081241000301') AS inv_r \gset
RESET ROLE;
SELECT pg_temp.as_user('t41_asing');
SELECT public.accept_committee_invite_v2(:'inv_r', 'Orang Asing', '081241000302', 'C', '01', 'occupied');
RESET ROLE;
SELECT r.id AS req_r FROM committee_join_requests r
JOIN complex_invites ci ON ci.id = r.invite_id WHERE ci.code = :'inv_r' \gset
SELECT pg_temp.as_user('t41_ketua');
SELECT public.decide_committee_join_request(:'req_r', FALSE);
RESET ROLE;
SELECT ok(
  NOT EXISTS (SELECT 1 FROM users WHERE auth_uid = 't41_asing'),
  '16. Permintaan yang ditolak tidak membuat akun pengurus'
);

-- 17-18. Masa tunggu 7 hari untuk pengurus selain ketua.
SELECT pg_temp.as_user('t41_bendahara');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('koordinator_keamanan', '081241000401')$q$,
  'P0001', 'TOO_NEW',
  '17. Bendahara yang baru menjabat belum bisa mengundang pengurus'
);
RESET ROLE;
UPDATE committee_terms ct SET start_date = start_date - 8
FROM users u
WHERE u.id = ct.user_id AND u.auth_uid = 't41_bendahara';
SELECT pg_temp.as_user('t41_bendahara');
SELECT lives_ok(
  $q$SELECT public.create_committee_invite('koordinator_keamanan', '081241000401')$q$,
  '18. Setelah 7 hari menjabat, bendahara bisa mengundang pengurus'
);
RESET ROLE;

-- 19. Maksimal 4 undangan aktif.
SELECT pg_temp.as_user('t41_ketua');
SELECT public.create_committee_invite('pemeriksa_kas', '081241000501');
SELECT public.create_committee_invite('pemeriksa_kas', '081241000502');
SELECT public.create_committee_invite('pemeriksa_kas', '081241000503');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('pemeriksa_kas', '081241000504')$q$,
  'P0001', 'INVITE_LIMIT',
  '19. Undangan aktif kelima ditolak'
);
RESET ROLE;

-- 20-21. RPC lama tidak bisa dipanggil akun biasa.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'accept_committee_invite'
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ),
  '20. accept_committee_invite versi lama tertutup'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'submit_registration_by_address'
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ),
  '21. submit_registration_by_address tertutup'
);

-- 22-24. Kode salah dihitung per IP lintas akun.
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
  '22. Kode salah tercatat per IP'
);
SELECT pg_temp.as_user('t41_tebak_baru');
SELECT throws_ok(
  $q$SELECT public.preview_invite('ZZZZ9999')$q$,
  'P0001', 'TOO_MANY_ATTEMPTS',
  '23. Akun baru dari IP yang sama tetap dibatasi'
);
SELECT throws_ok(
  format($q$SELECT public.accept_committee_invite_v2(%L, 'X', '081299999997', 'Z', '7', 'occupied')$q$, 'ZZZZ9998'),
  'P0001', 'TOO_MANY_ATTEMPTS',
  '24. Penerimaan undangan dari IP yang sama juga dibatasi'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
