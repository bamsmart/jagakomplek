-- TA-04: rate limit lebih tahan dibobol dan tabelnya dibersihkan.
--
-- 1. `app.client_ip()`: IP pemanggil dari `cf-connecting-ip` (diisi
--    Cloudflare, tidak bisa dipalsukan klien) atau entri PALING KANAN
--    `x-forwarded-for` (ditambahkan proxy terakhir). Entri paling kiri bisa
--    diisi sendiri oleh klien, jadi tidak dipakai lagi.
-- 2. `lookup_complex_server`: dibatasi per akun DAN per IP (akun Firebase
--    anonim baru tidak lagi berarti kuota baru), plus batas kode salah
--    (10 per jam per pemanggil) untuk menahan tebak-tebakan kode.
-- 3. `app.job_cleanup_rate_limits()`: hapus baris lebih dari 1 hari,
--    dijadwalkan harian bila pg_cron ada.

CREATE OR REPLACE FUNCTION app.client_ip()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SET search_path = public, app
AS $$
DECLARE
  v_headers JSONB;
  v_ip TEXT;
  v_parts TEXT[];
BEGIN
  BEGIN
    v_headers := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  EXCEPTION WHEN others THEN
    RETURN NULL;
  END;
  v_ip := nullif(trim(coalesce(v_headers ->> 'cf-connecting-ip', '')), '');
  IF v_ip IS NOT NULL THEN
    RETURN left(v_ip, 64);
  END IF;
  v_parts := string_to_array(coalesce(v_headers ->> 'x-forwarded-for', ''), ',');
  IF coalesce(array_length(v_parts, 1), 0) = 0 THEN
    RETURN NULL;
  END IF;
  RETURN left(nullif(trim(v_parts[array_length(v_parts, 1)]), ''), 64);
END;
$$;

REVOKE ALL ON FUNCTION app.client_ip() FROM PUBLIC, anon, authenticated;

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

  -- Kode salah: orang salah ketik beberapa kali, penebak ribuan kali.
  PERFORM app.check_rate_limit(
    'lookup_miss:' || coalesce(v_sub, v_ip, 'anon'), 10, INTERVAL '1 hour');
  RETURN jsonb_build_object('found', FALSE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.lookup_complex_server(TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION app.job_cleanup_rate_limits()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_rows INTEGER;
BEGIN
  DELETE FROM public.rpc_rate_limits
  WHERE window_started_at < NOW() - INTERVAL '1 day';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION app.job_cleanup_rate_limits() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.job_cleanup_rate_limits() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 20.00 UTC = 03.00 WIB
    PERFORM cron.schedule(
      'jk-rate-limit-cleanup',
      '0 20 * * *',
      $cron$SELECT app.job_cleanup_rate_limits();$cron$
    );
  ELSE
    RAISE WARNING 'TA-04: pg_cron tidak ada; jadwalkan app.job_cleanup_rate_limits() secara manual.';
  END IF;
END;
$$;
