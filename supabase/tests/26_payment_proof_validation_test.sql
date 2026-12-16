-- supabase/tests/26_payment_proof_validation_test.sql
-- KA-04: Reject external proof URLs, path traversal ('..'), other house/user paths,
-- and verify client_hint does not suppress server-side duplicate-hash / OCR flags.

BEGIN;
SELECT plan(8);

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

SELECT pg_temp.as_user('t26_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Bukti', 'Ketua B', '0812222111', 100000, 0) \gset
RESET ROLE;

SELECT id AS ketua_uid FROM users WHERE auth_uid = 't26_ketua' \gset
SELECT id AS comp_sec FROM fee_components WHERE complex_id = :'cx' AND lower(name) LIKE '%keamanan%' LIMIT 1 \gset

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('26000000-0000-0000-0000-000000000101', :'cx', 't26_warga1', 'Warga Satu', '0812222112', 'warga', TRUE),
  ('26000000-0000-0000-0000-000000000102', :'cx', 't26_warga2', 'Warga Dua', '0812222113', 'warga', TRUE);

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('26000000-0000-0000-0000-000000000001', :'cx', 'A', '1', 'A', 1, 'occupied'),
  ('26000000-0000-0000-0000-000000000002', :'cx', 'A', '2', 'A', 2, 'occupied');

INSERT INTO house_members (complex_id, house_id, user_id, member_type) VALUES
  (:'cx', '26000000-0000-0000-0000-000000000001', '26000000-0000-0000-0000-000000000101', 'owner'),
  (:'cx', '26000000-0000-0000-0000-000000000002', '26000000-0000-0000-0000-000000000102', 'owner');

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES ('26000000-0000-0000-0000-000000000301', :'cx', :'ketua_uid', 'BCA', '****1', 'Ketua B', 'Ketua');

INSERT INTO bills (id, complex_id, house_id, component_id, billing_month, item_label, amount_idr, paid_amount_idr, status) VALUES
  ('26000000-0000-0000-0000-000000000501', :'cx', '26000000-0000-0000-0000-000000000001', :'comp_sec', DATE '2027-01-01', 'Iuran Keamanan', 100000, 0, 'unpaid'),
  ('26000000-0000-0000-0000-000000000502', :'cx', '26000000-0000-0000-0000-000000000002', :'comp_sec', DATE '2027-01-01', 'Iuran Keamanan', 100000, 0, 'unpaid'),
  ('26000000-0000-0000-0000-000000000503', :'cx', '26000000-0000-0000-0000-000000000002', :'comp_sec', DATE '2027-02-01', 'Iuran Keamanan', 100000, 0, 'unpaid');

-- 1–3. Reject external URL, path traversal ('..'), and another house/user's folder path.
SELECT pg_temp.as_user('t26_warga1');
SELECT throws_ok(
  $$SELECT submit_payment_idempotent(
    '26000000-0000-0000-0000-00000000a001', '26000000-0000-0000-0000-000000000001',
    '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
    100000, 1, 100001, 'https://evil.example/fake.jpg'
  )$$,
  'P0001', 'INVALID_PROOF_URL',
  'KA-04: URL eksternal ditolak'
);

SELECT throws_ok(
  format($$SELECT submit_payment_idempotent(
    '26000000-0000-0000-0000-00000000a002', '26000000-0000-0000-0000-000000000001',
    '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
    100000, 1, 100001, '%s/26000000-0000-0000-0000-000000000101/../other/a.jpg'
  )$$, :'cx'),
  'P0001', 'INVALID_PROOF_URL',
  'KA-04: path dengan .. ditolak'
);

SELECT throws_ok(
  format($$SELECT submit_payment_idempotent(
    '26000000-0000-0000-0000-00000000a003', '26000000-0000-0000-0000-000000000001',
    '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
    100000, 1, 100001, '%s/26000000-0000-0000-0000-000000000002/2027/01/proof.jpg'
  )$$, :'cx'),
  'P0001', 'INVALID_PROOF_PATH',
  'KA-04: path milik rumah/akun lain ditolak'
);
RESET ROLE;

-- 4–6. Seed valid storage.objects row if storage schema is present, submit valid proof, verify client_hint stored.
DO $$
DECLARE
  v_cx UUID;
  v_path TEXT;
BEGIN
  SELECT complex_id INTO v_cx FROM users WHERE auth_uid = 't26_ketua' LIMIT 1;
  v_path := v_cx::text || '/26000000-0000-0000-0000-000000000101/2027/01/proof1.jpg';
  IF to_regclass('storage.objects') IS NOT NULL THEN
    INSERT INTO storage.objects (bucket_id, name, owner_id)
    VALUES ('payment-proofs', v_path, 't26_warga1')
    ON CONFLICT DO NOTHING;
  END IF;
END $$;

SELECT pg_temp.as_user('t26_warga1');
SELECT (submit_payment_idempotent(
  '26000000-0000-0000-0000-00000000a004', '26000000-0000-0000-0000-000000000001',
  '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
  100000, 1, 100001,
  :'cx' || '/26000000-0000-0000-0000-000000000101/2027/01/proof1.jpg',
  'sha-dup-26', NULL, NULL, 100001, DATE '2027-01-01', 'Berhasil', NOW(),
  90::smallint, 'likely', ARRAY['Kata transfer cocok']
)->>'payment_id')::uuid AS p_ok \gset
RESET ROLE;

SELECT is(
  (SELECT (client_hint->>'unverified_client_estimate')::boolean FROM payments WHERE id = :'p_ok'),
  TRUE,
  'KA-04: client_hint menandai verdict klien sebagai perkiraan belum terverifikasi'
);
SELECT is(
  (SELECT is_flagged_suspicious FROM payments WHERE id = :'p_ok'),
  FALSE,
  'KA-04: bukti valid tanpa duplikat dan nominal cocok tidak ditandai mencurigakan'
);

-- 7. Duplicate sha256 on House 2 STILL flags suspicious even when client sends 'likely'!
SELECT pg_temp.as_user('t26_warga2');
SELECT (submit_payment_idempotent(
  '26000000-0000-0000-0000-00000000a005', '26000000-0000-0000-0000-000000000002',
  '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-01-01'],
  100000, 2, 100002,
  pg_temp.proof('26000000-0000-0000-0000-000000000002'::uuid, 'pa005'), 'sha-dup-26', NULL, NULL, 100002, DATE '2027-01-01', 'Berhasil', NOW(),
  95::smallint, 'likely', ARRAY['Terlihat asli']
)->>'payment_id')::uuid AS p_dup \gset
RESET ROLE;

SELECT is(
  (SELECT is_flagged_suspicious FROM payments WHERE id = :'p_dup'),
  TRUE,
  'KA-04: verdict klien likely tidak bisa membypass deteksi duplikat hash server'
);

-- 8. OCR amount mismatch STILL flags suspicious even when client sends 'likely'!
SELECT pg_temp.as_user('t26_warga2');
SELECT (submit_payment_idempotent(
  '26000000-0000-0000-0000-00000000a006', '26000000-0000-0000-0000-000000000002',
  '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-02-01'],
  100000, 2, 100002,
  pg_temp.proof('26000000-0000-0000-0000-000000000002'::uuid, 'pa006'), 'sha-unique-26-2', NULL, NULL, 50000, DATE '2027-01-01', 'Berhasil', NOW(),
  95::smallint, 'likely', ARRAY['Terlihat asli']
)->>'payment_id')::uuid AS p_ocr \gset
RESET ROLE;

SELECT is(
  (SELECT is_flagged_suspicious FROM payments WHERE id = :'p_ocr'),
  TRUE,
  'KA-04: verdict klien likely tidak bisa membypass ketidakcocokan nominal OCR server'
);

-- 9. Storage path missing from storage.objects (when storage schema exists) is rejected, or skipped cleanly if storage schema absent.
SELECT pg_temp.as_user('t26_warga1');
SELECT CASE
  WHEN to_regclass('storage.objects') IS NOT NULL THEN
    throws_ok(
      format($$SELECT submit_payment_idempotent(
        '26000000-0000-0000-0000-00000000a007', '26000000-0000-0000-0000-000000000001',
        '26000000-0000-0000-0000-000000000301', ARRAY[DATE '2027-02-01'],
        100000, 1, 100001, '%s/26000000-0000-0000-0000-000000000101/2027/02/missing.jpg'
      )$$, :'cx'),
      'P0001', 'PROOF_NOT_FOUND',
      'KA-04: file bukti yang belum ada di storage.objects ditolak'
    )
  ELSE
    pass('KA-04: storage schema tidak terpasang di env ini (validasi prefix tetap aktif)')
END;
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
