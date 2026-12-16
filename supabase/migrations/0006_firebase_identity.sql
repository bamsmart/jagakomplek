-- 0006_firebase_identity.sql
-- F1.2 + F10.9: Migrate Supabase identity columns & functions from UUID `auth.uid()`
-- to Firebase Auth string UIDs via `(select auth.jwt() ->> 'sub')`.
--
-- Why:
--   Firebase Auth UIDs are 28-character non-UUID strings (e.g. `aB3dE5fG7hI9jK1lM3nO5pQ7rS9t`).
--   PostgreSQL's built-in `auth.uid()` attempts to cast `sub` to UUID and fails on Firebase tokens.
--   Using `app.current_sub()` keeps all RLS policies, self-serve onboarding RPCs, and immutable
--   audit logs working seamlessly with Supabase Third-Party Auth (Firebase).

CREATE SCHEMA IF NOT EXISTS app;
GRANT USAGE ON SCHEMA app TO authenticated, anon, service_role;

-- Returns the Firebase UID (`sub` claim) from the verified JWT, or NULL if unauthenticated.
CREATE OR REPLACE FUNCTION app.current_sub()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT NULLIF((SELECT auth.jwt() ->> 'sub'), '');
$$;

-- Returns the verified email claim from the JWT, if present.
CREATE OR REPLACE FUNCTION app.current_email()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT NULLIF((SELECT auth.jwt() ->> 'email'), '');
$$;

-- Returns the session kind custom claim (`'pos'` for paired HP pos, `'user'` otherwise).
CREATE OR REPLACE FUNCTION app.jwt_kind()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(NULLIF((SELECT auth.jwt() ->> 'kind'), ''), 'user');
$$;

-- Generates a random 6-digit guard PIN excluding trivial/weak sequences.
CREATE OR REPLACE FUNCTION app.generate_safe_pin()
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
  v_pin TEXT;
  v_bytes BYTEA;
  v_num INTEGER;
BEGIN
  LOOP
    v_bytes := gen_random_bytes(4);
    v_num := ((get_byte(v_bytes, 0) & 127) * 16777216
            + get_byte(v_bytes, 1) * 65536
            + get_byte(v_bytes, 2) * 256
            + get_byte(v_bytes, 3)) % 1000000;
    v_pin := lpad(v_num::text, 6, '0');
    EXIT WHEN v_pin NOT IN (
      '000000', '111111', '222222', '333333', '444444',
      '555555', '666666', '777777', '888888', '999999',
      '123456', '654321', '012345', '543210', '121212', '112233'
    );
  END LOOP;
  RETURN v_pin;
END;
$$;

GRANT EXECUTE ON FUNCTION app.current_sub() TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION app.current_email() TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION app.jwt_kind() TO authenticated, anon, service_role;

-- ---------------------------------------------------------------------------
-- 1. Convert UUID `auth_uid` columns to TEXT for Firebase UIDs
-- ---------------------------------------------------------------------------

DROP POLICY IF EXISTS rls_user_active_complex_self ON user_active_complex;

ALTER TABLE users
  ALTER COLUMN auth_uid TYPE TEXT USING auth_uid::text;

ALTER TABLE user_active_complex
  ALTER COLUMN auth_uid TYPE TEXT USING auth_uid::text;

ALTER TABLE complexes
  ALTER COLUMN created_by_auth_uid TYPE TEXT USING created_by_auth_uid::text;

CREATE POLICY rls_user_active_complex_self ON user_active_complex
FOR SELECT USING (auth_uid = app.current_sub());

CREATE INDEX IF NOT EXISTS idx_users_auth_uid ON users(auth_uid) WHERE auth_uid IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 2. Replace every `auth.uid()` lookup with `app.current_sub()`
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION current_user_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (
      SELECT uac.complex_id
      FROM user_active_complex uac
      JOIN users u ON u.complex_id = uac.complex_id
                  AND u.auth_uid = uac.auth_uid
                  AND u.is_active = TRUE
      WHERE uac.auth_uid = app.current_sub()
    ),
    (
      SELECT complex_id FROM users
      WHERE auth_uid = app.current_sub() AND is_active = TRUE
      ORDER BY created_at
      LIMIT 1
    )
  );
$$;

CREATE OR REPLACE FUNCTION current_app_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT id FROM users
  WHERE auth_uid = app.current_sub()
    AND complex_id = current_user_complex_id()
    AND is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION switch_active_complex(p_complex_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM users
    WHERE auth_uid = v_sub AND complex_id = p_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'NOT_A_MEMBER' USING HINT = 'Anda belum terdaftar di komplek ini.';
  END IF;
  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, p_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION my_complexes()
RETURNS TABLE (complex_id UUID, complex_name TEXT, is_active_choice BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT c.id, c.name, c.id = current_user_complex_id()
  FROM users u
  JOIN complexes c ON c.id = u.complex_id
  WHERE u.auth_uid = app.current_sub() AND u.is_active = TRUE
  ORDER BY c.name;
$$;

-- ---------------------------------------------------------------------------
-- 3. Self-serve onboarding RPCs migrated to `app.current_sub()`
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION create_complex(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT DEFAULT '',
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000
)
RETURNS TABLE (complex_id UUID, join_code TEXT, founder_user_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID;
  v_user_id UUID := gen_random_uuid();
  v_code TEXT;
  v_role_ketua UUID;
  v_component_id UUID;
  v_first_month DATE := (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(trim(coalesce(p_complex_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Nama komplek minimal 3 huruf.';
  END IF;
  IF p_security_fee_idr < 0 OR p_cleaning_fee_idr < 0
     OR p_security_fee_idr + p_cleaning_fee_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_FEE' USING HINT = 'Iuran bulanan harus lebih dari Rp0.';
  END IF;
  IF (
    SELECT count(*) FROM complexes
    WHERE created_by_auth_uid = v_sub AND created_at > NOW() - INTERVAL '1 day'
  ) >= 3 THEN
    RAISE EXCEPTION 'RATE_LIMITED' USING HINT = 'Coba lagi besok.';
  END IF;

  LOOP
    v_code := generate_join_code(6);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complexes c WHERE c.join_code = v_code);
  END LOOP;

  INSERT INTO complexes (name, join_code, created_by_auth_uid)
  VALUES (trim(p_complex_name), v_code, v_sub)
  RETURNING id INTO v_complex_id;

  INSERT INTO committee_roles (complex_id, code, display_name) VALUES
    (v_complex_id, 'ketua', 'Ketua'),
    (v_complex_id, 'bendahara', 'Bendahara'),
    (v_complex_id, 'koordinator_keamanan', 'Koordinator Keamanan'),
    (v_complex_id, 'sekretaris', 'Sekretaris'),
    (v_complex_id, 'pemeriksa_kas', 'Pemeriksa Kas');

  SELECT id INTO v_role_ketua FROM committee_roles
  WHERE committee_roles.complex_id = v_complex_id AND code = 'ketua';

  INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
  VALUES (
    v_user_id, v_complex_id, v_sub, trim(p_founder_name), coalesce(p_founder_phone, ''),
    app.current_email(), 'warga', TRUE
  );

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_complex_id, v_user_id, v_role_ketua, CURRENT_DATE);

  -- Default server-driven configurations (including hidden 20% deduction cap).
  INSERT INTO configurations (complex_id, config_key, config_value, is_internal_only) VALUES
    (v_complex_id, 'patrol_interval_hours', '3'::jsonb, FALSE),
    (v_complex_id, 'patrol_tolerance_minutes', '15'::jsonb, FALSE),
    (v_complex_id, 'patrol_min_photos_per_checkpoint', '3'::jsonb, FALSE),
    (v_complex_id, 'patrol_photo_min_gap_seconds', '5'::jsonb, FALSE),
    (v_complex_id, 'points_per_patrol_round', '1'::jsonb, FALSE),
    (v_complex_id, 'points_per_extra_activity', '5'::jsonb, FALSE),
    (v_complex_id, 'max_extra_activities_per_day', '2'::jsonb, FALSE),
    (v_complex_id, 'idr_per_point', '2000'::jsonb, FALSE),
    (v_complex_id, 'missed_round_deduction_idr', '10000'::jsonb, FALSE),
    (v_complex_id, 'max_monthly_bonus_idr', '300000'::jsonb, FALSE),
    (v_complex_id, 'missed_round_deduction_cap_percent', '20'::jsonb, TRUE),
    (v_complex_id, 'expense_dual_approval_threshold_idr', '1000000'::jsonb, FALSE),
    (v_complex_id, 'cash_register_max_idr', '1000000'::jsonb, FALSE),
    (v_complex_id, 'feature_flags', '{"kegiatanVoting":false,"lombaGang":false,"tolongMenolong":false,"pinjamBarang":false,"usahaWarga":false,"rondaWarga":false,"hadiahWargaTeraktif":false,"qrCheckpoint":false,"apresiasiPengurus":false,"bukuTamu":false}'::jsonb, FALSE)
  ON CONFLICT (complex_id, config_key) DO NOTHING;

  INSERT INTO shifts (complex_id, code, label, start_hour, end_hour) VALUES
    (v_complex_id, 'pagi', 'Pagi', 6, 14),
    (v_complex_id, 'siang', 'Siang', 14, 22),
    (v_complex_id, 'malam', 'Malam', 22, 6)
  ON CONFLICT (complex_id, code) DO NOTHING;

  IF p_security_fee_idr > 0 THEN
    INSERT INTO fee_components (complex_id, name, is_routine)
    VALUES (v_complex_id, 'Keamanan', TRUE)
    RETURNING id INTO v_component_id;
    INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month)
    VALUES (v_complex_id, v_component_id, p_security_fee_idr, v_first_month);
  END IF;
  IF p_cleaning_fee_idr > 0 THEN
    INSERT INTO fee_components (complex_id, name, is_routine)
    VALUES (v_complex_id, 'Kebersihan', TRUE)
    RETURNING id INTO v_component_id;
    INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month)
    VALUES (v_complex_id, v_component_id, p_cleaning_fee_idr, v_first_month);
  END IF;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, trim(p_founder_name), 'setup', 'Buat komplek baru', 'complexes', v_complex_id,
          jsonb_build_object('name', trim(p_complex_name)));

  RETURN QUERY SELECT v_complex_id, v_code, v_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION accept_committee_invite(
  p_code TEXT,
  p_full_name TEXT,
  p_phone TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_invite complex_invites%ROWTYPE;
  v_user_id UUID;
  v_role_id UUID;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = upper(trim(p_code)) AND kind = 'pengurus'
  FOR UPDATE;
  IF NOT FOUND OR v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke ketua.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Minta link baru ke ketua.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_invite.complex_id AND auth_uid = v_sub;
  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_invite.complex_id, v_sub, trim(p_full_name), coalesce(p_phone, ''),
            app.current_email(), 'warga', TRUE);
  END IF;

  SELECT id INTO v_role_id FROM committee_roles
  WHERE complex_id = v_invite.complex_id AND code = v_invite.committee_role_code;

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_invite.complex_id, v_user_id, v_role_id, CURRENT_DATE);

  UPDATE complex_invites SET used_by = v_user_id, used_at = NOW() WHERE id = v_invite.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_invite.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  RETURN v_invite.complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION add_guard_quick(
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent'
)
RETURNS TABLE (guard_id UUID, initial_pin TEXT, invite_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := gen_random_uuid();
  v_guard_id UUID := gen_random_uuid();
  v_pin TEXT := app.generate_safe_pin();
  v_code TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;

  INSERT INTO users (id, complex_id, full_name, phone, primary_role, is_approved)
  VALUES (v_user_id, v_complex_id, trim(p_full_name), coalesce(p_phone, ''), 'satpam', TRUE);

  INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
  VALUES (v_guard_id, v_complex_id, v_user_id, p_guard_type, p_phone_mode,
          crypt(v_pin, gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF p_phone_mode = 'personal' THEN
    LOOP
      v_code := generate_join_code(8);
      EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
    END LOOP;
    INSERT INTO complex_invites (complex_id, code, kind, guard_id, created_by)
    VALUES (v_complex_id, v_code, 'satpam', v_guard_id, current_app_user_id());
    RETURN QUERY SELECT v_guard_id, NULL::TEXT, v_code;
  ELSE
    RETURN QUERY SELECT v_guard_id, v_pin, NULL::TEXT;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION submit_registration_by_address(
  p_join_code TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT DEFAULT 'owner'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID;
  v_user_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_block TEXT := upper(trim(p_block));
  v_number TEXT := ltrim(trim(p_number), '0');
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT id INTO v_complex_id FROM complexes WHERE join_code = upper(trim(p_join_code));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF v_block = '' OR coalesce(v_number, '') = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;

  SELECT id INTO v_user_id FROM users WHERE complex_id = v_complex_id AND auth_uid = v_sub;
  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_complex_id, v_sub, trim(p_full_name), p_phone, app.current_email(), 'warga', FALSE);
  END IF;

  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND upper(block) = v_block AND ltrim(number, '0') = v_number;

  INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number, member_type)
  VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number, p_member_type)
  RETURNING id INTO v_request_id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  RETURN v_request_id;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0006', 'Firebase Auth string UID identity (app.current_sub), TEXT auth_uid columns, safe PIN generator')
ON CONFLICT (version) DO NOTHING;
