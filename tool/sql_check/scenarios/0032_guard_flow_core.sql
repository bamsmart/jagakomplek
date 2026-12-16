-- 0032: gaji satpam, tunjuk pengganti shift, akhiri shift.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0032","email":"ketua32@example.com"}';
CREATE TEMP TABLE c32 AS SELECT * FROM create_complex_v2('Komplek Tiga Dua','Pak Ketua','081200003232','A','05','occupied','BCA','3232323232','Pak Ketua',100000,50000,'op_0032');
GRANT SELECT ON c32 TO PUBLIC;
CREATE TEMP TABLE g32 (name TEXT, id UUID);
GRANT ALL ON g32 TO PUBLIC;
DO $$
DECLARE
  v_cx UUID := (SELECT complex_id FROM c32);
  v_a UUID; v_b UUID; v_slot UUID; v JSONB;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT guard_id INTO v_a FROM add_guard_quick('Pak Andi Tiga', '', 'post_shared', 'permanent');
  SELECT guard_id INTO v_b FROM add_guard_quick('Pak Budi Cadangan', '', 'post_shared', 'reserve');
  INSERT INTO g32 VALUES ('a', v_a), ('b', v_b);

  -- gaji: simpan lalu ubah di bulan yang sama, tidak dobel
  PERFORM set_guard_rate(v_a, 2700000, 0);
  PERFORM set_guard_rate(v_a, 2800000, 0);
  ASSERT (SELECT count(*) FROM guard_rates WHERE guard_id = v_a) = 1;
  ASSERT (SELECT base_salary_idr FROM guard_rates WHERE guard_id = v_a) = 2800000;
  PERFORM set_guard_rate(v_b, 0, 120000);
  ASSERT (SELECT reserve_shift_rate_idr FROM guard_rates WHERE guard_id = v_b) = 120000;
  BEGIN
    PERFORM set_guard_rate(v_a, -1, 0);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_RATE', SQLERRM; END;

  -- jadwal malam besok atas nama Andi, lalu tunjuk Budi sebagai pengganti
  v := publish_shift_schedule(v_today + 1, jsonb_build_array(
    jsonb_build_object('shift_date', v_today + 1, 'shift_code', 'malam', 'guard_id', v_a)));
  SELECT sa.id INTO v_slot FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.complex_id = v_cx AND sa.shift_date = v_today + 1 AND s.code = 'malam';
  v := assign_shift_guard(v_slot, v_b);
  ASSERT (v ->> 'changed')::boolean, v::text;
  ASSERT (SELECT guard_id FROM shift_assignments WHERE id = v_slot) = v_b;
  ASSERT EXISTS (SELECT 1 FROM notification_outbox WHERE payload ->> 'assignment_id' = v_slot::text);
  v := assign_shift_guard(v_slot, v_b);
  ASSERT NOT (v ->> 'changed')::boolean, v::text;

  -- shift yang sudah dimasuki tidak bisa diganti
  INSERT INTO attendance (complex_id, assignment_id, guard_id, selfie_url)
  VALUES (v_cx, v_slot, v_b, 'selfie.jpg');
  BEGIN
    PERFORM assign_shift_guard(v_slot, v_a);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'SHIFT_STARTED', SQLERRM; END;

  -- akhiri shift oleh pengurus keamanan
  ASSERT guard_end_shift(v_b) = 1;
  ASSERT (SELECT logout_at IS NOT NULL FROM attendance WHERE assignment_id = v_slot);
  ASSERT guard_end_shift(v_b) = 0;
END $$;

-- HP pos bisa mengakhiri shift; warga tidak bisa.
INSERT INTO pos_devices (complex_id, firebase_anon_sub) SELECT complex_id, 'anon-pos-0032' FROM c32;
SET request.jwt.claims = '{"sub":"anon-pos-0032"}';
DO $$ BEGIN
  ASSERT guard_end_shift((SELECT id FROM g32 WHERE name = 'a')) = 0;
  BEGIN
    PERFORM set_guard_rate((SELECT id FROM g32 WHERE name = 'a'), 1, 1);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;

SET request.jwt.claims = '{"sub":"uid-warga-0032","email":"w32@example.com"}';
DO $$ BEGIN
  BEGIN
    PERFORM guard_end_shift((SELECT id FROM g32 WHERE name = 'a'));
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM IN ('FORBIDDEN', 'NOT_SIGNED_IN'), SQLERRM; END;
END $$;
SELECT 'guard_flow_core OK';
