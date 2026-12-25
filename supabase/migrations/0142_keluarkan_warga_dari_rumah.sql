-- 0142_keluarkan_warga_dari_rumah.sql
-- Pengurus inti bisa mengeluarkan warga yang pindah atau salah disetujui.
--   * Tagihan, riwayat bayar, dan status rumah tidak berubah.
--   * Orang yang tidak punya rumah lain, jabatan, atau tugas satpam di komplek
--     itu kehilangan akses, melihat alasannya, dan bisa mendaftar lagi.

SET search_path = public, app;

-- Baris "ditolak" yang dibuat saat seseorang dikeluarkan, supaya aplikasi bisa
-- menyebutnya "dikeluarkan" dan bukan "pendaftaran ditolak".
ALTER TABLE public.registration_requests
  ADD COLUMN IF NOT EXISTS is_removal BOOLEAN NOT NULL DEFAULT FALSE;

CREATE OR REPLACE FUNCTION public.remove_house_member(p_house_id UUID, p_user_id UUID, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_me UUID := public.current_app_user_id();
  v_reason TEXT := left(trim(regexp_replace(coalesce(p_reason, ''), '\s+', ' ', 'g')), 200);
  v_house RECORD;
  v_member RECORD;
  v_label TEXT;
  v_keeps_access BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR v_me IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus inti yang bisa mengeluarkan warga.';
  END IF;
  IF p_user_id = v_me THEN
    RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Minta pengurus lain mengeluarkan Anda dari rumah ini.';
  END IF;
  IF length(v_reason) < 5 THEN
    RAISE EXCEPTION 'REASON_REQUIRED' USING HINT = 'Tulis alasannya, paling sedikit 5 huruf.';
  END IF;

  -- Kunci yang sama dengan persetujuan pendaftaran.
  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_complex_id::text));

  SELECT id, block, number, status INTO v_house
  FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rumah tidak ditemukan.';
  END IF;
  v_label := v_house.block || '-' || v_house.number;

  SELECT hm.id, hm.member_type, u.full_name INTO v_member
  FROM public.house_members hm
  JOIN public.users u ON u.id = hm.user_id
  WHERE hm.complex_id = v_complex_id AND hm.house_id = p_house_id
    AND hm.user_id = p_user_id AND hm.is_active
  FOR UPDATE OF hm;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Orang ini sudah tidak tercatat di rumah itu.';
  END IF;

  UPDATE public.house_members SET is_active = FALSE, lease_end = NULL WHERE id = v_member.id;

  v_keeps_access :=
    EXISTS (SELECT 1 FROM public.house_members hm
            WHERE hm.complex_id = v_complex_id AND hm.user_id = p_user_id AND hm.is_active)
    OR EXISTS (SELECT 1 FROM public.committee_terms ct
               WHERE ct.complex_id = v_complex_id AND ct.user_id = p_user_id AND ct.is_active
                 AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date))
    OR EXISTS (SELECT 1 FROM public.guards g
               WHERE g.complex_id = v_complex_id AND g.user_id = p_user_id AND g.is_active);

  IF NOT v_keeps_access THEN
    UPDATE public.users SET is_approved = FALSE WHERE id = p_user_id;
    INSERT INTO public.registration_requests (
      complex_id, user_id, house_id, proposed_block, proposed_number, member_type, house_status,
      status, reviewed_by, reviewed_at, rejection_note, is_removal
    ) VALUES (
      v_complex_id, p_user_id, p_house_id, v_house.block, v_house.number, v_member.member_type,
      CASE WHEN v_house.status = 'rented' OR v_member.member_type = 'tenant' THEN 'rented' ELSE 'occupied' END,
      'rejected', v_me, NOW(), v_reason, TRUE
    );
  END IF;

  PERFORM app.notify_user(
    v_complex_id, p_user_id, 'Anda dikeluarkan dari Rumah ' || v_label,
    format('Alasan pengurus: %s', v_reason),
    jsonb_build_object('type', 'house_member_removed', 'house_id', p_house_id));

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action,
                                 target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_me, 'Pengurus', 'houses',
          format('Keluarkan %s dari rumah %s', coalesce(nullif(trim(v_member.full_name), ''), 'warga'), v_label),
          'house_members', v_member.id,
          jsonb_build_object('member_type', v_member.member_type),
          jsonb_build_object('reason', v_reason, 'keeps_access', v_keeps_access));

  RETURN jsonb_build_object('keeps_access', v_keeps_access);
END;
$$;

REVOKE ALL ON FUNCTION public.remove_house_member(UUID, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.remove_house_member(UUID, UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION app.current_registration_complex_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
  SELECT rr.complex_id
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  LEFT JOIN public.user_active_complex uac
    ON uac.auth_uid = u.auth_uid AND uac.complex_id = rr.complex_id
  WHERE u.auth_uid = app.current_sub()
    AND (rr.status IN ('pending', 'rejected') OR (rr.status = 'approved' AND u.is_approved))
    AND (
      u.is_active = TRUE
      OR (u.is_approved = FALSE AND rr.status IN ('pending', 'rejected'))
    )
  ORDER BY
    (uac.complex_id IS NOT NULL) DESC,
    CASE rr.status WHEN 'pending' THEN 0 WHEN 'rejected' THEN 1 ELSE 2 END,
    rr.created_at DESC
  LIMIT 1;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_onboarding_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_user public.users%ROWTYPE;
  v_req public.registration_requests%ROWTYPE;
  v_complex_name TEXT;
  v_complex_join_code TEXT;
  v_has_house BOOLEAN := FALSE;
  v_missing JSONB := '[]'::jsonb;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_complex_id := COALESCE(public.current_user_complex_id(), app.current_registration_complex_id());
  v_user_id := COALESCE(public.current_app_user_id(), app.current_identity_user_id(v_complex_id));

  IF v_user_id IS NULL THEN
    RETURN jsonb_build_object('registration', NULL, 'profile_completed', FALSE, 'missing', '[]'::jsonb);
  END IF;

  SELECT * INTO v_user FROM public.users WHERE id = v_user_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('registration', NULL, 'profile_completed', FALSE, 'missing', '[]'::jsonb);
  END IF;

  SELECT * INTO v_req
  FROM public.registration_requests
  WHERE user_id = v_user.id
    AND complex_id = v_user.complex_id
    -- Persetujuan lama tidak berlaku lagi setelah orangnya dikeluarkan.
    AND (status IN ('pending', 'rejected') OR (status = 'approved' AND v_user.is_approved))
  ORDER BY CASE status WHEN 'pending' THEN 0 ELSE 1 END, created_at DESC
  LIMIT 1;

  IF v_req.id IS NOT NULL THEN
    SELECT c.name, c.join_code INTO v_complex_name, v_complex_join_code
    FROM public.complexes c
    WHERE c.id = v_req.complex_id;
  END IF;

  v_has_house := EXISTS (
    SELECT 1 FROM public.house_members hm WHERE hm.user_id = v_user.id AND hm.is_active = TRUE
  );

  IF length(trim(coalesce(v_user.full_name, ''))) < 3 THEN
    v_missing := v_missing || '["full_name"]'::jsonb;
  END IF;
  IF coalesce(v_user.phone, '') !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    v_missing := v_missing || '["phone"]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'registration', CASE WHEN v_req.id IS NULL THEN NULL ELSE jsonb_build_object(
      'request_id', v_req.id,
      'status', v_req.status,
      'complex_id', v_req.complex_id,
      'complex_name', v_complex_name,
      'join_code', v_complex_join_code,
      'block', v_req.proposed_block,
      'number', v_req.proposed_number,
      'member_type', v_req.member_type,
      'house_status', v_req.house_status,
      'rejection_note', v_req.rejection_note,
      'removed', v_req.is_removal,
      'owner_conflict', v_req.owner_conflict,
      'submitted_at', v_req.created_at,
      'reviewed_at', v_req.reviewed_at
    ) END,
    'is_approved', v_user.is_approved,
    'has_house', v_has_house,
    'profile_completed', v_user.profile_completed_at IS NOT NULL,
    'missing', v_missing,
    'full_name', v_user.full_name,
    'phone', v_user.phone,
    'email', v_user.email,
    'emergency_contact_name', v_user.emergency_contact_name,
    'emergency_contact_phone', v_user.emergency_contact_phone,
    'pending_phone', v_user.pending_phone,
    'whatsapp_reminder_enabled', v_user.whatsapp_reminder_enabled
  );
END;
$function$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0142', 'Pengurus inti mengeluarkan warga dari rumah')
ON CONFLICT (version) DO NOTHING;
