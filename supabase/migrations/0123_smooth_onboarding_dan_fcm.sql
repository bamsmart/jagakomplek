-- =============================================================================
-- Jaga Komplek — Migration 0123: Smooth Onboarding & Immediate FCM Pipeline
--
-- Menyelesaikan 5 kendala onboarding & notifikasi push:
--   1. FCM push lebih andal & instan:
--      - `upsert_push_token` mengizinkan calon pengurus yang statusnya
--        `menunggu` di `committee_join_requests` (24 jam terakhir) untuk
--        mendaftarkan token perangkatnya sebelum akun komplek dibuat.
--      - `decide_committee_join_request` langsung menautkan token calon
--        pengurus ke `user_id` baru sebelum mengirim `committee_join_approved`,
--        sehingga notifikasi persetujuan menemukan token penerima.
--      - Trigger `trg_notification_outbox_urgent_dispatch` langsung memicu
--        `send-push` (non-blocking) untuk notifikasi interaktif (onboarding,
--        pendaftaran, pembayaran, shift), bukan hanya darurat.
--      - AB-25 cleanup otomatis untuk token calon pengurus yang dibatalkan,
--        ditolak, atau kedaluwarsa.
--   2. Undang pengurus tidak mewajibkan nomor WhatsApp (bisa bagikan/salin link
--      di aplikasi): `app._create_committee_invite_impl` memvalidasi format
--      nomor hanya jika diisi, dan mengizinkan `p_target_phone` kosong/NULL.
--   3. Calon pengurus yang sudah disetujui ketua langsung aktif rumahnya:
--      `decide_committee_join_request` langsung membuat/menautkan `houses`,
--      mengaktifkan `house_members`, menutup `registration_requests` pending
--      (jika ada) sebagai `approved`, dan menerbitkan tagihan bulan berjalan
--      tanpa menunggu persetujuan pengurus kedua.
--   4. `preview_invite` mengembalikan status `'approved'` (beserta `complex_id`,
--      `complex_name`, `role_code`) bagi pemilik permintaan yang sudah
--      disetujui agar layar tunggu/refresh langsung mengarah ke dasbor tanpa
--      pernah memunculkan glitch "Undangan tidak berlaku", serta menaikkan
--      batas rate limit preview per IP dari 120 ke 600/jam untuk polling cepat.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Undang pengurus tanpa wajib nomor WhatsApp (validasi hanya bila diisi)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app._create_committee_invite_impl(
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
  v_raw_phone TEXT := trim(coalesce(p_target_phone, ''));
  v_phone TEXT := CASE
    WHEN v_raw_phone = '' THEN NULL
    ELSE app.normalize_wa_number(v_raw_phone)
  END;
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

  -- Jika nomor diisi manual tetapi formatnya salah, tetap tolak.
  IF v_raw_phone <> '' AND v_phone IS NULL THEN
    RAISE EXCEPTION 'INVALID_TARGET_PHONE'
      USING HINT = 'Nomor WhatsApp belum benar. Contoh: 0812 3456 7890.';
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
REVOKE ALL ON FUNCTION app._create_committee_invite_impl(TEXT, TEXT, UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Setujui calon pengurus -> rumah langsung sah & token push tertaut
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
  v_norm_block TEXT;
  v_norm_number TEXT;
  v_clean_block TEXT;
  v_code INTEGER;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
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
    INSERT INTO users (
      id, complex_id, auth_uid, full_name, phone, email, primary_role,
      is_approved, profile_completed_at
    )
    VALUES (
      v_user_id, v_req.complex_id, v_req.auth_uid, v_req.full_name, v_req.phone,
      v_req.email, 'warga', TRUE,
      CASE WHEN v_req.house_block IS NOT NULL THEN NOW() ELSE NULL END
    );
  ELSE
    UPDATE users
    SET phone = CASE WHEN coalesce(phone, '') = '' THEN v_req.phone ELSE phone END,
        is_approved = TRUE,
        is_active = TRUE,
        profile_completed_at = CASE
          WHEN v_req.house_block IS NOT NULL THEN COALESCE(profile_completed_at, NOW())
          ELSE profile_completed_at
        END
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

  -- Rumah langsung aktif saat disetujui ketua: tidak perlu antrean persetujuan
  -- pendaftaran warga/pengurus lain lagi.
  IF v_req.house_block IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
    v_norm_block := app.normalize_house_block(v_req.house_block);
    v_norm_number := app.normalize_house_number(v_req.house_number);
    v_clean_block := upper(regexp_replace(trim(v_req.house_block), '\s+', ' ', 'g'));

    SELECT id INTO v_house_id
    FROM public.houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;

    IF v_house_id IS NULL THEN
      SELECT min(s) INTO v_code
      FROM generate_series(1, 999) s
      WHERE NOT EXISTS (
        SELECT 1 FROM public.houses h
        WHERE h.complex_id = v_req.complex_id AND h.unique_code = s
      );
      IF v_code IS NULL THEN
        RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
      END IF;
      INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
      VALUES (
        v_req.complex_id,
        v_clean_block,
        v_norm_number,
        v_clean_block,
        v_code,
        CASE WHEN v_req.house_status = 'rented' THEN 'rented' ELSE 'occupied' END
      )
      RETURNING id INTO v_house_id;
    ELSE
      UPDATE public.houses
      SET status = CASE
        WHEN v_req.house_status = 'rented' THEN 'rented'
        WHEN status = 'vacant' OR v_req.house_status = 'occupied' THEN 'occupied'
        ELSE status
      END
      WHERE id = v_house_id AND status IN ('vacant', 'occupied', 'rented');
    END IF;

    INSERT INTO public.house_members (
      complex_id, house_id, user_id, member_type, approved_by, approved_at
    )
    VALUES (
      v_req.complex_id,
      v_house_id,
      v_user_id,
      CASE WHEN v_req.house_status = 'rented' THEN 'tenant' ELSE 'owner' END,
      v_me,
      NOW()
    )
    ON CONFLICT (house_id, user_id) DO UPDATE
      SET is_active = TRUE,
          member_type = EXCLUDED.member_type,
          approved_by = EXCLUDED.approved_by,
          approved_at = EXCLUDED.approved_at;

    UPDATE public.registration_requests
    SET status = 'approved',
        house_id = COALESCE(house_id, v_house_id),
        reviewed_by = v_me,
        reviewed_at = NOW()
    WHERE complex_id = v_req.complex_id
      AND user_id = v_user_id
      AND status = 'pending';

    PERFORM public.issue_house_bills_for_month(v_house_id, v_month);
  END IF;

  -- Tautkan token FCM yang didaftarkan calon saat menunggu ke user_id barunya
  -- sebelum notifikasi `committee_join_approved` dimasukkan ke outbox.
  UPDATE public.push_tokens
  SET user_id = v_user_id
  WHERE complex_id = v_req.complex_id
    AND auth_sub = v_req.auth_uid
    AND (user_id IS NULL OR user_id <> v_user_id);

  UPDATE complex_invites SET used_by = v_user_id, updated_at = NOW() WHERE id = v_req.invite_id;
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
  PERFORM app.notify_user(
    v_req.complex_id,
    v_user_id,
    'Anda sudah disetujui',
    'Anda sekarang ' || coalesce(v_role_label, v_req.role_code)
      || '. Buka aplikasi untuk mulai.',
    jsonb_build_object('type', 'committee_join_approved', 'role_code', v_req.role_code)
  );

  RETURN jsonb_build_object(
    'status', 'disetujui',
    'user_id', v_user_id,
    'house_id', v_house_id,
    'registration_request_id', NULL
  );
END;
$$;
REVOKE ALL ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_committee_join_request(UUID, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. preview_invite: kembalikan 'approved' untuk permintaan yang sudah
--    disetujui milik pemanggil + info komplek untuk waiting/approved.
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
  v_complex_name TEXT;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google dulu untuk membuka undangan.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('invite_preview_ip:' || v_ip, 600, INTERVAL '1 hour');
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
      SELECT c.name INTO v_complex_name FROM public.complexes c WHERE c.id = v_req.complex_id;
      IF v_req.status = 'disetujui' THEN
        RETURN jsonb_build_object(
          'status', 'approved',
          'request_status', 'disetujui',
          'kind', 'pengurus',
          'code', v_res ->> 'code',
          'complex_id', v_req.complex_id,
          'complex_name', v_complex_name,
          'role_code', v_req.role_code
        );
      END IF;
      IF v_req.status IN ('menunggu', 'ditolak', 'kedaluwarsa', 'dibatalkan') THEN
        RETURN jsonb_build_object(
          'status', CASE v_req.status WHEN 'menunggu' THEN 'pending_approval' ELSE 'rejected' END,
          'request_status', v_req.status,
          'kind', 'pengurus',
          'code', v_res ->> 'code',
          'complex_id', v_req.complex_id,
          'complex_name', v_complex_name,
          'role_code', v_req.role_code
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
-- 4. FCM token untuk calon pengurus menunggu + AB-25 cleanup
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.ab25_on_committee_join_closed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.status IN ('ditolak', 'dibatalkan', 'kedaluwarsa')
     AND OLD.status IS DISTINCT FROM NEW.status THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_uid = NEW.auth_uid AND u.is_approved = TRUE AND u.is_active = TRUE
    ) AND NOT EXISTS (
      SELECT 1 FROM public.registration_requests rr
      JOIN public.users u ON u.id = rr.user_id
      WHERE u.auth_uid = NEW.auth_uid AND rr.status = 'pending'
    ) AND NOT EXISTS (
      SELECT 1 FROM public.committee_join_requests r
      WHERE r.auth_uid = NEW.auth_uid
        AND r.id <> NEW.id
        AND r.status = 'menunggu'
        AND r.requested_at >= NOW() - INTERVAL '24 hours'
    ) THEN
      DELETE FROM public.push_tokens
      WHERE auth_sub = NEW.auth_uid AND complex_id = NEW.complex_id AND user_id IS NULL;
    END IF;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.ab25_on_committee_join_closed() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_ab25_committee_join_closed ON public.committee_join_requests;
CREATE TRIGGER trg_ab25_committee_join_closed
AFTER UPDATE OF status ON public.committee_join_requests
FOR EACH ROW
EXECUTE FUNCTION app.ab25_on_committee_join_closed();

CREATE OR REPLACE FUNCTION public.upsert_push_token(p_token TEXT, p_platform TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_pending_committee_cx UUID;
  v_pending_guard_cx UUID;
  v_complex_id UUID;
  v_user_id UUID;
  v_token TEXT := btrim(COALESCE(p_token, ''));
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT r.complex_id INTO v_pending_committee_cx
  FROM public.committee_join_requests r
  WHERE r.auth_uid = v_sub
    AND r.status = 'menunggu'
    AND r.requested_at >= NOW() - INTERVAL '24 hours'
  ORDER BY r.requested_at DESC
  LIMIT 1;

  SELECT ci.complex_id INTO v_pending_guard_cx
  FROM app.guard_link_requests glr
  JOIN public.complex_invites ci ON ci.id = glr.invite_id
  WHERE glr.pending_sub = v_sub
    AND ci.kind = 'satpam'
    AND ci.used_at IS NULL
    AND ci.revoked_at IS NULL
    AND ci.expires_at >= NOW()
  ORDER BY glr.requested_at DESC
  LIMIT 1;

  v_complex_id := COALESCE(
    public.current_user_complex_id(),
    app.current_registration_complex_id(),
    v_pending_committee_cx,
    v_pending_guard_cx
  );
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_user_id := COALESCE(
    public.current_app_user_id(),
    app.current_identity_user_id(v_complex_id)
  );

  IF length(v_token) = 0 OR length(v_token) > 4096 THEN
    RAISE EXCEPTION 'INVALID_PUSH_TOKEN'
      USING HINT = 'Token notifikasi tidak valid.';
  END IF;

  -- AB-25: pendaftar yang ditolak/batal dan tidak sedang menunggu persetujuan
  -- (warga, calon pengurus, maupun satpam) tidak menyimpan token.
  IF public.current_app_user_id() IS NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.registration_requests rr
       JOIN public.users u ON u.id = rr.user_id
       WHERE u.auth_uid = v_sub AND rr.status = 'pending'
     )
     AND v_pending_committee_cx IS NULL
     AND v_pending_guard_cx IS NULL THEN
    DELETE FROM public.push_tokens WHERE token = v_token AND auth_sub = v_sub;
    RETURN;
  END IF;

  -- AB-25: hapus dulu bila token sebelumnya dipakai akun lain.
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

  -- AB-18: paling banyak 3 token per akun.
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

CREATE OR REPLACE FUNCTION public.decide_guard_link(p_invite_id UUID, p_approve BOOLEAN)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_invite complex_invites%ROWTYPE;
  v_guard guards%ROWTYPE;
  v_name TEXT;
  v_guard_auth TEXT;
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
    DELETE FROM public.push_tokens
    WHERE auth_sub = v_req.pending_sub
      AND complex_id = v_complex_id
      AND user_id IS NULL;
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

  -- Tautkan token FCM satpam yang menunggu ke user_id satpam sebelum notifikasi dikirim.
  UPDATE public.push_tokens
  SET user_id = v_guard.user_id
  WHERE complex_id = v_guard.complex_id
    AND auth_sub = v_req.pending_sub
    AND (user_id IS NULL OR user_id <> v_guard.user_id);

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
REVOKE ALL ON FUNCTION public.decide_guard_link(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_guard_link(UUID, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Immediate push dispatch untuk notifikasi interaktif (onboarding, bayar,
--    shift), selain darurat — tanpa memblokir transaksi bila pg_net/Vault kosong.
-- ---------------------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_notification_outbox_urgent_dispatch ON public.notification_outbox;
CREATE TRIGGER trg_notification_outbox_urgent_dispatch
AFTER INSERT ON public.notification_outbox
FOR EACH ROW
WHEN (
  NEW.status = 'pending'
  AND (
    NEW.channel = 'darurat'
    OR COALESCE(NEW.payload ->> 'type', '') IN (
      'committee_join_request',
      'committee_join_approved',
      'committee_join_rejected',
      'committee_joined',
      'registration_submitted',
      'registration_approved',
      'registration_rejected',
      'guard_link_pending',
      'guard_link_approved',
      'payment_submitted',
      'payment_verified',
      'shift_started',
      'shift_hijack_reported'
    )
  )
)
EXECUTE FUNCTION app.trg_dispatch_urgent_outbox();

-- Pastikan cron `jk-invoke-send-push` dan jadwal lainnya terpasang.
DO $$
BEGIN
  IF to_regprocedure('app.ensure_cron_schedules()') IS NOT NULL THEN
    PERFORM app.ensure_cron_schedules();
  END IF;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0123', 'Smooth onboarding & FCM: undang pengurus tanpa wajib WA, rumah pengurus baru langsung sah, preview approved, token calon menunggu, dan dispatch FCM instan')
ON CONFLICT (version) DO NOTHING;
