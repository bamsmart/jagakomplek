-- 0097_ab13_panggilan_fungsi_server_dengan_jwt.sql
-- AB-13: fungsi server yang hanya dipanggil jadwal (send-push, quota-check,
-- archive-photos, cleanup-uploads) kini menolak permintaan tanpa JWT di gateway.
-- Pemanggil jadwal mengirim JWT dari Vault ('edge_gateway_jwt' atau
-- 'service_role_key') di Authorization, dan rahasia cron di x-cron-secret.
-- Bila keduanya belum diisi, perilaku lama dipakai (rahasia cron di kedua header).

CREATE OR REPLACE FUNCTION app.invoke_edge_function(p_function_name text, p_body jsonb DEFAULT '{}'::jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_project_url TEXT;
  v_secret TEXT;
  v_gateway_jwt TEXT;
  v_url TEXT;
  v_headers JSONB;
  v_request_id BIGINT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
    RAISE NOTICE 'pg_net is not enabled; skipping Edge Function %', p_function_name;
    RETURN NULL;
  END IF;

  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    RAISE NOTICE 'Supabase Vault is unavailable; skipping Edge Function %', p_function_name;
    RETURN NULL;
  END IF;

  EXECUTE $q$
    SELECT decrypted_secret
    FROM vault.decrypted_secrets
    WHERE name = 'project_url'
    ORDER BY created_at DESC
    LIMIT 1
  $q$ INTO v_project_url;

  EXECUTE $q$
    SELECT decrypted_secret
    FROM vault.decrypted_secrets
    WHERE name IN ('cron_secret', 'service_role_key')
    ORDER BY CASE WHEN name = 'cron_secret' THEN 0 ELSE 1 END, created_at DESC
    LIMIT 1
  $q$ INTO v_secret;

  IF coalesce(trim(v_project_url), '') = '' OR coalesce(trim(v_secret), '') = '' THEN
    RAISE NOTICE 'Vault secrets project_url/cron_secret not set; skipping %', p_function_name;
    RETURN NULL;
  END IF;

  -- AB-13: fungsi kini memakai verify_jwt = true, jadi gateway butuh JWT
  -- Supabase di Authorization. Rahasia cron tetap dikirim di x-cron-secret.
  EXECUTE $q$
    SELECT decrypted_secret
    FROM vault.decrypted_secrets
    WHERE name IN ('edge_gateway_jwt', 'service_role_key')
    ORDER BY CASE WHEN name = 'edge_gateway_jwt' THEN 0 ELSE 1 END, created_at DESC
    LIMIT 1
  $q$ INTO v_gateway_jwt;

  v_url := rtrim(trim(v_project_url), '/') || '/functions/v1/' || p_function_name;
  v_headers := jsonb_build_object(
    'Content-Type', 'application/json',
    'Authorization', 'Bearer ' || trim(coalesce(nullif(trim(v_gateway_jwt), ''), v_secret)),
    'x-cron-secret', trim(v_secret)
  );

  EXECUTE 'SELECT net.http_post(url := $1, headers := $2, body := $3)'
    INTO v_request_id
    USING v_url, v_headers, coalesce(p_body, '{}'::jsonb);

  RETURN v_request_id;
END;
$function$;
REVOKE ALL ON FUNCTION app.invoke_edge_function(TEXT, JSONB) FROM PUBLIC, anon, authenticated;
