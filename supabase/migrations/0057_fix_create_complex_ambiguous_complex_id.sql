-- 0057_fix_create_complex_ambiguous_complex_id.sql
-- Eliminate PL/pgSQL `42702` ("column reference complex_id is ambiguous") in
-- `create_complex`, `create_complex_v2`, and `pair_pos_device` regardless of
-- `#variable_conflict` or PostgreSQL version.
--
-- Why:
--   `RETURNS TABLE (complex_id UUID, ...)` declares an implicit PL/pgSQL OUT
--   variable named `complex_id`, which collides with the `complex_id` column
--   on `configurations`, `shifts`, `fee_rates`, `user_active_complex`,
--   `devices`, and `pos_devices`. Moving the PL/pgSQL logic into `app._*_impl`
--   functions with `out_*` return columns removes `complex_id` from PL/pgSQL
--   variable scope altogether, while `LANGUAGE sql` public wrappers preserve
--   the exact RPC signatures and PostgREST return shapes.

-- ---------------------------------------------------------------------------
-- 1. create_complex
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app._create_complex_impl(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT DEFAULT '',
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000
)
RETURNS TABLE (out_complex_id UUID, out_join_code TEXT, out_founder_user_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_claims JSONB;
  v_provider TEXT;
  v_kind TEXT;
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

  BEGIN
    v_claims := coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
  EXCEPTION WHEN others THEN
    v_claims := '{}'::jsonb;
  END;
  v_provider := coalesce(v_claims -> 'firebase' ->> 'sign_in_provider', '');
  v_kind := coalesce(v_claims ->> 'kind', '');
  IF v_provider = 'anonymous' OR v_kind = 'pos' THEN
    RAISE EXCEPTION 'ANONYMOUS_NOT_ALLOWED'
      USING HINT = 'Masuk dengan akun Google atau email untuk membuat komplek baru.';
  END IF;

  IF length(trim(coalesce(p_complex_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Nama komplek minimal 3 huruf.';
  END IF;
  IF p_security_fee_idr < 0 OR p_cleaning_fee_idr < 0
     OR p_security_fee_idr + p_cleaning_fee_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_FEE' USING HINT = 'Iuran bulanan harus lebih dari Rp0.';
  END IF;
  IF (
    SELECT count(*) FROM complexes c
    WHERE c.created_by_auth_uid = v_sub AND c.created_at > NOW() - INTERVAL '1 day'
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

  SELECT cr.id INTO v_role_ketua FROM committee_roles cr
  WHERE cr.complex_id = v_complex_id AND cr.code = 'ketua';

  INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
  VALUES (
    v_user_id, v_complex_id, v_sub, trim(p_founder_name), coalesce(p_founder_phone, ''),
    app.current_email(), 'warga', TRUE
  );

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_complex_id, v_user_id, v_role_ketua, CURRENT_DATE);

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

REVOKE ALL ON FUNCTION app._create_complex_impl(TEXT, TEXT, TEXT, BIGINT, BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app._create_complex_impl(TEXT, TEXT, TEXT, BIGINT, BIGINT) TO service_role;

CREATE OR REPLACE FUNCTION public.create_complex(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT DEFAULT '',
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000
)
RETURNS TABLE (complex_id UUID, join_code TEXT, founder_user_id UUID)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
  SELECT out_complex_id, out_join_code, out_founder_user_id
  FROM app._create_complex_impl(
    p_complex_name,
    p_founder_name,
    p_founder_phone,
    p_security_fee_idr,
    p_cleaning_fee_idr
  );
$$;

REVOKE ALL ON FUNCTION public.create_complex(TEXT, TEXT, TEXT, BIGINT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_complex(TEXT, TEXT, TEXT, BIGINT, BIGINT) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. create_complex_v2
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app._create_complex_v2_impl(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT,
  p_house_block TEXT,
  p_house_number TEXT,
  p_house_status TEXT,
  p_bank_name TEXT,
  p_bank_account_number TEXT,
  p_bank_account_holder TEXT,
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000,
  p_client_op_id TEXT DEFAULT NULL
)
RETURNS TABLE (out_complex_id UUID, out_join_code TEXT, out_founder_user_id UUID, out_house_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_house_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT := regexp_replace(coalesce(p_founder_phone, ''), '[^0-9+]', '', 'g');
  v_account TEXT := regexp_replace(coalesce(p_bank_account_number, ''), '[^0-9]', '', 'g');
  v_op TEXT := nullif(trim(coalesce(p_client_op_id, '')), '');
  v_existing RECORD;
  v_complex_id UUID;
  v_code TEXT;
  v_user_id UUID;
  v_house_id UUID;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan Google dulu.';
  END IF;

  IF v_op IS NOT NULL THEN
    SELECT c.id, c.join_code INTO v_existing
    FROM complexes c
    WHERE c.created_by_auth_uid = v_sub AND c.creation_op_id = v_op;
    IF FOUND THEN
      RETURN QUERY
        SELECT v_existing.id, v_existing.join_code, u.id,
               (SELECT hm.house_id FROM house_members hm
                WHERE hm.user_id = u.id AND hm.is_active = TRUE
                ORDER BY hm.created_at LIMIT 1)
        FROM users u
        WHERE u.complex_id = v_existing.id AND u.auth_uid = v_sub
        LIMIT 1;
      RETURN;
    END IF;
  END IF;

  IF length(trim(coalesce(p_founder_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama lengkap Anda.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 9 THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_block = '' OR v_number = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah Anda.';
  END IF;
  IF p_house_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;
  IF length(trim(coalesce(p_bank_name, ''))) < 2 OR length(trim(coalesce(p_bank_account_holder, ''))) < 2 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT' USING HINT = 'Isi nama bank dan nama pemilik rekening.';
  END IF;
  IF length(v_account) NOT BETWEEN 6 AND 20 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT' USING HINT = 'Nomor rekening harus 6 sampai 20 angka.';
  END IF;

  SELECT c.out_complex_id, c.out_join_code, c.out_founder_user_id
  INTO v_complex_id, v_code, v_user_id
  FROM app._create_complex_impl(
    p_complex_name,
    p_founder_name,
    v_phone,
    p_security_fee_idr,
    p_cleaning_fee_idr
  ) c;

  UPDATE complexes c SET creation_op_id = v_op WHERE c.id = v_complex_id;

  UPDATE fee_rates fr SET effective_month = v_this_month
  WHERE fr.complex_id = v_complex_id AND fr.effective_month > v_this_month;

  INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
  VALUES (v_complex_id, v_block, v_number, v_block, 1, p_house_status)
  RETURNING id INTO v_house_id;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_complex_id, v_house_id, v_user_id, 'owner', v_user_id, NOW());

  INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
  VALUES (v_complex_id, v_user_id, trim(p_bank_name), v_account, trim(p_bank_account_holder), 'Ketua');

  PERFORM issue_house_bills_for_month(v_house_id, v_this_month);

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, trim(p_founder_name), 'setup', 'Rumah ketua & rekening tujuan', 'houses', v_house_id,
          jsonb_build_object('house', v_block || '-' || v_number, 'status', p_house_status, 'bank', trim(p_bank_name)));

  RETURN QUERY SELECT v_complex_id, v_code, v_user_id, v_house_id;
END;
$$;

REVOKE ALL ON FUNCTION app._create_complex_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app._create_complex_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) TO service_role;

CREATE OR REPLACE FUNCTION public.create_complex_v2(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT,
  p_house_block TEXT,
  p_house_number TEXT,
  p_house_status TEXT,
  p_bank_name TEXT,
  p_bank_account_number TEXT,
  p_bank_account_holder TEXT,
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000,
  p_client_op_id TEXT DEFAULT NULL
)
RETURNS TABLE (complex_id UUID, join_code TEXT, founder_user_id UUID, house_id UUID)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
  SELECT out_complex_id, out_join_code, out_founder_user_id, out_house_id
  FROM app._create_complex_v2_impl(
    p_complex_name,
    p_founder_name,
    p_founder_phone,
    p_house_block,
    p_house_number,
    p_house_status,
    p_bank_name,
    p_bank_account_number,
    p_bank_account_holder,
    p_security_fee_idr,
    p_cleaning_fee_idr,
    p_client_op_id
  );
$$;

REVOKE ALL ON FUNCTION public.create_complex_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_complex_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. pair_pos_device (same RETURNS TABLE (complex_id, ...) pattern)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app._pair_pos_device_impl(
  p_code TEXT,
  p_device_fingerprint TEXT,
  p_label TEXT DEFAULT 'HP Pos'
)
RETURNS TABLE (out_pos_device_id UUID, out_complex_id UUID, out_complex_name TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_pair device_pairing_codes%ROWTYPE;
  v_device_id UUID;
  v_pos_id UUID;
  v_name TEXT;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_pair FROM device_pairing_codes dpc
  WHERE dpc.code = upper(trim(p_code))
  FOR UPDATE;
  IF NOT FOUND OR v_pair.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_INVALID' USING HINT = 'Kode QR tidak dikenal.';
  END IF;
  IF v_pair.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_USED' USING HINT = 'Kode QR sudah digunakan. Buat kode baru dari HP pengurus.';
  END IF;
  IF v_pair.expires_at < NOW() THEN
    RAISE EXCEPTION 'PAIR_CODE_EXPIRED' USING HINT = 'Kode QR sudah kedaluwarsa (10 menit). Buat kode baru.';
  END IF;

  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by, is_active)
  VALUES (v_pair.complex_id, coalesce(nullif(trim(p_label), ''), 'HP Pos'), p_device_fingerprint, TRUE, v_pair.created_by, TRUE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, user_id = NULL, is_active = TRUE, approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_device_id;

  INSERT INTO pos_devices (complex_id, device_id, firebase_anon_sub, label, paired_by, is_active)
  VALUES (v_pair.complex_id, v_device_id, v_sub, coalesce(nullif(trim(p_label), ''), 'HP Pos'), v_pair.created_by, TRUE)
  ON CONFLICT (firebase_anon_sub)
  DO UPDATE SET complex_id = EXCLUDED.complex_id, device_id = EXCLUDED.device_id, is_active = TRUE, last_seen_at = NOW()
  RETURNING id INTO v_pos_id;

  UPDATE device_pairing_codes dpc
  SET used_by_sub = v_sub, used_at = NOW()
  WHERE dpc.id = v_pair.id;

  SELECT c.name INTO v_name FROM complexes c WHERE c.id = v_pair.complex_id;

  RETURN QUERY SELECT v_pos_id, v_pair.complex_id, v_name;
END;
$$;

REVOKE ALL ON FUNCTION app._pair_pos_device_impl(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app._pair_pos_device_impl(TEXT, TEXT, TEXT) TO service_role;

CREATE OR REPLACE FUNCTION public.pair_pos_device(
  p_code TEXT,
  p_device_fingerprint TEXT,
  p_label TEXT DEFAULT 'HP Pos'
)
RETURNS TABLE (pos_device_id UUID, complex_id UUID, complex_name TEXT)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
  SELECT out_pos_device_id, out_complex_id, out_complex_name
  FROM app._pair_pos_device_impl(p_code, p_device_fingerprint, p_label);
$$;

REVOKE ALL ON FUNCTION public.pair_pos_device(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pair_pos_device(TEXT, TEXT, TEXT) TO authenticated, service_role;

INSERT INTO schema_migrations (version, description)
VALUES ('0057', 'Eliminate PL/pgSQL complex_id variable/column ambiguity in create_complex, create_complex_v2, and pair_pos_device')
ON CONFLICT (version) DO NOTHING;
