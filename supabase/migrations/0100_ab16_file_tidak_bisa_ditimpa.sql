-- 0100_ab16_file_tidak_bisa_ditimpa.sql
-- AB-16: foto keluhan dan avatar tidak bisa ditimpa orang lain, nota
-- pengeluaran tulis-sekali, dan isi file diperiksa (gambar sungguhan).
--
-- Isi:
--   1. Policy UPDATE storage: hanya bucket 'complaints' dan 'avatars', dan hanya
--      file milik akun pemanggil (owner_id = sub). 'expense-receipts' keluar dari
--      policy UPDATE sehingga nota pengeluaran tidak bisa diganti setelah diunggah.
--   2. Policy INSERT 'avatars': hanya pengurus inti atau sesi satpam/HP Pos
--      (warga tidak punya fitur unggah avatar).
--   3. Fungsi pembantu app.acting_for_guard(): satpam dari akun pribadi hanya
--      untuk dirinya sendiri, HP Pos hanya untuk satpam yang sedang absen di HP
--      Pos itu. Dipakai juga oleh AB-27 (0106).
--   4. set_guard_photo: foto wajib file avatar milik akun pemanggil, dan hanya
--      pengurus inti, satpam itu sendiri, atau HP Pos tempat satpam itu absen.
--   5. Pemeriksaan isi file: tabel app.upload_scans + RPC service role
--      list_unscanned_uploads / record_upload_scans. Edge Function cleanup-uploads
--      membaca beberapa byte awal dan menandai/menghapus file yang bukan gambar.

-- ---------------------------------------------------------------------------
-- 1 + 2. Policy storage
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND position('..' in name) = 0
        AND (
          (bucket_id IN ('patrol-photos', 'selfies') AND (
            (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
          ))
          OR (bucket_id = 'payment-proofs' AND (
            split_part(name, '/', 2) = (SELECT public.current_app_user_id())::text
            OR EXISTS (
              SELECT 1 FROM public.house_members hm
              WHERE hm.complex_id = (SELECT public.current_user_complex_id())
                AND hm.user_id = (SELECT public.current_app_user_id())
                AND hm.is_active = TRUE
                AND split_part(name, '/', 2) = hm.house_id::text
            )
          ))
          OR (bucket_id = 'expense-receipts' AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id()))))
          OR (bucket_id = 'complaints' AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
          -- AB-16: avatar hanya diunggah pengurus inti atau sesi satpam/HP Pos.
          OR (bucket_id = 'avatars' AND (
            (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
    $pol$;

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_update ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_update ON storage.objects
      FOR UPDATE TO authenticated
      USING (
        bucket_id IN ('complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND owner_id::text = (SELECT app.current_sub())
      )
      WITH CHECK (
        bucket_id IN ('complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND position('..' in name) = 0
        AND owner_id::text = (SELECT app.current_sub())
      )
    $pol$;
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 3. Bertindak atas nama satpam
-- ---------------------------------------------------------------------------
-- TRUE bila pemanggil boleh bertindak untuk satpam p_guard_id:
--   - akun pribadi satpam itu sendiri, atau
--   - HP Pos / sesi tempat satpam itu sedang absen (belum keluar, < 16 jam).
-- Pengurus inti TIDAK termasuk di sini; fungsi yang mengizinkan pengurus
-- memeriksanya sendiri.
CREATE OR REPLACE FUNCTION app.acting_for_guard(p_complex_id UUID, p_guard_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.guards g
    WHERE g.id = p_guard_id
      AND g.complex_id = p_complex_id
      AND g.is_active = TRUE
      AND g.user_id IS NOT NULL
      AND g.user_id = public.current_app_user_id()
  )
  OR EXISTS (
    SELECT 1 FROM public.attendance a
    WHERE a.complex_id = p_complex_id
      AND a.guard_id = p_guard_id
      AND a.session_sub IS NOT NULL
      AND a.session_sub = app.current_sub()
      AND a.logout_at IS NULL
      AND a.login_at > NOW() - INTERVAL '16 hours'
  );
$$;
REVOKE ALL ON FUNCTION app.acting_for_guard(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- File storage milik pemanggil di bucket tertentu, dalam folder komplek.
CREATE OR REPLACE FUNCTION app.assert_own_upload(
  p_complex_id UUID,
  p_bucket TEXT,
  p_path TEXT,
  p_max_age INTERVAL DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_path TEXT := NULLIF(btrim(COALESCE(p_path, '')), '');
  v_obj RECORD;
BEGIN
  IF v_path IS NULL THEN
    RETURN NULL;
  END IF;
  IF v_path ~* '^[a-z][a-z0-9+.-]*:'
     OR v_path LIKE '/%'
     OR v_path LIKE '%\\%'
     OR position('..' IN v_path) > 0
     OR split_part(v_path, '/', 1) <> p_complex_id::text
     OR length(v_path) > 300 THEN
    RAISE EXCEPTION 'INVALID_PHOTO_PATH'
      USING HINT = 'Foto tidak valid. Ambil foto lagi dari aplikasi.';
  END IF;
  IF to_regclass('storage.objects') IS NOT NULL THEN
    SELECT o.owner_id::text AS owner_id, o.created_at INTO v_obj
    FROM storage.objects o
    WHERE o.bucket_id = p_bucket AND o.name = v_path
    LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_PHOTO_PATH'
        USING HINT = 'Foto belum ada di server. Coba kirim lagi.';
    END IF;
    IF v_obj.owner_id IS NOT NULL AND v_obj.owner_id IS DISTINCT FROM app.current_sub() THEN
      RAISE EXCEPTION 'INVALID_PHOTO_PATH'
        USING HINT = 'Foto harus foto yang diunggah dari akun atau HP ini.';
    END IF;
    IF p_max_age IS NOT NULL AND v_obj.created_at < NOW() - p_max_age THEN
      RAISE EXCEPTION 'PHOTO_TOO_OLD'
        USING HINT = 'Foto sudah terlalu lama. Ambil foto baru.';
    END IF;
  END IF;
  RETURN v_path;
END;
$$;
REVOKE ALL ON FUNCTION app.assert_own_upload(UUID, TEXT, TEXT, INTERVAL) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. set_guard_photo
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_guard_photo(
  p_guard_id UUID,
  p_photo_url TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_guard_name TEXT;
  v_old_photo_url TEXT;
  v_actor_label TEXT;
  v_photo TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Pengguna tidak memiliki komplek aktif.';
  END IF;
  SELECT g.user_id, u.full_name, g.photo_url INTO v_guard_user_id, v_guard_name, v_old_photo_url
  FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  -- AB-16/AB-27: satpam lain atau HP Pos lain tidak boleh mengganti foto.
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR app.acting_for_guard(v_complex_id, p_guard_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Foto profil satpam hanya bisa diganti pengurus atau satpam bersangkutan.';
  END IF;
  -- AB-16: foto wajib file avatar yang diunggah akun/HP ini.
  v_photo := app.assert_own_upload(v_complex_id, 'avatars', p_photo_url);

  UPDATE public.guards SET photo_url = v_photo
  WHERE id = p_guard_id AND complex_id = v_complex_id;
  SELECT COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), v_guard_name, 'Sistem')
  INTO v_actor_label;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, v_actor_label, 'guards',
    CASE WHEN v_photo IS NULL
         THEN 'Hapus foto profil satpam ' || v_guard_name
         ELSE 'Ubah foto profil satpam ' || v_guard_name END,
    'guards', p_guard_id,
    jsonb_build_object('photo_url', v_old_photo_url),
    jsonb_build_object('photo_url', v_photo)
  );
  RETURN jsonb_build_object('guard_id', p_guard_id, 'photo_url', v_photo);
END;
$$;
REVOKE ALL ON FUNCTION public.set_guard_photo(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_guard_photo(UUID, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Pemeriksaan isi file
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS app.upload_scans (
  bucket_id TEXT NOT NULL,
  name TEXT NOT NULL,
  result TEXT NOT NULL CHECK (result IN ('image', 'not_image', 'removed', 'error')),
  detected TEXT,
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (bucket_id, name)
);
CREATE INDEX IF NOT EXISTS upload_scans_scanned_at_idx ON app.upload_scans (scanned_at);
REVOKE ALL ON app.upload_scans FROM PUBLIC, anon, authenticated;
GRANT ALL ON app.upload_scans TO service_role;

-- File unggahan 3 hari terakhir yang belum diperiksa isinya.
CREATE OR REPLACE FUNCTION public.list_unscanned_uploads(p_limit INT DEFAULT 100)
RETURNS TABLE (bucket_id TEXT, name TEXT, created_at TIMESTAMPTZ, size_bytes BIGINT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF to_regclass('storage.objects') IS NULL THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT o.bucket_id::text, o.name::text, o.created_at,
         NULLIF(o.metadata ->> 'size', '')::bigint
  FROM storage.objects o
  WHERE o.bucket_id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
    AND o.created_at > NOW() - INTERVAL '3 days'
    AND NOT EXISTS (
      SELECT 1 FROM app.upload_scans s
      WHERE s.bucket_id = o.bucket_id AND s.name = o.name
    )
  ORDER BY o.created_at
  LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 500);
END;
$$;
REVOKE ALL ON FUNCTION public.list_unscanned_uploads(INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_unscanned_uploads(INT) TO service_role;

-- Simpan hasil pemeriksaan: [{bucket_id, name, result, detected}].
CREATE OR REPLACE FUNCTION public.record_upload_scans(p_items JSONB)
RETURNS INT
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_count INT;
BEGIN
  INSERT INTO app.upload_scans (bucket_id, name, result, detected)
  SELECT i ->> 'bucket_id', i ->> 'name', i ->> 'result', left(i ->> 'detected', 40)
  FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) i
  WHERE i ->> 'bucket_id' IS NOT NULL
    AND i ->> 'name' IS NOT NULL
    AND i ->> 'result' IN ('image', 'not_image', 'removed', 'error')
  ON CONFLICT (bucket_id, name) DO UPDATE
    SET result = EXCLUDED.result, detected = EXCLUDED.detected, scanned_at = NOW();
  GET DIAGNOSTICS v_count = ROW_COUNT;
  -- Catatan pemeriksaan lebih dari 30 hari tidak diperlukan lagi.
  DELETE FROM app.upload_scans WHERE scanned_at < NOW() - INTERVAL '30 days';
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.record_upload_scans(JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_upload_scans(JSONB) TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0100', 'AB-16: file storage hanya bisa diganti pemiliknya, nota tulis-sekali, foto satpam dicek, pemeriksaan isi file')
ON CONFLICT (version) DO NOTHING;
