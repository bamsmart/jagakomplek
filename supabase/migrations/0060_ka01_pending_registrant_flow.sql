-- Migration 0060 (KA-01):
-- Pulihkan alur warga menunggu persetujuan & warga yang ditolak (regresi K-01 di 0050).
--   1. Tambah app.current_identity_user_id() & app.current_registration_complex_id()
--      tanpa melonggarkan current_user_complex_id() / current_app_user_id().
--   2. Perluas status registration_requests dengan 'cancelled' + RPC cancel_my_registration.
--   3. Perbarui submit_registration_v2, resubmit_registration, get_my_onboarding_state,
--      upsert_push_token, approve_registration, my_complexes, dan get_my_session_profile.

-- ---------------------------------------------------------------------------
-- 1. Perluas status registration_requests -> tambah 'cancelled'
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.registration_requests'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%status%'
  LOOP
    EXECUTE format('ALTER TABLE public.registration_requests DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.registration_requests
  ADD CONSTRAINT registration_requests_status_check
  CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled'));

-- ---------------------------------------------------------------------------
-- 2. Helper identitas pendaftaran (hanya untuk konteks pendaftaran/onboarding)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.current_registration_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT rr.complex_id
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  LEFT JOIN public.user_active_complex uac
    ON uac.auth_uid = u.auth_uid AND uac.complex_id = rr.complex_id
  WHERE u.auth_uid = app.current_sub()
    AND rr.status IN ('pending', 'rejected', 'approved')
    AND (
      u.is_active = TRUE
      OR (u.is_approved = FALSE AND rr.status IN ('pending', 'rejected'))
    )
  ORDER BY
    (uac.complex_id IS NOT NULL) DESC,
    CASE rr.status WHEN 'pending' THEN 0 WHEN 'rejected' THEN 1 ELSE 2 END,
    rr.created_at DESC
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION app.current_registration_complex_id() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.current_registration_complex_id() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION app.current_identity_user_id(p_complex_id UUID DEFAULT NULL)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT COALESCE(
    CASE
      WHEN p_complex_id IS NULL THEN public.current_app_user_id()
      ELSE (
        SELECT u.id FROM public.users u
        WHERE u.auth_uid = app.current_sub()
          AND u.complex_id = p_complex_id
          AND u.is_active = TRUE
          AND u.is_approved = TRUE
        LIMIT 1
      )
    END,
    (
      SELECT u.id
      FROM public.users u
      LEFT JOIN public.user_active_complex uac
        ON uac.auth_uid = u.auth_uid AND uac.complex_id = u.complex_id
      WHERE u.auth_uid = app.current_sub()
        AND (p_complex_id IS NULL OR u.complex_id = p_complex_id)
        AND (
          u.is_active = TRUE
          OR (
            u.is_approved = FALSE
            AND EXISTS (
              SELECT 1 FROM public.registration_requests rr
              WHERE rr.user_id = u.id
                AND rr.status IN ('pending', 'rejected')
            )
          )
        )
      ORDER BY
        (uac.complex_id IS NOT NULL) DESC,
        u.is_approved DESC,
        u.is_active DESC,
        u.created_at DESC
      LIMIT 1
    )
  );
$$;

REVOKE ALL ON FUNCTION app.current_identity_user_id(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.current_identity_user_id(UUID) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.current_pending_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT app.current_identity_user_id(NULL);
$$;

REVOKE ALL ON FUNCTION public.current_pending_user_id() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_pending_user_id() TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. my_complexes: hanya komplek yang sudah disetujui & aktif
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.my_complexes()
RETURNS TABLE (complex_id UUID, complex_name TEXT, is_active_choice BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT c.id, c.name, c.id = public.current_user_complex_id()
  FROM public.users u
  JOIN public.complexes c ON c.id = u.complex_id
  WHERE u.auth_uid = app.current_sub()
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
  ORDER BY c.name;
$$;

REVOKE ALL ON FUNCTION public.my_complexes() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_complexes() TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. submit_registration_v2, resubmit_registration, cancel_my_registration
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.submit_registration_v2(
  p_join_code TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT,
  p_house_status TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_email TEXT := app.current_email();
  v_complex_id UUID;
  v_user_id UUID;
  v_user_approved BOOLEAN;
  v_house_id UUID;
  v_request_id UUID;
  v_existing_req RECORD;
  v_other_req RECORD;
  v_conflict BOOLEAN := FALSE;
  v_name TEXT := trim(coalesce(p_full_name, ''));
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_raw_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_norm_block TEXT := app.normalize_house_block(p_block);
  v_norm_number TEXT := app.normalize_house_number(p_number);
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT id INTO v_complex_id
  FROM public.complexes
  WHERE join_code = upper(trim(coalesce(p_join_code, '')));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF length(v_name) < 3 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Isi nama lengkap.';
  END IF;
  IF v_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_norm_block = '' OR v_norm_number = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF p_member_type NOT IN ('owner', 'tenant', 'family') THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Pilih status Anda di rumah.';
  END IF;
  IF p_house_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Pilih apakah rumah dihuni pemilik atau disewa.';
  END IF;
  IF p_member_type = 'tenant' AND p_house_status <> 'rented' THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Penyewa berarti rumahnya disewa.';
  END IF;

  SELECT id, is_approved INTO v_user_id, v_user_approved
  FROM public.users
  WHERE complex_id = v_complex_id AND auth_uid = v_sub;

  -- Idempoten: jika sudah ada pendaftaran pending milik identitas yang sama di komplek yang sama,
  -- kembalikan pendaftaran tersebut, jangan error.
  IF v_user_id IS NOT NULL THEN
    SELECT id, owner_conflict INTO v_existing_req
    FROM public.registration_requests
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND status = 'pending'
    ORDER BY created_at DESC
    LIMIT 1;
    IF FOUND THEN
      IF NOT COALESCE(v_user_approved, FALSE) THEN
        UPDATE public.users SET is_active = TRUE WHERE id = v_user_id;
      END IF;
      INSERT INTO public.user_active_complex (auth_uid, complex_id)
      VALUES (v_sub, v_complex_id)
      ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();
      RETURN jsonb_build_object(
        'request_id', v_existing_req.id,
        'owner_conflict', v_existing_req.owner_conflict,
        'already_pending', TRUE
      );
    END IF;
  END IF;

  -- Jika masih ada pendaftaran pending di komplek lain, minta user membatalkan dulu.
  SELECT rr.id, c.name AS complex_name INTO v_other_req
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  JOIN public.complexes c ON c.id = rr.complex_id
  WHERE u.auth_uid = v_sub
    AND rr.complex_id <> v_complex_id
    AND rr.status = 'pending'
  ORDER BY rr.created_at DESC
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'OTHER_REGISTRATION_PENDING'
      USING HINT = format(
        'Anda masih memiliki pendaftaran menunggu di %s. Batalkan pendaftaran tersebut terlebih dahulu.',
        v_other_req.complex_name
      );
  END IF;

  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved, is_active)
    VALUES (v_user_id, v_complex_id, v_sub, v_name, v_phone, v_email, 'warga', FALSE, TRUE);
  ELSIF NOT v_user_approved THEN
    UPDATE public.users
    SET full_name = v_name,
        phone = v_phone,
        email = coalesce(v_email, email),
        is_active = TRUE
    WHERE id = v_user_id;
  END IF;

  SELECT id INTO v_house_id
  FROM public.houses
  WHERE complex_id = v_complex_id
    AND merged_into_house_id IS NULL
    AND app.normalize_house_block(block) = v_norm_block
    AND app.normalize_house_number(number) = v_norm_number
  LIMIT 1;

  IF p_member_type = 'owner' AND v_house_id IS NOT NULL THEN
    v_conflict := EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = v_house_id
        AND hm.member_type = 'owner'
        AND hm.is_active = TRUE
        AND hm.user_id <> v_user_id
    );
  END IF;

  INSERT INTO public.registration_requests (
    complex_id, user_id, house_id, proposed_block, proposed_number, member_type,
    email, house_status, owner_conflict
  )
  VALUES (
    v_complex_id, v_user_id, v_house_id, v_raw_block, v_norm_number, p_member_type,
    v_email, p_house_status, v_conflict
  )
  RETURNING id INTO v_request_id;

  INSERT INTO public.user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
  VALUES (
    v_complex_id, 'ketua', 'umum', 'Pendaftaran warga baru',
    format('%s mendaftar untuk rumah %s-%s.', v_name, v_raw_block, v_norm_number),
    jsonb_build_object('type', 'registration_submitted', 'request_id', v_request_id)
  );

  RETURN jsonb_build_object('request_id', v_request_id, 'owner_conflict', v_conflict);
END;
$$;

CREATE OR REPLACE FUNCTION public.resubmit_registration(
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT,
  p_house_status TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID;
  v_join_code TEXT;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  v_complex_id := COALESCE(public.current_user_complex_id(), app.current_registration_complex_id());
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Komplek tidak ditemukan. Masukkan kode komplek lagi.';
  END IF;
  SELECT c.join_code INTO v_join_code
  FROM public.complexes c WHERE c.id = v_complex_id;
  IF v_join_code IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Komplek tidak ditemukan. Masukkan kode komplek lagi.';
  END IF;
  RETURN public.submit_registration_v2(
    v_join_code, p_full_name, p_phone, p_block, p_number, p_member_type, p_house_status
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_my_registration(p_registration_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_req RECORD;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT rr.id, rr.complex_id, rr.user_id, rr.status, u.is_approved
  INTO v_req
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  WHERE rr.id = p_registration_id
    AND u.auth_uid = v_sub
  FOR UPDATE OF rr;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Pengajuan pendaftaran tidak ditemukan.';
  END IF;

  IF v_req.status NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'CANNOT_CANCEL' USING HINT = 'Pendaftaran yang sudah diproses tidak bisa dibatalkan.';
  END IF;

  UPDATE public.registration_requests
  SET status = 'cancelled'
  WHERE id = v_req.id;

  IF NOT COALESCE(v_req.is_approved, FALSE) THEN
    DELETE FROM public.user_active_complex
    WHERE auth_uid = v_sub
      AND complex_id = v_req.complex_id;
  END IF;

  RETURN jsonb_build_object(
    'request_id', v_req.id,
    'status', 'cancelled'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_my_registration(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_registration(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. approve_registration: jangan nonaktifkan akun saat ditolak + notifikasi
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.approve_registration(
  p_request_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_norm_block TEXT;
  v_norm_number TEXT;
  v_label TEXT;
  v_note TEXT;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT * INTO v_req FROM public.registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = public.current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
  v_label := v_req.proposed_block || '-' || v_req.proposed_number;

  IF NOT p_approve THEN
    v_note := COALESCE(nullif(trim(coalesce(p_note, '')), ''), 'Ditolak pengurus');
    UPDATE public.registration_requests
    SET status = 'rejected',
        reviewed_by = public.current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = v_note
    WHERE id = v_req.id;

    -- KA-01: biarkan users.is_active tetap TRUE agar warga bisa membaca alasan & mengajukan ulang,
    -- sementara is_approved tetap FALSE sehingga tidak bisa mengakses data komplek.
    UPDATE public.users
    SET is_active = TRUE
    WHERE id = v_req.user_id AND is_approved = FALSE;

    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah ditolak',
      format('Rumah %s: %s', v_label, v_note),
      jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id)
    );
    RETURN NULL;
  END IF;

  v_norm_block := app.normalize_house_block(v_req.proposed_block);
  v_norm_number := app.normalize_house_number(v_req.proposed_number);
  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM public.houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM public.houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (
      v_req.complex_id,
      upper(trim(v_req.proposed_block)),
      v_norm_number,
      upper(trim(v_req.proposed_block)),
      v_code,
      CASE
        WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
        ELSE 'occupied'
      END
    )
    RETURNING id INTO v_house_id;
  ELSE
    UPDATE public.houses
    SET status = CASE
      WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
      WHEN status = 'vacant' OR coalesce(v_req.house_status, '') = 'occupied' THEN 'occupied'
      ELSE status
    END
    WHERE id = v_house_id AND status IN ('vacant', 'occupied', 'rented');
  END IF;

  INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, public.current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE public.users SET is_approved = TRUE, is_active = TRUE WHERE id = v_req.user_id;

  UPDATE public.registration_requests
  SET status = 'approved',
      house_id = v_house_id,
      reviewed_by = public.current_app_user_id(),
      reviewed_at = NOW()
  WHERE id = v_req.id;

  PERFORM public.issue_house_bills_for_month(v_house_id, v_month);

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah disetujui',
    format('Rumah %s sudah aktif. Buka aplikasi untuk melihat tagihan bulan ini.', v_label),
    jsonb_build_object('type', 'registration_approved', 'request_id', v_req.id, 'house_id', v_house_id)
  );

  RETURN v_house_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. get_my_onboarding_state, upsert_push_token, get_my_session_profile
-- ---------------------------------------------------------------------------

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
  v_complex RECORD;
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
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_req.id IS NOT NULL THEN
    SELECT id, name, join_code INTO v_complex
    FROM public.complexes
    WHERE id = v_req.complex_id;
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
      'complex_name', v_complex.name,
      'join_code', v_complex.join_code,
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

CREATE OR REPLACE FUNCTION public.upsert_push_token(p_token TEXT, p_platform TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := COALESCE(public.current_user_complex_id(), app.current_registration_complex_id());
  v_user_id UUID := COALESCE(public.current_app_user_id(), app.current_identity_user_id(v_complex_id));
BEGIN
  IF v_sub IS NULL OR v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  INSERT INTO public.push_tokens (complex_id, user_id, auth_sub, token, platform, last_seen_at)
  VALUES (v_complex_id, v_user_id, v_sub, trim(p_token), p_platform, NOW())
  ON CONFLICT (token)
  DO UPDATE SET
    complex_id = EXCLUDED.complex_id,
    user_id = EXCLUDED.user_id,
    auth_sub = EXCLUDED.auth_sub,
    platform = EXCLUDED.platform,
    last_seen_at = NOW();
END;
$$;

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

REVOKE ALL ON FUNCTION public.submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_my_onboarding_state() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.upsert_push_token(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_my_session_profile() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_onboarding_state() TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_push_token(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_session_profile() TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0060', 'KA-01: Restore pending & rejected resident onboarding flow without relaxing complex data isolation')
ON CONFLICT (version) DO NOTHING;
