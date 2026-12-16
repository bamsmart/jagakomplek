-- Perbaikan: get_my_session_profile() gagal dengan
--   record "v_reg" is not assigned yet (SQLSTATE 55000)
-- untuk pengguna yang sudah login tetapi belum terhubung ke komplek dan
-- belum punya data pengguna (app.current_identity_user_id() = NULL).
-- Pada jalur itu SELECT ... INTO v_reg tidak pernah dijalankan, sehingga
-- membaca v_reg.status dkk. di jsonb_build_object memicu error dan aplikasi
-- menampilkan "Data belum bisa dimuat".
--
-- Perbaikan: isi v_reg dengan baris kosong (semua NULL) di awal, sama
-- seperti v_user. Logika lain tidak berubah.

CREATE OR REPLACE FUNCTION public.get_my_session_profile()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_reg_complex_id UUID;
  v_reg_user_id UUID;
  v_complex RECORD;
  v_user RECORD;
  v_pos RECORD;
  v_reg RECORD;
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

  SELECT NULL::uuid AS id, NULL::text AS full_name, NULL::text AS phone,
         NULL::text AS email, NULL::text AS primary_role,
         NULL::boolean AS is_approved, NULL::boolean AS whatsapp_reminder_enabled
  INTO v_user;

  SELECT NULL::uuid AS id, NULL::uuid AS complex_id, NULL::text AS status,
         NULL::text AS proposed_block, NULL::text AS proposed_number,
         NULL::text AS member_type, NULL::text AS house_status,
         NULL::text AS rejection_note, NULL::boolean AS owner_conflict,
         NULL::text AS complex_name, NULL::text AS join_code
  INTO v_reg;

  IF v_complex_id IS NULL THEN
    v_reg_complex_id := app.current_registration_complex_id();
    v_reg_user_id := app.current_identity_user_id(v_reg_complex_id);
    IF v_reg_user_id IS NOT NULL THEN
      SELECT id, full_name, phone, email, primary_role, is_approved, whatsapp_reminder_enabled
      INTO v_user
      FROM public.users
      WHERE id = v_reg_user_id;

      SELECT rr.id, rr.complex_id, rr.status, rr.proposed_block, rr.proposed_number,
             rr.member_type, rr.house_status, rr.rejection_note, rr.owner_conflict,
             c.name AS complex_name, c.join_code
      INTO v_reg
      FROM public.registration_requests rr
      JOIN public.complexes c ON c.id = rr.complex_id
      WHERE rr.user_id = v_reg_user_id
        AND rr.status IN ('pending', 'rejected')
      ORDER BY CASE rr.status WHEN 'pending' THEN 0 ELSE 1 END, rr.created_at DESC
      LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
      'has_active_complex', FALSE,
      'is_pos_device', FALSE,
      'registration_status', COALESCE(v_reg.status, 'none'),
      'registration_request_id', v_reg.id,
      'registration_complex_id', v_reg.complex_id,
      'registration_complex_name', v_reg.complex_name,
      'registration_join_code', COALESCE(v_reg.join_code, ''),
      'registration_block', v_reg.proposed_block,
      'registration_number', v_reg.proposed_number,
      'registration_member_type', v_reg.member_type,
      'registration_house_status', v_reg.house_status,
      'registration_rejection_note', v_reg.rejection_note,
      'registration_owner_conflict', COALESCE(v_reg.owner_conflict, FALSE),
      'full_name', COALESCE(v_user.full_name, 'Warga'),
      'phone', COALESCE(v_user.phone, ''),
      'email', v_user.email
    );
  END IF;

  SELECT id, name, join_code, is_setup_locked
  INTO v_complex
  FROM public.complexes
  WHERE id = v_complex_id;

  SELECT id, label
  INTO v_pos
  FROM public.pos_devices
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
    FROM public.users
    WHERE id = v_user_id
      AND complex_id = v_complex_id
      AND is_active = TRUE;

    SELECT COALESCE(jsonb_agg(hm.house_id ORDER BY hm.created_at), '[]'::jsonb)
    INTO v_house_ids
    FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.user_id = v_user_id
      AND hm.is_active = TRUE
      AND hm.house_id IS NOT NULL;

    SELECT COALESCE(jsonb_agg(DISTINCT cr.code), '[]'::jsonb)
    INTO v_committee_roles
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_complex_id
      AND ct.user_id = v_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

    SELECT g.id
    INTO v_guard_id
    FROM public.guards g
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
    'registration_status', CASE
      WHEN v_is_pos OR COALESCE(v_user.is_approved, FALSE) THEN 'approved'
      ELSE 'pending'
    END,
    'whatsapp_reminder_enabled', COALESCE(v_user.whatsapp_reminder_enabled, TRUE),
    'house_ids', v_house_ids,
    'committee_roles', v_committee_roles,
    'guard_id', v_guard_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_session_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_session_profile() TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0076', 'Fix get_my_session_profile: record v_reg not assigned for signed-in users without a profile')
ON CONFLICT (version) DO NOTHING;
