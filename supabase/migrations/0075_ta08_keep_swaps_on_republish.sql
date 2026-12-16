-- TA-08: menerbitkan ulang jadwal tidak lagi menghapus tukar shift atau
-- pengganti yang sudah disetujui.
--
-- Setiap kali satpam sebuah slot diganti di luar penerbitan (tukar shift,
-- ambil tawaran shift, atau pengurus menunjuk pengganti), satpam yang
-- semula dijadwalkan dicatat di `planned_guard_id`. Saat jadwal diterbitkan
-- ulang:
--   * slot yang rencananya tidak berubah (satpam rencana = planned_guard_id)
--     tetap memakai pengganti;
--   * slot yang rencananya diubah pengurus memakai rencana baru dan
--     penggantinya batal (dihitung sebagai `cancelled`).

ALTER TABLE public.shift_assignments
  ADD COLUMN IF NOT EXISTS planned_guard_id UUID REFERENCES public.guards(id);

COMMENT ON COLUMN public.shift_assignments.planned_guard_id IS
  'Satpam di jadwal terbit sebelum diganti lewat tukar shift atau pengganti; NULL bila tidak ada penggantian.';

CREATE OR REPLACE FUNCTION app.track_shift_override()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.guard_id IS NOT DISTINCT FROM OLD.guard_id THEN
    RETURN NEW;
  END IF;
  -- Penerbitan jadwal mengatur planned_guard_id sendiri.
  IF coalesce(current_setting('app.publishing_schedule', TRUE), '') = 'on' THEN
    RETURN NEW;
  END IF;
  IF OLD.planned_guard_id IS NULL THEN
    NEW.planned_guard_id := OLD.guard_id;
  END IF;
  -- Kembali ke satpam semula: tidak ada penggantian lagi.
  IF NEW.guard_id IS NOT DISTINCT FROM NEW.planned_guard_id THEN
    NEW.planned_guard_id := NULL;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION app.track_shift_override() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_track_shift_override ON public.shift_assignments;
CREATE TRIGGER trg_track_shift_override
  BEFORE UPDATE OF guard_id ON public.shift_assignments
  FOR EACH ROW EXECUTE FUNCTION app.track_shift_override();

CREATE OR REPLACE FUNCTION public.publish_shift_schedule(p_month DATE, p_assignments JSONB)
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
  v_existing RECORD;
  v_saved INTEGER := 0;
  v_skipped INTEGER := 0;
  v_kept INTEGER := 0;
  v_cancelled INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa menerbitkan jadwal.';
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

  PERFORM set_config('app.publishing_schedule', 'on', TRUE);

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

    SELECT sa.id, sa.guard_id, sa.planned_guard_id INTO v_existing
    FROM shift_assignments sa
    WHERE sa.complex_id = v_complex_id AND sa.shift_date = v_date AND sa.shift_id = v_shift_id
    FOR UPDATE;

    IF v_date < v_today
       OR (v_existing.id IS NOT NULL AND EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = v_existing.id)) THEN
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;

    IF v_existing.id IS NOT NULL AND v_existing.planned_guard_id IS NOT NULL THEN
      IF v_guard_id IS NOT DISTINCT FROM v_existing.planned_guard_id
         AND EXISTS (SELECT 1 FROM guards g WHERE g.id = v_existing.guard_id AND g.is_active = TRUE) THEN
        -- Rencana slot ini tidak berubah: pengganti tetap.
        UPDATE shift_assignments
        SET is_published = TRUE,
            is_weekly_off_slot = coalesce((v_item ->> 'is_weekly_off_slot')::boolean, FALSE),
            updated_by = v_user_id,
            updated_at = NOW()
        WHERE id = v_existing.id;
        v_kept := v_kept + 1;
        v_saved := v_saved + 1;
        CONTINUE;
      END IF;
      IF v_guard_id IS DISTINCT FROM v_existing.guard_id THEN
        v_cancelled := v_cancelled + 1;
      END IF;
    END IF;

    INSERT INTO shift_assignments (complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot,
                                   is_published, updated_by, updated_at)
    VALUES (v_complex_id, v_date, v_shift_id, v_guard_id,
            coalesce((v_item ->> 'is_weekly_off_slot')::boolean, FALSE), TRUE, v_user_id, NOW())
    ON CONFLICT (complex_id, shift_date, shift_id) DO UPDATE
    SET guard_id = EXCLUDED.guard_id,
        planned_guard_id = NULL,
        is_weekly_off_slot = EXCLUDED.is_weekly_off_slot,
        is_published = TRUE,
        acknowledged_at = CASE WHEN shift_assignments.guard_id IS DISTINCT FROM EXCLUDED.guard_id
                               THEN NULL ELSE shift_assignments.acknowledged_at END,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW();
    v_saved := v_saved + 1;
  END LOOP;

  PERFORM set_config('app.publishing_schedule', '', TRUE);

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules',
          'Terbitkan jadwal ' || to_char(v_month_start, 'YYYY-MM'), 'shift_assignments',
          jsonb_build_object('disimpan', v_saved, 'dilewati', v_skipped,
                             'pengganti_tetap', v_kept, 'pengganti_batal', v_cancelled));
  RETURN jsonb_build_object('saved', v_saved, 'skipped', v_skipped,
                            'kept_overrides', v_kept, 'cancelled_overrides', v_cancelled);
END;
$$;

REVOKE ALL ON FUNCTION public.publish_shift_schedule(DATE, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_shift_schedule(DATE, JSONB) TO authenticated;
