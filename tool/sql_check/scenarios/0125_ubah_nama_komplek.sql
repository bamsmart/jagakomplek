-- Pengurus mengubah nama perumahan; warga biasa ditolak; tercatat di audit log.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0125","email":"ketua125@example.com"}';
CREATE TEMP TABLE c125 AS SELECT * FROM create_complex_v2('Komplek Lama','Pak Ketua','081200001250','A','1','occupied','BCA','1250125012','Pak Ketua',100000,50000,'op_0125');
GRANT SELECT ON c125 TO PUBLIC;

SET request.jwt.claims = '{"sub":"uid-warga-0125","email":"warga125@example.com"}';
CREATE TEMP TABLE r125 AS SELECT submit_registration_v2((SELECT join_code FROM c125), 'Bu Warga', '081299991250', 'C', '3', 'owner', 'occupied') AS v;
GRANT SELECT ON r125 TO PUBLIC;

SET request.jwt.claims = '{"sub":"uid-ketua-0125","email":"ketua125@example.com"}';
DO $$
DECLARE res JSONB;
BEGIN
  PERFORM approve_registration(((SELECT v FROM r125) ->> 'request_id')::uuid, TRUE, NULL);
  BEGIN
    PERFORM rename_complex('  ');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_COMPLEX_NAME', SQLERRM; END;
  res := rename_complex('  Perumahan   Melati  Indah ');
  ASSERT res ->> 'name' = 'Perumahan Melati Indah', res::text;
  ASSERT (res ->> 'changed')::boolean, res::text;
  ASSERT (SELECT name FROM complexes WHERE id = (SELECT complex_id FROM c125)) = 'Perumahan Melati Indah';
  ASSERT EXISTS (
    SELECT 1 FROM audit_logs
    WHERE complex_id = (SELECT complex_id FROM c125)
      AND target_table = 'complexes'
      AND old_value ->> 'name' = 'Komplek Lama'
      AND new_value ->> 'name' = 'Perumahan Melati Indah'
  ), 'audit log tidak tercatat';
  res := rename_complex('Perumahan Melati Indah');
  ASSERT NOT (res ->> 'changed')::boolean, res::text;
END $$;

SET request.jwt.claims = '{"sub":"uid-warga-0125","email":"warga125@example.com"}';
DO $$ BEGIN
  BEGIN
    PERFORM rename_complex('Komplek Curian');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
  -- Warga mengganti namanya sendiri langsung tersimpan.
  PERFORM update_my_profile('Bu Warga Baru', NULL, NULL, NULL, NULL);
  ASSERT (SELECT full_name FROM users WHERE id = current_app_user_id()) = 'Bu Warga Baru';
END $$;
SELECT 'rename_complex OK';
