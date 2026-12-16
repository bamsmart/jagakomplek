-- 0102_ab18_batas_notifikasi.sql
-- AB-18: batas notifikasi dari ganti nomor WA, pengumuman, dan token push.
--
--   1. Ganti nomor WA: satu permintaan menunggu per akun; permintaan baru
--      menggantikan yang lama tanpa notifikasi baru; paling banyak 3 per minggu.
--   2. Pengumuman: paling banyak 5 per hari per komplek yang dikirim sebagai
--      notifikasi; selebihnya tetap terbit tanpa notifikasi. Pengumuman
--      "penting" paling banyak 1 per hari; berikutnya terbit sebagai biasa.
--   3. push_tokens: paling banyak 3 token per akun (yang paling lama dihapus),
--      hanya lewat upsert_push_token (tulis langsung lewat REST dicabut),
--      panjang token paling banyak 4096 karakter.

-- ---------------------------------------------------------------------------
-- 1. Ganti nomor WA
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.update_my_profile(
  p_full_name TEXT DEFAULT NULL,
  p_new_phone TEXT DEFAULT NULL,
  p_emergency_name TEXT DEFAULT NULL,
  p_emergency_phone TEXT DEFAULT NULL,
  p_whatsapp_reminder BOOLEAN DEFAULT NULL,
  p_mark_complete BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user users%ROWTYPE;
  v_new_phone TEXT := regexp_replace(coalesce(p_new_phone, ''), '[^0-9+]', '', 'g');
  v_em_phone TEXT := regexp_replace(coalesce(p_emergency_phone, ''), '[^0-9+]', '', 'g');
  v_phone_requested BOOLEAN := FALSE;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_user FROM users WHERE id = current_app_user_id() FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_full_name IS NOT NULL AND length(trim(p_full_name)) < 3 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Isi nama lengkap.';
  END IF;
  IF v_new_phone <> '' AND v_new_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_em_phone <> '' AND v_em_phone !~ '^\+?[0-9]{6,15}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Nomor kontak darurat belum benar.';
  END IF;

  UPDATE users SET
    full_name = CASE WHEN p_full_name IS NULL THEN full_name ELSE trim(p_full_name) END,
    emergency_contact_name = CASE WHEN p_emergency_name IS NULL THEN emergency_contact_name
                                  ELSE nullif(trim(p_emergency_name), '') END,
    emergency_contact_phone = CASE WHEN p_emergency_phone IS NULL THEN emergency_contact_phone
                                   ELSE nullif(v_em_phone, '') END,
    whatsapp_reminder_enabled = coalesce(p_whatsapp_reminder, whatsapp_reminder_enabled),
    profile_completed_at = CASE WHEN p_mark_complete THEN coalesce(profile_completed_at, NOW())
                                ELSE profile_completed_at END
  WHERE id = v_user.id;

  -- Nomor WA belum ada: langsung disimpan. Ganti nomor: diajukan ke pengurus.
  IF v_new_phone <> '' AND v_new_phone <> coalesce(v_user.phone, '') THEN
    IF coalesce(v_user.phone, '') !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
      UPDATE users SET phone = v_new_phone WHERE id = v_user.id;
    ELSIF v_new_phone IS DISTINCT FROM v_user.pending_phone THEN
      -- AB-18: paling banyak 3 permintaan ganti nomor per minggu.
      BEGIN
        PERFORM app.check_rate_limit('phone_change:' || v_user.id::text, 3, INTERVAL '7 days');
      EXCEPTION WHEN raise_exception THEN
        RAISE EXCEPTION 'RATE_LIMITED'
          USING HINT = 'Ganti nomor WA paling banyak 3 kali seminggu. Coba lagi minggu depan.';
      END;
      UPDATE users SET pending_phone = v_new_phone, pending_phone_requested_at = NOW()
      WHERE id = v_user.id;
      v_phone_requested := TRUE;
      -- AB-18: hanya satu permintaan menunggu per akun. Permintaan baru
      -- menggantikan yang lama tanpa notifikasi baru ke pengurus.
      IF v_user.pending_phone IS NULL THEN
        INSERT INTO notification_outbox (complex_id, recipient_role, channel, title, body, payload)
        VALUES (v_user.complex_id, 'sekretaris', 'umum', 'Permintaan ganti nomor WA',
                format('%s minta nomor WA diganti.', v_user.full_name),
                jsonb_build_object('type', 'phone_change_requested', 'user_id', v_user.id));
      END IF;
    ELSE
      -- Nomor yang sama sudah menunggu persetujuan.
      v_phone_requested := TRUE;
    END IF;
  END IF;

  RETURN jsonb_build_object('phone_change_requested', v_phone_requested);
END;
$$;
REVOKE ALL ON FUNCTION public.update_my_profile(TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_profile(TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Pengumuman
-- ---------------------------------------------------------------------------
-- Awal hari ini (WIB) dalam UTC.
CREATE OR REPLACE FUNCTION app.wib_day_start(p_at TIMESTAMPTZ DEFAULT NOW())
RETURNS TIMESTAMPTZ
LANGUAGE sql
STABLE
AS $$
  SELECT ((p_at AT TIME ZONE 'Asia/Jakarta')::date)::timestamp AT TIME ZONE 'Asia/Jakarta';
$$;

CREATE OR REPLACE FUNCTION public.trg_outbox_on_announcement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  -- AB-18: paling banyak 5 pengumuman per hari per komplek yang dikirim
  -- sebagai notifikasi. Selebihnya tetap terbit dan bisa dibaca di aplikasi.
  IF (
    SELECT count(*) FROM announcements a
    WHERE a.complex_id = NEW.complex_id
      AND a.id <> NEW.id
      AND a.published_at >= app.wib_day_start(NEW.published_at)
      AND a.published_at < app.wib_day_start(NEW.published_at) + INTERVAL '1 day'
  ) >= 5 THEN
    RETURN NEW;
  END IF;

  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    NEW.title,
    left(NEW.body, 140),
    jsonb_build_object('type', 'announcement', 'announcement_id', NEW.id)
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.id <> coalesce(NEW.published_by, '00000000-0000-0000-0000-000000000000'::uuid);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.trg_outbox_on_announcement() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trg_outbox_on_announcement() TO service_role;

CREATE OR REPLACE FUNCTION public.publish_announcement(
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_title TEXT := trim(COALESCE(p_title, ''));
  v_body TEXT := trim(COALESCE(p_body, ''));
  v_important BOOLEAN := COALESCE(p_is_important, FALSE);
  v_downgraded BOOLEAN := FALSE;
  v_today_count INTEGER;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang dapat menerbitkan pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;

  -- Urutkan penerbitan per komplek supaya hitungan harian tepat.
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || v_complex_id::text));

  -- AB-18: pengumuman penting paling banyak 1 per hari.
  IF v_important AND EXISTS (
    SELECT 1 FROM announcements a
    WHERE a.complex_id = v_complex_id
      AND a.is_important
      AND a.published_at >= app.wib_day_start()
  ) THEN
    v_important := FALSE;
    v_downgraded := TRUE;
  END IF;
  SELECT count(*) INTO v_today_count
  FROM announcements a
  WHERE a.complex_id = v_complex_id
    AND a.published_at >= app.wib_day_start();

  INSERT INTO announcements (
    complex_id, title, body, is_important, published_by
  ) VALUES (
    v_complex_id, left(v_title, 160), left(v_body, 2000), v_important, v_user_id
  )
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'announcements', 'announcements', v_id, 'Terbitkan pengumuman', jsonb_build_object('title', left(v_title, 160))
  );

  RETURN jsonb_build_object(
    'announcement_id', v_id,
    'push_sent', v_today_count < 5,
    'important_downgraded', v_downgraded
  );
END;
$$;
REVOKE ALL ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. Token push
-- ---------------------------------------------------------------------------
ALTER TABLE public.push_tokens
  DROP CONSTRAINT IF EXISTS push_tokens_token_length;
ALTER TABLE public.push_tokens
  ADD CONSTRAINT push_tokens_token_length CHECK (length(token) BETWEEN 1 AND 4096) NOT VALID;

-- Aplikasi hanya membaca dan menghapus tokennya sendiri; menulis lewat RPC.
DROP POLICY IF EXISTS rls_push_tokens_self ON public.push_tokens;
DROP POLICY IF EXISTS rls_push_tokens_self_read ON public.push_tokens;
DROP POLICY IF EXISTS rls_push_tokens_self_delete ON public.push_tokens;
CREATE POLICY rls_push_tokens_self_read ON public.push_tokens
FOR SELECT USING (auth_sub = (SELECT app.current_sub()));
CREATE POLICY rls_push_tokens_self_delete ON public.push_tokens
FOR DELETE USING (auth_sub = (SELECT app.current_sub()));
REVOKE INSERT, UPDATE ON public.push_tokens FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.upsert_push_token(p_token TEXT, p_platform TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := COALESCE(public.current_user_complex_id(), app.current_registration_complex_id());
  v_user_id UUID := COALESCE(public.current_app_user_id(), app.current_identity_user_id(v_complex_id));
  v_token TEXT := btrim(COALESCE(p_token, ''));
BEGIN
  IF v_sub IS NULL OR v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_token) = 0 OR length(v_token) > 4096 THEN
    RAISE EXCEPTION 'INVALID_PUSH_TOKEN'
      USING HINT = 'Token notifikasi tidak valid.';
  END IF;
  INSERT INTO public.push_tokens (complex_id, user_id, auth_sub, token, platform, last_seen_at)
  VALUES (v_complex_id, v_user_id, v_sub, v_token, p_platform, NOW())
  ON CONFLICT (token)
  DO UPDATE SET
    complex_id = EXCLUDED.complex_id,
    user_id = EXCLUDED.user_id,
    auth_sub = EXCLUDED.auth_sub,
    platform = EXCLUDED.platform,
    last_seen_at = NOW();

  -- AB-18: paling banyak 3 token per akun; yang paling lama tidak dipakai dihapus.
  DELETE FROM public.push_tokens pt
  WHERE pt.auth_sub = v_sub
    AND pt.id NOT IN (
      SELECT k.id FROM public.push_tokens k
      WHERE k.auth_sub = v_sub
      ORDER BY k.last_seen_at DESC, k.created_at DESC
      LIMIT 3
    );
END;
$$;
REVOKE ALL ON FUNCTION public.upsert_push_token(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_push_token(TEXT, TEXT) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0102', 'AB-18: batas ganti nomor WA, notifikasi pengumuman, dan token push per akun')
ON CONFLICT (version) DO NOTHING;
