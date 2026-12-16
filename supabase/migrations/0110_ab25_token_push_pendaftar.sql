-- 0110_ab25_token_push_pendaftar.sql
-- AB-25: token notifikasi milik pendaftar yang ditolak atau batal tidak lagi
-- tertinggal, dan token tidak diam-diam berpindah ke akun lain.
--
-- 1. upsert_push_token: bila token masih tercatat di akun lain (HP dipakai
--    masuk akun berbeda), baris lama dihapus dulu ("pindah akun"), lalu dicatat
--    baru untuk akun pemanggil. Pendaftar yang pendaftarannya tinggal ditolak
--    atau dibatalkan (tidak ada yang menunggu) tidak lagi bisa mendaftarkan token.
-- 2. Pendaftaran dibatalkan -> token akun itu langsung dihapus.
-- 3. Pendaftaran ditolak -> token dihapus setelah notifikasi "Pendaftaran rumah
--    ditolak" selesai dikirim (atau gagal), supaya pemberitahuan itu tetap sampai.
-- Kiriman ke semua warga (send-push, peran all_warga) kini hanya ke akun yang
-- sudah disetujui dan aktif.

CREATE OR REPLACE FUNCTION app.ab25_clear_unapproved_push_tokens(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;
  -- Hanya untuk akun yang belum disetujui dan tidak punya pendaftaran yang
  -- masih menunggu.
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_user_id AND u.is_approved = TRUE)
     OR EXISTS (
       SELECT 1 FROM public.registration_requests rr
       WHERE rr.user_id = p_user_id AND rr.status = 'pending'
     ) THEN
    RETURN;
  END IF;
  DELETE FROM public.push_tokens WHERE user_id = p_user_id;
END;
$$;
REVOKE ALL ON FUNCTION app.ab25_clear_unapproved_push_tokens(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ab25_on_registration_closed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.status = 'cancelled' AND OLD.status IS DISTINCT FROM 'cancelled' THEN
    PERFORM app.ab25_clear_unapproved_push_tokens(NEW.user_id);
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.ab25_on_registration_closed() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_ab25_registration_closed ON public.registration_requests;
CREATE TRIGGER trg_ab25_registration_closed
AFTER UPDATE OF status ON public.registration_requests
FOR EACH ROW
EXECUTE FUNCTION app.ab25_on_registration_closed();

CREATE OR REPLACE FUNCTION app.ab25_on_rejection_notice_done()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.status IN ('sent', 'failed')
     AND OLD.status IS DISTINCT FROM NEW.status
     AND NEW.payload ->> 'type' = 'registration_rejected' THEN
    PERFORM app.ab25_clear_unapproved_push_tokens(NEW.recipient_user_id);
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.ab25_on_rejection_notice_done() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_ab25_rejection_notice_done ON public.notification_outbox;
CREATE TRIGGER trg_ab25_rejection_notice_done
AFTER UPDATE OF status ON public.notification_outbox
FOR EACH ROW
EXECUTE FUNCTION app.ab25_on_rejection_notice_done();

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

  -- AB-25: pendaftar yang ditolak/batal dan tidak sedang menunggu persetujuan
  -- tidak perlu notifikasi komplek. Tidak dianggap galat supaya aplikasi diam.
  IF public.current_app_user_id() IS NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.registration_requests rr
       JOIN public.users u ON u.id = rr.user_id
       WHERE u.auth_uid = v_sub AND rr.status = 'pending'
     ) THEN
    DELETE FROM public.push_tokens WHERE token = v_token AND auth_sub = v_sub;
    RETURN;
  END IF;

  -- AB-25: token masih tercatat di akun lain (HP dipakai masuk akun berbeda).
  -- Hapus baris lama ("pindah akun") lalu catat baru, bukan memindahkan diam-diam.
  DELETE FROM public.push_tokens
  WHERE token = v_token AND auth_sub IS DISTINCT FROM v_sub;

  INSERT INTO public.push_tokens (complex_id, user_id, auth_sub, token, platform, last_seen_at)
  VALUES (v_complex_id, v_user_id, v_sub, v_token, p_platform, NOW())
  ON CONFLICT (token)
  DO UPDATE SET
    complex_id = EXCLUDED.complex_id,
    user_id = EXCLUDED.user_id,
    platform = EXCLUDED.platform,
    last_seen_at = NOW()
  WHERE public.push_tokens.auth_sub = EXCLUDED.auth_sub;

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

-- Bersihkan sisa token pendaftar lama yang sudah ditolak atau batal.
DELETE FROM public.push_tokens pt
USING public.users u
WHERE pt.user_id = u.id
  AND u.is_approved = FALSE
  AND NOT EXISTS (
    SELECT 1 FROM public.registration_requests rr
    WHERE rr.user_id = u.id AND rr.status = 'pending'
  );

INSERT INTO public.schema_migrations (version, description)
VALUES ('0110', 'AB-25: token push pendaftar ditolak/batal dibersihkan dan tidak pindah akun diam-diam')
ON CONFLICT (version) DO NOTHING;
