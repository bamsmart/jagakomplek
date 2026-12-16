-- 0117_perbaiki_status_onboarding_tanpa_pengajuan.sql
-- get_my_onboarding_state (dipakai aplikasi setiap kali memuat data komplek)
-- gagal dengan galat 'record "v_complex" is not assigned yet' untuk akun yang
-- tidak punya pengajuan pendaftaran, misalnya ketua yang membuat komplek atau
-- warga dan satpam yang ditambahkan langsung oleh pengurus.
--
-- Penyebabnya variabel RECORD v_complex hanya diisi bila ada pengajuan, tetapi
-- tetap dibaca di bagian akhir. Aplikasi lama menelan galat ini; aplikasi
-- v1.0.0-beta.2 menganggapnya fatal sehingga layar "Data belum bisa dimuat"
-- muncul. Nama dan kode komplek sekarang disimpan di variabel teks biasa.
-- Isi jawaban tidak berubah.

CREATE OR REPLACE FUNCTION public.get_my_onboarding_state()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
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
    AND status IN ('pending', 'rejected', 'approved')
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
$$;

REVOKE ALL ON FUNCTION public.get_my_onboarding_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_onboarding_state() TO authenticated;
