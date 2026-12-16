-- Ubah blok, nomor, dan status rumah oleh pengurus.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0027","email":"ketua27@example.com"}';
CREATE TEMP TABLE c27 AS SELECT * FROM create_complex_v2('Komplek Dua Tujuh','Pak Ketua','081200002727','A','07','occupied','BCA','2727272727','Pak Ketua',100000,50000,'op_0027');
GRANT SELECT ON c27 TO PUBLIC;
SET request.jwt.claims = '{"sub":"uid-warga-0027","email":"warga27@example.com"}';
CREATE TEMP TABLE r27 AS SELECT submit_registration_v2((SELECT join_code FROM c27), 'Bu Warga Tujuh', '081299992727', 'C', '3', 'owner', 'occupied') AS v;
GRANT SELECT ON r27 TO PUBLIC;
DO $$ BEGIN
  BEGIN
    PERFORM update_house_details((SELECT house_id FROM c27), 'B', '1', NULL);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;

SET request.jwt.claims = '{"sub":"uid-ketua-0027","email":"ketua27@example.com"}';
DO $$
DECLARE
  v_house UUID := (SELECT house_id FROM c27);
  res JSONB;
BEGIN
  PERFORM approve_registration(((SELECT v FROM r27) ->> 'request_id')::uuid, TRUE, NULL);
  res := update_house_details(v_house, ' b ', '012', 'rented');
  ASSERT res ->> 'block' = 'B' AND res ->> 'number' = '12' AND res ->> 'status' = 'rented', res::text;
  ASSERT (SELECT block || '-' || number || ':' || status FROM houses WHERE id = v_house) = 'B-12:rented';
  -- tagihan rumah tetap menempel
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house) > 0;
  -- bentrok dengan rumah warga C-3
  BEGIN
    PERFORM update_house_details(v_house, 'c', '03', NULL);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'HOUSE_EXISTS', SQLERRM; END;
  BEGIN
    PERFORM update_house_details(v_house, '', '1', NULL);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_ADDRESS', SQLERRM; END;
  BEGIN
    PERFORM update_house_details(v_house, 'B', '12', 'hilang');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_HOUSE_STATUS', SQLERRM; END;
END $$;
SELECT 'update_house_details OK';
