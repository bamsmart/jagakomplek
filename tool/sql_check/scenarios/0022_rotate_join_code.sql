-- Tahap 6.3: ganti kode komplek.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0022","email":"ketua22@example.com"}';
CREATE TEMP TABLE c22 AS SELECT * FROM create_complex_v2('Komplek Dua Dua','Pak Ketua','081200002222','A','02','occupied','BCA','2222222222','Pak Ketua',100000,50000,'op_0022');
GRANT SELECT ON c22 TO PUBLIC;
CREATE TEMP TABLE new_code AS SELECT rotate_join_code() AS code;
GRANT SELECT ON new_code TO PUBLIC;
DO $$ BEGIN
  ASSERT (SELECT code FROM new_code) <> (SELECT join_code FROM c22);
  ASSERT (SELECT join_code FROM complexes WHERE id = (SELECT complex_id FROM c22)) = (SELECT code FROM new_code);
END $$;

SET request.jwt.claims = '{"sub":"uid-warga-0022","email":"w22@example.com"}';
DO $$ BEGIN
  BEGIN
    PERFORM submit_registration_v2((SELECT join_code FROM c22), 'Bu Warga', '081299992222', 'B', '1', 'owner', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'COMPLEX_NOT_FOUND', SQLERRM; END;
  PERFORM submit_registration_v2((SELECT code FROM new_code), 'Bu Warga', '081299992222', 'B', '1', 'owner', 'occupied');
  BEGIN
    PERFORM rotate_join_code();
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;
SELECT 'rotate_join_code OK';
