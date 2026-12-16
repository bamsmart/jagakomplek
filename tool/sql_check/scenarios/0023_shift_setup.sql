-- Persiapan komplek: atur shift satpam, jadwal tanpa titik patroli.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0023","email":"ketua23@example.com"}';
CREATE TEMP TABLE c23 AS SELECT * FROM create_complex_v2('Komplek Dua Tiga','Pak Ketua','081200002323','A','03','occupied','BCA','2323232323','Pak Ketua',100000,50000,'op_0023');
GRANT SELECT ON c23 TO PUBLIC;
DO $$
DECLARE
  v_cx UUID := (SELECT complex_id FROM c23);
  v_guard UUID;
  v JSONB;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  -- 2 shift harus menutup 24 jam
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":5}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;
  -- 4 shift tidak boleh
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":12},{"code":"siang","start_hour":12,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":0},{"code":"malam","start_hour":0,"end_hour":6}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SHIFTS', SQLERRM; END;

  ASSERT set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":6}]'::jsonb) = 2;
  ASSERT (SELECT count(*) FROM shifts WHERE complex_id = v_cx AND is_active) = 2;
  ASSERT (SELECT is_active FROM shifts WHERE complex_id = v_cx AND code = 'siang') = FALSE;
  ASSERT (SELECT end_hour FROM shifts WHERE complex_id = v_cx AND code = 'pagi') = 18;

  -- satpam pertama, lalu jadwal langsung bisa terbit tanpa titik patroli
  SELECT guard_id INTO v_guard FROM add_guard_quick('Pak Satpam Dua Tiga', '', 'post_shared');
  v := publish_shift_schedule(v_today, jsonb_build_array(
    jsonb_build_object('shift_date', v_today, 'shift_code', 'malam', 'guard_id', v_guard)));
  ASSERT (v ->> 'saved')::int = 1, v::text;
  -- shift yang dimatikan tidak bisa dijadwalkan
  BEGIN
    PERFORM publish_shift_schedule(v_today, jsonb_build_array(
      jsonb_build_object('shift_date', v_today, 'shift_code', 'siang', 'guard_id', v_guard)));
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SCHEDULE', SQLERRM; END;

  -- kembali ke 3 shift: siang aktif lagi
  ASSERT set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":14},{"code":"siang","start_hour":14,"end_hour":22},{"code":"malam","start_hour":22,"end_hour":6}]'::jsonb) = 3;
  ASSERT (SELECT count(*) FROM shifts WHERE complex_id = v_cx AND is_active) = 3;
END $$;

SET request.jwt.claims = '{"sub":"uid-warga-0023","email":"w23@example.com"}';
DO $$ BEGIN
  BEGIN
    PERFORM set_shift_configs('[{"code":"pagi","start_hour":6,"end_hour":18},{"code":"malam","start_hour":18,"end_hour":6}]'::jsonb);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM IN ('FORBIDDEN', 'NO_COMPLEX'), SQLERRM; END;
END $$;
SELECT 'set_shift_configs OK';
