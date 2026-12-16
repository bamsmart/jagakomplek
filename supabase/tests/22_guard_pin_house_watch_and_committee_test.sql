-- pgTAP tests for Migration 0058:
--   1. Guard PIN set by committee (`add_guard_quick` custom PIN, `reset_guard_pin` custom/auto)
--   2. Titip Rumah (`house_watches`, `submit_house_watch`, `cancel_house_watch`,
--      `mark_entrusted_checked`, strict neighbor privacy isolation)
--   3. Equal executive committee access (`ketua`, `bendahara`, `koordinator_keamanan`,
--      `sekretaris`) vs read-only + audit sign-off for `pemeriksa_kas`, while preserving
--      anti-self-approval guardrails.

BEGIN;
SELECT plan(28);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT, p_email TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', COALESCE(p_email, p_sub || '@example.com'),
      'email_verified', TRUE,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT, TEXT) TO PUBLIC;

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

-- Setup complex via create_complex_v2 as Ketua
SELECT pg_temp.as_user('t22_ketua');
SELECT complex_id AS cx, house_id AS h_ketua
FROM public.create_complex_v2(
  'Komplek T22', 'Ketua T22', '081200000101',
  'A', '01', 'occupied', 'BCA', '1112223334', 'Ketua T22',
  100000, 50000, 'op-t22-create'
) \gset
RESET ROLE;

SELECT id AS uid_ketua FROM public.users WHERE auth_uid = 't22_ketua' \gset
SELECT join_code AS jcode FROM public.complexes WHERE id = :'cx'::uuid \gset
SELECT id AS bank_id FROM public.bank_accounts WHERE complex_id = :'cx'::uuid LIMIT 1 \gset

-- Ketua invites Bendahara, Koordinator Keamanan, Sekretaris, and Pemeriksa Kas
SELECT pg_temp.as_user('t22_ketua');
SELECT public.create_committee_invite('bendahara', '081222000001') AS inv_bendahara \gset
SELECT public.create_committee_invite('koordinator_keamanan', '081222000002') AS inv_koord \gset
SELECT public.create_committee_invite('sekretaris', '081222000003') AS inv_sekre \gset
SELECT public.create_committee_invite('pemeriksa_kas', '081222000004') AS inv_auditor \gset
RESET ROLE;

SELECT pg_temp.as_user('t22_bendahara');
SELECT public.accept_committee_invite_v2(:'inv_bendahara', 'Bendahara T22', '081200000102', 'A', '02', 'occupied') AS res_b \gset
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_bendahara', 't22_ketua');
SELECT pg_temp.as_user('t22_bendahara');
RESET ROLE;

SELECT pg_temp.as_user('t22_koord');
SELECT public.accept_committee_invite_v2(:'inv_koord', 'Koordinator T22', '081200000103', 'A', '03', 'occupied') AS res_k \gset
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_koord', 't22_ketua');
SELECT pg_temp.as_user('t22_koord');
RESET ROLE;

SELECT pg_temp.as_user('t22_sekre');
SELECT public.accept_committee_invite_v2(:'inv_sekre', 'Sekretaris T22', '081200000104', 'A', '04', 'occupied') AS res_s \gset
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_sekre', 't22_ketua');
SELECT pg_temp.as_user('t22_sekre');
RESET ROLE;

SELECT pg_temp.as_user('t22_auditor');
SELECT public.accept_committee_invite_v2(:'inv_auditor', 'Pemeriksa Kas T22', '081200000105', 'A', '05', 'occupied') AS res_a \gset
RESET ROLE;
SELECT pg_temp.approve_join(:'inv_auditor', 't22_ketua');
SELECT pg_temp.as_user('t22_auditor');
RESET ROLE;

-- Setup two approved residents in separate houses for Titip Rumah privacy tests
INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status)
VALUES
  ('22220000-0000-0000-0000-000000000011'::uuid, :'cx'::uuid, 'B', '11', 'B', 11, 'occupied'),
  ('22220000-0000-0000-0000-000000000012'::uuid, :'cx'::uuid, 'B', '12', 'B', 12, 'occupied');

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('22220000-0000-0000-0000-000000000111'::uuid, :'cx'::uuid, 't22_warga_1', 'Warga Satu', '081200000201', 'warga', TRUE),
  ('22220000-0000-0000-0000-000000000112'::uuid, :'cx'::uuid, 't22_warga_2', 'Warga Dua', '081200000202', 'warga', TRUE);

INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES
  (:'cx'::uuid, '22220000-0000-0000-0000-000000000011'::uuid, '22220000-0000-0000-0000-000000000111'::uuid, 'owner', TRUE),
  (:'cx'::uuid, '22220000-0000-0000-0000-000000000012'::uuid, '22220000-0000-0000-0000-000000000112'::uuid, 'owner', TRUE);

-- =============================================================================
-- PART 1: PIN Satpam Bisa Di-set oleh Pengurus
-- =============================================================================

-- 1. Reject weak PIN on add_guard_quick
SELECT pg_temp.as_user('t22_sekre');
SELECT throws_ok(
  $q$SELECT * FROM public.add_guard_quick('Pak Guard Weak', '0812333444', 'post_shared', 'permanent', '123456')$q$,
  'P0001',
  'WEAK_PIN',
  '1. add_guard_quick rejects weak PIN 123456'
);

-- 2. Reject invalid (5-digit) PIN on add_guard_quick
SELECT throws_ok(
  $q$SELECT * FROM public.add_guard_quick('Pak Guard Short', '0812333445', 'post_shared', 'permanent', '12345')$q$,
  'P0001',
  'INVALID_PIN_FORMAT',
  '2. add_guard_quick rejects non-6-digit PIN'
);

-- 3. Sekretaris can add guard with custom 6-digit PIN
SELECT guard_id AS g_custom, initial_pin AS pin_custom
FROM public.add_guard_quick('Pak Slamet Custom', '0812333446', 'post_shared', 'permanent', '739204') \gset
SELECT is(:'pin_custom'::text, '739204'::text, '3. Sekretaris can set custom 6-digit PIN when adding guard');

-- 4. Guard PIN omitted -> auto-generated safe 6-digit PIN
SELECT guard_id AS g_auto, initial_pin AS pin_auto
FROM public.add_guard_quick('Pak Budi Auto', '0812333447', 'post_shared', 'permanent', NULL) \gset
SELECT ok(:'pin_auto' ~ '^[0-9]{6}$', '4. add_guard_quick generates 6-digit PIN when custom PIN omitted');
RESET ROLE;

-- Setup live shift matching current WIB hour so guard_check_in verifies the PIN hash
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES (
  '22220000-0000-0000-0000-000000000501'::uuid,
  :'cx'::uuid,
  'pagi',
  'Shift Uji',
  EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::smallint,
  ((EXTRACT(HOUR FROM (NOW() AT TIME ZONE 'Asia/Jakarta'))::int + 8) % 24)::smallint
)
ON CONFLICT (complex_id, code) DO UPDATE
  SET start_hour = EXCLUDED.start_hour,
      end_hour = EXCLUDED.end_hour;

INSERT INTO public.shift_assignments (complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT
  :'cx'::uuid,
  (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
  s.id,
  :'g_custom'::uuid,
  FALSE,
  TRUE
FROM public.shifts s
WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';

-- HP Pos yang sudah dipasangkan (sesi Firebase anonim) untuk absensi satpam.
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx'::uuid, 't22_pos', 'HP Pos T22', :'uid_ketua'::uuid);

-- AB-17: selfie wajib file baru di storage milik sesi ini; buat objek tiruan untuk tes.
CREATE OR REPLACE FUNCTION pg_temp.selfie(p_tag TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_name TEXT := public.current_user_complex_id()::text || '/2026/12/' || p_tag || '_' || gen_random_uuid()::text || '.jpg';
BEGIN
  INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
  VALUES ('selfies', v_name, app.current_sub(), '{"size": 1000}'::jsonb);
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.selfie(TEXT) TO PUBLIC;

-- 5. guard_check_in succeeds with committee-set custom PIN 739204
SELECT pg_temp.as_user('t22_pos');
SELECT is(
  (
    public.guard_check_in(
      :'g_custom'::uuid,
      '739204',
      pg_temp.selfie('t22'),
      -6.2,
      106.8,
      '22220000-0000-0000-0000-000000000601'::uuid
    )->>'ok'
  )::boolean,
  TRUE,
  '5. Guard can check in using the custom PIN set by Sekretaris'
);
RESET ROLE;

-- 6. Bendahara can update existing guard PIN to another custom PIN and unlock failed attempts
UPDATE public.guards SET failed_pin_attempts = 5, pin_locked_until = NOW() + INTERVAL '5 minutes'
WHERE id = :'g_custom'::uuid;

SELECT pg_temp.as_user('t22_bendahara');
SELECT is(
  public.reset_guard_pin(:'g_custom'::uuid, '482916'),
  '482916',
  '6. Bendahara can set custom guard PIN via reset_guard_pin'
);
RESET ROLE;

-- 7. Failed attempt counter & lockout cleared after reset_guard_pin
SELECT is(
  (SELECT failed_pin_attempts FROM public.guards WHERE id = :'g_custom'::uuid),
  0,
  '7. reset_guard_pin clears failed_pin_attempts and lock'
);

-- 8. Koordinator Keamanan can auto-regenerate guard PIN with NULL
SELECT pg_temp.as_user('t22_koord');
SELECT ok(
  public.reset_guard_pin(:'g_auto'::uuid, NULL) ~ '^[0-9]{6}$',
  '8. Koordinator Keamanan can auto-generate guard PIN with NULL'
);

-- 9. reset_guard_pin rejects weak PIN
SELECT throws_ok(
  format($q$SELECT public.reset_guard_pin(%L::uuid, '111111')$q$, :'g_auto'),
  'P0001',
  'WEAK_PIN',
  '9. reset_guard_pin rejects weak PIN 111111'
);
RESET ROLE;

-- 10. Pemeriksa Kas is forbidden from setting guard PIN or adding guard
SELECT pg_temp.as_user('t22_auditor');
SELECT throws_ok(
  format($q$SELECT public.reset_guard_pin(%L::uuid, '482916')$q$, :'g_auto'),
  'P0001',
  'FORBIDDEN',
  '10. Pemeriksa Kas cannot reset/set guard PIN'
);
RESET ROLE;

-- =============================================================================
-- PART 2: Fitur Titip Rumah & Isolasi Privasi
-- =============================================================================

-- 11. Warga 1 submits house watch for House B-11
SELECT pg_temp.as_user('t22_warga_1');
SELECT public.submit_house_watch(
  '22220000-0000-0000-0000-000000000011'::uuid,
  (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
  ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 5),
  'Lampu teras nyala otomatis, kunci dititip keluarga',
  '081299990001',
  '22220000-0000-0000-0000-000000000701'::uuid
) AS watch_1 \gset

SELECT ok(:'watch_1'::uuid IS NOT NULL, '11. Resident submits active house watch for own house');

-- 12. Overlapping active watch is rejected
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('22220000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 1),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 7)
  ),
  'P0001',
  'WATCH_OVERLAP',
  '12. Overlapping house watch for same house raises WATCH_OVERLAP'
);

-- 13. Duration over 180 days is rejected
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('22220000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 10),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 200)
  ),
  'P0001',
  'DURATION_TOO_LONG',
  '13. House watch longer than 180 days raises DURATION_TOO_LONG'
);
RESET ROLE;

-- 14. Koordinator Keamanan checks entrusted house and check links to house_watch_id
SELECT pg_temp.as_user('t22_koord');
SELECT public.mark_entrusted_checked(
  '22220000-0000-0000-0000-000000000011'::uuid,
  'Pagar terkunci aman, lampu menyala',
  'patrol-photos/t22/check-b11.jpg'
) AS check_1 \gset
RESET ROLE;

SELECT is(
  (SELECT house_watch_id FROM public.house_watch_checks WHERE id = :'check_1'::uuid),
  :'watch_1'::uuid,
  '14. mark_entrusted_checked links house_watch_checks.house_watch_id to active watch'
);

-- 15. Neighbor (Warga 2, House B-12) cannot read Warga 1's house_watches or checks
SELECT pg_temp.as_user('t22_warga_2');
SELECT is(
  (SELECT count(*)::int FROM public.house_watches WHERE id = :'watch_1'::uuid),
  0,
  '15. Neighbor cannot see another house vacant dates via RLS'
);

-- 16. Neighbor cannot see check logs/photos for Warga 1's house
SELECT is(
  (SELECT count(*)::int FROM public.house_watch_checks WHERE id = :'check_1'::uuid),
  0,
  '16. Neighbor cannot see another house patrol checks via RLS'
);

-- 17. Neighbor cannot submit house watch for Warga 1's house
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('22220000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 20),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 22)
  ),
  'P0001',
  'FORBIDDEN',
  '17. Resident cannot submit house watch for another house'
);

-- 18. Resident still receives exact T-03 FORBIDDEN message on mark_entrusted_checked
SELECT throws_ok(
  $q$SELECT public.mark_entrusted_checked('22220000-0000-0000-0000-000000000011'::uuid, 'Hack', NULL)$q$,
  'P0001',
  'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mencatat cek rumah kosong.',
  '18. T-03 message preserved when resident calls mark_entrusted_checked'
);
RESET ROLE;

-- 19. Warga 1 CAN see their own house watch & check, and mark it completed ("Sudah pulang")
SELECT pg_temp.as_user('t22_warga_1');
SELECT is(
  (SELECT count(*)::int FROM public.house_watch_checks WHERE id = :'check_1'::uuid),
  1,
  '19. House resident can read their own house watch checks'
);

SELECT lives_ok(
  format($q$SELECT public.cancel_house_watch(%L::uuid, 'completed')$q$, :'watch_1'),
  '20. Resident can mark own active house watch completed'
);
RESET ROLE;

SELECT is(
  (SELECT status FROM public.house_watches WHERE id = :'watch_1'::uuid),
  'completed',
  '21. Completed house watch transitions status to completed'
);

-- =============================================================================
-- PART 3: Semua Pengurus Eksekutif Setara vs Pemeriksa Kas Baca-Saja & Audit
-- =============================================================================

-- 22. Sekretaris, Bendahara, Koordinator Keamanan can execute governance/finance/guard RPCs
SELECT pg_temp.as_user('t22_sekre');
SELECT throws_ok(
  $q$SELECT public.create_committee_invite('bendahara', '081222000005')$q$,
  'P0001', 'TOO_NEW',
  '22. Sekretaris yang baru menjabat belum bisa mengundang pengurus (AB-01)'
);
SELECT lives_ok(
  $q$SELECT public.rotate_join_code()$q$,
  '23. Sekretaris can rotate join code'
);
RESET ROLE;

SELECT pg_temp.as_user('t22_koord');
SELECT lives_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'MANDIRI', '9876543210', 'Kas Komplek', 'Koordinator')$q$,
  '24. Koordinator Keamanan can add bank account'
);
RESET ROLE;

SELECT pg_temp.as_user('t22_bendahara');
SELECT lives_ok(
  $q$SELECT public.create_pos_pairing_code()$q$,
  '25. Bendahara can generate POS device pairing code'
);
SELECT lives_ok(
  $q$SELECT public.update_complex_config('{"featureFlags": {"bukuTamu": true}}'::jsonb)$q$,
  '26. Bendahara can update complex config'
);
RESET ROLE;

-- 27. Pemeriksa Kas is blocked from executive mutations (e.g. upsert_bank_account)
SELECT pg_temp.as_user('t22_auditor');
SELECT throws_ok(
  $q$SELECT public.upsert_bank_account(NULL, 'BRI', '5556667778', 'Auditor', 'Pemeriksa')$q$,
  'P0001',
  'FORBIDDEN',
  '27. Pemeriksa Kas stays read-only and cannot mutate bank accounts'
);

-- 28. Pemeriksa Kas CAN sign off reconciliation & monthly report audits
RESET ROLE;
INSERT INTO public.reconciliations (id, complex_id, bank_account_id, statement_balance_idr, submitted_by)
VALUES ('22220000-0000-0000-0000-000000000801'::uuid, :'cx'::uuid, :'bank_id'::uuid, 1000000, :'uid_ketua'::uuid);

INSERT INTO public.published_reports (id, complex_id, period_month, notes, published_by)
VALUES ('22220000-0000-0000-0000-000000000802'::uuid, :'cx'::uuid, '2027-01-01'::date, 'Laporan uji', :'uid_ketua'::uuid);

SELECT pg_temp.as_user('t22_auditor');
SELECT lives_ok(
  $q$
  SELECT public.mark_reconciliation_audited('22220000-0000-0000-0000-000000000801'::uuid);
  SELECT public.mark_report_audited('22220000-0000-0000-0000-000000000802'::uuid);
  $q$,
  '28. Pemeriksa Kas can sign off reconciliation and monthly report audits'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
