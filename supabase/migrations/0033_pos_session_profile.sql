-- 0033: HP pos bisa memuat komplek (daftar nama satpam).
--
-- get_my_session_profile() (0013) membaca v_user.* padahal untuk HP pos
-- (sesi anonim tanpa baris users) record itu tidak pernah diisi. PL/pgSQL
-- lalu gagal dengan 'record "v_user" is not assigned yet', sehingga HP pos
-- yang sudah dipasangkan tidak pernah memuat data komplek dan layar Masuk
-- shift tidak menampilkan nama satpam.

CREATE OR REPLACE FUNCTION get_my_session_profile()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_complex RECORD;
  v_user RECORD;
  v_pos RECORD;
  v_house_ids JSONB := '[]'::jsonb;
  v_committee_roles JSONB := '[]'::jsonb;
  v_guard_id UUID;
  v_is_pos BOOLEAN := FALSE;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Sesi login tidak ditemukan.';
  END IF;

  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  -- HP pos tidak punya baris users: isi v_user dengan NULL supaya
  -- v_user.full_name dkk. bisa dibaca (sebelumnya error 'record "v_user" is
  -- not assigned yet', HP pos tidak pernah memuat daftar satpam).
  SELECT NULL::uuid AS id, NULL::text AS full_name, NULL::text AS phone,
         NULL::text AS email, NULL::text AS primary_role,
         NULL::boolean AS is_approved, NULL::boolean AS whatsapp_reminder_enabled
  INTO v_user;

  IF v_complex_id IS NULL THEN
    RETURN jsonb_build_object(
      'has_active_complex', FALSE,
      'is_pos_device', FALSE
    );
  END IF;

  SELECT id, name, join_code, is_setup_locked
  INTO v_complex
  FROM complexes
  WHERE id = v_complex_id;

  SELECT id, label
  INTO v_pos
  FROM pos_devices
  WHERE firebase_anon_sub = v_sub
    AND complex_id = v_complex_id
    AND is_active = TRUE
  LIMIT 1;

  IF FOUND THEN
    v_is_pos := TRUE;
  END IF;

  IF v_user_id IS NOT NULL THEN
    SELECT id, full_name, phone, email, primary_role, is_approved, whatsapp_reminder_enabled
    INTO v_user
    FROM users
    WHERE id = v_user_id
      AND complex_id = v_complex_id
      AND is_active = TRUE;

    SELECT COALESCE(jsonb_agg(hm.house_id ORDER BY hm.created_at), '[]'::jsonb)
    INTO v_house_ids
    FROM house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.user_id = v_user_id
      AND hm.is_active = TRUE
      AND hm.house_id IS NOT NULL;

    SELECT COALESCE(jsonb_agg(DISTINCT cr.code), '[]'::jsonb)
    INTO v_committee_roles
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_complex_id
      AND ct.user_id = v_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

    SELECT g.id
    INTO v_guard_id
    FROM guards g
    WHERE g.complex_id = v_complex_id
      AND g.user_id = v_user_id
      AND g.is_active = TRUE
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'has_active_complex', TRUE,
    'complex_id', v_complex.id,
    'complex_name', v_complex.name,
    'join_code', COALESCE(v_complex.join_code, ''),
    'is_setup_locked', COALESCE(v_complex.is_setup_locked, FALSE),
    'is_pos_device', v_is_pos,
    'pos_label', v_pos.label,
    'user_id', v_user.id,
    'full_name', COALESCE(v_user.full_name, v_pos.label, 'Warga'),
    'phone', COALESCE(v_user.phone, ''),
    'email', v_user.email,
    'primary_role', COALESCE(v_user.primary_role, CASE WHEN v_is_pos THEN 'satpam' ELSE 'warga' END),
    'is_approved', COALESCE(v_user.is_approved, v_is_pos),
    'whatsapp_reminder_enabled', COALESCE(v_user.whatsapp_reminder_enabled, TRUE),
    'house_ids', v_house_ids,
    'committee_roles', v_committee_roles,
    'guard_id', v_guard_id
  );
END;
$$;

REVOKE ALL ON FUNCTION get_my_session_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_my_session_profile() TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0033', 'HP pos: get_my_session_profile tanpa baris users')
ON CONFLICT (version) DO NOTHING;
