-- Antrean ganti nomor WA untuk ketua/sekretaris.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0024","email":"ketua24@example.com"}';
CREATE TEMP TABLE c24 AS SELECT * FROM create_complex_v2('Komplek Dua Empat','Pak Ketua','081200002424','A','04','occupied','BCA','2424242424','Pak Ketua',100000,50000,'op_0024');
GRANT SELECT ON c24 TO PUBLIC;

SET request.jwt.claims = '{"sub":"uid-warga-0024","email":"warga24@example.com"}';
CREATE TEMP TABLE r24 AS SELECT submit_registration_v2((SELECT join_code FROM c24), 'Bu Warga Empat', '081299992424', 'C', '3', 'owner', 'occupied') AS v;
GRANT SELECT ON r24 TO PUBLIC;

SET request.jwt.claims = '{"sub":"uid-ketua-0024","email":"ketua24@example.com"}';
DO $$ BEGIN
  PERFORM approve_registration(((SELECT v FROM r24) ->> 'request_id')::uuid, TRUE, NULL);
  ASSERT (SELECT count(*) FROM list_phone_change_requests()) = 0;
END $$;

SET request.jwt.claims = '{"sub":"uid-warga-0024","email":"warga24@example.com"}';
DO $$ BEGIN
  PERFORM update_my_profile(NULL, '081377772424', NULL, NULL, NULL);
  BEGIN
    PERFORM list_phone_change_requests();
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;

SET request.jwt.claims = '{"sub":"uid-ketua-0024","email":"ketua24@example.com"}';
DO $$
DECLARE r RECORD;
BEGIN
  SELECT * INTO r FROM list_phone_change_requests();
  ASSERT r.full_name = 'Bu Warga Empat', r::text;
  ASSERT r.house_label = 'C-3', r::text;
  ASSERT r.current_phone = '081299992424' AND r.pending_phone = '081377772424', r::text;
  PERFORM review_phone_change(r.user_id, FALSE);
  ASSERT (SELECT count(*) FROM list_phone_change_requests()) = 0;
  ASSERT (SELECT phone FROM users WHERE id = r.user_id) = '081299992424';
END $$;
SELECT 'list_phone_change_requests OK';
