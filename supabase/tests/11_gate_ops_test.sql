-- supabase/tests/11_gate_ops_test.sql
-- pgTAP regression tests for migration 0046 (T33 + T05).

BEGIN;
SELECT plan(5);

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

SELECT pg_temp.as_user('o11_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T33', 'Ketua 11', '0811000111', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('11000000-0000-0000-0000-000000000102', :'cx', 'o11_satpam', 'Satpam 11', '08130011', 'satpam', TRUE);

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('11000000-0000-0000-0000-000000000150', :'cx', '11000000-0000-0000-0000-000000000102', 'permanent', 'post_shared', 'hash', DATE '2026-01-01');

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('11000000-0000-0000-0000-000000000001', :'cx', 'F', '1', 'Gang 1', 51, 'occupied');

INSERT INTO guest_visits (id, complex_id, target_house_id, guest_name, purpose, expires_at) VALUES
  ('11000000-0000-0000-0000-000000000201', :'cx', '11000000-0000-0000-0000-000000000001', 'Tamu 1', 'Bertamu', NOW() + INTERVAL '30 minutes');

INSERT INTO packages (id, complex_id, house_id, recipient_name, pickup_code, arrival_photo_url, received_by_guard_id) VALUES
  ('11000000-0000-0000-0000-000000000301', :'cx', '11000000-0000-0000-0000-000000000001', 'Warga F1', '1234', 'cx/pkg.jpg', '11000000-0000-0000-0000-000000000150');

-- Sejak 0070 cek rumah hanya untuk rumah yang sedang dititipkan.
INSERT INTO house_watches (complex_id, house_id, submitted_by, start_date, end_date)
SELECT :'cx', '11000000-0000-0000-0000-000000000001', u.id,
       (NOW() AT TIME ZONE 'Asia/Jakarta')::date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 2
FROM users u WHERE u.auth_uid = 'o11_ketua';

SELECT pg_temp.as_user('o11_ketua');

SELECT lives_ok(
  $$SELECT allow_guest_visit('11000000-0000-0000-0000-000000000201')$$,
  'allow_guest_visit berhasil'
);
SELECT is(
  (SELECT status FROM guest_visits WHERE id = '11000000-0000-0000-0000-000000000201'),
  'allowed',
  'status tamu berubah menjadi allowed'
);

SELECT lives_ok(
  $$SELECT mark_package_picked_up('11000000-0000-0000-0000-000000000301', 'Ibu F1')$$,
  'mark_package_picked_up berhasil'
);

SELECT isnt(
  create_logbook_entry(NULL, 'Shift aman', '2 HT, 1 senter')::UUID,
  NULL,
  'create_logbook_entry berhasil'
);

SELECT isnt(
  mark_entrusted_checked('11000000-0000-0000-0000-000000000001', 'Pagar terkunci')::UUID,
  NULL,
  'mark_entrusted_checked berhasil'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
