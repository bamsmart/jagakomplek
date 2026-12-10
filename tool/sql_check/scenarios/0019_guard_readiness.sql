-- Tahap 3: titik patroli & jadwal shift tersimpan di server.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0019","email":"ketua19@example.com"}';
CREATE TEMP TABLE c19 AS SELECT * FROM create_complex_v2('Komplek Sembilan Belas','Pak Ketua','081299990000','A','02','occupied','BNI','1122334455','Pak Ketua',100000,50000,'op_0019');
DO $$
DECLARE v_cp UUID; v JSONB; v_guard UUID; v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  -- jadwal belum bisa: belum ada satpam
  BEGIN
    PERFORM publish_shift_schedule(v_today, '[{"shift_date":"2000-01-01","shift_code":"pagi"}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'NO_GUARDS', SQLERRM; END;
  SELECT guard_id INTO v_guard FROM add_guard_quick('Pak Satpam Andi', '', 'post_shared');
  -- 0023: titik patroli tidak lagi wajib; tanggal di luar bulan tetap ditolak
  BEGIN
    PERFORM publish_shift_schedule(v_today, '[{"shift_date":"2000-01-01","shift_code":"pagi"}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SCHEDULE', SQLERRM; END;
  -- GPS tidak akurat ditolak
  BEGIN
    PERFORM upsert_checkpoint(NULL, 'Gang Mawar', -6.2, 106.8, 75);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'GPS_INACCURATE', SQLERRM; END;
  v_cp := upsert_checkpoint(NULL, 'Gang Mawar', -6.2, 106.8, 12);
  ASSERT (SELECT qr_secret IS NOT NULL FROM checkpoints WHERE id = v_cp);
  BEGIN
    PERFORM upsert_checkpoint(NULL, 'gang  mawar', -6.21, 106.81, 10);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'DUPLICATE_CHECKPOINT', SQLERRM; END;
  PERFORM upsert_checkpoint(v_cp, 'Gang Mawar Utara', -6.2001, 106.8001, 8);
  ASSERT (SELECT name FROM checkpoints WHERE id = v_cp) = 'Gang Mawar Utara';

  -- terbitkan jadwal hari ini + kemarin (kemarin dilewati bila masih bulan yang sama)
  v := publish_shift_schedule(v_today, jsonb_build_array(
    jsonb_build_object('shift_date', v_today, 'shift_code', 'pagi', 'guard_id', v_guard),
    jsonb_build_object('shift_date', v_today, 'shift_code', 'malam', 'guard_id', v_guard),
    jsonb_build_object('shift_date', v_today, 'shift_code', 'siang', 'guard_id', NULL, 'is_weekly_off_slot', true)
  ));
  ASSERT (v->>'saved')::int = 3, v::text;
  ASSERT (SELECT count(*) FROM shift_assignments WHERE complex_id = (SELECT complex_id FROM c19) AND is_published) = 3;
  -- ubah satu hari saja: kirim ulang satu slot, tidak dobel
  v := publish_shift_schedule(v_today, jsonb_build_array(
    jsonb_build_object('shift_date', v_today, 'shift_code', 'siang', 'guard_id', v_guard)));
  ASSERT (SELECT count(*) FROM shift_assignments WHERE complex_id = (SELECT complex_id FROM c19)) = 3;
  ASSERT (SELECT guard_id FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id
          WHERE sa.complex_id = (SELECT complex_id FROM c19) AND s.code = 'siang') = v_guard;
  -- tanggal di luar bulan ditolak
  BEGIN
    PERFORM publish_shift_schedule(v_today, jsonb_build_array(
      jsonb_build_object('shift_date', v_today + 40, 'shift_code', 'pagi', 'guard_id', v_guard)));
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SCHEDULE', SQLERRM; END;
  PERFORM deactivate_checkpoint(v_cp);
  ASSERT NOT (SELECT is_active FROM checkpoints WHERE id = v_cp);
END $$;
SELECT 'guard_readiness OK';
