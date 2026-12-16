-- 0082_ab04_kuota_storage.sql
-- AB-04: batas unggahan Storage per akun dan per komplek, batas bucket yang
-- dipaksa, dan daftar file yang tidak dipakai untuk dibersihkan.
--
-- Isi:
--   1. Batas bucket (privat, ukuran per file, tipe file) dipasang ulang dengan
--      UPDATE, sehingga bucket yang dibuat lewat dashboard ikut terkunci.
--   2. Fungsi app.storage_quota_ok() + policy INSERT RESTRICTIVE di
--      storage.objects. Melewati batas -> error 'STORAGE_QUOTA'.
--   3. public.list_orphan_uploads() (service_role saja) untuk Edge Function
--      cleanup-uploads: file lama di bucket unggahan warga/pengurus yang tidak
--      dirujuk baris data mana pun.

-- ---------------------------------------------------------------------------
-- 1. Batas bucket dipaksa
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('storage.buckets') IS NOT NULL THEN
    UPDATE storage.buckets b
    SET public = FALSE,
        file_size_limit = v.size_limit,
        allowed_mime_types = v.mimes
    FROM (VALUES
      ('patrol-photos', 524288::bigint, ARRAY['image/jpeg', 'image/webp']),
      ('selfies', 524288::bigint, ARRAY['image/jpeg', 'image/webp']),
      ('payment-proofs', 1048576::bigint, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('expense-receipts', 1048576::bigint, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('complaints', 1048576::bigint, ARRAY['image/jpeg', 'image/png', 'image/webp']),
      ('avatars', 524288::bigint, ARRAY['image/jpeg', 'image/png', 'image/webp'])
    ) AS v(id, size_limit, mimes)
    WHERE b.id = v.id;
  END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- 2. Kuota unggahan
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS app.storage_quota_settings (
  id BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (id),
  per_account_daily INT NOT NULL DEFAULT 30,
  per_guard_daily INT NOT NULL DEFAULT 400,
  per_complex_daily INT NOT NULL DEFAULT 2000,
  per_complex_30d_bytes BIGINT NOT NULL DEFAULT 209715200, -- 200 MB
  assumed_object_bytes BIGINT NOT NULL DEFAULT 262144      -- dipakai bila ukuran belum tercatat
);
INSERT INTO app.storage_quota_settings (id) VALUES (TRUE) ON CONFLICT (id) DO NOTHING;
REVOKE ALL ON app.storage_quota_settings FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.storage_quota_ok(p_bucket_id TEXT, p_name TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_cx UUID;
  v_prefix TEXT;
  v_cfg app.storage_quota_settings%ROWTYPE;
  v_all_buckets CONSTANT TEXT[] := ARRAY['patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars'];
  v_user_buckets CONSTANT TEXT[] := ARRAY['payment-proofs', 'expense-receipts', 'complaints', 'avatars'];
  v_count BIGINT;
  v_bytes BIGINT;
  v_limit INT;
BEGIN
  IF p_bucket_id IS NULL OR NOT (p_bucket_id = ANY (v_all_buckets)) THEN
    RETURN TRUE; -- bucket lain diatur policy lain
  END IF;
  IF v_sub IS NULL OR p_name IS NULL THEN
    RETURN FALSE;
  END IF;

  BEGIN
    v_cx := split_part(p_name, '/', 1)::uuid;
  EXCEPTION WHEN others THEN
    RETURN FALSE;
  END;
  v_prefix := v_cx::text || '/%';

  SELECT * INTO v_cfg FROM app.storage_quota_settings WHERE id;

  -- Batas per akun dalam 24 jam (HP Pos dan satpam lebih longgar untuk foto patroli/absen).
  SELECT count(*) INTO v_count
  FROM storage.objects o
  WHERE o.bucket_id = ANY (v_all_buckets)
    AND o.name LIKE v_prefix
    AND o.owner_id = v_sub
    AND o.created_at > now() - interval '24 hours';

  v_limit := v_cfg.per_account_daily;
  IF app.is_guard_session(v_cx) THEN
    v_limit := v_cfg.per_guard_daily;
  END IF;
  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Batas unggahan harian akun ini sudah tercapai.';
  END IF;

  -- Batas per komplek dalam 24 jam.
  SELECT count(*) INTO v_count
  FROM storage.objects o
  WHERE o.bucket_id = ANY (v_all_buckets)
    AND o.name LIKE v_prefix
    AND o.created_at > now() - interval '24 hours';

  IF v_count >= v_cfg.per_complex_daily THEN
    RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Batas unggahan harian komplek sudah tercapai.';
  END IF;

  -- Batas byte per komplek dalam 30 hari untuk bucket unggahan warga/pengurus.
  IF p_bucket_id = ANY (v_user_buckets) THEN
    SELECT COALESCE(sum(
             COALESCE(NULLIF(o.metadata ->> 'size', '')::bigint, v_cfg.assumed_object_bytes)
           ), 0)
    INTO v_bytes
    FROM storage.objects o
    WHERE o.bucket_id = ANY (v_user_buckets)
      AND o.name LIKE v_prefix
      AND o.created_at > now() - interval '30 days';

    IF v_bytes >= v_cfg.per_complex_30d_bytes THEN
      RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Ruang unggahan komplek bulan ini sudah penuh.';
    END IF;
  END IF;

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION app.storage_quota_ok(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.storage_quota_ok(TEXT, TEXT) TO authenticated, service_role;

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_upload_quota ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_upload_quota ON storage.objects
      AS RESTRICTIVE
      FOR INSERT TO authenticated
      WITH CHECK (app.storage_quota_ok(bucket_id, name))
    $pol$;
  END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- 3. Daftar file yang tidak dirujuk
-- ---------------------------------------------------------------------------
-- Mengumpulkan semua jalur Storage yang disebut di kolom tabel public yang
-- namanya mengarah ke file (url/path/foto/bukti/lampiran). Jalur dikenali dari
-- pola "<uuid komplek>/...".
CREATE OR REPLACE FUNCTION app.referenced_upload_paths()
RETURNS TABLE (path TEXT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  r RECORD;
  v_sql TEXT := '';
  v_expr TEXT;
BEGIN
  FOR r IN
    SELECT c.table_name, c.column_name, c.data_type
    FROM information_schema.columns c
    JOIN information_schema.tables t
      ON t.table_schema = c.table_schema AND t.table_name = c.table_name
    WHERE c.table_schema = 'public'
      AND t.table_type = 'BASE TABLE'
      AND c.data_type IN ('text', 'character varying', 'jsonb', 'json', 'ARRAY')
      AND c.column_name ~ '(url|path|photo|proof|receipt|attachment|image|avatar|logo|selfie|evidence|file)'
      AND c.column_name !~ 'hash'
  LOOP
    v_expr := format('%I::text', r.column_name);
    v_sql := v_sql || CASE WHEN v_sql = '' THEN '' ELSE ' UNION ALL ' END
      || format('SELECT %s AS t FROM public.%I WHERE %I IS NOT NULL', v_expr, r.table_name, r.column_name);
  END LOOP;

  IF v_sql = '' THEN
    RETURN;
  END IF;

  RETURN QUERY EXECUTE
    'SELECT DISTINCT m[1] FROM (' || v_sql || ') s, '
    || 'LATERAL regexp_matches(s.t, '
    || quote_literal('([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[^"\s,}?#\]]+)')
    || ', ''g'') AS m';
END;
$$;

REVOKE ALL ON FUNCTION app.referenced_upload_paths() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.referenced_upload_paths() TO service_role;

CREATE OR REPLACE FUNCTION public.list_orphan_uploads(
  p_min_age INTERVAL DEFAULT INTERVAL '7 days',
  p_limit INT DEFAULT 500
)
RETURNS TABLE (bucket_id TEXT, name TEXT, created_at TIMESTAMPTZ, size_bytes BIGINT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_min_age INTERVAL := GREATEST(COALESCE(p_min_age, INTERVAL '7 days'), INTERVAL '48 hours');
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 500), 1), 1000);
BEGIN
  IF to_regclass('storage.objects') IS NULL THEN
    RETURN;
  END IF;

  -- Pengaman: kalau tidak ada satu pun jalur yang dirujuk, anggap pemindaian
  -- gagal dan jangan menyarankan apa pun untuk dihapus.
  IF NOT EXISTS (SELECT 1 FROM app.referenced_upload_paths()) THEN
    RETURN;
  END IF;

  RETURN QUERY
  WITH refs AS MATERIALIZED (
    SELECT DISTINCT rp.path FROM app.referenced_upload_paths() rp
  )
  SELECT o.bucket_id::text, o.name::text, o.created_at,
         NULLIF(o.metadata ->> 'size', '')::bigint
  FROM storage.objects o
  WHERE o.bucket_id IN ('payment-proofs', 'expense-receipts', 'complaints', 'avatars')
    AND o.created_at < now() - v_min_age
    AND NOT EXISTS (SELECT 1 FROM refs r WHERE r.path = o.name)
  ORDER BY o.created_at
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.list_orphan_uploads(INTERVAL, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_orphan_uploads(INTERVAL, INT) TO service_role;

-- Jadwal harian 04:00 WIB (21:00 UTC). Edge Function hanya menghitung
-- (tanpa menghapus) sampai env CLEANUP_UPLOADS_DELETE=true dipasang.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-invoke-cleanup-uploads',
      '0 21 * * *',
      $cron$SELECT app.invoke_edge_function('cleanup-uploads');$cron$
    );
  ELSE
    RAISE WARNING 'pg_cron tidak aktif; jadwal cleanup-uploads tidak dipasang';
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Jadwal cleanup-uploads dilewati: %', SQLERRM;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0082', 'AB-04: kuota unggahan storage, batas bucket dipaksa, daftar file tidak terpakai')
ON CONFLICT (version) DO NOTHING;
