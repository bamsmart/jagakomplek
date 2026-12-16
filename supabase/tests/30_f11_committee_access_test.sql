-- pgTAP F-11: semua pengurus bisa mengatur semua fitur pengurus, dengan pagar pengaman.
--   - pemeriksa kas baca saja, kecuali pengurus menyalakan auditor_can_manage
--   - kunci auditor_can_manage tidak bisa diubah lewat update_complex_config
--   - memberhentikan pengurus lain butuh persetujuan pengurus kedua
--   - mundur ditolak kalau tidak ada pengurus pengelola lain
--   - serah terima tidak bisa dikonfirmasi oleh yang menyerahkan

BEGIN;
SELECT plan(31);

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

CREATE OR REPLACE FUNCTION pg_temp.approve_join(p_code TEXT, p_approver TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
  v_id UUID;
BEGIN
  SELECT r.id INTO v_id
  FROM public.committee_join_requests r
  JOIN public.complex_invites ci ON ci.id = r.invite_id
  WHERE ci.code = p_code;
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_approver, 'role', 'authenticated', 'email', p_approver || '@example.com',
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.decide_committee_join_request(v_id, TRUE);
  EXECUTE 'RESET ROLE';
END;
$$;

SELECT pg_temp.as_user('t30_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T30', 'Ketua T30', '081230000101',
  'A', '01', 'occupied', 'BCA', '3012223334', 'Ketua T30',
  100000, 50000, 'op-t30-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081230000001') AS inv_b \gset
SELECT public.create_committee_invite('koordinator_keamanan', '081230000002') AS inv_k \gset
SELECT public.create_committee_invite('sekretaris', '081230000003') AS inv_s \gset
SELECT public.create_committee_invite('pemeriksa_kas', '081230000004') AS inv_a \gset
RESET ROLE;

SELECT pg_temp.as_user('t30_bendahara');
SELECT public.accept_committee_invite_v2(:'inv_b', 'Bendahara T30', '081230000102', 'A', '02', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_b', 't30_ketua');
SELECT pg_temp.as_user('t30_bendahara');
RESET ROLE;
SELECT pg_temp.as_user('t30_koord');
SELECT public.accept_committee_invite_v2(:'inv_k', 'Koordinator T30', '081230000103', 'A', '03', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_k', 't30_ketua');
SELECT pg_temp.as_user('t30_koord');
RESET ROLE;
SELECT pg_temp.as_user('t30_sekre');
SELECT public.accept_committee_invite_v2(:'inv_s', 'Sekretaris T30', '081230000104', 'A', '04', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_s', 't30_ketua');
SELECT pg_temp.as_user('t30_sekre');
RESET ROLE;
SELECT pg_temp.as_user('t30_auditor');
SELECT public.accept_committee_invite_v2(:'inv_a', 'Pemeriksa T30', '081230000105', 'A', '05', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_a', 't30_ketua');
SELECT pg_temp.as_user('t30_auditor');
RESET ROLE;

SELECT id AS uid_ketua FROM public.users WHERE auth_uid = 't30_ketua' \gset
SELECT id AS uid_bendahara FROM public.users WHERE auth_uid = 't30_bendahara' \gset
SELECT id AS uid_koord FROM public.users WHERE auth_uid = 't30_koord' \gset
SELECT id AS uid_sekre FROM public.users WHERE auth_uid = 't30_sekre' \gset
SELECT id AS uid_auditor FROM public.users WHERE auth_uid = 't30_auditor' \gset

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('30300000-0000-0000-0000-000000000011'::uuid, :'cx'::uuid, 'C', '11', 'C', 311, 'occupied');
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('30300000-0000-0000-0000-000000000111'::uuid, :'cx'::uuid, 't30_warga', 'Warga T30', '081230000201', 'warga', TRUE);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES (:'cx'::uuid, '30300000-0000-0000-0000-000000000011'::uuid, '30300000-0000-0000-0000-000000000111'::uuid, 'owner', TRUE);

-- ===========================================================================
-- A. Pemeriksa kas ikut mengatur
-- ===========================================================================
SELECT pg_temp.as_user('t30_bendahara');
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"auditor_can_manage": true}'::jsonb)$q$,
  'P0001', 'RESERVED_CONFIG_KEY',
  '1. auditor_can_manage tidak bisa diubah lewat update_complex_config'
);
SELECT throws_ok(
  $q$SELECT public.register_post_device('t30-fp-1', 'HP pos depan')$q$,
  '42501', NULL,
  '2. RPC lama register_post_device ditutup (AB-11); HP pos dipasang lewat QR'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_auditor');
SELECT throws_ok(
  $q$SELECT public.set_auditor_can_manage(TRUE)$q$,
  'P0001', 'FORBIDDEN',
  '3. Pemeriksa kas tidak bisa menyalakan haknya sendiri'
);
SELECT throws_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BRI', '3055566677', 'Kas', 'Pemeriksa')$q$,
  'P0001', 'FORBIDDEN',
  '4. Bawaan: pemeriksa kas baca saja'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_ketua');
SELECT is(public.set_auditor_can_manage(TRUE), TRUE, '5. Ketua menyalakan "pemeriksa kas ikut mengatur"');
RESET ROLE;

SELECT pg_temp.as_user('t30_auditor');
SELECT lives_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BRI', '3055566677', 'Kas', 'Pemeriksa')$q$,
  '6. Setelah dinyalakan, pemeriksa kas bisa mengatur fitur pengurus'
);
SELECT ok(
  (SELECT bool_and((m ->> 'can_manage')::boolean) FROM jsonb_array_elements(public.list_committee_members()) m),
  '7. list_committee_members: semua pengurus can_manage saat mode penuh'
);
RESET ROLE;

SELECT ok(
  EXISTS (SELECT 1 FROM public.audit_logs WHERE complex_id = :'cx'::uuid AND action = 'Pemeriksa kas ikut mengatur'),
  '8. Perubahan hak akses tercatat di audit_logs'
);
SELECT ok(
  (SELECT count(*) FROM public.notification_outbox
   WHERE complex_id = :'cx'::uuid AND payload ->> 'type' = 'committee_access_changed') = 4,
  '9. Empat pengurus lain mendapat notifikasi perubahan hak akses'
);

SELECT pg_temp.as_user('t30_bendahara');
SELECT is(public.set_auditor_can_manage(FALSE), FALSE, '10. Bendahara mematikan lagi');
RESET ROLE;

SELECT pg_temp.as_user('t30_auditor');
SELECT throws_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BNI', '3077788899', 'Kas', 'Pemeriksa')$q$,
  'P0001', 'FORBIDDEN',
  '11. Setelah dimatikan, pemeriksa kas kembali baca saja'
);
SELECT is(
  (SELECT count(*) FROM jsonb_array_elements(public.list_committee_members()) m WHERE (m ->> 'is_me')::boolean),
  1::bigint,
  '12. list_committee_members menandai tepat satu baris sebagai diri sendiri'
);
SELECT is(
  (SELECT (m ->> 'can_manage')::boolean FROM jsonb_array_elements(public.list_committee_members()) m
   WHERE m ->> 'user_id' = :'uid_auditor'),
  FALSE,
  '13. Pemeriksa kas tampil sebagai baca saja'
);
RESET ROLE;

-- ===========================================================================
-- B. Memberhentikan pengurus lain
-- ===========================================================================
SELECT pg_temp.as_user('t30_ketua');
SELECT throws_ok(
  format('SELECT public.request_committee_removal(%L::uuid, %L)', :'uid_ketua', 'Mau berhenti'),
  'P0001', 'USE_RESIGN',
  '14. Tidak bisa mengusulkan memberhentikan diri sendiri'
);
SELECT throws_ok(
  format('SELECT public.request_committee_removal(%L::uuid, %L)', :'uid_sekre', 'ok'),
  'P0001', 'INVALID_REASON',
  '15. Alasan terlalu pendek ditolak'
);
SELECT public.request_committee_removal(:'uid_sekre'::uuid, 'Tidak aktif tiga bulan') AS rq_sekre \gset
SELECT throws_ok(
  format('SELECT public.request_committee_removal(%L::uuid, %L)', :'uid_sekre', 'Usulan kedua'),
  'P0001', 'REMOVAL_PENDING',
  '16. Hanya satu usulan menunggu per pengurus'
);
SELECT throws_ok(
  format('SELECT public.approve_committee_removal(%L::uuid)', :'rq_sekre'),
  'P0001', 'SAME_OFFICER',
  '17. Pengusul tidak bisa menyetujui usulannya sendiri'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_auditor');
SELECT throws_ok(
  format('SELECT public.request_committee_removal(%L::uuid, %L)', :'uid_koord', 'Pemeriksa mencoba'),
  'P0001', 'FORBIDDEN',
  '18. Pemeriksa kas (baca saja) tidak bisa mengusulkan pemberhentian'
);
SELECT is(jsonb_array_length(public.list_committee_removal_requests()), 1, '19. Pemeriksa kas bisa melihat usulan yang menunggu');
RESET ROLE;

SELECT pg_temp.as_user('t30_sekre');
SELECT throws_ok(
  format('SELECT public.approve_committee_removal(%L::uuid)', :'rq_sekre'),
  'P0001', 'TARGET_CANNOT_DECIDE',
  '20. Pengurus yang diusulkan tidak bisa menyetujui'
);
SELECT throws_ok(
  format('SELECT public.cancel_committee_removal(%L::uuid)', :'rq_sekre'),
  'P0001', 'TARGET_CANNOT_DECIDE',
  '21. Pengurus yang diusulkan tidak bisa membatalkan'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_warga');
SELECT is((SELECT count(*) FROM public.committee_removal_requests), 0::bigint, '22. Warga tidak bisa melihat usulan pemberhentian');
RESET ROLE;

-- AB-21: penyetuju harus sudah menjabat 30 hari dan bukan undangan baru dari
-- pengusul. Anggap bendahara sudah lama menjabat.
UPDATE public.committee_terms SET start_date = start_date - 40
WHERE complex_id = :'cx' AND user_id = (SELECT id FROM public.users WHERE auth_uid = 't30_bendahara');
UPDATE public.complex_invites SET created_at = created_at - INTERVAL '40 days', used_at = used_at - INTERVAL '40 days'
WHERE complex_id = :'cx' AND code = :'inv_b';
SELECT pg_temp.as_user('t30_bendahara');
SELECT lives_ok(
  format('SELECT public.approve_committee_removal(%L::uuid)', :'rq_sekre'),
  '23. Pengurus kedua menyetujui pemberhentian'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_sekre');
SELECT throws_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BSI', '3099900011', 'Kas', 'Sekretaris')$q$,
  'P0001', 'FORBIDDEN',
  '24. Setelah diberhentikan, hak pengurus langsung hilang'
);
RESET ROLE;

SELECT ok(
  EXISTS (SELECT 1 FROM public.notification_outbox
          WHERE recipient_user_id = :'uid_sekre'::uuid AND payload ->> 'type' = 'committee_removed'),
  '25. Pengurus yang diberhentikan mendapat pemberitahuan'
);

-- Usulan kedaluwarsa
SELECT pg_temp.as_user('t30_ketua');
SELECT public.request_committee_removal(:'uid_koord'::uuid, 'Contoh usulan lama') AS rq_koord \gset
RESET ROLE;
UPDATE public.committee_removal_requests SET expires_at = NOW() - INTERVAL '1 minute' WHERE id = :'rq_koord'::uuid;
SELECT pg_temp.as_user('t30_bendahara');
SELECT throws_ok(
  format('SELECT public.approve_committee_removal(%L::uuid)', :'rq_koord'),
  'P0001', 'REQUEST_EXPIRED',
  '26. Usulan yang lewat 7 hari tidak bisa disetujui'
);
RESET ROLE;

-- ===========================================================================
-- C. Serah terima & mundur
-- ===========================================================================
SELECT pg_temp.as_user('t30_koord');
SELECT public.initiate_committee_handover('Penerus Koordinator', 'Koordinator Keamanan', 0, NULL, NULL) AS ho \gset
SELECT throws_ok(
  format('SELECT public.complete_committee_handover(%L::uuid)', :'ho'),
  'P0001', 'SAME_OFFICER',
  '27. Yang menyerahkan jabatan tidak bisa mengonfirmasi serah terimanya sendiri'
);
RESET ROLE;

SELECT pg_temp.as_user('t30_auditor');
SELECT lives_ok($q$SELECT public.resign_from_committee('Pindah rumah')$q$, '28. Pemeriksa kas bisa mundur');
RESET ROLE;

SELECT pg_temp.as_user('t30_ketua');
SELECT throws_ok(
  $q$SELECT public.resign_from_committee('Sibuk kerja')$q$,
  'P0001', 'LAST_KETUA',
  '28b. Ketua satu-satunya tidak bisa mundur (0078); jabatan ketua diserahkan lewat serah terima'
);
RESET ROLE;
-- Akhiri masa jabatan ketua langsung supaya skenario "pengurus terakhir" di bawah tetap teruji.
UPDATE public.committee_terms SET is_active = FALSE
WHERE complex_id = :'cx'::uuid AND user_id = :'uid_ketua'::uuid;
SELECT pg_temp.as_user('t30_bendahara');
SELECT lives_ok($q$SELECT public.resign_from_committee(NULL)$q$, '29. Pengurus bisa mundur selama masih ada pengurus lain');
RESET ROLE;

SELECT pg_temp.as_user('t30_koord');
SELECT throws_ok(
  $q$SELECT public.resign_from_committee('Terakhir')$q$,
  'P0001', 'LAST_COMMITTEE',
  '30. Pengurus pengelola terakhir tidak bisa mundur'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
