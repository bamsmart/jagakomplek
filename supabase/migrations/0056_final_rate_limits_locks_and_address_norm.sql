-- 0056: Final hardening batch (T-22, S-06, R-01)
-- - T-22: Rate-limit lookup_complex_server; require non-anonymous auth for create_complex / create_complex_v2
-- - S-06: Track archive failures on patrol_photos so broken Storage objects don't stall queue
-- - R-01: Per-complex advisory lock & normalized house address (A-01 == A-1) in approve_registration & set_my_house

-- ---------------------------------------------------------------------------
-- 1. S-06: Archive failure tracking on patrol_photos
-- ---------------------------------------------------------------------------
ALTER TABLE public.patrol_photos
  ADD COLUMN IF NOT EXISTS archive_failed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS archive_error TEXT;

-- ---------------------------------------------------------------------------
-- 2. T-22: Rate-limit helper & table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.rpc_rate_limits (
  bucket_key TEXT PRIMARY KEY,
  window_started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  request_count INTEGER NOT NULL DEFAULT 1
);

ALTER TABLE public.rpc_rate_limits ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION app.check_rate_limit(
  p_bucket_key TEXT,
  p_max_requests INTEGER,
  p_window INTERVAL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_now TIMESTAMPTZ := NOW();
  v_row public.rpc_rate_limits%ROWTYPE;
BEGIN
  IF p_bucket_key IS NULL OR trim(p_bucket_key) = '' THEN
    RETURN;
  END IF;

  INSERT INTO public.rpc_rate_limits (bucket_key, window_started_at, request_count)
  VALUES (p_bucket_key, v_now, 1)
  ON CONFLICT (bucket_key) DO UPDATE
    SET
      request_count = CASE
        WHEN public.rpc_rate_limits.window_started_at + p_window <= v_now THEN 1
        ELSE public.rpc_rate_limits.request_count + 1
      END,
      window_started_at = CASE
        WHEN public.rpc_rate_limits.window_started_at + p_window <= v_now THEN v_now
        ELSE public.rpc_rate_limits.window_started_at
      END
  RETURNING * INTO v_row;

  IF v_row.request_count > p_max_requests THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Terlalu banyak percobaan. Coba lagi beberapa menit lagi.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION app.check_rate_limit(TEXT, INTEGER, INTERVAL) FROM PUBLIC, anon, authenticated;

-- Rate-limit lookup_complex_server (20 lookups per 5 minutes per caller)
CREATE OR REPLACE FUNCTION public.lookup_complex_server(p_join_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_code TEXT := upper(trim(coalesce(p_join_code, '')));
  v_caller TEXT;
  v_headers JSONB;
  v_dir RECORD;
  v_local RECORD;
BEGIN
  BEGIN
    v_headers := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  EXCEPTION WHEN others THEN
    v_headers := '{}'::jsonb;
  END;
  v_caller := coalesce(
    nullif(app.current_sub(), ''),
    nullif(split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1), ''),
    'anon'
  );
  PERFORM app.check_rate_limit('lookup_complex:' || v_caller, 20, INTERVAL '5 minutes');

  IF v_code = '' THEN
    RETURN jsonb_build_object('found', FALSE);
  END IF;

  SELECT join_code, complex_id, complex_name, supabase_url, supabase_publishable_key, is_dedicated_server
  INTO v_dir
  FROM complex_directory
  WHERE join_code = v_code
    AND is_active = TRUE
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'found', TRUE,
      'join_code', v_dir.join_code,
      'complex_id', v_dir.complex_id,
      'complex_name', v_dir.complex_name,
      'supabase_url', v_dir.supabase_url,
      'supabase_publishable_key', v_dir.supabase_publishable_key,
      'is_dedicated_server', v_dir.is_dedicated_server
    );
  END IF;

  SELECT id, name, join_code
  INTO v_local
  FROM complexes
  WHERE join_code = v_code
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'found', TRUE,
      'join_code', v_local.join_code,
      'complex_id', v_local.id,
      'complex_name', v_local.name,
      'supabase_url', '',
      'supabase_publishable_key', '',
      'is_dedicated_server', FALSE
    );
  END IF;

  RETURN jsonb_build_object('found', FALSE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.lookup_complex_server(TEXT) TO anon, authenticated;

-- Require non-anonymous auth for create_complex (and therefore create_complex_v2)
CREATE OR REPLACE FUNCTION public.create_complex(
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
#variable_conflict use_column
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

-- ---------------------------------------------------------------------------
-- 3. R-01: House address normalization & per-complex advisory lock
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.normalize_house_number(p_number TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app, extensions
AS $$
  SELECT coalesce(
    nullif(
      regexp_replace(
        regexp_replace(upper(trim(coalesce(p_number, ''))), '[\s\-]+', '', 'g'),
        '^0+(?=[0-9])',
        ''
      ),
      ''
    ),
    upper(regexp_replace(trim(coalesce(p_number, '')), '[\s\-]+', '', 'g'))
  );
$$;

CREATE OR REPLACE FUNCTION app.normalize_house_block(p_block TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app, extensions
AS $$
  SELECT upper(regexp_replace(trim(coalesce(p_block, '')), '[\s\-]+', '', 'g'));
$$;

CREATE OR REPLACE FUNCTION public.approve_registration(
  p_request_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_req_auth_uid TEXT;
  v_norm_block TEXT;
  v_norm_number TEXT;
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

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));

  IF NOT p_approve THEN
    UPDATE registration_requests
    SET status = 'rejected',
        reviewed_by = current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = p_note
    WHERE id = v_req.id;

    SELECT auth_uid INTO v_req_auth_uid
    FROM users
    WHERE id = v_req.user_id;

    UPDATE users
    SET is_active = FALSE
    WHERE id = v_req.user_id
      AND is_approved = FALSE;

    IF v_req_auth_uid IS NOT NULL THEN
      DELETE FROM user_active_complex
      WHERE auth_uid = v_req_auth_uid
        AND complex_id = v_req.complex_id;
    END IF;

    RETURN NULL;
  END IF;

  v_norm_block := app.normalize_house_block(v_req.proposed_block);
  v_norm_number := app.normalize_house_number(v_req.proposed_number);

  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, upper(trim(v_req.proposed_block)), v_norm_number, upper(trim(v_req.proposed_block)), v_code,
            CASE WHEN v_req.member_type = 'tenant' THEN 'rented' ELSE 'occupied' END)
    RETURNING id INTO v_house_id;
  END IF;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE users SET is_approved = TRUE, is_active = TRUE WHERE id = v_req.user_id;

  UPDATE registration_requests
  SET status = 'approved', house_id = v_house_id, reviewed_by = current_app_user_id(), reviewed_at = NOW()
  WHERE id = v_req.id;

  RETURN v_house_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_my_house(
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT 'occupied'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := app.normalize_house_number(p_number);
  v_norm_block TEXT := app.normalize_house_block(p_block);
  v_status TEXT := coalesce(nullif(trim(coalesce(p_status, '')), ''), 'occupied');
  v_current_house_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_code INTEGER;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Warga mendaftarkan rumah lewat pendaftaran warga.';
  END IF;
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_complex_id::text));

  SELECT hm.house_id INTO v_current_house_id
  FROM house_members hm
  WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ORDER BY hm.created_at
  LIMIT 1;

  IF v_current_house_id IS NOT NULL THEN
    IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara']) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Minta ketua, sekretaris, atau bendahara mengubah data rumah Anda.';
    END IF;
    PERFORM update_house_details(v_current_house_id, v_block, v_number, v_status);
    RETURN jsonb_build_object('result', 'updated', 'house_id', v_current_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  IF has_committee_role(v_complex_id, ARRAY['ketua']) THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_number
    LIMIT 1;
    IF v_house_id IS NULL THEN
      SELECT min(s) INTO v_code FROM generate_series(1, 999) s
      WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_complex_id AND h.unique_code = s);
      IF v_code IS NULL THEN
        RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
      END IF;
      INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
      VALUES (v_complex_id, v_block, v_number, v_block, v_code, v_status)
      RETURNING id INTO v_house_id;
    ELSE
      UPDATE houses SET status = v_status WHERE id = v_house_id;
    END IF;

    INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
    VALUES (v_complex_id, v_house_id, v_user_id,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_user_id, NOW())
    ON CONFLICT (house_id, user_id) DO UPDATE
      SET is_active = TRUE, member_type = EXCLUDED.member_type,
          approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;

    UPDATE registration_requests
    SET status = 'approved', house_id = v_house_id, reviewed_by = v_user_id, reviewed_at = NOW()
    WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending';

    PERFORM issue_house_bills_for_month(v_house_id, v_month);

    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, v_user_id, 'Ketua', 'houses', 'Isi rumah ketua ' || v_block || '-' || v_number,
            'houses', v_house_id, jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));

    RETURN jsonb_build_object('result', 'linked', 'house_id', v_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
    AND app.normalize_house_block(block) = v_norm_block
    AND app.normalize_house_number(number) = v_number
  LIMIT 1;

  SELECT id INTO v_request_id FROM registration_requests
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending'
  LIMIT 1
  FOR UPDATE;

  IF v_request_id IS NULL THEN
    INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number,
                                       member_type, house_status)
    VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_status)
    RETURNING id INTO v_request_id;
  ELSE
    UPDATE registration_requests
    SET house_id = v_house_id, proposed_block = v_block, proposed_number = v_number,
        member_type = CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END,
        house_status = v_status
    WHERE id = v_request_id;
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Ajukan rumah ' || v_block || '-' || v_number,
          'registration_requests', v_request_id,
          jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));

  RETURN jsonb_build_object('result', 'pending', 'request_id', v_request_id,
                            'block', v_block, 'number', v_number, 'status', v_status);
END;
$$;

REVOKE ALL ON FUNCTION public.set_my_house(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_house(TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0056', 'Final rate limits, non-anonymous create_complex, archive failure tracking, house advisory locks & normalization')
ON CONFLICT (version) DO NOTHING;
