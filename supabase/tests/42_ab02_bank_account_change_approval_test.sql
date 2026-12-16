-- supabase/tests/42_ab02_bank_account_change_approval_test.sql
-- AB-02: rekening tujuan iuran berubah hanya lewat persetujuan pengurus lain
-- dan masa tunggu 24 jam, dengan notifikasi dan pengumuman.
BEGIN;
SELECT plan(19);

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

-- Komplek dengan satu pengurus pengelola (ketua saja).
SELECT pg_temp.as_user('t42_solo');
SELECT complex_id AS cx_solo
FROM public.create_complex_v2(
  'Komplek T42 Solo', 'Ketua Solo', '081242000901',
  'A', '01', 'occupied', 'BCA', '4290001112', 'Ketua Solo',
  100000, 50000, 'op-t42-solo'
) \gset
SELECT id AS acc_solo FROM public.bank_accounts
WHERE complex_id = :'cx_solo'::uuid AND NOT is_cash_register LIMIT 1 \gset

-- 1-3. Satu pengurus: disetujui otomatis tetapi tetap menunggu 24 jam.
SELECT is(
  (public.request_bank_account_change(:'acc_solo'::uuid, 'BRI', '4290009998', 'Orang Lain', 'Bendahara')) ->> 'status',
  'disetujui',
  '1. Komplek dengan satu pengurus: perubahan disetujui otomatis'
);
RESET ROLE;
SELECT is(
  (SELECT account_number_masked FROM public.bank_accounts WHERE id = :'acc_solo'::uuid),
  '4290001112',
  '2. Nomor rekening lama tetap berlaku selama masa tunggu'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.announcements WHERE complex_id = :'cx_solo'::uuid AND title = 'Rekening iuran berubah'),
  '3. Pengumuman otomatis ke warga dibuat'
);

-- Komplek dengan ketua dan bendahara.
SELECT pg_temp.as_user('t42_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T42', 'Ketua T42', '081242000101',
  'A', '01', 'occupied', 'BCA', '4212223334', 'Ketua T42',
  100000, 50000, 'op-t42-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081242000001') AS inv_b \gset
RESET ROLE;
SELECT pg_temp.as_user('t42_bendahara');
SELECT public.accept_committee_invite_v2(:'inv_b', 'Bendahara T42', '081242000102', 'A', '02', 'occupied');
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_b', 't42_ketua');
SELECT pg_temp.as_user('t42_bendahara');
RESET ROLE;
SELECT id AS acc FROM public.bank_accounts WHERE complex_id = :'cx'::uuid AND NOT is_cash_register LIMIT 1 \gset

-- 4-7. Bendahara mengajukan ganti nomor rekening.
SELECT pg_temp.as_user('t42_bendahara');
SELECT (public.request_bank_account_change(:'acc'::uuid, 'BNI', '4299988877', 'Bendahara T42', 'Bendahara')) ->> 'change_id' AS ch \gset
SELECT is(
  (SELECT status FROM public.bank_account_changes WHERE id = :'ch'::uuid),
  'menunggu',
  '4. Permintaan ganti rekening berstatus menunggu'
);
SELECT is(
  (SELECT account_number_masked FROM public.bank_accounts WHERE id = :'acc'::uuid),
  '4212223334',
  '5. Rekening lama belum berubah'
);
SELECT throws_ok(
  format('SELECT public.decide_bank_account_change(%L::uuid, TRUE)', :'ch'),
  'P0001', 'SAME_OFFICER',
  '6. Pengusul tidak bisa menyetujui permintaannya sendiri'
);
SELECT throws_ok(
  format($q$SELECT public.request_bank_account_change(%L::uuid, 'BSI', '4211100022', 'X Y Z', 'Bendahara')$q$, :'acc'),
  'P0001', 'CHANGE_PENDING',
  '7. Rekening yang sedang menunggu tidak bisa diajukan ulang'
);
RESET ROLE;

SELECT ok(
  EXISTS (
    SELECT 1 FROM public.notification_outbox o JOIN public.users u ON u.id = o.recipient_user_id
    WHERE o.complex_id = :'cx'::uuid AND u.auth_uid = 't42_ketua'
      AND o.title = 'Perubahan rekening perlu persetujuan'
  ),
  '8. Ketua diberi tahu ada permintaan ganti rekening'
);

-- 9-12. Ketua menyetujui: berlaku setelah 24 jam.
SELECT pg_temp.as_user('t42_ketua');
SELECT is(
  (public.decide_bank_account_change(:'ch'::uuid, TRUE)) ->> 'status',
  'disetujui',
  '9. Pengurus lain bisa menyetujui'
);
RESET ROLE;
SELECT ok(
  (SELECT effective_at BETWEEN NOW() + INTERVAL '23 hours' AND NOW() + INTERVAL '25 hours'
     FROM public.bank_account_changes WHERE id = :'ch'::uuid),
  '10. Berlaku 24 jam setelah disetujui'
);
SELECT is(app.apply_due_bank_account_changes(), 0, '11. Belum ada yang diterapkan sebelum masa tunggu habis');
UPDATE public.bank_account_changes SET effective_at = NOW() - INTERVAL '1 minute' WHERE id = :'ch'::uuid;
SELECT is(app.apply_due_bank_account_changes(), 1, '12. Setelah masa tunggu, perubahan diterapkan');
SELECT is(
  (SELECT account_number_masked FROM public.bank_accounts WHERE id = :'acc'::uuid),
  '4299988877',
  '13. Nomor rekening baru berlaku'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.notification_outbox o
          JOIN public.announcements a ON a.id = (o.payload ->> 'announcement_id')::uuid
          WHERE a.complex_id = :'cx'::uuid AND a.title = 'Rekening iuran berubah'),
  '14. Warga mendapat notifikasi pengumuman perubahan rekening'
);

-- 15-17. Rekening baru menunggu tidak bisa dipakai untuk pembayaran; tolak dan batal.
SELECT pg_temp.as_user('t42_ketua');
SELECT (public.request_bank_account_change(NULL, 'MANDIRI', '4277766655', 'Ketua T42', 'Ketua')) ->> 'change_id' AS ch2 \gset
RESET ROLE;
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE complex_id = :'cx'::uuid AND account_number_masked = '4277766655'),
  '15. Rekening baru yang menunggu belum ada di daftar rekening tujuan'
);
SELECT pg_temp.as_user('t42_bendahara');
SELECT is(
  (public.decide_bank_account_change(:'ch2'::uuid, FALSE, 'Bukan rekening komplek')) ->> 'status',
  'ditolak',
  '16. Pengurus lain bisa menolak'
);
SELECT (public.request_bank_account_change(NULL, 'BSI', '4255544433', 'Bendahara T42', 'Bendahara')) ->> 'change_id' AS ch3 \gset
RESET ROLE;
SELECT pg_temp.as_user('t42_ketua');
SELECT public.decide_bank_account_change(:'ch3'::uuid, TRUE);
SELECT lives_ok(
  format('SELECT public.cancel_bank_account_change(%L::uuid)', :'ch3'),
  '17. Perubahan yang sudah disetujui masih bisa dibatalkan sebelum berlaku'
);
RESET ROLE;
UPDATE public.bank_account_changes SET effective_at = NOW() - INTERVAL '1 minute' WHERE id = :'ch3'::uuid;
SELECT is(app.apply_due_bank_account_changes(), 0, '18. Perubahan yang dibatalkan tidak diterapkan');

-- 19. upsert_bank_account lama ikut lewat jalur persetujuan.
SELECT pg_temp.as_user('t42_bendahara');
SELECT ok(
  public.upsert_bank_account(:'acc'::uuid, 'BCA', '4211122233', 'Bendahara T42', 'Bendahara') IS NULL
  AND (SELECT account_number_masked FROM public.bank_accounts WHERE id = :'acc'::uuid) = '4299988877',
  '19. upsert_bank_account tidak lagi mengubah rekening seketika'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
