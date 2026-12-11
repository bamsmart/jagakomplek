-- 0032: Alur satpam inti tersimpan di server.
--   1. set_guard_rate      : gaji pokok satpam tetap / tarif per shift cadangan.
--   2. assign_shift_guard  : pengurus menunjuk pengganti untuk satu shift,
--                            supaya pengganti bisa masuk shift (guard_check_in
--                            mencari jadwal atas nama satpam itu).
--   3. guard_end_shift     : satpam mengakhiri shift (logout_at diisi).

-- ---------------------------------------------------------------------------
-- 1. Gaji satpam
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_guard_rate(
  p_guard_id UUID,
  p_base_salary_idr BIGINT,
  p_reserve_shift_rate_idr BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_name TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua, koordinator keamanan, atau bendahara yang bisa mengatur gaji satpam.';
  END IF;
  SELECT u.full_name INTO v_name
  FROM guards g JOIN users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;
  IF p_base_salary_idr IS NULL OR p_base_salary_idr < 0 OR p_base_salary_idr > 50000000
     OR p_reserve_shift_rate_idr IS NULL OR p_reserve_shift_rate_idr < 0
     OR p_reserve_shift_rate_idr > 5000000 THEN
    RAISE EXCEPTION 'INVALID_RATE' USING HINT = 'Isi gaji dan tarif per shift dengan angka yang wajar.';
  END IF;

  -- Berlaku mulai bulan ini; slip bulan lalu tidak berubah.
  INSERT INTO guard_rates (complex_id, guard_id, base_salary_idr, reserve_shift_rate_idr,
                           effective_month, proposed_by, approved_by, approved_at)
  VALUES (v_complex_id, p_guard_id, p_base_salary_idr, p_reserve_shift_rate_idr,
          v_month, v_user_id, v_user_id, NOW())
  ON CONFLICT (guard_id, effective_month) DO UPDATE
  SET base_salary_idr = EXCLUDED.base_salary_idr,
      reserve_shift_rate_idr = EXCLUDED.reserve_shift_rate_idr,
      proposed_by = EXCLUDED.proposed_by,
      approved_by = EXCLUDED.approved_by,
      approved_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll',
          'Atur gaji ' || v_name, 'guard_rates',
          jsonb_build_object('gaji_pokok', p_base_salary_idr, 'tarif_shift', p_reserve_shift_rate_idr,
                             'mulai', to_char(v_month, 'YYYY-MM')));

  RETURN jsonb_build_object('guard_id', p_guard_id, 'effective_month', v_month);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Tunjuk satpam untuk satu shift (pengganti)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assign_shift_guard(p_assignment_id UUID, p_guard_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
  v_slot RECORD;
  v_end_wib TIMESTAMP;
  v_guard_user UUID;
  v_old_name TEXT;
  v_new_name TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau koordinator keamanan yang bisa mengubah jadwal.';
  END IF;

  SELECT sa.id, sa.shift_date, sa.guard_id, s.label, s.start_hour, s.end_hour
  INTO v_slot
  FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id
  FOR UPDATE OF sa;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Shift ini tidak ada di jadwal. Muat ulang jadwal.';
  END IF;

  SELECT g.user_id INTO v_guard_user FROM guards g
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id AND g.is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_GUARD' USING HINT = 'Satpam ini sudah tidak aktif.';
  END IF;

  v_end_wib := CASE
    WHEN v_slot.end_hour <= v_slot.start_hour
      THEN (v_slot.shift_date + 1)::timestamp + make_interval(hours => v_slot.end_hour)
    ELSE v_slot.shift_date::timestamp + make_interval(hours => v_slot.end_hour)
  END;
  IF v_end_wib <= v_now_wib THEN
    RAISE EXCEPTION 'SHIFT_PASSED' USING HINT = 'Shift ini sudah selesai, tidak bisa diganti.';
  END IF;
  IF EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = v_slot.id) THEN
    RAISE EXCEPTION 'SHIFT_STARTED'
      USING HINT = 'Satpam sudah masuk di shift ini. Minta dia mengakhiri shift dulu.';
  END IF;
  IF v_slot.guard_id = p_guard_id THEN
    RETURN jsonb_build_object('assignment_id', v_slot.id, 'guard_id', p_guard_id, 'changed', FALSE);
  END IF;

  SELECT full_name INTO v_old_name FROM users u JOIN guards g ON g.user_id = u.id WHERE g.id = v_slot.guard_id;
  SELECT full_name INTO v_new_name FROM users WHERE id = v_guard_user;

  UPDATE shift_assignments
  SET guard_id = p_guard_id,
      is_weekly_off_slot = FALSE,
      is_published = TRUE,
      acknowledged_at = NULL,
      updated_by = v_user_id,
      updated_at = NOW()
  WHERE id = v_slot.id;

  INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id, v_guard_user, 'jadwal', 'Anda ditunjuk jaga',
    format('Shift %s, %s. Masuk shift di HP pos seperti biasa.', v_slot.label,
           to_char(v_slot.shift_date, 'DD-MM-YYYY')),
    jsonb_build_object('type', 'shift_assigned', 'assignment_id', v_slot.id)
  );

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table,
                          target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules',
          format('Tunjuk %s untuk shift %s %s', v_new_name, v_slot.label, to_char(v_slot.shift_date, 'YYYY-MM-DD')),
          'shift_assignments', v_slot.id,
          jsonb_build_object('satpam', coalesce(v_old_name, 'kosong')),
          jsonb_build_object('satpam', v_new_name));

  RETURN jsonb_build_object('assignment_id', v_slot.id, 'guard_id', p_guard_id, 'changed', TRUE);
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Akhiri shift
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guard_end_shift(p_guard_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_closed INTEGER;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  -- HP pos, satpam itu sendiri, atau pengurus keamanan.
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR EXISTS (SELECT 1 FROM guards WHERE id = p_guard_id AND complex_id = v_complex_id
               AND user_id = current_app_user_id())
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Shift hanya bisa diakhiri dari HP pos atau akun satpam itu.';
  END IF;

  UPDATE attendance
  SET logout_at = NOW()
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND logout_at IS NULL;
  GET DIAGNOSTICS v_closed = ROW_COUNT;
  RETURN v_closed;
END;
$$;

REVOKE ALL ON FUNCTION set_guard_rate(UUID, BIGINT, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION assign_shift_guard(UUID, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION guard_end_shift(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_guard_rate(UUID, BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION assign_shift_guard(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION guard_end_shift(UUID) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0032', 'Alur satpam inti: gaji, tunjuk pengganti, akhiri shift')
ON CONFLICT (version) DO NOTHING;
