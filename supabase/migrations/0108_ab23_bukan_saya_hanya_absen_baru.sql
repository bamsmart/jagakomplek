-- 0108_ab23_bukan_saya_hanya_absen_baru.sql
-- AB-23: "Bukan saya" hanya untuk absen yang masih berjalan atau selesai
-- kurang dari 12 jam lalu, satu kali per absen, dan PIN dikunci 24 jam
-- (bukan 365 hari). Pengurus tetap bisa membuka kunci lebih cepat dengan
-- reset PIN setelah memeriksa.

CREATE OR REPLACE FUNCTION public.report_unauthorized_shift_checkin(
  p_attendance_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard RECORD;
  v_att RECORD;
  v_guard_name TEXT;
  v_locked_until TIMESTAMPTZ;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan akun pribadi satpam untuk menyanggah shift.';
  END IF;

  SELECT id, user_id
  INTO v_guard
  FROM guards
  WHERE complex_id = v_complex_id
    AND user_id = v_user_id
    AND is_active = TRUE
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya akun satpam pemilik PIN yang dapat menekan Bukan saya.';
  END IF;

  SELECT full_name INTO v_guard_name FROM users WHERE id = v_user_id;

  SELECT id, assignment_id, login_at, logout_at, hijack_reported_at
  INTO v_att
  FROM attendance
  WHERE complex_id = v_complex_id
    AND guard_id = v_guard.id
    AND (p_attendance_id IS NULL OR id = p_attendance_id)
  ORDER BY login_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ACTIVE_ATTENDANCE' USING HINT = 'Tidak ditemukan catatan masuk shift untuk disanggah.';
  END IF;

  -- Satu kali per absen: tekan ulang (mis. dari notifikasi kedua) tidak
  -- mengunci ulang dan tidak mengirim peringatan baru.
  IF v_att.hijack_reported_at IS NOT NULL THEN
    RETURN jsonb_build_object(
      'ok', TRUE,
      'attendance_id', v_att.id,
      'guard_id', v_guard.id,
      'pin_locked', FALSE,
      'already_reported', TRUE,
      'reported_at', v_att.hijack_reported_at
    );
  END IF;

  -- Hanya absen yang masih berjalan atau selesai kurang dari 12 jam lalu.
  IF v_att.logout_at IS NOT NULL AND v_att.logout_at < NOW() - INTERVAL '12 hours' THEN
    RAISE EXCEPTION 'ATTENDANCE_TOO_OLD'
      USING HINT = '"Bukan saya" hanya untuk absen yang masih berjalan atau selesai kurang dari 12 jam lalu. Hubungi koordinator keamanan.';
  END IF;

  UPDATE attendance
  SET hijack_reported_at = NOW(),
      logout_at = COALESCE(logout_at, NOW())
  WHERE id = v_att.id;

  -- Kunci PIN 24 jam sampai koordinator memeriksa (reset PIN membuka kunci).
  -- Kunci yang sudah lebih lama (dari pengurus) tidak dipendekkan.
  UPDATE guards
  SET failed_pin_attempts = 5,
      pin_locked_at = NOW(),
      pin_locked_until = GREATEST(COALESCE(pin_locked_until, NOW()), NOW() + INTERVAL '24 hours'),
      pin_updated_at = NOW()
  WHERE id = v_guard.id
  RETURNING pin_locked_until INTO v_locked_until;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE(v_guard_name, 'Satpam'),
    'satpam',
    'Sanggah masuk shift (Bukan saya) & kunci PIN 24 jam',
    'attendance',
    v_att.id,
    'Satpam menekan Bukan saya pada notifikasi/layar shift aktif'
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload
  ) VALUES
  (
    v_complex_id,
    'koordinator_keamanan',
    'darurat',
    'PERINGATAN: Sanggahan Shift Satpam',
    format('%s melaporkan "Bukan saya" pada login shift. PIN dikunci 24 jam, mohon cek pos dan reset PIN bila aman.', COALESCE(v_guard_name, 'Satpam')),
    jsonb_build_object(
      'type', 'shift_hijack_reported',
      'attendance_id', v_att.id,
      'guard_id', v_guard.id
    )
  ),
  (
    v_complex_id,
    'ketua',
    'darurat',
    'PERINGATAN: Sanggahan Shift Satpam',
    format('%s melaporkan "Bukan saya" pada login shift. PIN dikunci 24 jam.', COALESCE(v_guard_name, 'Satpam')),
    jsonb_build_object(
      'type', 'shift_hijack_reported',
      'attendance_id', v_att.id,
      'guard_id', v_guard.id
    )
  );

  RETURN jsonb_build_object(
    'ok', TRUE,
    'attendance_id', v_att.id,
    'guard_id', v_guard.id,
    'pin_locked', TRUE,
    'already_reported', FALSE,
    'locked_until', v_locked_until,
    'reported_at', NOW()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.report_unauthorized_shift_checkin(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_unauthorized_shift_checkin(UUID) TO authenticated;

-- Kunci 365 hari lama dari "Bukan saya" dipendekkan menjadi paling lama
-- 24 jam dari sekarang. Kunci lain (salah PIN) paling lama 1 jam, jadi tidak
-- tersentuh.
UPDATE public.guards
SET pin_locked_until = NOW() + INTERVAL '24 hours'
WHERE pin_locked_until > NOW() + INTERVAL '30 days';

INSERT INTO public.schema_migrations (version, description)
VALUES ('0108', 'AB-23: Bukan saya hanya untuk absen < 12 jam, sekali per absen, kunci PIN 24 jam')
ON CONFLICT (version) DO NOTHING;
