-- Migrasi 0145: wajib update aplikasi Android dan ringkasan error harian.
--
-- 1. `app_min_builds` menyimpan versionCode terendah yang masih boleh dipakai.
--    Nilai awal 0 = tidak ada HP yang diminta update. Diubah lewat GitHub
--    Actions "Atur Versi Wajib" (docs/panduan-versi-wajib-dan-error.md).
-- 2. `client_error_daily_report()` merangkum `client_errors` satu hari WIB untuk
--    GitHub Issue. Repo ini PUBLIK, jadi hasilnya hanya jenis error, halaman,
--    versi, dan jumlah. Teks error, akun, dan komplek tidak pernah ikut.

-- ---------------------------------------------------------------------------
-- 1. Versi minimal
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_min_builds (
  platform TEXT PRIMARY KEY CHECK (platform IN ('android')),
  min_build INTEGER NOT NULL DEFAULT 0 CHECK (min_build BETWEEN 0 AND 2100000000),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.app_min_builds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_min_builds FROM PUBLIC, anon, authenticated;

INSERT INTO public.app_min_builds (platform, min_build)
VALUES ('android', 0)
ON CONFLICT (platform) DO NOTHING;

-- Boleh dipanggil sebelum login: HP versi lama harus tahu sebelum masuk.
-- Isinya satu angka yang memang bukan rahasia.
CREATE OR REPLACE FUNCTION public.get_min_app_build(p_platform TEXT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT jsonb_build_object('min_build', COALESCE(
    (SELECT min_build FROM public.app_min_builds WHERE platform = lower(p_platform)),
    0
  ));
$$;
REVOKE ALL ON FUNCTION public.get_min_app_build(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_min_app_build(TEXT) TO anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Ringkasan error harian
-- ---------------------------------------------------------------------------
-- Jenis error dari daftar tetap. Teks aslinya bisa memuat data warga, jadi yang
-- tidak dikenal menjadi 'Lainnya', bukan ditampilkan apa adanya.
CREATE OR REPLACE FUNCTION app.client_error_kind(p_message TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app
AS $$
  SELECT CASE
    WHEN p_message ~* 'SocketException|ClientException|TimeoutException|HandshakeException|Failed host lookup|Failed to fetch|Connection (closed|reset|refused)'
      THEN 'Koneksi internet'
    WHEN p_message ~* 'PostgrestException|StorageException|FunctionException' THEN 'Permintaan ke server ditolak'
    WHEN p_message ~* 'FirebaseAuth|FirebaseException|firebase_auth|AuthException' THEN 'Login atau Firebase'
    WHEN p_message ~* 'RenderFlex overflowed|overflowed by' THEN 'Tampilan terpotong'
    WHEN p_message ~* 'Null check operator|NoSuchMethodError' THEN 'Data kosong tidak tertangani'
    WHEN p_message ~* 'is not a subtype of|FormatException' THEN 'Bentuk data tidak sesuai'
    WHEN p_message ~* 'after dispose|defunct|deactivated widget' THEN 'Layar sudah ditutup'
    WHEN p_message ~* 'RangeError|Bad state' THEN 'Urutan data tidak terduga'
    WHEN p_message ~* 'PlatformException|MissingPluginException' THEN 'Fitur HP (kamera, lokasi, dll.)'
    WHEN p_message ~* 'OutOfMemory|out of memory' THEN 'Memori HP habis'
    ELSE 'Lainnya'
  END;
$$;
REVOKE ALL ON FUNCTION app.client_error_kind(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.client_error_daily_report(p_day DATE DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_day DATE := COALESCE(p_day, (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 1);
  v_from TIMESTAMPTZ := v_day::timestamp AT TIME ZONE 'Asia/Jakarta';
  v_to TIMESTAMPTZ := (v_day + 1)::timestamp AT TIME ZONE 'Asia/Jakarta';
  v_result JSONB;
BEGIN
  WITH e AS (
    SELECT
      app.client_error_kind(c.error_message) AS kind,
      -- Hanya alamat halaman berhuruf kecil; bentuk lain tidak ditampilkan.
      CASE WHEN c.context ->> 'route' ~ '^(/[a-z][a-z-]{0,30}){1,4}$'
           THEN c.context ->> 'route' ELSE '-' END AS route,
      c.platform,
      CASE WHEN c.app_version ~ '^[0-9]+\.[0-9]+\.[0-9]+[0-9a-z.+-]{0,20}$'
           THEN c.app_version ELSE '-' END AS version,
      c.auth_sub
    FROM client_errors c
    WHERE c.created_at >= v_from AND c.created_at < v_to
  ),
  g AS (
    SELECT kind, route, platform,
           count(*) AS n,
           count(DISTINCT auth_sub) AS accounts,
           array_agg(DISTINCT version ORDER BY version) AS versions
    FROM e
    GROUP BY kind, route, platform
  ),
  top AS (
    SELECT * FROM g ORDER BY accounts DESC, n DESC, kind, route, platform LIMIT 10
  )
  SELECT jsonb_build_object(
    'day', v_day,
    'total', (SELECT count(*) FROM e),
    'accounts', (SELECT count(DISTINCT auth_sub) FROM e),
    'group_count', (SELECT count(*) FROM g),
    'groups', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'kind', kind, 'route', route, 'platform', platform,
        'count', n, 'accounts', accounts, 'versions', to_jsonb(versions[1:5])
      ) ORDER BY accounts DESC, n DESC, kind, route, platform)
      FROM top
    ), '[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.client_error_daily_report(DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.client_error_daily_report(DATE) TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0145', 'Versi minimal aplikasi Android dan ringkasan error harian tanpa data warga')
ON CONFLICT (version) DO NOTHING;
