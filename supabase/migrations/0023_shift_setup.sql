-- Alur persiapan komplek (setelah komplek dibuat):
--   * Pengurus mengatur jumlah shift satpam (2 atau 3) dan jam mulai/selesainya
--     lewat set_shift_configs. Shift yang tidak dipakai dinonaktifkan, bukan
--     dihapus, supaya riwayat absensi lama tetap utuh.
--   * Jadwal bisa diterbitkan begitu ada satpam aktif. Titik patroli tidak lagi
--     wajib lebih dulu; titik patroli tetap ada di kartu Kesiapan komplek.

ALTER TABLE shifts ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

CREATE OR REPLACE FUNCTION set_shift_configs(p_shifts JSONB)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_item JSONB;
  v_code TEXT;
  v_start INTEGER;
  v_end INTEGER;
  v_codes TEXT[] := ARRAY[]::TEXT[];
  v_total INTEGER := 0;
  v_count INTEGER;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa mengatur shift.';
  END IF;
  IF p_shifts IS NULL OR jsonb_typeof(p_shifts) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Pilih 2 atau 3 shift.';
  END IF;
  v_count := jsonb_array_length(p_shifts);
  IF v_count NOT IN (2, 3) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Pilih 2 atau 3 shift.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_shifts) LOOP
    v_code := v_item ->> 'code';
    v_start := (v_item ->> 'start_hour')::int;
    v_end := (v_item ->> 'end_hour')::int;
    IF v_code IS NULL OR v_code NOT IN ('pagi', 'siang', 'malam') OR v_code = ANY (v_codes)
       OR v_start IS NULL OR v_end IS NULL
       OR v_start NOT BETWEEN 0 AND 23 OR v_end NOT BETWEEN 0 AND 23 OR v_start = v_end THEN
      RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Periksa jam mulai dan selesai tiap shift.';
    END IF;
    v_codes := v_codes || v_code;
    v_total := v_total + CASE WHEN v_end > v_start THEN v_end - v_start ELSE 24 - v_start + v_end END;
  END LOOP;
  IF v_count = 2 AND NOT (v_codes @> ARRAY['pagi', 'malam']) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Dua shift memakai Pagi dan Malam.';
  END IF;
  IF v_total <> 24 THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Semua shift harus menutup 24 jam tanpa celah atau tumpang tindih.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_shifts) LOOP
    v_code := v_item ->> 'code';
    INSERT INTO shifts (complex_id, code, label, start_hour, end_hour, is_active)
    VALUES (v_complex_id, v_code, initcap(v_code),
            (v_item ->> 'start_hour')::int, (v_item ->> 'end_hour')::int, TRUE)
    ON CONFLICT (complex_id, code) DO UPDATE
    SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour,
        label = EXCLUDED.label, is_active = TRUE;
  END LOOP;

  UPDATE shifts SET is_active = FALSE
  WHERE complex_id = v_complex_id AND NOT (code = ANY (v_codes));

  -- Jadwal ke depan untuk shift yang dimatikan ikut dihapus, kecuali yang
  -- sudah ada absensinya.
  DELETE FROM shift_assignments sa
  USING shifts s
  WHERE sa.shift_id = s.id AND s.complex_id = v_complex_id AND s.is_active = FALSE
    AND sa.complex_id = v_complex_id AND sa.shift_date >= v_today
    AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = sa.id);

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules', 'Atur shift satpam', 'shifts', p_shifts);

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION publish_shift_schedule(p_month DATE, p_assignments JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month_start DATE := date_trunc('month', p_month)::date;
  v_month_end DATE := (date_trunc('month', p_month) + INTERVAL '1 month - 1 day')::date;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_item JSONB;
  v_date DATE;
  v_shift_id UUID;
  v_guard_id UUID;
  v_existing UUID;
  v_saved INTEGER := 0;
  v_skipped INTEGER := 0;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa menerbitkan jadwal.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM guards WHERE complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'NO_GUARDS' USING HINT = 'Tambah minimal 1 satpam dulu sebelum membuat jadwal.';
  END IF;
  IF v_month_end < v_today THEN
    RAISE EXCEPTION 'MONTH_PASSED' USING HINT = 'Bulan ini sudah lewat. Pilih bulan berjalan atau bulan depan.';
  END IF;
  IF p_assignments IS NULL OR jsonb_typeof(p_assignments) <> 'array' OR jsonb_array_length(p_assignments) = 0 THEN
    RAISE EXCEPTION 'EMPTY_SCHEDULE' USING HINT = 'Jadwal masih kosong.';
  END IF;
  IF jsonb_array_length(p_assignments) > 31 * 3 THEN
    RAISE EXCEPTION 'EMPTY_SCHEDULE' USING HINT = 'Jadwal melebihi satu bulan.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_assignments) LOOP
    v_date := (v_item ->> 'shift_date')::date;
    IF v_date IS NULL OR v_date < v_month_start OR v_date > v_month_end THEN
      RAISE EXCEPTION 'INVALID_SCHEDULE' USING HINT = 'Ada tanggal di luar bulan yang dipilih.';
    END IF;

    SELECT id INTO v_shift_id FROM shifts
    WHERE complex_id = v_complex_id AND code = v_item ->> 'shift_code' AND is_active = TRUE;
    IF v_shift_id IS NULL THEN
      RAISE EXCEPTION 'INVALID_SCHEDULE' USING HINT = 'Jenis shift tidak dikenal.';
    END IF;

    v_guard_id := nullif(v_item ->> 'guard_id', '')::uuid;
    IF v_guard_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM guards WHERE id = v_guard_id AND complex_id = v_complex_id AND is_active = TRUE
    ) THEN
      RAISE EXCEPTION 'INVALID_GUARD' USING HINT = 'Ada satpam yang sudah tidak aktif di jadwal. Muat ulang lalu buat lagi.';
    END IF;

    -- Shift yang sudah lewat atau sudah dimulai tidak diubah.
    SELECT sa.id INTO v_existing FROM shift_assignments sa
    WHERE sa.complex_id = v_complex_id AND sa.shift_date = v_date AND sa.shift_id = v_shift_id;
    IF v_date < v_today
       OR (v_existing IS NOT NULL AND EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = v_existing)) THEN
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;

    INSERT INTO shift_assignments (complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot,
                                   is_published, updated_by, updated_at)
    VALUES (v_complex_id, v_date, v_shift_id, v_guard_id,
            coalesce((v_item ->> 'is_weekly_off_slot')::boolean, FALSE), TRUE, v_user_id, NOW())
    ON CONFLICT (complex_id, shift_date, shift_id) DO UPDATE
    SET guard_id = EXCLUDED.guard_id,
        is_weekly_off_slot = EXCLUDED.is_weekly_off_slot,
        is_published = TRUE,
        acknowledged_at = CASE WHEN shift_assignments.guard_id IS DISTINCT FROM EXCLUDED.guard_id
                               THEN NULL ELSE shift_assignments.acknowledged_at END,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW();
    v_saved := v_saved + 1;
  END LOOP;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules',
          'Terbitkan jadwal ' || to_char(v_month_start, 'YYYY-MM'), 'shift_assignments',
          jsonb_build_object('disimpan', v_saved, 'dilewati', v_skipped));

  RETURN jsonb_build_object('saved', v_saved, 'skipped', v_skipped);
END;
$$;

REVOKE ALL ON FUNCTION set_shift_configs(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION publish_shift_schedule(DATE, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_shift_configs(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION publish_shift_schedule(DATE, JSONB) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0023', 'Atur jumlah & jam shift satpam; jadwal tidak wajib menunggu titik patroli')
ON CONFLICT (version) DO NOTHING;
