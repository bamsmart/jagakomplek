-- supabase/tests/47_ab29_account_deletion_rules_test.sql
-- AB-29: hapus akun mengikuti aturan berhenti jadi pengurus.
BEGIN;
SELECT plan(8);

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

SELECT pg_temp.as_user('t47_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T47', 'Ketua T47', '081247000101',
  'A', '01', 'occupied', 'BCA', '4712223334', 'Ketua T47',
  100000, 50000, 'op-t47-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't47_ketua' \gset

-- Warga biasa dan bendahara.
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('47000000-0000-0000-0000-000000000002', :'cx', 't47_bendahara', 'Bendahara T47', '081247000102', 'warga', TRUE),
  ('47000000-0000-0000-0000-000000000003', :'cx', 't47_warga', 'Warga T47', '081247000103', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '47000000-0000-0000-0000-000000000002', r.id, CURRENT_DATE
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';

-- 1. Ketua satu-satunya tidak bisa menghapus akun.
SELECT pg_temp.as_user('t47_ketua');
SELECT throws_ok(
  $q$SELECT public.request_account_deletion()$q$,
  'LAST_KETUA', '1. Ketua satu-satunya tidak bisa menghapus akun'
);
RESET ROLE;

-- 2. Bendahara dengan serah terima berjalan tidak bisa menghapus akun.
INSERT INTO public.committee_handovers (complex_id, from_user_id, to_officer_name, position_label, role_code, status)
VALUES (:'cx', '47000000-0000-0000-0000-000000000002', 'Penerus', 'Bendahara', 'bendahara', 'menunggu_saldo');
SELECT pg_temp.as_user('t47_bendahara');
SELECT throws_ok(
  $q$SELECT public.request_account_deletion()$q$,
  'HANDOVER_IN_PROGRESS', '2. Bendahara dengan serah terima berjalan tidak bisa menghapus akun'
);
RESET ROLE;
SELECT ok(
  (SELECT full_name FROM public.users WHERE id = '47000000-0000-0000-0000-000000000002') = 'Bendahara T47',
  '3. Data bendahara tidak berubah setelah ditolak'
);

-- 4. Warga biasa tetap bisa menghapus akun langsung.
SELECT pg_temp.as_user('t47_warga');
SELECT lives_ok($q$SELECT public.request_account_deletion()$q$, '4. Warga biasa bisa menghapus akun');
RESET ROLE;

-- 5-8. Bendahara tanpa serah terima: boleh, jabatan berakhir, pengurus lain diberi tahu,
-- nama asli tersimpan tertutup.
UPDATE public.committee_handovers SET status = 'dibatalkan' WHERE complex_id = :'cx'::uuid;
SELECT pg_temp.as_user('t47_bendahara');
SELECT lives_ok($q$SELECT public.request_account_deletion()$q$, '5. Bendahara tanpa serah terima bisa menghapus akun');
RESET ROLE;
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM public.committee_terms
    WHERE user_id = '47000000-0000-0000-0000-000000000002' AND is_active = TRUE
  ),
  '6. Jabatan bendahara berakhir'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.notification_outbox
    WHERE recipient_user_id = :'ketua_id'::uuid AND payload->>'type' = 'committee_account_deleted'
  ),
  '7. Ketua diberi tahu pengurus menghapus akun'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM app.deleted_officer_records
    WHERE user_id = '47000000-0000-0000-0000-000000000002' AND full_name = 'Bendahara T47'
  ),
  '8. Nama asli pengurus tersimpan untuk pembukuan'
);

SELECT * FROM finish();
ROLLBACK;
