-- Perbaikan celah dari analisis edge case (Desember 2026):
--   1. set_shift_configs menolak shift yang total 24 jam tetapi tumpang tindih
--      atau berlubang (misalnya 06-14, 06-14, 14-22), dan jam yang bukan angka
--      bulat.
--   2. Ganti nomor WA ketua tidak lagi macet saat komplek belum punya ketua
--      atau sekretaris lain: pemohon boleh menyetujui sendiri hanya jika tidak
--      ada peninjau lain. Antrean tidak menampilkan permintaan sendiri yang
--      memang tidak bisa disetujui sendiri.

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
  v_starts INTEGER[] := ARRAY[]::INTEGER[];
  v_ends INTEGER[] := ARRAY[]::INTEGER[];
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
    IF jsonb_typeof(v_item -> 'start_hour') IS DISTINCT FROM 'number'
       OR jsonb_typeof(v_item -> 'end_hour') IS DISTINCT FROM 'number'
       OR (v_item ->> 'start_hour') !~ '^[0-9]+$' OR (v_item ->> 'end_hour') !~ '^[0-9]+$' THEN
      RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Jam shift harus angka bulat 0 sampai 23.';
    END IF;
    v_start := (v_item ->> 'start_hour')::int;
    v_end := (v_item ->> 'end_hour')::int;
    IF v_code IS NULL OR v_code NOT IN ('pagi', 'siang', 'malam') OR v_code = ANY (v_codes)
       OR v_start IS NULL OR v_end IS NULL
       OR v_start NOT BETWEEN 0 AND 23 OR v_end NOT BETWEEN 0 AND 23 OR v_start = v_end THEN
      RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Periksa jam mulai dan selesai tiap shift.';
    END IF;
    v_codes := v_codes || v_code;
    v_starts := v_starts || v_start;
    v_ends := v_ends || v_end;
    v_total := v_total + CASE WHEN v_end > v_start THEN v_end - v_start ELSE 24 - v_start + v_end END;
  END LOOP;
  IF v_count = 2 AND NOT (v_codes @> ARRAY['pagi', 'malam']) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Dua shift memakai Pagi dan Malam.';
  END IF;
  -- Total 24 jam saja belum cukup (06-14, 06-14, 14-22 juga 24 jam). Tiap
  -- shift harus mulai di jam yang berbeda dan selesai tepat saat shift lain
  -- mulai, sehingga pos terjaga bersambung tanpa celah atau tumpang tindih.
  IF (SELECT count(DISTINCT s) FROM unnest(v_starts) s) <> v_count
     OR NOT (v_starts @> v_ends AND v_ends @> v_starts) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Jam shift harus bersambung: tiap shift selesai saat shift berikutnya mulai.';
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

-- Ada ketua/sekretaris aktif lain selain pengguna ini di komplek tersebut?
CREATE OR REPLACE FUNCTION app.has_other_phone_reviewer(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    JOIN users u ON u.id = ct.user_id AND u.is_active
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id <> p_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
      AND cr.code IN ('ketua', 'sekretaris')
  );
$$;

REVOKE ALL ON FUNCTION app.has_other_phone_reviewer(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION review_phone_change(p_user_id UUID, p_approve BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user users%ROWTYPE;
  v_me UUID := current_app_user_id();
BEGIN
  SELECT * INTO v_user FROM users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR v_user.pending_phone IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_user.complex_id, ARRAY['ketua', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_user.id = v_me AND app.has_other_phone_reviewer(v_user.complex_id, v_me) THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Nomor Anda sendiri harus disetujui pengurus lain.';
  END IF;
  UPDATE users SET
    phone = CASE WHEN p_approve THEN pending_phone ELSE phone END,
    pending_phone = NULL,
    pending_phone_requested_at = NULL
  WHERE id = v_user.id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_user.complex_id, v_me, 'Pengurus', 'residents',
          CASE WHEN p_approve THEN 'Setujui ganti nomor WA' ELSE 'Tolak ganti nomor WA' END,
          'users', v_user.id,
          jsonb_build_object('self', v_user.id = v_me));
END;
$$;

CREATE OR REPLACE FUNCTION list_phone_change_requests()
RETURNS TABLE (
  user_id UUID,
  full_name TEXT,
  house_label TEXT,
  current_phone TEXT,
  pending_phone TEXT,
  requested_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_me UUID := current_app_user_id();
  v_can_self BOOLEAN;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau sekretaris yang bisa melihat permintaan ganti nomor.';
  END IF;
  v_can_self := NOT app.has_other_phone_reviewer(v_complex_id, v_me);
  RETURN QUERY
  SELECT u.id, u.full_name,
         (SELECT h.block || '-' || h.number
            FROM house_members hm JOIN houses h ON h.id = hm.house_id
           WHERE hm.user_id = u.id AND hm.is_active
           ORDER BY hm.created_at LIMIT 1),
         u.phone, u.pending_phone, u.pending_phone_requested_at
  FROM users u
  WHERE u.complex_id = v_complex_id AND u.pending_phone IS NOT NULL AND u.is_active
    AND (u.id <> v_me OR v_can_self)
  ORDER BY u.pending_phone_requested_at NULLS LAST;
END;
$$;

REVOKE ALL ON FUNCTION set_shift_configs(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION review_phone_change(UUID, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION list_phone_change_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_shift_configs(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION review_phone_change(UUID, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION list_phone_change_requests() TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0025', 'Shift wajib bersambung; ganti nomor WA ketua tidak macet saat tanpa peninjau lain')
ON CONFLICT (version) DO NOTHING;
