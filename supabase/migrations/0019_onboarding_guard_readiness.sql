-- 0019_onboarding_guard_readiness.sql
-- Onboarding Tahap 3: satpam siap bekerja (keputusan Bams, 10 Des 2026).
--   * Titik patroli tersimpan di server (sebelumnya hanya di HP koordinator):
--     upsert_checkpoint menolak lokasi dengan akurasi GPS lebih dari 50 m.
--   * Jadwal shift tersimpan di server: publish_shift_schedule menerima daftar slot
--     (bisa satu bulan penuh, bisa satu hari saja untuk mengubah jadwal per hari).
--     Baru bisa diterbitkan setelah ada minimal 1 satpam aktif dan 1 titik patroli.
--     Shift yang sudah lewat atau sudah dimulai (ada absensi) tidak diubah.

-- ---------------------------------------------------------------------------
-- 1. Titik patroli
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION upsert_checkpoint(
  p_checkpoint_id UUID,
  p_name TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_accuracy_meters DOUBLE PRECISION,
  p_radius_meters INTEGER DEFAULT 30
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_name TEXT := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_id UUID;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa menyimpan titik patroli.';
  END IF;
  IF length(v_name) < 2 OR length(v_name) > 60 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama titik, misalnya Gang Mawar.';
  END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180
     OR (p_latitude = 0 AND p_longitude = 0) THEN
    RAISE EXCEPTION 'INVALID_LOCATION' USING HINT = 'Lokasi belum terbaca. Nyalakan GPS lalu coba lagi.';
  END IF;
  IF p_accuracy_meters IS NULL OR p_accuracy_meters > 50 THEN
    RAISE EXCEPTION 'GPS_INACCURATE'
      USING HINT = 'Sinyal GPS kurang tepat (lebih dari 50 m). Pindah ke tempat terbuka, tunggu sebentar, lalu simpan lagi.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM checkpoints
    WHERE complex_id = v_complex_id AND is_active = TRUE
      AND lower(name) = lower(v_name)
      AND (p_checkpoint_id IS NULL OR id <> p_checkpoint_id)
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_CHECKPOINT' USING HINT = 'Nama titik ini sudah dipakai.';
  END IF;

  IF p_checkpoint_id IS NULL THEN
    INSERT INTO checkpoints (complex_id, name, latitude, longitude, radius_meters, qr_secret, sort_order)
    VALUES (v_complex_id, v_name, p_latitude, p_longitude,
            greatest(15, least(coalesce(p_radius_meters, 30), 100)),
            encode(gen_random_bytes(16), 'hex'),
            coalesce((SELECT max(sort_order) + 1 FROM checkpoints WHERE complex_id = v_complex_id), 0))
    RETURNING id INTO v_id;
  ELSE
    UPDATE checkpoints
    SET name = v_name, latitude = p_latitude, longitude = p_longitude,
        radius_meters = greatest(15, least(coalesce(p_radius_meters, 30), 100)),
        is_active = TRUE
    WHERE id = p_checkpoint_id AND complex_id = v_complex_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik patroli tidak ditemukan.';
    END IF;
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'patrol', 'Simpan titik patroli ' || v_name,
          'checkpoints', v_id,
          jsonb_build_object('lat', round(p_latitude::numeric, 5), 'lng', round(p_longitude::numeric, 5),
                             'akurasi_m', round(p_accuracy_meters::numeric, 0)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION deactivate_checkpoint(p_checkpoint_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_name TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  UPDATE checkpoints SET is_active = FALSE
  WHERE id = p_checkpoint_id AND complex_id = v_complex_id
  RETURNING name INTO v_name;
  IF v_name IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik patroli tidak ditemukan.';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'patrol', 'Nonaktifkan titik patroli ' || v_name,
          'checkpoints', p_checkpoint_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Jadwal shift
-- ---------------------------------------------------------------------------

-- p_assignments: [{"shift_date":"2026-12-11","shift_code":"pagi","guard_id":"<uuid>|null",
--                  "is_weekly_off_slot":false}, ...]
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
  IF NOT EXISTS (SELECT 1 FROM checkpoints WHERE complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'NO_CHECKPOINTS' USING HINT = 'Simpan minimal 1 titik patroli dulu sebelum membuat jadwal.';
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
    WHERE complex_id = v_complex_id AND code = v_item ->> 'shift_code';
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

REVOKE ALL ON FUNCTION upsert_checkpoint(UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INTEGER) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION deactivate_checkpoint(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION publish_shift_schedule(DATE, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION upsert_checkpoint(UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION deactivate_checkpoint(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION publish_shift_schedule(DATE, JSONB) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0019', 'Titik patroli & jadwal shift tersimpan di server (upsert_checkpoint, publish_shift_schedule)')
ON CONFLICT (version) DO NOTHING;
