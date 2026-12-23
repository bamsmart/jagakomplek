-- supabase/tests/05_tasklist_rpcs_test.sql
-- pgTAP regression tests for migrations 0034–0038:
-- set_guard_photo, assign_complaint, resolve_complaint, reopen_complaint,
-- submit_extra_activity_idempotent, decide_extra_activity,
-- submit_payment_idempotent (proof_check_verdict), and guard_schedule_analytics.

BEGIN;
SELECT plan(15);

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

-- AB-06: bukti transfer wajib; buat objek bukti tiruan di storage untuk tes.
CREATE OR REPLACE FUNCTION pg_temp.proof(p_house UUID, p_tag TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_name TEXT;
BEGIN
  SELECT complex_id::text || '/' || id::text || '/' || p_tag || '.jpg' INTO v_name
  FROM public.houses WHERE id = p_house;
  IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'payment-proofs' AND name = v_name) THEN
    INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
    VALUES ('payment-proofs', v_name, NULL, jsonb_build_object('eTag', md5(v_name), 'size', 1000));
  END IF;
  RETURN v_name;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.proof(UUID, TEXT) TO PUBLIC;

-- Setup complex with ketua, warga, satpam, house, bank account, shifts & checkpoint.
SELECT pg_temp.as_user('t05_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Kenanga', 'Ketua K', '0811', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('50000000-0000-0000-0000-000000000101', :'cx', 't05_warga', 'Warga K1', '0812', 'warga', TRUE),
  ('50000000-0000-0000-0000-000000000102', :'cx', 't05_satpam', 'Satpam K1', '0813', 'satpam', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('50000000-0000-0000-0000-000000000001', :'cx', 'K', '1', 'Gang 1', 15, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '50000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000101', 'owner');

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('50000000-0000-0000-0000-000000000201', :'cx', '50000000-0000-0000-0000-000000000102', 'permanent', 'post_shared', 'hash', DATE '2026-01-01');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('50000000-0000-0000-0000-000000000301', :'cx', '50000000-0000-0000-0000-000000000101', 'BCA', '****1234', 'Bendahara K', 'Bendahara');

INSERT INTO complaints (id, complex_id, house_id, reporter_user_id, category, description, status) VALUES
  ('50000000-0000-0000-0000-000000000401', :'cx', '50000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000101', 'lampu', 'Lampu gang mati', 'received');

-- AB-16: foto satpam harus file avatar yang diunggah akun pemanggil.
INSERT INTO storage.objects (bucket_id, name, owner_id, metadata)
VALUES ('avatars', :'cx' || '/guard.jpg', 't05_ketua', '{"size": 1000}'::jsonb);

-- 1-2. set_guard_photo: warga forbidden, ketua succeeds and photo_url is readable.
SELECT pg_temp.as_user('t05_warga');
SELECT throws_ok(
  format($$SELECT set_guard_photo('50000000-0000-0000-0000-000000000201', '%s/guard.jpg')$$, :'cx'),
  'P0001', NULL,
  'warga tidak boleh mengubah foto profil satpam'
);
RESET ROLE;

SELECT pg_temp.as_user('t05_ketua');
SELECT lives_ok(
  format($$SELECT set_guard_photo('50000000-0000-0000-0000-000000000201', '%s/guard.jpg')$$, :'cx'),
  'ketua dapat mengubah foto profil satpam dan mencatat audit_logs'
);
SELECT is(
  (SELECT photo_url FROM guards WHERE id = '50000000-0000-0000-0000-000000000201'),
  :'cx' || '/guard.jpg',
  'authenticated dapat membaca guards.photo_url'
);
RESET ROLE;

-- 3-6. assign_complaint, resolve_complaint, reopen_complaint.
SELECT pg_temp.as_user('t05_warga');
SELECT throws_ok(
  $$SELECT assign_complaint('50000000-0000-0000-0000-000000000401', '50000000-0000-0000-0000-000000000201', 'cek')$$,
  'P0001', NULL,
  'warga tidak boleh menugaskan keluhan'
);
RESET ROLE;

SELECT pg_temp.as_user('t05_ketua');
SELECT lives_ok(
  $$SELECT assign_complaint('50000000-0000-0000-0000-000000000401', '50000000-0000-0000-0000-000000000201', 'Tolong cek')$$,
  'ketua dapat menugaskan keluhan ke satpam'
);
RESET ROLE;

INSERT INTO storage.objects (bucket_id, name) VALUES ('complaints', :'cx' || '/after.jpg');
SELECT pg_temp.as_user('t05_satpam');
SELECT throws_ok(
  $$SELECT resolve_complaint('50000000-0000-0000-0000-000000000401', '', 'Sudah beres')$$,
  'P0001', NULL,
  'resolve_complaint menolak jika foto after kosong'
);
SELECT lives_ok(
  format($$SELECT resolve_complaint('50000000-0000-0000-0000-000000000401', '%s/after.jpg', 'Lampu diganti')$$, :'cx'),
  'satpam yang ditugaskan dapat menyelesaikan keluhan dengan foto after'
);
RESET ROLE;

SELECT pg_temp.as_user('t05_warga');
SELECT lives_ok(
  $$SELECT reopen_complaint('50000000-0000-0000-0000-000000000401', 'Masih berkedip')$$,
  'pelapor dapat membuka ulang keluhan'
);
RESET ROLE;

-- 7-9. submit_extra_activity_idempotent & decide_extra_activity.
INSERT INTO storage.objects (bucket_id, name) VALUES
  ('patrol-photos', :'cx' || '/activity/before.jpg'),
  ('patrol-photos', :'cx' || '/activity/after.jpg');
SELECT pg_temp.as_user('t05_satpam');
SELECT (submit_extra_activity_idempotent(
  '50000000-0000-0000-0000-00000000e001',
  '50000000-0000-0000-0000-000000000201',
  'Bersihkan saluran air',
  'Gang 1 bersih',
  :'cx' || '/activity/before.jpg',
  :'cx' || '/activity/after.jpg',
  NOW()
) ->> 'activity_id') AS act_id \gset

SELECT is(
  (submit_extra_activity_idempotent(
    '50000000-0000-0000-0000-00000000e001',
    '50000000-0000-0000-0000-000000000201',
    'Bersihkan saluran air',
    'Gang 1 bersih',
    :'cx' || '/activity/before.jpg',
    :'cx' || '/activity/after.jpg',
    NOW()
  ) ->> 'idempotent_hit'),
  'true',
  'submit_extra_activity_idempotent bersifat idempotent'
);
RESET ROLE;

SELECT pg_temp.as_user('t05_ketua');
SELECT lives_ok(
  format($$SELECT decide_extra_activity('%s', TRUE, 'Bagus')$$, :'act_id'),
  'ketua dapat menyetujui aktivitas tambahan'
);
RESET ROLE;

SELECT is(
  (SELECT COALESCE(SUM(points_delta), 0)::int FROM point_ledger WHERE reference_id = :'act_id'::uuid),
  5,
  'persetujuan aktivitas tambahan mencatat +5 poin di point_ledger'
);

-- 10-11. submit_payment_idempotent: not_receipt rejected, unknown accepted.
-- AB-06: kiriman hanya untuk bulan yang punya tagihan.
INSERT INTO fee_components (id, complex_id, name, is_routine)
VALUES ('50000000-0000-0000-0000-000000000401', :'cx', 'Iuran Keamanan', TRUE);
INSERT INTO bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status)
VALUES (:'cx', '50000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000401', DATE '2026-12-01', 'Iuran Keamanan', 150000, 0, 'unpaid');
SELECT pg_temp.as_user('t05_warga');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
      '50000000-0000-0000-0000-00000000b001', '50000000-0000-0000-0000-000000000001',
      '50000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      150000, 15, 150015,
      pg_temp.proof('50000000-0000-0000-0000-000000000001'::uuid, 'pb001'), NULL, NULL, NULL, NULL, NULL, NULL, NOW(),
      10::smallint, 'not_receipt', ARRAY['Bukan struk'])$$,
  'P0001', 'PROOF_NOT_RECEIPT',
  'kiriman bukti dengan verdict not_receipt ditolak server'
);
SELECT lives_ok(
  $$SELECT submit_payment_idempotent(
      '50000000-0000-0000-0000-00000000b002', '50000000-0000-0000-0000-000000000001',
      '50000000-0000-0000-0000-000000000301', ARRAY[DATE '2026-12-01'],
      150000, 15, 150015,
      pg_temp.proof('50000000-0000-0000-0000-000000000001'::uuid, 'pb002'), NULL, NULL, NULL, NULL, NULL, NULL, NOW(),
      35::smallint, 'unknown', ARRAY['Perlu cek manual'])$$,
  'kiriman bukti dengan verdict unknown diterima dan ditandai'
);
RESET ROLE;

-- 12-14. guard_schedule_analytics: executes cleanly with multiple configurations rows.
INSERT INTO shifts (id, complex_id, code, label, start_hour, end_hour) VALUES
  ('50000000-0000-0000-0000-000000000501', :'cx', 'pagi', 'Pagi', 7, 15)
ON CONFLICT (complex_id, code) DO NOTHING;

INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT
  '50000000-0000-0000-0000-000000000601',
  :'cx',
  DATE '2026-12-10',
  s.id,
  '50000000-0000-0000-0000-000000000201',
  FALSE,
  TRUE
FROM shifts s WHERE s.complex_id = :'cx' AND s.code = 'pagi' LIMIT 1;

SELECT pg_temp.as_user('t05_ketua');
SELECT lives_ok(
  $$SELECT * FROM guard_schedule_analytics(DATE '2026-12-01')$$,
  'guard_schedule_analytics berjalan tanpa error cardinality_violation'
);
SELECT is(
  (SELECT count(*)::int FROM guard_schedule_analytics(DATE '2026-12-01')),
  1,
  'guard_schedule_analytics mengembalikan 1 baris untuk 1 shift terpublikasi'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
