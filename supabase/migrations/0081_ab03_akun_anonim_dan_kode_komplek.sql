-- 0081_ab03_akun_anonim_dan_kode_komplek.sql
-- AB-03: akun anonim tidak lagi diperlakukan seperti warga, dan pencarian kode
-- komplek dibatasi sama di semua jalur.
--   * submit_registration_v2 dan resubmit_registration menolak akun anonim
--     dan akun HP Pos.
--   * Kode komplek salah dihitung bersama untuk lookup_complex_server dan
--     pendaftaran: 10 per jam per akun, 30 per jam per IP. Jatah diperiksa
--     sebelum mencari, jadi kode benar pun tidak dijawab setelah jatah habis.
--   * Pendaftaran dengan kode salah tidak lagi RAISE, supaya hitungannya
--     tersimpan; aplikasi membaca kolom `error`.
--   * firebase-set-claims memakai claims_rate_check untuk membatasi
--     permintaan klaim per akun dan per IP.

-- ---------------------------------------------------------------------------
-- 1. Jatah kode komplek salah
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.join_code_caller_key()
RETURNS TEXT
LANGUAGE sql
STABLE
SET search_path = public, app
AS $$
  SELECT coalesce(nullif(app.current_sub(), ''), app.client_ip(), 'anon');
$$;

CREATE OR REPLACE FUNCTION app.join_code_miss_budget_left()
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT := app.client_ip();
BEGIN
  IF app.rate_budget_used('lookup_miss:' || app.join_code_caller_key(), INTERVAL '1 hour') >= 10 THEN
    RETURN FALSE;
  END IF;
  IF v_ip IS NOT NULL AND app.rate_budget_used('lookup_miss_ip:' || v_ip, INTERVAL '1 hour') >= 30 THEN
    RETURN FALSE;
  END IF;
  RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION app.record_join_code_miss()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT := app.client_ip();
BEGIN
  PERFORM app.bump_rate_counter('lookup_miss:' || app.join_code_caller_key(), INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.bump_rate_counter('lookup_miss_ip:' || v_ip, INTERVAL '1 hour');
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION app.join_code_caller_key() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.join_code_miss_budget_left() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.record_join_code_miss() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. lookup_complex_server: jatah diperiksa sebelum mencari
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.lookup_complex_server(p_join_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_code TEXT := upper(trim(coalesce(p_join_code, '')));
  v_sub TEXT := nullif(app.current_sub(), '');
  v_ip TEXT := app.client_ip();
  v_dir RECORD;
  v_local RECORD;
BEGIN
  IF v_sub IS NOT NULL THEN
    PERFORM app.check_rate_limit('lookup_complex:' || v_sub, 20, INTERVAL '5 minutes');
  END IF;
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('lookup_complex_ip:' || v_ip, 60, INTERVAL '5 minutes');
  END IF;
  IF v_sub IS NULL AND v_ip IS NULL THEN
    PERFORM app.check_rate_limit('lookup_complex:anon', 20, INTERVAL '5 minutes');
  END IF;

  IF v_code = '' THEN
    RETURN jsonb_build_object('found', FALSE);
  END IF;

  IF NOT app.join_code_miss_budget_left() THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi.';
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

  PERFORM app.record_join_code_miss();
  RETURN jsonb_build_object('found', FALSE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.lookup_complex_server(TEXT) TO anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Pendaftaran warga
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  RENAME TO _submit_registration_v2_impl;
ALTER FUNCTION public._submit_registration_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app._submit_registration_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;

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
  v_ip TEXT := app.client_ip();
BEGIN
  PERFORM app.require_real_account('Daftar sebagai warga dengan akun Google.');
  IF NOT app.join_code_miss_budget_left() THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi.';
  END IF;
  PERFORM app.check_rate_limit('registration:' || app.current_sub(), 10, INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('registration_ip:' || v_ip, 30, INTERVAL '1 hour');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.complexes
    WHERE join_code = upper(trim(coalesce(p_join_code, '')))
  ) THEN
    -- Tidak RAISE supaya hitungan kode salah tersimpan.
    PERFORM app.record_join_code_miss();
    RETURN jsonb_build_object('error', 'COMPLEX_NOT_FOUND', 'hint', 'Kode komplek tidak ditemukan.');
  END IF;

  RETURN app._submit_registration_v2_impl(
    p_join_code, p_full_name, p_phone, p_block, p_number, p_member_type, p_house_status);
END;
$$;

REVOKE ALL ON FUNCTION public.submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

ALTER FUNCTION public.resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  RENAME TO _resubmit_registration_impl;
ALTER FUNCTION public._resubmit_registration_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app._resubmit_registration_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;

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
BEGIN
  PERFORM app.require_real_account('Daftar sebagai warga dengan akun Google.');
  RETURN app._resubmit_registration_impl(
    p_full_name, p_phone, p_block, p_number, p_member_type, p_house_status);
END;
$$;

REVOKE ALL ON FUNCTION public.resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Batas untuk firebase-set-claims (dipanggil Edge Function dengan service role)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.claims_rate_check(
  p_uid TEXT,
  p_ip TEXT,
  p_is_anonymous BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT := left(nullif(trim(coalesce(p_ip, '')), ''), 64);
BEGIN
  IF p_uid IS NULL OR trim(p_uid) = '' THEN
    RETURN FALSE;
  END IF;
  IF app.bump_rate_counter('set_claims_uid:' || p_uid, INTERVAL '1 hour') > 20 THEN
    RETURN FALSE;
  END IF;
  IF v_ip IS NOT NULL THEN
    IF app.bump_rate_counter('set_claims_ip:' || v_ip, INTERVAL '1 hour') > 120 THEN
      RETURN FALSE;
    END IF;
    -- Akun anonim baru hanya dibutuhkan untuk memasangkan HP Pos.
    IF coalesce(p_is_anonymous, FALSE)
       AND app.bump_rate_counter('set_claims_anon_ip:' || v_ip, INTERVAL '1 hour') > 10 THEN
      RETURN FALSE;
    END IF;
  END IF;
  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.claims_rate_check(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claims_rate_check(TEXT, TEXT, BOOLEAN) TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0081', 'AB-03: tolak akun anonim di pendaftaran warga, jatah kode komplek salah dipakai bersama dan diperiksa sebelum mencari, batas firebase-set-claims')
ON CONFLICT (version) DO NOTHING;
