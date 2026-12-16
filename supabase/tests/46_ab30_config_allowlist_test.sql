-- supabase/tests/46_ab30_config_allowlist_test.sql
-- AB-30: update_complex_config hanya menerima kunci yang dikenal dengan batas
-- nilai; batas selisih serah terima tidak bisa dinaikkan saat serah terima
-- berjalan; perubahan uang dikabarkan ke pengurus lain.
BEGIN;
SELECT plan(11);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t46_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T46', 'Ketua T46', '081246000101',
  'A', '01', 'occupied', 'BCA', '4612223334', 'Ketua T46',
  100000, 50000, 'op-t46-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't46_ketua' \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('46000000-0000-0000-0000-000000000002', :'cx', 't46_bendahara', 'Bendahara T46', '081246000102', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '46000000-0000-0000-0000-000000000002', r.id, CURRENT_DATE
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';

SELECT pg_temp.as_user('t46_bendahara');

SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"handover_variance_tolerance_idr": 100000000}'::jsonb)$q$,
  'CONFIG_OUT_OF_RANGE', '1. Batas selisih serah terima Rp100 juta ditolak'
);
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"apa_saja": 1}'::jsonb)$q$,
  'UNKNOWN_CONFIG_KEY', '2. Kunci tak dikenal ditolak'
);
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"locked_rating_months": []}'::jsonb)$q$,
  'RESERVED_CONFIG_KEY', '3. Penguncian penilaian tidak bisa ditimpa lewat pengaturan umum'
);
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"maxExtraActivitiesPerDay": 999}'::jsonb)$q$,
  'CONFIG_OUT_OF_RANGE', '4. Bonus kegiatan tanpa batas ditolak'
);
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"featureFlags": {"bukuTamu": "ya"}}'::jsonb)$q$,
  'CONFIG_OUT_OF_RANGE', '5. Nilai bukan true/false di modul pelengkap ditolak'
);
SELECT lives_ok(
  $q$SELECT public.update_complex_config('{"complexId": "x", "complexName": "Komplek T46", "patrolIntervalHours": 2, "maxGpsAccuracyWarningMeters": 50.0, "auditorCanManage": false, "featureFlags": {"bukuTamu": true}}'::jsonb)$q$,
  '6. Pengaturan dari aplikasi (camelCase) tetap bisa disimpan'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.configurations WHERE complex_id = :'cx'::uuid AND config_key IN ('complexId', 'auditorCanManage')),
  '7. Kunci yang tidak dipakai server tidak disimpan'
);

-- 8-9. Nilai uang yang berubah dikabarkan ke pengurus lain.
SELECT lives_ok(
  $q$SELECT public.update_complex_config('{"handover_variance_tolerance_idr": 20000}'::jsonb)$q$,
  '8. Batas selisih dalam batas wajar bisa disimpan'
);
SELECT lives_ok(
  $q$SELECT public.update_complex_config('{"handover_variance_tolerance_idr": 50000}'::jsonb)$q$,
  '9. Batas selisih bisa diubah lagi'
);
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.notification_outbox
    WHERE complex_id = :'cx'::uuid AND recipient_user_id = :'ketua_id'::uuid
      AND payload->>'type' = 'config_changed'
  ),
  '10. Ketua diberi tahu saat pengaturan uang diubah'
);

-- 11. Saat serah terima berjalan, batas selisih tidak bisa dinaikkan.
INSERT INTO public.committee_handovers (complex_id, from_user_id, to_officer_name, position_label, role_code, status)
VALUES (:'cx', '46000000-0000-0000-0000-000000000002', 'Penerus', 'Bendahara', 'bendahara', 'menunggu_saldo');
SELECT pg_temp.as_user('t46_ketua');
SELECT throws_ok(
  $q$SELECT public.update_complex_config('{"handover_variance_tolerance_idr": 90000}'::jsonb)$q$,
  'HANDOVER_IN_PROGRESS', '11. Batas selisih tidak bisa dinaikkan saat serah terima berjalan'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
