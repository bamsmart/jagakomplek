-- Celah dari analisis edge case: shift bersambung, ganti WA ketua.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0025","email":"ketua25@example.com"}';
CREATE TEMP TABLE c25 AS SELECT * FROM create_complex_v2('Komplek Dua Lima','Pak Ketua','081200002525','A','05','occupied','BCA','2525252525','Pak Ketua',100000,50000,'op_0025');
GRANT SELECT ON c25 TO PUBLIC;
DO $$
BEGIN
  -- total 24 jam tetapi tumpang tindih dan berlubang
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":14},{"code":"siang","start_hour":6,"end_hour":14},{"code":"malam","start_hour":14,"end_hour":22}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;
  -- tiga shift 8 jam yang tidak bersambung (06-14, 15-23, 23-07 = 24 jam)
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":14},{"code":"siang","start_hour":15,"end_hour":23},{"code":"malam","start_hour":23,"end_hour":6}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;
  -- jam bukan angka bulat
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":"6","end_hour":18},{"code":"malam","start_hour":18,"end_hour":6}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6.5,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":6.5}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;
  -- yang benar tetap lolos, termasuk melewati tengah malam
  ASSERT set_shift_configs('[{"code":"pagi","start_hour":7,"end_hour":15},{"code":"siang","start_hour":15,"end_hour":23},{"code":"malam","start_hour":23,"end_hour":7}]'::jsonb) = 3;
END $$;

-- Ketua sendirian: ganti nomornya sendiri tidak macet.
DO $$
DECLARE r RECORD;
BEGIN
  PERFORM update_my_profile(NULL, '081300002525', NULL, NULL, NULL);
  SELECT * INTO r FROM list_phone_change_requests();
  ASSERT r.pending_phone = '081300002525', r::text;
  PERFORM review_phone_change(r.user_id, TRUE);
  ASSERT (SELECT phone FROM users WHERE id = r.user_id) = '081300002525';
END $$;

-- Begitu ada sekretaris, ketua tidak boleh menyetujui nomornya sendiri dan
-- permintaannya tidak muncul di antreannya sendiri.
CREATE TEMP TABLE inv25 AS SELECT create_committee_invite('sekretaris') AS code;
GRANT SELECT ON inv25 TO PUBLIC;
SET request.jwt.claims = '{"sub":"uid-sekre-0025","email":"sekre25@example.com"}';
SELECT accept_committee_invite_v2((SELECT code FROM inv25), 'Bu Sekretaris', '081255552525', 'B', '7', 'occupied') IS NOT NULL;

SET request.jwt.claims = '{"sub":"uid-ketua-0025","email":"ketua25@example.com"}';
DO $$
DECLARE v_me UUID := current_app_user_id();
BEGIN
  PERFORM update_my_profile(NULL, '081311112525', NULL, NULL, NULL);
  ASSERT (SELECT count(*) FROM list_phone_change_requests()) = 0;
  BEGIN
    PERFORM review_phone_change(v_me, TRUE);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'SELF_APPROVAL', SQLERRM; END;
END $$;

SET request.jwt.claims = '{"sub":"uid-sekre-0025","email":"sekre25@example.com"}';
DO $$
DECLARE r RECORD;
BEGIN
  SELECT * INTO r FROM list_phone_change_requests();
  ASSERT r.full_name = 'Pak Ketua' AND r.pending_phone = '081311112525', r::text;
  PERFORM review_phone_change(r.user_id, TRUE);
  ASSERT (SELECT phone FROM users WHERE id = r.user_id) = '081311112525';
END $$;
SELECT 'edge case fixes OK';
