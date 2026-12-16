-- supabase/tests/23_pending_registrant_flow_test.sql
-- Behavioral pgTAP tests for KA-01:
-- 1) Pending user can call get_my_onboarding_state, get_my_session_profile, upsert_push_token,
--    and idempotent submit_registration_v2, while seeing 0 rows in users/houses/bills/payments.
-- 2) Pending user cannot register at a 2nd complex until cancel_my_registration is called.
-- 3) Rejected user remains active, sees registration_status = 'rejected' and rejection_note,
--    still sees 0 rows in complex tables, and can call resubmit_registration.
-- 4) Approval restores access & emits registration_approved notification for registered push token.

BEGIN;
SELECT plan(16);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t23_ketua_1');
SELECT complex_id AS cx1, join_code AS jc1 FROM create_complex('Komplek Mawar', 'Ketua Mawar', '08111111111', 100000, 50000) \gset
RESET ROLE;

SELECT pg_temp.as_user('t23_ketua_2');
SELECT complex_id AS cx2, join_code AS jc2 FROM create_complex('Komplek Melati', 'Ketua Melati', '08112222222', 100000, 50000) \gset
RESET ROLE;

-- Seed house + bill + payment in cx1 to prove isolation.
INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status)
VALUES ('23000000-0000-0000-0000-000000000001', :'cx1', 'A', '1', 'A', 1, 'occupied');

INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('23000000-0000-0000-0000-000000000011', :'cx1', 'Keamanan', TRUE);

INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, status)
VALUES ('23000000-0000-0000-0000-000000000021', :'cx1', '23000000-0000-0000-0000-000000000001', '23000000-0000-0000-0000-000000000011', DATE '2026-12-01', 'Keamanan', 100000, 'unpaid');

-- 1. Warga registers to cx1.
SELECT pg_temp.as_user('t23_warga');
SELECT (submit_registration_v2(:'jc1', 'Budi Santoso', '081234567890', 'B', '7', 'owner', 'occupied') ->> 'request_id')::uuid AS req1 \gset

SELECT is(
  (SELECT get_my_onboarding_state() -> 'registration' ->> 'status'),
  'pending',
  'KA-01: pendaftar menunggu dapat membaca status get_my_onboarding_state'
);

SELECT is(
  (SELECT get_my_session_profile() ->> 'has_active_complex')::boolean,
  FALSE,
  'KA-01: pendaftar menunggu tetap has_active_complex = false'
);

SELECT is(
  (SELECT get_my_session_profile() ->> 'registration_status'),
  'pending',
  'KA-01: get_my_session_profile mengembalikan registration_status = pending'
);

SELECT lives_ok(
  $$SELECT upsert_push_token('fcm_t23_pending_token', 'android')$$,
  'KA-01: pendaftar menunggu bisa mendaftarkan push token'
);

SELECT is(
  (SELECT (submit_registration_v2(:'jc1', 'Budi Santoso', '081234567890', 'B', '7', 'owner', 'occupied') ->> 'request_id')::uuid),
  :'req1'::uuid,
  'KA-01: submit_registration_v2 ke komplek yang sama bersifat idempoten'
);

SELECT is(
  (SELECT count(*) FROM bills WHERE complex_id = :'cx1')
  + (SELECT count(*) FROM houses WHERE complex_id = :'cx1')
  + (SELECT count(*) FROM users WHERE complex_id = :'cx1'),
  0::bigint,
  'KA-01: pendaftar menunggu tidak bisa membaca bills, houses, atau users komplek'
);

-- Cannot submit to a 2nd complex while pending in cx1.
SELECT throws_ok(
  format($$SELECT submit_registration_v2('%s', 'Budi Santoso', '081234567890', 'C', '2', 'owner', 'occupied')$$, :'jc2'),
  'P0001',
  'OTHER_REGISTRATION_PENDING',
  'KA-01: tidak bisa mendaftar di komplek kedua sebelum membatalkan yang lama'
);

-- Cancel in cx1 -> can register in cx2, then re-register back to cx1 for reject/approve test.
SELECT is(
  (SELECT cancel_my_registration(:'req1') ->> 'status'),
  'cancelled',
  'KA-01: pendaftar bisa membatalkan pengajuan pending'
);
SELECT (submit_registration_v2(:'jc2', 'Budi Santoso', '081234567890', 'C', '2', 'owner', 'occupied') ->> 'request_id')::uuid AS req2 \gset
SELECT cancel_my_registration(:'req2');
SELECT (submit_registration_v2(:'jc1', 'Budi Santoso', '081234567890', 'B', '7', 'owner', 'occupied') ->> 'request_id')::uuid AS req1b \gset
RESET ROLE;

-- 2. Ketua 1 rejects req1b -> user stays active, sees rejection note, still isolated from bills.
SELECT pg_temp.as_user('t23_ketua_1');
SELECT approve_registration(:'req1b', FALSE, 'Nomor blok salah, harusnya B-08');
RESET ROLE;

SELECT pg_temp.as_user('t23_warga');
SELECT is(
  (SELECT get_my_session_profile() ->> 'registration_status'),
  'rejected',
  'KA-01: setelah ditolak, get_my_session_profile mengembalikan registration_status = rejected'
);
SELECT is(
  (SELECT get_my_session_profile() ->> 'registration_rejection_note'),
  'Nomor blok salah, harusnya B-08',
  'KA-01: alasan penolakan terbaca di get_my_session_profile'
);
SELECT is(
  (SELECT get_my_onboarding_state() -> 'registration' ->> 'rejection_note'),
  'Nomor blok salah, harusnya B-08',
  'KA-01: alasan penolakan terbaca di get_my_onboarding_state'
);
SELECT is(
  (SELECT count(*) FROM bills WHERE complex_id = :'cx1')
  + (SELECT count(*) FROM payments WHERE complex_id = :'cx1')
  + (SELECT count(*) FROM houses WHERE complex_id = :'cx1'),
  0::bigint,
  'KA-01: pendaftar yang ditolak tetap tidak bisa membaca data komplek'
);

-- Resubmit with corrected address.
SELECT (resubmit_registration('Budi Santoso', '081234567890', 'B', '8', 'owner', 'occupied') ->> 'request_id')::uuid AS req1c \gset
SELECT is(
  (SELECT get_my_onboarding_state() -> 'registration' ->> 'status'),
  'pending',
  'KA-01: resubmit_registration berhasil membuat pengajuan pending baru'
);
RESET ROLE;

-- 3. Ketua 1 approves -> user gets active access, push token intact, notification emitted.
SELECT pg_temp.as_user('t23_ketua_1');
SELECT (approve_registration(:'req1c', TRUE, NULL)->>'house_id')::uuid AS house_b8 \gset
RESET ROLE;

SELECT pg_temp.as_user('t23_warga');
SELECT is(
  (SELECT get_my_session_profile() ->> 'has_active_complex')::boolean,
  TRUE,
  'KA-01: setelah disetujui has_active_complex = true'
);
SELECT ok(
  (SELECT count(*) FROM houses WHERE id = :'house_b8') = 1,
  'KA-01: setelah disetujui warga dapat membaca rumahnya'
);
RESET ROLE;

SELECT ok(
  EXISTS (
    SELECT 1 FROM notification_outbox
    WHERE complex_id = :'cx1'
      AND payload ->> 'type' = 'registration_approved'
      AND payload ->> 'request_id' = :'req1c'
  ),
  'KA-01: notifikasi persetujuan pendaftaran tercatat di notification_outbox'
);

SELECT * FROM finish();
ROLLBACK;
