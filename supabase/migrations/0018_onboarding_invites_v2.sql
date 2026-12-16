-- 0018_onboarding_invites_v2.sql
-- Onboarding Tahap 2: undangan pengurus dan satpam HP pribadi (keputusan Bams, 10 Des 2026).
--   * preview_invite: layar Gabung tahu jenis undangan (warga / pengurus / satpam) dan
--     statusnya sebelum orang mengisi apa pun. Kode salah tidak membocorkan data komplek
--     dan dibatasi 10 percobaan salah per jam per akun.
--   * list_invites / revoke_invite / list_committee_members: lembar "Ajak pengurus" dan
--     kartu kesiapan membaca status dari server, bukan dari HP.
--   * accept_committee_invite_v2: pengurus baru wajib menghubungkan rumah (keputusan 4).
--     Rumahnya diajukan sebagai pendaftaran yang disetujui pengurus lain.
--   * approve_registration: pengurus tidak boleh menyetujui pendaftaran rumahnya sendiri.
--   * accept_guard_invite: satpam HP pribadi wajib masuk Google (keputusan 5); akun Google
--     itu diikat ke data satpamnya.

-- ---------------------------------------------------------------------------
-- 1. Batas percobaan kode salah
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS invite_preview_attempts (
  id BIGSERIAL PRIMARY KEY,
  auth_sub TEXT NOT NULL,
  attempted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS invite_preview_attempts_sub_idx
  ON invite_preview_attempts (auth_sub, attempted_at DESC);
ALTER TABLE invite_preview_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE invite_preview_attempts FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.normalize_invite_code(p_code TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT upper(
    regexp_replace(
      regexp_replace(trim(coalesce(p_code, '')), '^.*gabung/', '', 'i'),
      '[^A-Za-z0-9]', '', 'g'
    )
  );
$$;

-- ---------------------------------------------------------------------------
-- 2. Pratinjau undangan
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION preview_invite(p_code TEXT)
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

-- ---------------------------------------------------------------------------
-- 3. Undangan & pengurus untuk lembar "Ajak pengurus"
-- ---------------------------------------------------------------------------

-- Ketua tidak mengundang ketua kedua; jabatan harus jabatan yang dikenal.
CREATE OR REPLACE FUNCTION create_committee_invite(p_role_code TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua yang bisa mengundang pengurus.';
  END IF;
  IF p_role_code IS NULL
     OR p_role_code NOT IN ('bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas') THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Pilih jabatan yang diundang.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (complex_id, code, kind, committee_role_code, created_by)
  VALUES (v_complex_id, v_code, 'pengurus', p_role_code, current_app_user_id());

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Ketua', 'committee', 'Buat link undangan pengurus',
          'complex_invites', jsonb_build_object('role', p_role_code));
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION list_invites()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.created_at DESC)
    FROM (
      SELECT ci.code, ci.kind, ci.committee_role_code AS role_code, ci.guard_id,
             gu.full_name AS guard_name,
             coalesce(inviter.full_name, 'Pengurus') AS inviter_name,
             used.full_name AS used_by_name,
             ci.created_at, ci.expires_at, ci.used_at, ci.revoked_at
      FROM complex_invites ci
      LEFT JOIN users inviter ON inviter.id = ci.created_by
      LEFT JOIN users used ON used.id = ci.used_by
      LEFT JOIN guards g ON g.id = ci.guard_id
      LEFT JOIN users gu ON gu.id = g.user_id
      WHERE ci.complex_id = v_complex_id
      ORDER BY ci.created_at DESC
      LIMIT 50
    ) x
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION revoke_invite(p_code TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_invite complex_invites%ROWTYPE;
BEGIN
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF NOT has_committee_role(
    v_complex_id,
    CASE WHEN v_invite.kind = 'pengurus' THEN ARRAY['ketua']
         ELSE ARRAY['ketua', 'koordinator_keamanan'] END
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai, jadi tidak bisa dibatalkan.';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RETURN;
  END IF;
  UPDATE complex_invites SET revoked_at = NOW() WHERE id = v_invite.id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'committee', 'Batalkan link undangan',
          'complex_invites', v_invite.id, jsonb_build_object('status', 'aktif'), jsonb_build_object('status', 'dibatalkan'));
END;
$$;

-- Semua anggota komplek boleh melihat siapa pengurusnya (untuk kontak & kartu kesiapan).
CREATE OR REPLACE FUNCTION list_committee_members()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR current_app_user_id() IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.start_date, x.full_name)
    FROM (
      SELECT u.id AS user_id, u.full_name, u.phone,
             array_agg(DISTINCT cr.code) AS role_codes,
             min(ct.start_date) AS start_date,
             EXISTS (
               SELECT 1 FROM house_members hm
               WHERE hm.user_id = u.id AND hm.complex_id = v_complex_id AND hm.is_active = TRUE
             ) AS has_house,
             EXISTS (
               SELECT 1 FROM registration_requests rr
               WHERE rr.user_id = u.id AND rr.complex_id = v_complex_id AND rr.status = 'pending'
             ) AS house_pending
      FROM committee_terms ct
      JOIN committee_roles cr ON cr.id = ct.role_id
      JOIN users u ON u.id = ct.user_id AND u.is_active = TRUE
      WHERE ct.complex_id = v_complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      GROUP BY u.id, u.full_name, u.phone
    ) x
  ), '[]'::jsonb);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Pengurus menerima undangan dan menghubungkan rumah (keputusan 4)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION accept_committee_invite_v2(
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
  v_invite complex_invites%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_house_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_user_id UUID;
  v_role_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_has_house BOOLEAN;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan Google dulu.';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'pengurus'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_REVOKED' USING HINT = 'Link ini sudah dibatalkan ketua. Minta link baru.';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke ketua.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Minta link baru ke ketua.';
  END IF;

  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama lengkap Anda.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 9 THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_invite.complex_id AND auth_uid = v_sub;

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

  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_invite.complex_id, v_sub, trim(p_full_name), v_phone,
            app.current_email(), 'warga', TRUE);
  ELSE
    UPDATE users SET phone = CASE WHEN coalesce(phone, '') = '' THEN v_phone ELSE phone END
    WHERE id = v_user_id;
  END IF;

  SELECT id INTO v_role_id FROM committee_roles
  WHERE complex_id = v_invite.complex_id AND code = v_invite.committee_role_code;

  IF EXISTS (
    SELECT 1 FROM committee_terms ct
    WHERE ct.user_id = v_user_id AND ct.role_id = v_role_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
  ) THEN
    RAISE EXCEPTION 'ALREADY_MEMBER' USING HINT = 'Anda sudah memegang jabatan ini di komplek tersebut.';
  END IF;

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_invite.complex_id, v_user_id, v_role_id, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF NOT v_has_house THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_invite.complex_id AND upper(block) = v_block
      AND ltrim(upper(number), '0') = ltrim(v_number, '0');

    SELECT id INTO v_request_id FROM registration_requests
    WHERE complex_id = v_invite.complex_id AND user_id = v_user_id AND status = 'pending'
    LIMIT 1;
    IF v_request_id IS NULL THEN
      INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number, member_type)
      VALUES (v_invite.complex_id, v_user_id, v_house_id, v_block, v_number,
              CASE WHEN p_house_status = 'rented' THEN 'tenant' ELSE 'owner' END)
      RETURNING id INTO v_request_id;
    END IF;
  END IF;

  UPDATE complex_invites SET used_by = v_user_id, used_at = NOW() WHERE id = v_invite.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_invite.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_invite.complex_id, v_user_id, trim(p_full_name), 'committee', 'Bergabung sebagai pengurus',
          'committee_terms', v_user_id,
          jsonb_build_object('role', v_invite.committee_role_code,
                             'house', CASE WHEN v_has_house THEN 'sudah ada' ELSE v_block || '-' || v_number END));

  RETURN jsonb_build_object(
    'complex_id', v_invite.complex_id,
    'user_id', v_user_id,
    'role_code', v_invite.committee_role_code,
    'registration_request_id', v_request_id,
    'house_pending', v_request_id IS NOT NULL
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Persetujuan rumah: tidak boleh menyetujui pengajuan sendiri
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION approve_registration(p_request_id UUID, p_approve BOOLEAN, p_note TEXT DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
BEGIN
  SELECT * INTO v_req FROM registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_req.complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  IF NOT p_approve THEN
    UPDATE registration_requests
    SET status = 'rejected', reviewed_by = current_app_user_id(), reviewed_at = NOW(), rejection_note = p_note
    WHERE id = v_req.id;
    RETURN NULL;
  END IF;

  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND upper(block) = upper(v_req.proposed_block)
      AND ltrim(upper(number), '0') = ltrim(upper(v_req.proposed_number), '0');
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, v_req.proposed_block, v_req.proposed_number, v_req.proposed_block, v_code,
            CASE WHEN v_req.member_type = 'tenant' THEN 'rented' ELSE 'occupied' END)
    RETURNING id INTO v_house_id;
  END IF;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE users SET is_approved = TRUE WHERE id = v_req.user_id;

  UPDATE registration_requests
  SET status = 'approved', house_id = v_house_id, reviewed_by = current_app_user_id(), reviewed_at = NOW()
  WHERE id = v_req.id;

  RETURN v_house_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Satpam HP pribadi wajib masuk Google (keputusan 5)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION accept_guard_invite(
  p_code TEXT,
  p_new_pin TEXT,
  p_device_fingerprint TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_invite complex_invites%ROWTYPE;
  v_guard guards%ROWTYPE;
  v_guard_auth TEXT;
  v_other_user UUID;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN'
      USING HINT = 'Satpam dengan HP pribadi masuk dengan Google dulu, lalu buka link lagi.';
  END IF;
  IF p_new_pin !~ '^\d{6}$' THEN
    RAISE EXCEPTION 'INVALID_PIN_FORMAT' USING HINT = 'PIN harus 6 angka.';
  END IF;
  IF p_new_pin IN ('000000', '111111', '123456', '654321', '121212') THEN
    RAISE EXCEPTION 'WEAK_PIN' USING HINT = 'PIN terlalu mudah ditebak.';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'satpam'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_REVOKED' USING HINT = 'Link ini sudah dibatalkan. Minta link baru ke koordinator keamanan.';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke koordinator keamanan.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Minta link baru ke koordinator keamanan.';
  END IF;

  SELECT * INTO v_guard FROM guards WHERE id = v_invite.guard_id;
  SELECT auth_uid INTO v_guard_auth FROM users WHERE id = v_guard.user_id;
  IF v_guard_auth IS NOT NULL AND v_guard_auth <> v_sub THEN
    RAISE EXCEPTION 'GUARD_ALREADY_LINKED'
      USING HINT = 'Data satpam ini sudah terhubung ke akun Google lain. Hubungi koordinator keamanan.';
  END IF;
  SELECT id INTO v_other_user FROM users
  WHERE complex_id = v_guard.complex_id AND auth_uid = v_sub AND id <> v_guard.user_id
  LIMIT 1;
  IF v_other_user IS NOT NULL THEN
    RAISE EXCEPTION 'ACCOUNT_IN_USE'
      USING HINT = 'Akun Google ini sudah dipakai sebagai warga atau pengurus di komplek ini. Pakai akun Google lain untuk satpam.';
  END IF;

  UPDATE users SET auth_uid = v_sub, email = coalesce(email, app.current_email())
  WHERE id = v_guard.user_id;

  UPDATE guards
  SET pin_hash = crypt(p_new_pin, gen_salt('bf')), failed_pin_attempts = 0, pin_locked_until = NULL
  WHERE id = v_guard.id;

  -- Satu satpam hanya aktif di satu HP pribadi; HP lama dinonaktifkan.
  UPDATE devices SET is_active = FALSE
  WHERE complex_id = v_guard.complex_id AND user_id = v_guard.user_id AND is_post_shared = FALSE;

  INSERT INTO devices (complex_id, user_id, device_label, device_fingerprint, is_post_shared)
  VALUES (v_guard.complex_id, v_guard.user_id, 'HP pribadi', p_device_fingerprint, FALSE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET user_id = EXCLUDED.user_id, is_post_shared = FALSE, is_active = TRUE;

  UPDATE complex_invites SET used_by = v_guard.user_id, used_at = NOW() WHERE id = v_invite.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_guard.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  RETURN v_guard.id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Hak akses
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION app.normalize_invite_code(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.normalize_invite_code(TEXT) TO authenticated, service_role;

REVOKE ALL ON FUNCTION preview_invite(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION list_invites() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION revoke_invite(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION list_committee_members() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION accept_guard_invite(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION approve_registration(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION preview_invite(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION list_invites() TO authenticated;
GRANT EXECUTE ON FUNCTION revoke_invite(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION list_committee_members() TO authenticated;
GRANT EXECUTE ON FUNCTION accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION accept_guard_invite(TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0018', 'Undangan v2: preview_invite, list/revoke, pengurus wajib rumah, satpam HP pribadi wajib Google')
ON CONFLICT (version) DO NOTHING;
