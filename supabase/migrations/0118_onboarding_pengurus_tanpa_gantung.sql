-- 0118_onboarding_pengurus_tanpa_gantung.sql
-- Onboarding pengurus tanpa alur menggantung (lihat docs/usecase/Onboarding.md).
--   * Satu rumah hanya boleh satu pengurus: calon pengurus yang mengisi rumah
--     yang sudah dipakai pengurus lain (atau calon pengurus lain yang masih
--     menunggu) ditolak dengan HOUSE_HAS_COMMITTEE dan pesan yang jelas. Dicek
--     saat membuat undangan untuk warga terpilih, saat link dibuka, dan sekali
--     lagi saat pengurus inti menekan Setujui.
--   * Permintaan pengurus yang 24 jam tidak diputuskan menjadi 'kedaluwarsa'
--     (dulu tetap 'menunggu' selamanya dan tombol Setujui gagal).
--   * Pembuka link bisa membatalkan permintaannya sendiri ('dibatalkan').
--   * preview_invite memberi tahu pembuka link bila permintaannya ditolak,
--     kedaluwarsa, atau dibatalkan, supaya layar menunggu punya jalan keluar.
--   * list_invites ikut mengirim status permintaan pengurus dan tanda HP
--     satpam yang menunggu konfirmasi, supaya aplikasi pengurus memuat ulang
--     kartu persetujuan setiap kali undangan berubah (complex_invites ada di
--     realtime) dan bisa menghitungnya di "Perlu tindakan".
--   * Saat akun dihapus, pendaftaran dan permintaan pengurus yang masih
--     menunggu ikut ditutup.

-- ---------------------------------------------------------------------------
-- 1. Status baru permintaan pengurus
-- ---------------------------------------------------------------------------

ALTER TABLE public.committee_join_requests
  DROP CONSTRAINT IF EXISTS committee_join_requests_status_check;
ALTER TABLE public.committee_join_requests
  ADD CONSTRAINT committee_join_requests_status_check
  CHECK (status IN ('menunggu', 'disetujui', 'ditolak', 'kedaluwarsa', 'dibatalkan'));

-- Menutup permintaan yang 24 jam tidak diputuskan. Dipanggil oleh RPC yang
-- membaca permintaan dan oleh pg_cron tiap jam.
CREATE OR REPLACE FUNCTION app.expire_committee_join_requests(p_complex_id UUID DEFAULT NULL)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  WITH closed AS (
    UPDATE public.committee_join_requests
    SET status = 'kedaluwarsa', decided_at = NOW()
    WHERE status = 'menunggu'
      AND requested_at < NOW() - INTERVAL '24 hours'
      AND (p_complex_id IS NULL OR complex_id = p_complex_id)
    RETURNING invite_id
  ),
  touched AS (
    -- Sentuh undangannya supaya HP pengurus memuat ulang lewat realtime.
    UPDATE public.complex_invites ci
    SET updated_at = NOW()
    FROM closed
    WHERE ci.id = closed.invite_id
    RETURNING ci.id
  )
  SELECT count(*) INTO v_count FROM touched;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION app.expire_committee_join_requests(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.expire_committee_join_requests(UUID) TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-committee-join-requests-expire',
      '20 * * * *',
      $cron$SELECT app.expire_committee_join_requests();$cron$
    );
  ELSE
    RAISE WARNING 'pg_cron tidak tersedia: permintaan pengurus kedaluwarsa hanya ditutup saat daftar dibuka.';
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Satu rumah satu pengurus
--    Mengembalikan pemakai rumah itu: pengurus aktif yang tinggal di rumah
--    tersebut (anggota rumah aktif, atau pendaftaran rumahnya masih menunggu),
--    atau calon pengurus lain yang permintaannya masih menunggu. Orang yang
--    sama (p_skip_user / p_skip_auth_uid) tidak dihitung.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.house_committee_holder(
  p_complex_id UUID,
  p_block TEXT,
  p_number TEXT,
  p_skip_user UUID DEFAULT NULL,
  p_skip_auth_uid TEXT DEFAULT NULL,
  p_skip_request UUID DEFAULT NULL
)
RETURNS TABLE (holder_name TEXT, holder_role TEXT, is_candidate BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  WITH target AS (
    SELECT app.normalize_house_block(p_block) AS b,
           app.normalize_house_number(p_number) AS n
  ),
  officers AS (
    SELECT DISTINCT ON (u.id)
           u.id AS user_id, u.auth_uid, u.full_name,
           coalesce(cr.display_name, cr.code) AS role_label
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    JOIN users u ON u.id = ct.user_id AND u.is_active = TRUE
    WHERE ct.complex_id = p_complex_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    ORDER BY u.id, cr.code = 'ketua' DESC
  )
  SELECT o.full_name, o.role_label, FALSE
  FROM officers o, target t
  WHERE (p_skip_user IS NULL OR o.user_id <> p_skip_user)
    AND (p_skip_auth_uid IS NULL OR o.auth_uid IS DISTINCT FROM p_skip_auth_uid)
    AND (
      EXISTS (
        SELECT 1 FROM house_members hm
        JOIN houses h ON h.id = hm.house_id
        WHERE hm.user_id = o.user_id AND hm.complex_id = p_complex_id AND hm.is_active = TRUE
          AND app.normalize_house_block(h.block) = t.b
          AND app.normalize_house_number(h.number) = t.n
      )
      OR EXISTS (
        SELECT 1 FROM registration_requests rr
        LEFT JOIN houses h ON h.id = rr.house_id
        WHERE rr.user_id = o.user_id AND rr.complex_id = p_complex_id AND rr.status = 'pending'
          AND app.normalize_house_block(coalesce(h.block, rr.proposed_block)) = t.b
          AND app.normalize_house_number(coalesce(h.number, rr.proposed_number)) = t.n
      )
    )
  UNION ALL
  SELECT r.full_name, coalesce(cr.display_name, r.role_code), TRUE
  FROM committee_join_requests r
  LEFT JOIN committee_roles cr ON cr.complex_id = r.complex_id AND cr.code = r.role_code
  CROSS JOIN target t
  WHERE r.complex_id = p_complex_id
    AND r.status = 'menunggu'
    AND r.requested_at >= NOW() - INTERVAL '24 hours'
    AND r.house_block IS NOT NULL
    AND (p_skip_request IS NULL OR r.id <> p_skip_request)
    AND (p_skip_auth_uid IS NULL OR r.auth_uid <> p_skip_auth_uid)
    AND app.normalize_house_block(r.house_block) = t.b
    AND app.normalize_house_number(r.house_number) = t.n
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION app.house_committee_holder(UUID, TEXT, TEXT, UUID, TEXT, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.house_committee_holder(UUID, TEXT, TEXT, UUID, TEXT, UUID) TO service_role;

-- Rumah-rumah aktif milik seorang warga (untuk calon pengurus yang sudah
-- tinggal di komplek dan tidak mengisi alamat).
CREATE OR REPLACE FUNCTION app.user_house_addresses(p_user_id UUID, p_complex_id UUID)
RETURNS TABLE (block TEXT, number TEXT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT h.block, h.number
  FROM house_members hm
  JOIN houses h ON h.id = hm.house_id
  WHERE hm.user_id = p_user_id AND hm.complex_id = p_complex_id AND hm.is_active = TRUE;
$$;
REVOKE ALL ON FUNCTION app.user_house_addresses(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.user_house_addresses(UUID, UUID) TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Membuat undangan untuk warga terpilih: tolak bila rumahnya sudah punya
--    pengurus lain.
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.create_committee_invite(TEXT, TEXT, UUID) RENAME TO _create_committee_invite_impl;
ALTER FUNCTION public._create_committee_invite_impl(TEXT, TEXT, UUID) SET SCHEMA app;
REVOKE ALL ON FUNCTION app._create_committee_invite_impl(TEXT, TEXT, UUID) FROM PUBLIC, anon, authenticated;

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
  v_house RECORD;
  v_holder RECORD;
BEGIN
  IF p_target_user_id IS NOT NULL AND v_complex_id IS NOT NULL
     AND app.is_executive_committee(v_complex_id) THEN
    FOR v_house IN SELECT * FROM app.user_house_addresses(p_target_user_id, v_complex_id) LOOP
      SELECT * INTO v_holder
      FROM app.house_committee_holder(v_complex_id, v_house.block, v_house.number, p_target_user_id);
      IF FOUND THEN
        RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
          USING HINT = format(
            'Rumah %s-%s sudah dipakai %s (%s). Satu rumah hanya boleh satu pengurus. Pilih warga dari rumah lain.',
            v_house.block, v_house.number, v_holder.holder_name, v_holder.holder_role);
      END IF;
    END LOOP;
  END IF;
  RETURN app._create_committee_invite_impl(p_role_code, p_target_phone, p_target_user_id);
END;
$$;
REVOKE ALL ON FUNCTION public.create_committee_invite(TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_committee_invite(TEXT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Membuka link pengurus (sama dengan 0079, ditambah cek satu rumah satu
--    pengurus). Pesan untuk pembuka link tidak menyebut nama pengurus lain,
--    karena orang itu belum menjadi anggota komplek.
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
  v_house RECORD;
  v_holder RECORD;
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
    PERFORM app.expire_committee_join_requests(v_invite.complex_id);
    SELECT * INTO v_req FROM committee_join_requests
    WHERE invite_id = v_invite.id AND auth_uid = v_sub;
    IF FOUND AND v_req.status = 'menunggu' THEN
      RETURN jsonb_build_object('status', 'pending_approval', 'request_id', v_req.id,
                                'complex_id', v_invite.complex_id,
                                'role_code', v_invite.committee_role_code);
    END IF;
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke pengurus.';
  END IF;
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

  -- Satu rumah satu pengurus. Link belum terpakai bila ditolak di sini, jadi
  -- pembuka link bisa memperbaiki alamat selama link masih berlaku.
  IF v_has_house THEN
    FOR v_house IN SELECT * FROM app.user_house_addresses(v_user_id, v_invite.complex_id) LOOP
      SELECT * INTO v_holder
      FROM app.house_committee_holder(v_invite.complex_id, v_house.block, v_house.number,
                                      v_user_id, v_sub);
      IF FOUND THEN
        RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
          USING HINT = format(
            'Rumah Anda (%s-%s) sudah tercatat sebagai rumah pengurus lain. Satu rumah hanya boleh satu pengurus. Hubungi ketua yang mengundang Anda.',
            v_house.block, v_house.number);
      END IF;
    END LOOP;
  ELSE
    SELECT * INTO v_holder
    FROM app.house_committee_holder(v_invite.complex_id, v_block, v_number, v_user_id, v_sub);
    IF FOUND THEN
      RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
        USING HINT = format(
          'Rumah %s-%s sudah dipakai pengurus lain. Satu rumah hanya boleh satu pengurus. Periksa lagi blok dan nomor rumah Anda, atau hubungi ketua yang mengundang Anda.',
          v_block, v_number);
    END IF;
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

-- ---------------------------------------------------------------------------
-- 5. Pembuka link membatalkan permintaannya sendiri.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.cancel_my_committee_join_request(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_req committee_join_requests%ROWTYPE;
BEGIN
  PERFORM app.require_real_account();
  SELECT r.* INTO v_req
  FROM committee_join_requests r
  JOIN complex_invites ci ON ci.id = r.invite_id
  WHERE ci.code = app.normalize_invite_code(p_code) AND r.auth_uid = v_sub
  FOR UPDATE OF r;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Permintaan tidak ditemukan.';
  END IF;
  IF v_req.status <> 'menunggu' THEN
    RAISE EXCEPTION 'JOIN_REQUEST_CLOSED' USING HINT = 'Permintaan ini sudah diputuskan pengurus.';
  END IF;
  UPDATE committee_join_requests
  SET status = 'dibatalkan', decided_at = NOW()
  WHERE id = v_req.id;
  UPDATE complex_invites SET updated_at = NOW() WHERE id = v_req.invite_id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_req.complex_id, NULL, v_req.full_name, 'committee', 'Batalkan permintaan pengurus',
          'committee_join_requests', jsonb_build_object('request_id', v_req.id, 'role', v_req.role_code));
  RETURN jsonb_build_object('status', 'dibatalkan');
END;
$$;
REVOKE ALL ON FUNCTION public.cancel_my_committee_join_request(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_committee_join_request(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Daftar permintaan untuk pengurus inti: kedaluwarsa ditutup dulu, dan
--    setiap baris membawa peringatan bila rumahnya sudah punya pengurus.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.list_committee_join_requests()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus inti yang bisa melihat permintaan ini.';
  END IF;
  PERFORM app.expire_committee_join_requests(v_complex_id);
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
             r.requested_at + INTERVAL '24 hours' AS expires_at,
             decider.full_name AS decided_by_name,
             CASE WHEN r.status = 'menunggu' AND r.house_block IS NOT NULL THEN (
               SELECT format('Rumah %s-%s sudah dipakai %s (%s).',
                             r.house_block, r.house_number, h.holder_name, h.holder_role)
               FROM app.house_committee_holder(r.complex_id, r.house_block, r.house_number,
                                               NULL, r.auth_uid, r.id) h
             ) END AS house_conflict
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

-- ---------------------------------------------------------------------------
-- 7. Setujui atau tolak. Perubahan dari 0079:
--    * pesan JOIN_REQUEST_CLOSED menyebut dibatalkan atau kedaluwarsa;
--    * Setujui dicek lagi terhadap aturan satu rumah satu pengurus;
--    * menolak ikut menyentuh undangan supaya HP pengurus lain memuat ulang;
--    * pembuka link diberi notifikasi saat disetujui (dan saat ditolak bila
--      dia sudah warga komplek ini).
-- ---------------------------------------------------------------------------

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
  v_house RECORD;
  v_holder RECORD;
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
    RAISE EXCEPTION 'JOIN_REQUEST_CLOSED' USING HINT = CASE v_req.status
      WHEN 'dibatalkan' THEN 'Permintaan ini sudah dibatalkan oleh orangnya.'
      WHEN 'kedaluwarsa' THEN 'Permintaan ini sudah lewat 24 jam. Kirim link undangan baru kalau masih perlu.'
      ELSE 'Permintaan ini sudah diputuskan.'
    END;
  END IF;

  SELECT cr.id, cr.display_name INTO v_role_id, v_role_label
  FROM committee_roles cr
  WHERE cr.complex_id = v_req.complex_id AND cr.code = v_req.role_code;

  IF NOT coalesce(p_approve, FALSE) THEN
    UPDATE committee_join_requests
    SET status = 'ditolak', decided_by = v_me, decided_at = NOW()
    WHERE id = v_req.id;
    UPDATE complex_invites SET updated_at = NOW() WHERE id = v_req.invite_id;
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
    VALUES (v_complex_id, v_me, COALESCE((SELECT full_name FROM users WHERE id = v_me), 'Pengurus'),
            'committee', 'Tolak permintaan pengurus', 'committee_join_requests',
            jsonb_build_object('request_id', v_req.id, 'role', v_req.role_code, 'email', v_req.email));
    -- Warga komplek ini yang ditolak diberi tahu lewat notifikasi. Orang baru
    -- (belum punya akun di komplek) melihatnya di layar menunggu.
    PERFORM app.notify_user(
      v_req.complex_id,
      (SELECT id FROM users WHERE complex_id = v_req.complex_id AND auth_uid = v_req.auth_uid),
      'Permintaan pengurus ditolak',
      'Permintaan Anda menjadi ' || coalesce(v_role_label, v_req.role_code)
        || ' tidak disetujui. Hubungi ketua kalau ini keliru.',
      jsonb_build_object('type', 'committee_join_rejected', 'request_id', v_req.id)
    );
    RETURN jsonb_build_object('status', 'ditolak');
  END IF;

  -- Setujui setelah 24 jam gagal (0079 memberi 7 hari). Barisnya ditutup
  -- 'kedaluwarsa' oleh list_committee_join_requests dan pg_cron (RAISE di
  -- sini membatalkan perubahan apa pun di transaksi ini).
  IF v_req.requested_at < NOW() - INTERVAL '24 hours' THEN
    RAISE EXCEPTION 'JOIN_REQUEST_EXPIRED'
      USING HINT = 'Permintaan ini sudah lebih dari 24 jam dan ditutup. Kirim link undangan baru kalau masih perlu.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_req.complex_id AND auth_uid = v_req.auth_uid;

  -- Satu rumah satu pengurus, dicek lagi saat menyetujui.
  IF v_req.house_block IS NOT NULL THEN
    SELECT * INTO v_holder
    FROM app.house_committee_holder(v_req.complex_id, v_req.house_block, v_req.house_number,
                                    v_user_id, v_req.auth_uid, v_req.id);
    IF FOUND THEN
      RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
        USING HINT = format(
          'Rumah %s-%s sudah dipakai %s (%s). Satu rumah hanya boleh satu pengurus. Tolak permintaan ini, lalu undang orang dari rumah lain.',
          v_req.house_block, v_req.house_number, v_holder.holder_name, v_holder.holder_role);
    END IF;
  ELSIF v_user_id IS NOT NULL THEN
    FOR v_house IN SELECT * FROM app.user_house_addresses(v_user_id, v_req.complex_id) LOOP
      SELECT * INTO v_holder
      FROM app.house_committee_holder(v_req.complex_id, v_house.block, v_house.number,
                                      v_user_id, v_req.auth_uid, v_req.id);
      IF FOUND THEN
        RAISE EXCEPTION 'HOUSE_HAS_COMMITTEE'
          USING HINT = format(
            'Rumah %s-%s sudah dipakai %s (%s). Satu rumah hanya boleh satu pengurus. Tolak permintaan ini, lalu undang orang dari rumah lain.',
            v_house.block, v_house.number, v_holder.holder_name, v_holder.holder_role);
      END IF;
    END LOOP;
  END IF;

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
    WHERE complex_id = v_req.complex_id
      AND app.normalize_house_block(block) = app.normalize_house_block(v_req.house_block)
      AND app.normalize_house_number(number) = app.normalize_house_number(v_req.house_number)
    LIMIT 1;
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
  -- Pembuka link tahu dia sudah disetujui (dulu tidak ada pemberitahuan).
  PERFORM app.notify_user(
    v_req.complex_id,
    v_user_id,
    'Anda sudah disetujui',
    'Anda sekarang ' || coalesce(v_role_label, v_req.role_code)
      || '. Buka aplikasi untuk mulai.',
    jsonb_build_object('type', 'committee_join_approved', 'role_code', v_req.role_code)
  );

  RETURN jsonb_build_object('status', 'disetujui', 'user_id', v_user_id,
                            'registration_request_id', v_reg_id);
END;
$$;
REVOKE ALL ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Pratinjau undangan: pembuka link tahu hasil permintaannya.
--    status pending_approval | rejected, ditambah request_status
--    (menunggu | ditolak | kedaluwarsa | dibatalkan).
-- ---------------------------------------------------------------------------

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
    IF FOUND THEN
      IF v_req.status = 'menunggu' AND v_req.requested_at < NOW() - INTERVAL '24 hours' THEN
        PERFORM app.expire_committee_join_requests(v_req.complex_id);
        v_req.status := 'kedaluwarsa';
      END IF;
      -- Aplikasi lama hanya mengenal pending_approval dan rejected, jadi
      -- kedaluwarsa dan dibatalkan dikirim sebagai rejected dengan
      -- request_status yang dibaca aplikasi baru.
      IF v_req.status IN ('menunggu', 'ditolak', 'kedaluwarsa', 'dibatalkan') THEN
        RETURN jsonb_build_object(
          'status', CASE v_req.status WHEN 'menunggu' THEN 'pending_approval' ELSE 'rejected' END,
          'request_status', v_req.status,
          'kind', 'pengurus',
          'code', v_res ->> 'code'
        );
      END IF;
    END IF;
  END IF;
  RETURN v_res;
END;
$$;
REVOKE ALL ON FUNCTION public.preview_invite(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preview_invite(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. list_invites: status permintaan pengurus dan HP satpam yang menunggu.
-- ---------------------------------------------------------------------------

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
             ci.created_at, ci.expires_at, ci.used_at, ci.revoked_at,
             ci.pending_at,
             jr.id AS join_request_id,
             CASE WHEN jr.status = 'menunggu' AND jr.requested_at < NOW() - INTERVAL '24 hours'
                  THEN 'kedaluwarsa' ELSE jr.status END AS join_request_status,
             jr.full_name AS join_request_name
      FROM complex_invites ci
      LEFT JOIN users inviter ON inviter.id = ci.created_by
      LEFT JOIN users used ON used.id = ci.used_by
      LEFT JOIN users target ON target.id = ci.target_user_id
      LEFT JOIN guards g ON g.id = ci.guard_id
      LEFT JOIN users gu ON gu.id = g.user_id
      LEFT JOIN committee_join_requests jr ON jr.invite_id = ci.id
      WHERE ci.complex_id = v_complex_id
      ORDER BY ci.created_at DESC
      LIMIT 50
    ) x
  ), '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.list_invites() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_invites() TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. Hapus akun menutup permintaan yang masih menunggu (pendaftaran rumah
--     dan permintaan pengurus), supaya pengurus tidak menyetujui akun yang
--     sudah tidak ada.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.trg_close_requests_of_deleted_account()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  UPDATE public.registration_requests
  SET status = 'cancelled'
  WHERE user_id = NEW.id AND status = 'pending';
  IF OLD.auth_uid IS NOT NULL THEN
    UPDATE public.committee_join_requests
    SET status = 'dibatalkan', decided_at = NOW()
    WHERE auth_uid = OLD.auth_uid AND status = 'menunggu';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_close_requests_of_deleted_account() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_close_requests_of_deleted_account ON public.users;
CREATE TRIGGER trg_close_requests_of_deleted_account
  AFTER UPDATE OF auth_uid, is_active ON public.users
  FOR EACH ROW
  WHEN (OLD.auth_uid IS NOT NULL AND NEW.auth_uid IS NULL AND NEW.is_active = FALSE)
  EXECUTE FUNCTION app.trg_close_requests_of_deleted_account();

INSERT INTO public.schema_migrations (version, description)
VALUES ('0118', 'Onboarding pengurus: satu rumah satu pengurus, permintaan kedaluwarsa 24 jam, batal sendiri, status permintaan di list_invites dan preview_invite, hapus akun menutup permintaan')
ON CONFLICT (version) DO NOTHING;
