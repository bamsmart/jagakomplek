-- 0121_undangan_pengurus_bawa_nomor_hp.sql
-- Undangan pengurus sudah membawa nomor WhatsApp dari pengundang (target_phone),
-- sehingga penerima undangan tidak perlu mengisinya ulang saat menerima link.
--   * app._preview_invite_impl mengembalikan target_phone untuk undangan
--     pengurus yang masih aktif.
--   * accept_committee_invite_v2 memakai v_invite.target_phone bila p_phone
--     dikirim kosong oleh aplikasi.

CREATE OR REPLACE FUNCTION app._preview_invite_impl(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_code TEXT := app.normalize_invite_code(p_code);
  v_invite RECORD;
  v_complex RECORD;
  v_status TEXT;
  v_failures INTEGER;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan Google dulu.';
  END IF;

  SELECT count(*) INTO v_failures
  FROM invite_preview_attempts
  WHERE auth_sub = v_sub AND attempted_at > NOW() - INTERVAL '1 hour';
  IF v_failures >= 10 THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;

  IF length(v_code) >= 4 THEN
    SELECT ci.*, c.name AS complex_name,
           inviter.full_name AS inviter_name,
           gu.full_name AS guard_name
    INTO v_invite
    FROM complex_invites ci
    JOIN complexes c ON c.id = ci.complex_id
    LEFT JOIN users inviter ON inviter.id = ci.created_by
    LEFT JOIN guards g ON g.id = ci.guard_id
    LEFT JOIN users gu ON gu.id = g.user_id
    WHERE ci.code = v_code;

    IF FOUND THEN
      v_status := CASE
        WHEN v_invite.revoked_at IS NOT NULL THEN 'revoked'
        WHEN v_invite.used_at IS NOT NULL THEN 'used'
        WHEN v_invite.expires_at < NOW() THEN 'expired'
        ELSE 'active'
      END;
      IF v_status <> 'active' THEN
        -- Undangan yang tidak berlaku tidak menampilkan data komplek.
        RETURN jsonb_build_object('status', v_status, 'kind', v_invite.kind, 'code', v_code);
      END IF;
      RETURN jsonb_build_object(
        'status', 'active',
        'kind', v_invite.kind,
        'code', v_code,
        'complex_name', v_invite.complex_name,
        'role_code', v_invite.committee_role_code,
        'guard_name', v_invite.guard_name,
        'inviter_name', coalesce(v_invite.inviter_name, 'Pengurus'),
        'target_phone', CASE WHEN v_invite.kind = 'pengurus' THEN v_invite.target_phone END,
        'expires_at', v_invite.expires_at
      );
    END IF;

    SELECT id, name INTO v_complex FROM complexes WHERE join_code = v_code;
    IF FOUND THEN
      RETURN jsonb_build_object(
        'status', 'active',
        'kind', 'warga',
        'code', v_code,
        'complex_name', v_complex.name
      );
    END IF;
  END IF;

  INSERT INTO invite_preview_attempts (auth_sub) VALUES (v_sub);
  RETURN jsonb_build_object('status', 'not_found', 'code', v_code);
END;
$$;
REVOKE ALL ON FUNCTION app._preview_invite_impl(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.accept_committee_invite_v2(
  p_code TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_house_block TEXT,
  p_house_number TEXT,
  p_house_status TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
#variable_conflict use_column
DECLARE
  v_sub TEXT := app.current_sub();
  v_ip TEXT := app.client_ip();
  v_invite complex_invites%ROWTYPE;
  v_req committee_join_requests%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_house_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT;
  v_user_id UUID;
  v_has_house BOOLEAN;
  v_role_label TEXT;
  v_request_id UUID;
  v_house RECORD;
  v_holder RECORD;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google untuk menerima undangan pengurus.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  PERFORM app.check_rate_limit('accept_invite:' || v_sub, 10, INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('accept_invite_ip:' || v_ip, 30, INTERVAL '1 hour');
  END IF;

  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'pengurus'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND' USING HINT = 'Kode undangan tidak ditemukan. Periksa lagi link-nya.';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_REVOKED' USING HINT = 'Link ini sudah dibatalkan. Minta link baru ke pengurus.';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    PERFORM app.expire_committee_join_requests(v_invite.complex_id);
    SELECT * INTO v_req FROM committee_join_requests
    WHERE invite_id = v_invite.id AND auth_uid = v_sub;
    IF FOUND AND v_req.status = 'menunggu' THEN
      RETURN jsonb_build_object('status', 'pending_approval', 'request_id', v_req.id,
                                'complex_id', v_invite.complex_id,
                                'role_code', v_invite.committee_role_code);
    END IF;
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke pengurus.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED'
      USING HINT = 'Link ini sudah lewat 10 menit. Minta pengurus mengirim link baru.';
  END IF;

  v_phone := regexp_replace(
    coalesce(nullif(trim(coalesce(p_phone, '')), ''), v_invite.target_phone, ''),
    '[^0-9+]', '', 'g'
  );

  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama lengkap Anda.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 9 THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_invite.complex_id AND auth_uid = v_sub;
  IF v_user_id IS NOT NULL AND v_user_id = v_invite.created_by THEN
    RAISE EXCEPTION 'INVALID_TARGET' USING HINT = 'Link ini untuk orang lain, bukan untuk Anda sendiri.';
  END IF;
  v_has_house := v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM house_members hm
    WHERE hm.user_id = v_user_id AND hm.complex_id = v_invite.complex_id AND hm.is_active = TRUE
  );
  IF NOT v_has_house THEN
    IF v_block = '' OR v_number = '' THEN
      RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah Anda di komplek ini.';
    END IF;
    IF p_house_status NOT IN ('occupied', 'rented') THEN
      RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih dihuni sendiri atau disewa.';
    END IF;
  END IF;
  IF v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.user_id = v_user_id AND cr.complex_id = v_invite.complex_id
      AND cr.code = v_invite.committee_role_code AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
  ) THEN
    RAISE EXCEPTION 'ALREADY_MEMBER' USING HINT = 'Anda sudah memegang jabatan ini di komplek tersebut.';
  END IF;

  -- Satu rumah satu pengurus. Link belum terpakai bila ditolak di sini, jadi
  -- pembuka link bisa memperbaiki alamat selama link masih berlaku.
  IF v_has_house THEN
    FOR v_house IN SELECT * FROM app.user_house_addresses(v_user_id, v_invite.complex_id) LOOP
      SELECT * INTO v_holder
      FROM app.house_committee_holder(v_invite.complex_id, v_house.block, v_house.number,
                                      v_user_id, v_sub);
      IF FOUND THEN
        RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
          USING HINT = format(
            'Rumah Anda (%s-%s) sudah tercatat sebagai rumah pengurus lain. Satu rumah hanya boleh satu pengurus. Hubungi ketua yang mengundang Anda.',
            v_house.block, v_house.number);
      END IF;
    END LOOP;
  ELSE
    SELECT * INTO v_holder
    FROM app.house_committee_holder(v_invite.complex_id, v_block, v_number, v_user_id, v_sub);
    IF FOUND THEN
      RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
        USING HINT = format(
          'Rumah %s-%s sudah dipakai pengurus lain. Satu rumah hanya boleh satu pengurus. Periksa lagi blok dan nomor rumah Anda, atau hubungi ketua yang mengundang Anda.',
          v_block, v_number);
    END IF;
  END IF;

  INSERT INTO committee_join_requests (
    invite_id, complex_id, role_code, auth_uid, email, full_name, phone,
    house_block, house_number, house_status
  )
  VALUES (
    v_invite.id, v_invite.complex_id, v_invite.committee_role_code, v_sub, app.current_email(),
    trim(p_full_name), v_phone,
    CASE WHEN v_has_house THEN NULL ELSE v_block END,
    CASE WHEN v_has_house THEN NULL ELSE v_number END,
    CASE WHEN v_has_house THEN NULL ELSE p_house_status END
  )
  RETURNING id INTO v_request_id;

  UPDATE complex_invites SET used_at = NOW() WHERE id = v_invite.id;

  SELECT cr.display_name INTO v_role_label
  FROM committee_roles cr
  WHERE cr.complex_id = v_invite.complex_id AND cr.code = v_invite.committee_role_code;

  PERFORM app.notify_committee(
    v_invite.complex_id,
    NULL,
    'Setujui pengurus baru?',
    trim(p_full_name) || ' (' || coalesce(app.current_email(), 'tanpa email') || ') membuka link undangan '
      || coalesce(v_role_label, v_invite.committee_role_code)
      || '. Setujui kalau Anda memang mengundang orang ini.',
    jsonb_build_object('type', 'committee_join_request', 'request_id', v_request_id)
  );

  RETURN jsonb_build_object('status', 'pending_approval', 'request_id', v_request_id,
                            'complex_id', v_invite.complex_id,
                            'role_code', v_invite.committee_role_code);
END;
$$;
REVOKE ALL ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0121', 'Undangan pengurus mengembalikan target_phone di preview_invite dan memakai nomor itu bila p_phone kosong')
ON CONFLICT (version) DO NOTHING;
