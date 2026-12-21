-- 0128: Ubah, nonaktifkan, aktifkan lagi, dan hapus satpam tersimpan di server.
--
-- Sebelumnya tombol "Ubah" dan "Hapus/Nonaktifkan" di daftar satpam hanya
-- mengubah data di HP pengurus. Setelah data dimuat ulang, satpam yang sudah
-- dinonaktifkan aktif lagi dan tetap bisa masuk shift. RPC di bawah ini
-- menyimpan perubahan itu di server:
--   - update_guard_profile: nama, nomor HP, jenis HP, jenis satpam, dan
--     (opsional) gaji lewat set_guard_rate. Pindah ke HP pribadi membuat
--     link undangan baru bila belum ada.
--   - set_guard_active: nonaktifkan (end_date hari ini, undangan yang belum
--     dipakai dicabut, jadwal mulai besok dikosongkan supaya pengurus memilih
--     pengganti) atau aktifkan lagi.
--   - delete_guard: hapus permanen hanya bila satpam belum punya jadwal
--     terbit, absensi, atau riwayat lain. Kalau ada, GUARD_HAS_HISTORY.
-- Semua hanya untuk pengurus pengelola (app.is_executive_committee) dan
-- tercatat di audit_logs.

CREATE OR REPLACE FUNCTION public.update_guard_profile(
  p_guard_id UUID,
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent',
  p_base_salary_idr BIGINT DEFAULT NULL,
  p_reserve_shift_rate_idr BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard guards%ROWTYPE;
  v_old_name TEXT;
  v_old_phone TEXT;
  v_name TEXT := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_invite TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT coalesce(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengubah data satpam.';
  END IF;
  IF length(v_name) < 3 OR length(v_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_NAME'
      USING HINT = 'Nama satpam 3 sampai 80 huruf.';
  END IF;
  IF p_phone_mode NOT IN ('post_shared', 'personal')
     OR p_guard_type NOT IN ('permanent', 'reserve') THEN
    RAISE EXCEPTION 'INVALID_INPUT';
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;

  IF length(v_phone) >= 9 AND EXISTS (
    SELECT 1 FROM guards g JOIN users u ON u.id = g.user_id
    WHERE g.complex_id = v_complex_id
      AND g.id <> p_guard_id
      AND g.is_active
      AND regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g') = v_phone
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PHONE'
      USING HINT = 'Nomor HP ini sudah dipakai satpam lain.';
  END IF;

  SELECT full_name, phone INTO v_old_name, v_old_phone
  FROM users WHERE id = v_guard.user_id;

  UPDATE users
  SET full_name = v_name, phone = coalesce(p_phone, '')
  WHERE id = v_guard.user_id;

  UPDATE guards
  SET phone_mode = p_phone_mode, guard_type = p_guard_type
  WHERE id = p_guard_id;

  -- Pindah ke HP pribadi: satpam butuh link undangan untuk masuk.
  IF p_phone_mode = 'personal' AND v_guard.phone_mode <> 'personal' AND NOT EXISTS (
    SELECT 1 FROM complex_invites ci
    WHERE ci.guard_id = p_guard_id AND ci.kind = 'satpam'
      AND ci.used_at IS NULL AND ci.revoked_at IS NULL
      AND (ci.expires_at IS NULL OR ci.expires_at > NOW())
  ) THEN
    v_invite := public.renew_guard_invite(p_guard_id);
  END IF;

  IF p_base_salary_idr IS NOT NULL OR p_reserve_shift_rate_idr IS NOT NULL THEN
    PERFORM public.set_guard_rate(
      p_guard_id,
      coalesce(p_base_salary_idr, 0),
      coalesce(p_reserve_shift_rate_idr, 0));
  END IF;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id,
    action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id),
    'satpam', 'guards', p_guard_id,
    'Ubah data satpam ' || v_name,
    jsonb_build_object('nama', v_old_name, 'hp', v_old_phone,
                       'jenis', v_guard.guard_type, 'mode_hp', v_guard.phone_mode),
    jsonb_build_object('nama', v_name, 'hp', coalesce(p_phone, ''),
                       'jenis', p_guard_type, 'mode_hp', p_phone_mode)
  );

  RETURN jsonb_build_object('guard_id', p_guard_id, 'invite_code', v_invite);
END;
$$;

REVOKE ALL ON FUNCTION public.update_guard_profile(UUID, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_guard_profile(UUID, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.set_guard_active(
  p_guard_id UUID,
  p_active BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard guards%ROWTYPE;
  v_name TEXT;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_released INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT coalesce(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa menonaktifkan atau mengaktifkan satpam.';
  END IF;
  IF p_active IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT';
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;
  SELECT full_name INTO v_name FROM users WHERE id = v_guard.user_id;

  IF v_guard.is_active = p_active THEN
    RETURN jsonb_build_object('guard_id', p_guard_id, 'is_active', p_active,
                              'changed', FALSE, 'released_shifts', 0);
  END IF;

  IF p_active THEN
    UPDATE guards SET is_active = TRUE, end_date = NULL WHERE id = p_guard_id;
  ELSE
    UPDATE guards SET is_active = FALSE, end_date = v_today WHERE id = p_guard_id;
    -- Link undangan yang belum dipakai tidak boleh lagi membuka akses.
    UPDATE complex_invites
    SET revoked_at = NOW(), updated_at = NOW()
    WHERE guard_id = p_guard_id AND kind = 'satpam'
      AND used_at IS NULL AND revoked_at IS NULL;
    -- Jadwal mulai besok dikosongkan supaya pengurus menunjuk pengganti.
    UPDATE shift_assignments
    SET guard_id = NULL, updated_by = v_user_id, updated_at = NOW()
    WHERE complex_id = v_complex_id AND guard_id = p_guard_id
      AND shift_date > v_today;
    GET DIAGNOSTICS v_released = ROW_COUNT;
  END IF;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id,
    action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id),
    'satpam', 'guards', p_guard_id,
    CASE WHEN p_active THEN 'Aktifkan kembali satpam ' ELSE 'Nonaktifkan satpam ' END
      || coalesce(v_name, ''),
    jsonb_build_object('aktif', v_guard.is_active),
    jsonb_build_object('aktif', p_active, 'jadwal_dikosongkan', v_released)
  );

  RETURN jsonb_build_object('guard_id', p_guard_id, 'is_active', p_active,
                            'changed', TRUE, 'released_shifts', v_released);
END;
$$;

REVOKE ALL ON FUNCTION public.set_guard_active(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_guard_active(UUID, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_guard(p_guard_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard guards%ROWTYPE;
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT coalesce(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa menghapus satpam.';
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;
  SELECT full_name INTO v_name FROM users WHERE id = v_guard.user_id;

  IF EXISTS (SELECT 1 FROM attendance WHERE guard_id = p_guard_id)
     OR EXISTS (SELECT 1 FROM shift_assignments
                WHERE guard_id = p_guard_id AND is_published) THEN
    RAISE EXCEPTION 'GUARD_HAS_HISTORY'
      USING HINT = 'Satpam ini punya jadwal atau riwayat tugas. Nonaktifkan saja supaya riwayatnya tetap tersimpan.';
  END IF;

  -- Jadwal draf yang belum terbit boleh dikosongkan.
  UPDATE shift_assignments SET guard_id = NULL, updated_by = v_user_id, updated_at = NOW()
  WHERE guard_id = p_guard_id AND NOT is_published;

  BEGIN
    DELETE FROM guards WHERE id = p_guard_id;
    DELETE FROM users WHERE id = v_guard.user_id
      AND NOT EXISTS (SELECT 1 FROM guards WHERE user_id = v_guard.user_id);
  EXCEPTION WHEN foreign_key_violation THEN
    RAISE EXCEPTION 'GUARD_HAS_HISTORY'
      USING HINT = 'Satpam ini punya jadwal atau riwayat tugas. Nonaktifkan saja supaya riwayatnya tetap tersimpan.';
  END;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id,
    action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id),
    'satpam', 'guards', p_guard_id,
    'Hapus satpam ' || coalesce(v_name, ''),
    jsonb_build_object('nama', v_name),
    jsonb_build_object('status', 'dihapus')
  );

  RETURN jsonb_build_object('guard_id', p_guard_id, 'deleted', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.delete_guard(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_guard(UUID) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0128', 'Ubah, nonaktifkan, aktifkan lagi, dan hapus satpam di server')
ON CONFLICT (version) DO NOTHING;
