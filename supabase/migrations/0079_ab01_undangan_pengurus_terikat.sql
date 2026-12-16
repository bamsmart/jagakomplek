-- 0079_ab01_undangan_pengurus_terikat.sql
-- AB-01: undangan pengurus diperketat.
--   * Helper bersama: app.is_anonymous_identity(), app.require_real_account(),
--     app.email_verified(), penghitung batas yang tidak ikut batal saat RPC gagal.
--   * Undangan pengurus wajib ditujukan ke satu orang (email Google atau warga
--     terdaftar), berlaku 24 jam, maksimal 4 aktif dan 6 per hari per komplek.
--   * Pengurus yang baru menjabat kurang dari 7 hari (selain ketua) belum bisa
--     mengundang pengurus.
--   * Akun anonim dan akun HP Pos tidak bisa membuka atau menerima undangan.
--   * Semua pengurus diberi tahu saat ada pengurus baru bergabung.
--   * RPC lama yang sudah tidak dipakai aplikasi ditutup.

-- ---------------------------------------------------------------------------
-- 1. Helper identitas
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.jwt_claims()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SET search_path = public, app
AS $$
BEGIN
  RETURN coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
EXCEPTION WHEN others THEN
  RETURN '{}'::jsonb;
END;
$$;

CREATE OR REPLACE FUNCTION app.is_anonymous_identity()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SET search_path = public, app
AS $$
  SELECT coalesce(app.jwt_claims() #>> '{firebase,sign_in_provider}', '') = 'anonymous'
      OR coalesce(app.jwt_claims() ->> 'kind', '') IN ('pos', 'anon');
$$;

CREATE OR REPLACE FUNCTION app.require_real_account(p_hint TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
STABLE
SET search_path = public, app
AS $$
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Masuk dengan Google dulu.';
  END IF;
  IF app.is_anonymous_identity() THEN
    RAISE EXCEPTION 'ANONYMOUS_NOT_ALLOWED'
      USING HINT = coalesce(p_hint, 'Masuk dengan akun Google dulu untuk melanjutkan.');
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION app.email_verified()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SET search_path = public, app
AS $$
  SELECT lower(coalesce(app.jwt_claims() ->> 'email_verified', 'false')) = 'true';
$$;

CREATE OR REPLACE FUNCTION app.mask_email(p_email TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_email IS NULL OR position('@' IN p_email) < 2 THEN NULL
    ELSE left(p_email, 1) || '***' || substr(p_email, position('@' IN p_email))
  END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Penghitung batas yang tidak membatalkan RPC
--    app.check_rate_limit menaikkan hitungan lalu RAISE; RAISE ikut membatalkan
--    kenaikan itu. Untuk menghitung percobaan gagal, RPC memeriksa sisa jatah
--    dulu (rate_budget_used) lalu menaikkan hitungan tanpa RAISE
--    (bump_rate_counter) di jalur yang tidak gagal.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.rate_budget_used(p_bucket_key TEXT, p_window INTERVAL)
RETURNS INTEGER
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT coalesce((
    SELECT CASE WHEN r.window_started_at + p_window <= NOW() THEN 0 ELSE r.request_count END
    FROM public.rpc_rate_limits r
    WHERE r.bucket_key = p_bucket_key
  ), 0);
$$;

CREATE OR REPLACE FUNCTION app.bump_rate_counter(p_bucket_key TEXT, p_window INTERVAL)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_now TIMESTAMPTZ := NOW();
  v_count INTEGER;
BEGIN
  IF p_bucket_key IS NULL OR trim(p_bucket_key) = '' THEN
    RETURN 0;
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
  RETURNING request_count INTO v_count;
  RETURN v_count;
END;
$$;

-- Jatah kode undangan yang salah, dipakai bersama preview_invite dan
-- penerimaan undangan: 10 per jam per akun, 30 per jam per IP.
CREATE OR REPLACE FUNCTION app.invite_miss_budget_left()
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_ip TEXT := app.client_ip();
BEGIN
  IF v_sub IS NOT NULL AND app.rate_budget_used('invite_miss:' || v_sub, INTERVAL '1 hour') >= 10 THEN
    RETURN FALSE;
  END IF;
  IF v_ip IS NOT NULL AND app.rate_budget_used('invite_miss_ip:' || v_ip, INTERVAL '1 hour') >= 30 THEN
    RETURN FALSE;
  END IF;
  RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION app.record_invite_miss()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_ip TEXT := app.client_ip();
BEGIN
  IF v_sub IS NOT NULL THEN
    PERFORM app.bump_rate_counter('invite_miss:' || v_sub, INTERVAL '1 hour');
  END IF;
  IF v_ip IS NOT NULL THEN
    PERFORM app.bump_rate_counter('invite_miss_ip:' || v_ip, INTERVAL '1 hour');
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION app.jwt_claims() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.is_anonymous_identity() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.require_real_account(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.email_verified() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.rate_budget_used(TEXT, INTERVAL) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.bump_rate_counter(TEXT, INTERVAL) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.invite_miss_budget_left() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.record_invite_miss() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.jwt_claims() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.is_anonymous_identity() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.require_real_account(TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.email_verified() TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Undangan pengurus terikat ke satu orang
-- ---------------------------------------------------------------------------

ALTER TABLE public.complex_invites
  ADD COLUMN IF NOT EXISTS target_user_id UUID REFERENCES public.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS target_email TEXT;

-- Link pengurus lama yang belum dipakai tidak terikat ke siapa pun: dibatalkan.
UPDATE public.complex_invites
SET revoked_at = NOW()
WHERE kind = 'pengurus'
  AND used_at IS NULL
  AND revoked_at IS NULL
  AND target_user_id IS NULL
  AND target_email IS NULL;

CREATE OR REPLACE FUNCTION app.invite_matches_caller(p_target_user_id UUID, p_target_email TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT
    (p_target_user_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = p_target_user_id AND u.auth_uid::text = app.current_sub()
    ))
    OR (p_target_email IS NOT NULL
        AND app.email_verified()
        AND lower(coalesce(app.current_email(), '')) = lower(p_target_email));
$$;
REVOKE ALL ON FUNCTION app.invite_matches_caller(UUID, TEXT) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.create_committee_invite(TEXT);

CREATE OR REPLACE FUNCTION public.create_committee_invite(
  p_role_code TEXT,
  p_target_email TEXT DEFAULT NULL,
  p_target_user_id UUID DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_me UUID := current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_email TEXT := lower(trim(coalesce(p_target_email, '')));
  v_target public.users%ROWTYPE;
  v_active INTEGER;
  v_code TEXT;
BEGIN
  PERFORM app.require_real_account();
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengundang pengurus.';
  END IF;
  IF p_role_code IS NULL
     OR p_role_code NOT IN ('bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas') THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Pilih jabatan yang diundang.';
  END IF;

  -- Masa tunggu: selain ketua, pengurus baru bisa mengundang setelah 7 hari menjabat.
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua']) AND NOT EXISTS (
    SELECT 1
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_complex_id
      AND ct.user_id = v_me
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= v_today)
      AND cr.code = ANY(app.executive_role_codes(v_complex_id))
      AND ct.start_date <= v_today - 7
  ) THEN
    RAISE EXCEPTION 'TOO_NEW'
      USING HINT = 'Pengurus baru bisa mengundang pengurus lain setelah 7 hari menjabat. Minta ketua yang mengundang.';
  END IF;

  IF p_target_user_id IS NOT NULL THEN
    SELECT * INTO v_target FROM users
    WHERE id = p_target_user_id AND complex_id = v_complex_id AND is_active = TRUE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_TARGET' USING HINT = 'Warga yang dipilih tidak ditemukan di komplek ini.';
    END IF;
    IF v_target.id = v_me THEN
      RAISE EXCEPTION 'INVALID_TARGET' USING HINT = 'Tidak bisa mengundang diri sendiri.';
    END IF;
    IF v_email = '' THEN
      v_email := lower(trim(coalesce(v_target.email, '')));
    END IF;
  END IF;

  IF p_target_user_id IS NULL AND v_email = '' THEN
    RAISE EXCEPTION 'INVITE_TARGET_REQUIRED'
      USING HINT = 'Isi email Google orang yang diundang. Link hanya bisa dipakai akun itu.';
  END IF;
  IF v_email <> '' AND v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'INVALID_TARGET_EMAIL' USING HINT = 'Format email belum benar.';
  END IF;
  IF v_email <> '' AND v_email = lower(coalesce(app.current_email(), '')) THEN
    RAISE EXCEPTION 'INVALID_TARGET' USING HINT = 'Tidak bisa mengundang diri sendiri.';
  END IF;

  SELECT count(*) INTO v_active
  FROM complex_invites
  WHERE complex_id = v_complex_id
    AND kind = 'pengurus'
    AND used_at IS NULL
    AND revoked_at IS NULL
    AND expires_at > NOW();
  IF v_active >= 4 THEN
    RAISE EXCEPTION 'INVITE_LIMIT'
      USING HINT = 'Masih ada 4 link undangan pengurus yang aktif. Batalkan link yang tidak dipakai dulu.';
  END IF;
  PERFORM app.check_rate_limit('committee_invite_day:' || v_complex_id::text, 6, INTERVAL '1 day');

  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (
    complex_id, code, kind, committee_role_code, created_by, expires_at, target_user_id, target_email
  )
  VALUES (
    v_complex_id, v_code, 'pengurus', p_role_code, v_me, NOW() + INTERVAL '24 hours',
    p_target_user_id, nullif(v_email, '')
  );
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_me,
          COALESCE((SELECT full_name FROM users WHERE id = v_me), 'Pengurus'),
          'committee', 'Buat link undangan pengurus', 'complex_invites',
          jsonb_build_object('role', p_role_code, 'target_email', nullif(v_email, ''),
                             'target_user_id', p_target_user_id));
  RETURN v_code;
END;
$$;

REVOKE ALL ON FUNCTION public.create_committee_invite(TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_committee_invite(TEXT, TEXT, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.list_invites()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.created_at DESC)
    FROM (
      SELECT ci.code, ci.kind, ci.committee_role_code AS role_code, ci.guard_id,
             gu.full_name AS guard_name,
             coalesce(inviter.full_name, 'Pengurus') AS inviter_name,
             used.full_name AS used_by_name,
             ci.target_email,
             target.full_name AS target_name,
             ci.created_at, ci.expires_at, ci.used_at, ci.revoked_at
      FROM complex_invites ci
      LEFT JOIN users inviter ON inviter.id = ci.created_by
      LEFT JOIN users used ON used.id = ci.used_by
      LEFT JOIN users target ON target.id = ci.target_user_id
      LEFT JOIN guards g ON g.id = ci.guard_id
      LEFT JOIN users gu ON gu.id = g.user_id
      WHERE ci.complex_id = v_complex_id
      ORDER BY ci.created_at DESC
      LIMIT 50
    ) x
  ), '[]'::jsonb);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Pratinjau undangan: tolak akun anonim, batas per IP, beri tahu bila bukan
--    untuk akun ini.
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.preview_invite(TEXT) RENAME TO _preview_invite_impl;
ALTER FUNCTION public._preview_invite_impl(TEXT) SET SCHEMA app;
REVOKE ALL ON FUNCTION app._preview_invite_impl(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.preview_invite(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT := app.client_ip();
  v_res JSONB;
  v_invite RECORD;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google dulu untuk membuka undangan.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('invite_preview_ip:' || v_ip, 120, INTERVAL '1 hour');
  END IF;

  v_res := app._preview_invite_impl(p_code);

  IF v_res ->> 'status' = 'not_found' THEN
    PERFORM app.record_invite_miss();
    RETURN v_res;
  END IF;

  IF v_res ->> 'status' = 'active' AND v_res ->> 'kind' = 'pengurus' THEN
    SELECT ci.target_user_id, ci.target_email INTO v_invite
    FROM complex_invites ci
    WHERE ci.code = v_res ->> 'code';
    IF NOT app.invite_matches_caller(v_invite.target_user_id, v_invite.target_email) THEN
      -- Bukan untuk akun ini: jangan tampilkan nama komplek atau pengundang.
      RETURN jsonb_build_object(
        'status', 'not_for_you',
        'kind', 'pengurus',
        'code', v_res ->> 'code',
        'target_email_hint', app.mask_email(v_invite.target_email),
        'email_unverified', v_invite.target_email IS NOT NULL
          AND lower(coalesce(app.current_email(), '')) = lower(v_invite.target_email)
          AND NOT app.email_verified()
      );
    END IF;
  END IF;
  RETURN v_res;
END;
$$;

REVOKE ALL ON FUNCTION public.preview_invite(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preview_invite(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Menerima undangan pengurus
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  RENAME TO _accept_committee_invite_v2_impl;
ALTER FUNCTION public._accept_committee_invite_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app._accept_committee_invite_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;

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
DECLARE
  v_ip TEXT := app.client_ip();
  v_invite complex_invites%ROWTYPE;
  v_res JSONB;
  v_role_label TEXT;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google yang diundang untuk menjadi pengurus.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  PERFORM app.check_rate_limit('accept_invite:' || app.current_sub(), 10, INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('accept_invite_ip:' || v_ip, 30, INTERVAL '1 hour');
  END IF;

  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'pengurus';
  IF FOUND AND v_invite.used_at IS NULL AND v_invite.revoked_at IS NULL
     AND v_invite.expires_at >= NOW()
     AND NOT app.invite_matches_caller(v_invite.target_user_id, v_invite.target_email) THEN
    IF v_invite.target_email IS NOT NULL
       AND lower(coalesce(app.current_email(), '')) = lower(v_invite.target_email) THEN
      RAISE EXCEPTION 'EMAIL_NOT_VERIFIED'
        USING HINT = 'Email akun ini belum terverifikasi. Masuk dengan akun Google yang diundang.';
    END IF;
    RAISE EXCEPTION 'INVITE_NOT_FOR_YOU'
      USING HINT = 'Link ini dibuat untuk akun lain. Masuk dengan akun Google yang diundang, atau minta link baru ke pengurus.';
  END IF;

  v_res := app._accept_committee_invite_v2_impl(
    p_code, p_full_name, p_phone, p_house_block, p_house_number, p_house_status);

  SELECT cr.display_name INTO v_role_label
  FROM committee_roles cr
  WHERE cr.complex_id = (v_res ->> 'complex_id')::uuid AND cr.code = v_res ->> 'role_code';

  PERFORM app.notify_committee(
    (v_res ->> 'complex_id')::uuid,
    ARRAY[(v_res ->> 'user_id')::uuid],
    'Pengurus baru bergabung',
    trim(p_full_name) || ' bergabung sebagai ' || coalesce(v_role_label, v_res ->> 'role_code')
      || '. Kalau Anda tidak mengenal orang ini, segera periksa di daftar pengurus.',
    jsonb_build_object('type', 'committee_joined', 'user_id', v_res ->> 'user_id',
                       'role_code', v_res ->> 'role_code')
  );
  RETURN v_res;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Menerima undangan satpam (HP pribadi): tolak akun anonim, batas percobaan
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.accept_guard_invite(TEXT, TEXT, TEXT) RENAME TO _accept_guard_invite_impl;
ALTER FUNCTION public._accept_guard_invite_impl(TEXT, TEXT, TEXT) SET SCHEMA app;
REVOKE ALL ON FUNCTION app._accept_guard_invite_impl(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.accept_guard_invite(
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
  v_ip TEXT := app.client_ip();
BEGIN
  PERFORM app.require_real_account(
    'Satpam dengan HP pribadi masuk dengan Google dulu, lalu buka link lagi.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  PERFORM app.check_rate_limit('accept_invite:' || app.current_sub(), 10, INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('accept_invite_ip:' || v_ip, 30, INTERVAL '1 hour');
  END IF;
  RETURN app._accept_guard_invite_impl(p_code, p_new_pin, p_device_fingerprint);
END;
$$;

REVOKE ALL ON FUNCTION public.accept_guard_invite(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_guard_invite(TEXT, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. RPC lama yang tidak dipakai aplikasi lagi
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN ('accept_committee_invite', 'submit_registration_by_address')
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.sig);
  END LOOP;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0079', 'AB-01: undangan pengurus terikat ke satu akun, 24 jam, batas undangan, masa tunggu pengundang, tolak akun anonim, RPC lama ditutup')
ON CONFLICT (version) DO NOTHING;
