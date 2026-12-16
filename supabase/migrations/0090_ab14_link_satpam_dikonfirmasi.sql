-- AB-14: link undangan satpam tidak lagi langsung menjadi kunci akun satpam.
--   * Link satpam berlaku 24 jam dan bisa dibuat ulang oleh pengurus
--     (renew_guard_invite); link lama otomatis batal.
--   * Satpam yang ganti HP bisa diberi link baru; akun lama diganti setelah
--     pengurus mengonfirmasi.
--   * Membuka link hanya mencatat permintaan (akun Google, PIN, HP). Akun baru
--     menjadi satpam setelah pengurus menekan "Benar, ini HP <nama>".
--   * Pengurus diberi tahu saat link dipakai; satpam diberi tahu saat HP-nya
--     dikonfirmasi.
--   * Penolakan akun anonim dan batas percobaan sudah ada sejak 0079 (AB-01).

-- Kapan link terakhir dibuka (untuk tampilan pengurus).
ALTER TABLE public.complex_invites
  ADD COLUMN IF NOT EXISTS pending_at TIMESTAMPTZ;

-- Data akun yang menunggu konfirmasi disimpan di skema app (tidak terbaca
-- lewat REST atau Realtime), termasuk hash PIN yang dipilih satpam.
CREATE TABLE IF NOT EXISTS app.guard_link_requests (
  invite_id UUID PRIMARY KEY REFERENCES public.complex_invites(id) ON DELETE CASCADE,
  pending_sub TEXT NOT NULL,
  pending_pin_hash TEXT NOT NULL,
  pending_fingerprint TEXT,
  pending_email TEXT,
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
REVOKE ALL ON app.guard_link_requests FROM PUBLIC, anon, authenticated;

-- 1. Link satpam berlaku 24 jam.
CREATE OR REPLACE FUNCTION app.cap_guard_invite_expiry()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'app'
AS $$
BEGIN
  IF NEW.kind = 'satpam' THEN
    NEW.expires_at := LEAST(
      COALESCE(NEW.expires_at, NOW() + INTERVAL '1 day'),
      COALESCE(NEW.created_at, NOW()) + INTERVAL '1 day');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cap_guard_invite_expiry ON public.complex_invites;
CREATE TRIGGER trg_cap_guard_invite_expiry
  BEFORE INSERT ON public.complex_invites
  FOR EACH ROW EXECUTE FUNCTION app.cap_guard_invite_expiry();

UPDATE public.complex_invites
SET expires_at = LEAST(expires_at, NOW() + INTERVAL '1 day')
WHERE kind = 'satpam' AND used_at IS NULL AND revoked_at IS NULL;

-- 2. Membuka link = permintaan menunggu konfirmasi pengurus.
CREATE OR REPLACE FUNCTION app._accept_guard_invite_impl(p_code text, p_new_pin text, p_device_fingerprint text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_sub TEXT := app.current_sub();
  v_invite complex_invites%ROWTYPE;
  v_guard guards%ROWTYPE;
  v_guard_name TEXT;
  v_guard_auth TEXT;
  v_other_user UUID;
  v_pending app.guard_link_requests%ROWTYPE;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN'
      USING HINT = 'Satpam dengan HP pribadi masuk dengan Google dulu, lalu buka link lagi.';
  END IF;
  IF p_new_pin !~ '^\d{6}$' THEN
    RAISE EXCEPTION 'INVALID_PIN_FORMAT' USING HINT = 'PIN harus 6 angka.';
  END IF;
  IF p_new_pin IN ('000000', '111111', '123456', '654321', '121212') THEN
    RAISE EXCEPTION 'WEAK_PIN' USING HINT = 'PIN terlalu mudah ditebak.';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'satpam'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_REVOKED' USING HINT = 'Link ini sudah dibatalkan. Minta link baru ke koordinator keamanan.';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke koordinator keamanan.';
  END IF;
  IF v_invite.expires_at < NOW() OR v_invite.created_at < NOW() - INTERVAL '1 day' THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Minta link baru ke koordinator keamanan.';
  END IF;
  -- Link yang sedang menunggu konfirmasi untuk akun lain tidak bisa dipakai.
  SELECT * INTO v_pending FROM app.guard_link_requests WHERE invite_id = v_invite.id;
  IF FOUND AND v_pending.pending_sub <> v_sub THEN
    RAISE EXCEPTION 'INVITE_IN_USE'
      USING HINT = 'Link ini sudah dibuka di HP lain. Minta link baru ke koordinator keamanan.';
  END IF;

  SELECT * INTO v_guard FROM guards WHERE id = v_invite.guard_id;
  SELECT auth_uid, full_name INTO v_guard_auth, v_guard_name FROM users WHERE id = v_guard.user_id;
  -- Satpam yang ganti HP/akun boleh memakai link baru: akun lama baru
  -- diganti setelah pengurus mengonfirmasi.
  SELECT id INTO v_other_user FROM users
  WHERE complex_id = v_guard.complex_id AND auth_uid = v_sub AND id <> v_guard.user_id
  LIMIT 1;
  IF v_other_user IS NOT NULL THEN
    RAISE EXCEPTION 'ACCOUNT_IN_USE'
      USING HINT = 'Akun Google ini sudah dipakai sebagai warga atau pengurus di komplek ini. Pakai akun Google lain untuk satpam.';
  END IF;

  INSERT INTO app.guard_link_requests (invite_id, pending_sub, pending_pin_hash, pending_fingerprint, pending_email)
  VALUES (v_invite.id, v_sub, crypt(p_new_pin, gen_salt('bf')), p_device_fingerprint, app.current_email())
  ON CONFLICT (invite_id) DO UPDATE
  SET pending_pin_hash = EXCLUDED.pending_pin_hash,
      pending_fingerprint = EXCLUDED.pending_fingerprint,
      pending_email = EXCLUDED.pending_email,
      requested_at = NOW();
  UPDATE complex_invites SET pending_at = NOW(), updated_at = NOW() WHERE id = v_invite.id;

  IF v_pending.invite_id IS NULL THEN
    PERFORM app.notify_committee(
      v_guard.complex_id, NULL,
      'Satpam membuka link',
      'Link satpam ' || COALESCE(v_guard_name, '') || ' baru dibuka. Buka aplikasi dan konfirmasi bila ini memang HP-nya.',
      jsonb_build_object('type', 'guard_link_pending', 'invite_id', v_invite.id, 'guard_id', v_guard.id));
  END IF;

  RETURN v_guard.id;
END;
$function$;

REVOKE ALL ON FUNCTION app._accept_guard_invite_impl(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- 3. Pengurus membuat link baru (link lama batal).
CREATE OR REPLACE FUNCTION public.renew_guard_invite(p_guard_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $$
DECLARE
  v_complex_id uuid := current_user_complex_id();
  v_guard guards%ROWTYPE;
  v_name text;
  v_code text;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  PERFORM app.check_rate_limit('renew_guard_invite:' || v_complex_id::text, 20, INTERVAL '1 day');
  SELECT * INTO v_guard FROM guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND';
  END IF;
  SELECT full_name INTO v_name FROM users WHERE id = v_guard.user_id;

  UPDATE complex_invites
  SET revoked_at = NOW(), updated_at = NOW()
  WHERE guard_id = p_guard_id AND kind = 'satpam' AND used_at IS NULL AND revoked_at IS NULL;

  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (complex_id, code, kind, guard_id, created_by, expires_at)
  VALUES (v_complex_id, v_code, 'satpam', p_guard_id, current_app_user_id(), NOW() + INTERVAL '1 day');

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, current_app_user_id(), app.session_actor_label(v_complex_id), 'satpam', 'Buat link baru untuk HP satpam',
          'guards', p_guard_id, jsonb_build_object('satpam', v_name));
  RETURN v_code;
END;
$$;

REVOKE ALL ON FUNCTION public.renew_guard_invite(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.renew_guard_invite(uuid) TO authenticated;

-- 4. Daftar HP satpam yang menunggu konfirmasi.
CREATE OR REPLACE FUNCTION public.list_guard_link_requests()
RETURNS TABLE (invite_id uuid, guard_id uuid, guard_name text, email text, requested_at timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'app'
AS $$
DECLARE
  v_complex_id uuid := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN QUERY
  SELECT ci.id, ci.guard_id, u.full_name, r.pending_email, r.requested_at
  FROM complex_invites ci
  JOIN app.guard_link_requests r ON r.invite_id = ci.id
  JOIN guards g ON g.id = ci.guard_id
  JOIN users u ON u.id = g.user_id
  WHERE ci.complex_id = v_complex_id
    AND ci.kind = 'satpam'
    AND ci.used_at IS NULL
    AND ci.revoked_at IS NULL
    AND ci.expires_at >= NOW()
  ORDER BY r.requested_at;
END;
$$;

REVOKE ALL ON FUNCTION public.list_guard_link_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_guard_link_requests() TO authenticated;

-- 5. Pengurus mengonfirmasi atau menolak.
CREATE OR REPLACE FUNCTION public.decide_guard_link(p_invite_id uuid, p_approve boolean)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $$
DECLARE
  v_complex_id uuid := current_user_complex_id();
  v_invite complex_invites%ROWTYPE;
  v_guard guards%ROWTYPE;
  v_name text;
  v_guard_auth text;
  v_req app.guard_link_requests%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE id = p_invite_id AND complex_id = v_complex_id AND kind = 'satpam'
  FOR UPDATE;
  IF FOUND THEN
    SELECT * INTO v_req FROM app.guard_link_requests WHERE invite_id = v_invite.id;
  END IF;
  IF v_invite.id IS NULL OR v_req.invite_id IS NULL
     OR v_invite.used_at IS NOT NULL OR v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Permintaan ini sudah diproses.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Buat link baru untuk satpam ini.';
  END IF;
  SELECT * INTO v_guard FROM guards WHERE id = v_invite.guard_id;
  SELECT full_name, auth_uid INTO v_name, v_guard_auth FROM users WHERE id = v_guard.user_id;

  IF NOT COALESCE(p_approve, FALSE) THEN
    UPDATE complex_invites SET revoked_at = NOW(), updated_at = NOW() WHERE id = v_invite.id;
    DELETE FROM app.guard_link_requests WHERE invite_id = v_invite.id;
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, current_app_user_id(), app.session_actor_label(v_complex_id), 'satpam', 'Tolak HP satpam',
            'guards', v_guard.id, jsonb_build_object('satpam', v_name, 'email', v_req.pending_email));
    RETURN v_guard.id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM users
    WHERE complex_id = v_guard.complex_id AND auth_uid = v_req.pending_sub AND id <> v_guard.user_id
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_IN_USE'
      USING HINT = 'Akun Google ini sudah dipakai sebagai warga atau pengurus di komplek ini.';
  END IF;

  UPDATE users SET auth_uid = v_req.pending_sub, email = COALESCE(email, v_req.pending_email)
  WHERE id = v_guard.user_id;

  UPDATE guards
  SET pin_hash = v_req.pending_pin_hash, failed_pin_attempts = 0, pin_locked_until = NULL
  WHERE id = v_guard.id;
  DELETE FROM app.guard_pin_failures WHERE guard_id = v_guard.id;

  -- Satu satpam hanya aktif di satu HP pribadi; HP lama dinonaktifkan.
  UPDATE devices SET is_active = FALSE
  WHERE complex_id = v_guard.complex_id AND user_id = v_guard.user_id AND is_post_shared = FALSE;
  IF v_req.pending_fingerprint IS NOT NULL THEN
    INSERT INTO devices (complex_id, user_id, device_label, device_fingerprint, is_post_shared)
    VALUES (v_guard.complex_id, v_guard.user_id, 'HP pribadi', v_req.pending_fingerprint, FALSE)
    ON CONFLICT (complex_id, device_fingerprint)
    DO UPDATE SET user_id = EXCLUDED.user_id, is_post_shared = FALSE, is_active = TRUE;
  END IF;

  UPDATE complex_invites
  SET used_by = v_guard.user_id, used_at = NOW(), updated_at = NOW()
  WHERE id = v_invite.id;
  DELETE FROM app.guard_link_requests WHERE invite_id = v_invite.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_req.pending_sub, v_guard.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, current_app_user_id(), app.session_actor_label(v_complex_id), 'satpam', 'Konfirmasi HP satpam',
          'guards', v_guard.id, jsonb_build_object('satpam', v_name, 'email', v_req.pending_email));
  PERFORM app.notify_user(v_complex_id, v_guard.user_id,
    'HP Anda sudah dikonfirmasi',
    'Pengurus sudah mengonfirmasi HP Anda. Silakan masuk shift.',
    jsonb_build_object('type', 'guard_link_approved'));
  RETURN v_guard.id;
END;
$$;

REVOKE ALL ON FUNCTION public.decide_guard_link(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_guard_link(uuid, boolean) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0090', 'AB-14: link satpam 24 jam, bisa dibuat ulang, HP satpam dikonfirmasi pengurus')
ON CONFLICT (version) DO NOTHING;
