-- 0079_ab01_undangan_pengurus_terikat.sql
-- AB-01: undangan pengurus diperketat.
--   * Helper bersama: app.is_anonymous_identity(), app.require_real_account(),
--     app.email_verified(), penghitung batas yang tidak ikut batal saat RPC gagal.
--   * Undangan pengurus dikirim ke nomor WhatsApp, berlaku 10 menit (dicek di
--     server), sekali pakai, maksimal 4 aktif dan 10 per hari per komplek.
--   * Orang yang membuka link baru menjadi pengurus setelah disetujui pengurus
--     inti; sebelum itu belum ada akses pengurus apa pun.
--   * Pengurus yang baru menjabat kurang dari 7 hari (selain ketua) belum bisa
--     mengundang pengurus.
--   * Akun anonim dan akun HP Pos tidak bisa membuka atau menerima undangan.
--   * Pengurus diberi tahu saat ada permintaan dan saat pengurus baru bergabung.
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
-- 3. Undangan pengurus: dikirim ke nomor WhatsApp, berlaku 10 menit, sekali
--    pakai, dan orang yang membuka link baru menjadi pengurus setelah
--    disetujui pengurus inti. Nomor WhatsApp hanya untuk mengirim link; server
--    tidak bisa memastikan nomor itu milik siapa.
-- ---------------------------------------------------------------------------

ALTER TABLE public.complex_invites
  ADD COLUMN IF NOT EXISTS target_user_id UUID REFERENCES public.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS target_phone TEXT;

-- Link pengurus lama yang belum dipakai berlaku terlalu lama: dibatalkan.
UPDATE public.complex_invites
SET revoked_at = NOW()
WHERE kind = 'pengurus'
  AND used_at IS NULL
  AND revoked_at IS NULL;

-- Nomor Indonesia dalam format 62xxxxxxxxxx (tanpa +), NULL bila tidak valid.
CREATE OR REPLACE FUNCTION app.normalize_wa_number(p_phone TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app
AS $$
DECLARE
  v TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
BEGIN
  IF v LIKE '0%' THEN
    v := '62' || substr(v, 2);
  ELSIF v LIKE '8%' THEN
    v := '62' || v;
  END IF;
  IF v !~ '^62[0-9]{8,13}$' THEN
    RETURN NULL;
  END IF;
  RETURN v;
END;
$$;
REVOKE ALL ON FUNCTION app.normalize_wa_number(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.normalize_wa_number(TEXT) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.create_committee_invite(TEXT);

CREATE OR REPLACE FUNCTION public.create_committee_invite(
  p_role_code TEXT,
  p_target_phone TEXT DEFAULT NULL,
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
  v_phone TEXT := app.normalize_wa_number(p_target_phone);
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
    IF v_phone IS NULL THEN
      v_phone := app.normalize_wa_number(v_target.phone);
    END IF;
  END IF;

  IF v_phone IS NULL THEN
    RAISE EXCEPTION 'INVALID_TARGET_PHONE'
      USING HINT = 'Nomor WhatsApp belum benar. Contoh: 0812 3456 7890.';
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
      USING HINT = 'Masih ada 4 link undangan pengurus yang aktif. Tunggu 10 menit atau batalkan link yang tidak dipakai.';
  END IF;
  PERFORM app.check_rate_limit('committee_invite_day:' || v_complex_id::text, 10, INTERVAL '1 day');

  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (
    complex_id, code, kind, committee_role_code, created_by, expires_at, target_user_id, target_phone
  )
  VALUES (
    v_complex_id, v_code, 'pengurus', p_role_code, v_me, NOW() + INTERVAL '10 minutes',
    p_target_user_id, v_phone
  );
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_me,
          COALESCE((SELECT full_name FROM users WHERE id = v_me), 'Pengurus'),
          'committee', 'Buat link undangan pengurus', 'complex_invites',
          jsonb_build_object('role', p_role_code, 'target_phone', v_phone,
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
             ci.target_phone,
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

-- Permintaan bergabung dari orang yang membuka link pengurus.
CREATE TABLE IF NOT EXISTS public.committee_join_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  invite_id UUID NOT NULL REFERENCES public.complex_invites(id) ON DELETE CASCADE,
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  role_code TEXT NOT NULL,
  auth_uid TEXT NOT NULL,
  email TEXT,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  house_block TEXT,
  house_number TEXT,
  house_status TEXT,
  status TEXT NOT NULL DEFAULT 'menunggu'
    CHECK (status IN ('menunggu', 'disetujui', 'ditolak')),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  decided_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  decided_at TIMESTAMPTZ,
  result_user_id UUID REFERENCES public.users(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS committee_join_requests_invite_uq
  ON public.committee_join_requests (invite_id);
CREATE INDEX IF NOT EXISTS committee_join_requests_complex_idx
  ON public.committee_join_requests (complex_id, status, requested_at DESC);
ALTER TABLE public.committee_join_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.committee_join_requests FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Pratinjau undangan: tolak akun anonim, batas per IP, dan beri tahu
--    pembuka link bila permintaannya masih menunggu persetujuan.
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
  v_req committee_join_requests%ROWTYPE;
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

  IF v_res ->> 'status' = 'used' AND v_res ->> 'kind' = 'pengurus' THEN
    SELECT r.* INTO v_req
    FROM committee_join_requests r
    JOIN complex_invites ci ON ci.id = r.invite_id
    WHERE ci.code = v_res ->> 'code' AND r.auth_uid = app.current_sub();
    IF FOUND AND v_req.status IN ('menunggu', 'ditolak') THEN
      RETURN jsonb_build_object(
        'status', CASE v_req.status WHEN 'menunggu' THEN 'pending_approval' ELSE 'rejected' END,
        'kind', 'pengurus',
        'code', v_res ->> 'code'
      );
    END IF;
  END IF;
  RETURN v_res;
END;
$$;

REVOKE ALL ON FUNCTION public.preview_invite(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preview_invite(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Membuka link pengurus: membuat permintaan yang menunggu persetujuan.
--    Belum ada akses pengurus apa pun sampai pengurus inti menyetujui.
-- ---------------------------------------------------------------------------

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
#variable_conflict use_column
DECLARE
  v_sub TEXT := app.current_sub();
  v_ip TEXT := app.client_ip();
  v_invite complex_invites%ROWTYPE;
  v_req committee_join_requests%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_house_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_user_id UUID;
  v_has_house BOOLEAN;
  v_role_label TEXT;
  v_request_id UUID;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google untuk menerima undangan pengurus.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  PERFORM app.check_rate_limit('accept_invite:' || v_sub, 10, INTERVAL '1 hour');
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('accept_invite_ip:' || v_ip, 30, INTERVAL '1 hour');
  END IF;

  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND kind = 'pengurus'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND' USING HINT = 'Kode undangan tidak ditemukan. Periksa lagi link-nya.';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_REVOKED' USING HINT = 'Link ini sudah dibatalkan. Minta link baru ke pengurus.';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    SELECT * INTO v_req FROM committee_join_requests
    WHERE invite_id = v_invite.id AND auth_uid = v_sub;
    IF FOUND AND v_req.status = 'menunggu' THEN
      RETURN jsonb_build_object('status', 'pending_approval', 'request_id', v_req.id,
                                'complex_id', v_invite.complex_id,
                                'role_code', v_invite.committee_role_code);
    END IF;
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke pengurus.';
  END IF;
  -- Kedaluwarsa dihitung di server, bukan dari jam HP.
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED'
      USING HINT = 'Link ini sudah lewat 10 menit. Minta pengurus mengirim link baru.';
  END IF;

  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama lengkap Anda.';
  END IF;
  IF length(regexp_replace(v_phone, '[^0-9]', '', 'g')) < 9 THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_invite.complex_id AND auth_uid = v_sub;
  IF v_user_id IS NOT NULL AND v_user_id = v_invite.created_by THEN
    RAISE EXCEPTION 'INVALID_TARGET' USING HINT = 'Link ini untuk orang lain, bukan untuk Anda sendiri.';
  END IF;
  v_has_house := v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM house_members hm
    WHERE hm.user_id = v_user_id AND hm.complex_id = v_invite.complex_id AND hm.is_active = TRUE
  );
  IF NOT v_has_house THEN
    IF v_block = '' OR v_number = '' THEN
      RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah Anda di komplek ini.';
    END IF;
    IF p_house_status NOT IN ('occupied', 'rented') THEN
      RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih dihuni sendiri atau disewa.';
    END IF;
  END IF;
  IF v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.user_id = v_user_id AND cr.complex_id = v_invite.complex_id
      AND cr.code = v_invite.committee_role_code AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
  ) THEN
    RAISE EXCEPTION 'ALREADY_MEMBER' USING HINT = 'Anda sudah memegang jabatan ini di komplek tersebut.';
  END IF;

  INSERT INTO committee_join_requests (
    invite_id, complex_id, role_code, auth_uid, email, full_name, phone,
    house_block, house_number, house_status
  )
  VALUES (
    v_invite.id, v_invite.complex_id, v_invite.committee_role_code, v_sub, app.current_email(),
    trim(p_full_name), v_phone,
    CASE WHEN v_has_house THEN NULL ELSE v_block END,
    CASE WHEN v_has_house THEN NULL ELSE v_number END,
    CASE WHEN v_has_house THEN NULL ELSE p_house_status END
  )
  RETURNING id INTO v_request_id;

  -- Sekali pakai: link langsung tertutup begitu dibuka dan diisi.
  UPDATE complex_invites SET used_at = NOW() WHERE id = v_invite.id;

  SELECT cr.display_name INTO v_role_label
  FROM committee_roles cr
  WHERE cr.complex_id = v_invite.complex_id AND cr.code = v_invite.committee_role_code;

  PERFORM app.notify_committee(
    v_invite.complex_id,
    NULL,
    'Setujui pengurus baru?',
    trim(p_full_name) || ' (' || coalesce(app.current_email(), 'tanpa email') || ') membuka link undangan '
      || coalesce(v_role_label, v_invite.committee_role_code)
      || '. Setujui kalau Anda memang mengundang orang ini.',
    jsonb_build_object('type', 'committee_join_request', 'request_id', v_request_id)
  );

  RETURN jsonb_build_object('status', 'pending_approval', 'request_id', v_request_id,
                            'complex_id', v_invite.complex_id,
                            'role_code', v_invite.committee_role_code);
END;
$$;

REVOKE ALL ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- Daftar permintaan untuk pengurus inti.
CREATE OR REPLACE FUNCTION public.list_committee_join_requests()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus inti yang bisa melihat permintaan ini.';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.is_open DESC, x.requested_at DESC)
    FROM (
      SELECT r.id, r.role_code,
             coalesce(cr.display_name, r.role_code) AS role_label,
             r.full_name, r.email, r.phone,
             CASE WHEN r.house_block IS NULL THEN NULL
                  ELSE r.house_block || '-' || r.house_number END AS house_label,
             coalesce(inviter.full_name, 'Pengurus') AS invited_by_name,
             ci.target_phone AS invited_phone,
             r.status, r.status = 'menunggu' AS is_open,
             r.requested_at, r.decided_at,
             decider.full_name AS decided_by_name
      FROM committee_join_requests r
      JOIN complex_invites ci ON ci.id = r.invite_id
      LEFT JOIN committee_roles cr ON cr.complex_id = r.complex_id AND cr.code = r.role_code
      LEFT JOIN users inviter ON inviter.id = ci.created_by
      LEFT JOIN users decider ON decider.id = r.decided_by
      WHERE r.complex_id = v_complex_id
        AND (r.status = 'menunggu' OR r.requested_at > NOW() - INTERVAL '30 days')
      ORDER BY r.requested_at DESC
      LIMIT 50
    ) x
  ), '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.list_committee_join_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_committee_join_requests() TO authenticated;

-- Setujui atau tolak. Saat disetujui, akun pembuka link baru dibuatkan
-- jabatan pengurus dan pengajuan rumahnya.
CREATE OR REPLACE FUNCTION public.decide_committee_join_request(
  p_request_id UUID,
  p_approve BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_me UUID := current_app_user_id();
  v_req committee_join_requests%ROWTYPE;
  v_user_id UUID;
  v_role_id UUID;
  v_role_label TEXT;
  v_house_id UUID;
  v_reg_id UUID;
BEGIN
  PERFORM app.require_real_account();
  SELECT * INTO v_req FROM committee_join_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_complex_id IS NULL OR v_req.complex_id <> v_complex_id THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Permintaan tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus inti yang bisa menyetujui pengurus baru.';
  END IF;
  IF v_req.auth_uid = app.current_sub() THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Permintaan sendiri disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'menunggu' THEN
    RAISE EXCEPTION 'JOIN_REQUEST_CLOSED' USING HINT = 'Permintaan ini sudah diputuskan.';
  END IF;

  SELECT cr.id, cr.display_name INTO v_role_id, v_role_label
  FROM committee_roles cr
  WHERE cr.complex_id = v_req.complex_id AND cr.code = v_req.role_code;

  IF NOT coalesce(p_approve, FALSE) THEN
    UPDATE committee_join_requests
    SET status = 'ditolak', decided_by = v_me, decided_at = NOW()
    WHERE id = v_req.id;
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
    VALUES (v_complex_id, v_me, COALESCE((SELECT full_name FROM users WHERE id = v_me), 'Pengurus'),
            'committee', 'Tolak permintaan pengurus', 'committee_join_requests',
            jsonb_build_object('request_id', v_req.id, 'role', v_req.role_code, 'email', v_req.email));
    RETURN jsonb_build_object('status', 'ditolak');
  END IF;

  IF v_req.requested_at < NOW() - INTERVAL '7 days' THEN
    RAISE EXCEPTION 'JOIN_REQUEST_EXPIRED'
      USING HINT = 'Permintaan ini sudah lebih dari 7 hari. Kirim link undangan baru.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_req.complex_id AND auth_uid = v_req.auth_uid;
  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_req.complex_id, v_req.auth_uid, v_req.full_name, v_req.phone,
            v_req.email, 'warga', TRUE);
  ELSE
    UPDATE users SET phone = CASE WHEN coalesce(phone, '') = '' THEN v_req.phone ELSE phone END
    WHERE id = v_user_id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM committee_terms ct
    WHERE ct.user_id = v_user_id AND ct.role_id = v_role_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
  ) THEN
    RAISE EXCEPTION 'ALREADY_MEMBER' USING HINT = 'Orang ini sudah memegang jabatan tersebut.';
  END IF;

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_req.complex_id, v_user_id, v_role_id, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF v_req.house_block IS NOT NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id AND upper(block) = v_req.house_block
      AND ltrim(upper(number), '0') = ltrim(v_req.house_number, '0');
    SELECT id INTO v_reg_id FROM registration_requests
    WHERE complex_id = v_req.complex_id AND user_id = v_user_id AND status = 'pending'
    LIMIT 1;
    IF v_reg_id IS NULL THEN
      INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number, member_type)
      VALUES (v_req.complex_id, v_user_id, v_house_id, v_req.house_block, v_req.house_number,
              CASE WHEN v_req.house_status = 'rented' THEN 'tenant' ELSE 'owner' END)
      RETURNING id INTO v_reg_id;
    END IF;
  END IF;

  UPDATE complex_invites SET used_by = v_user_id WHERE id = v_req.invite_id;
  UPDATE committee_join_requests
  SET status = 'disetujui', decided_by = v_me, decided_at = NOW(), result_user_id = v_user_id
  WHERE id = v_req.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_req.auth_uid, v_req.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_req.complex_id, v_me, COALESCE((SELECT full_name FROM users WHERE id = v_me), 'Pengurus'),
          'committee', 'Setujui pengurus baru', 'committee_terms', v_user_id,
          jsonb_build_object('role', v_req.role_code, 'name', v_req.full_name, 'email', v_req.email,
                             'house', coalesce(v_req.house_block || '-' || v_req.house_number, 'sudah ada')));

  PERFORM app.notify_committee(
    v_req.complex_id,
    ARRAY[v_user_id, v_me],
    'Pengurus baru bergabung',
    v_req.full_name || ' bergabung sebagai ' || coalesce(v_role_label, v_req.role_code)
      || '. Kalau Anda tidak mengenal orang ini, segera periksa di daftar pengurus.',
    jsonb_build_object('type', 'committee_joined', 'user_id', v_user_id, 'role_code', v_req.role_code)
  );

  RETURN jsonb_build_object('status', 'disetujui', 'user_id', v_user_id,
                            'registration_request_id', v_reg_id);
END;
$$;
REVOKE ALL ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) TO authenticated;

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
