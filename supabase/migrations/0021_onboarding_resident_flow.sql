-- 0021_onboarding_resident_flow.sql
-- Onboarding Tahap 5: warga daftar sampai Beranda (keputusan Bams, 10 Des 2026).
--   * Data wajib warga: nama, WA, blok, nomor, status rumah (dihuni/disewa), peran.
--     Email diambil dari akun Google.
--   * Satu pengajuan menunggu per akun; bentrok pemilik ditandai untuk pengurus.
--   * Disetujui: tagihan bulan berjalan langsung terbit (keputusan 2), tanpa dobel
--     dengan cron tanggal 1. Ditolak: alasan wajib diisi.
--   * Warga melihat status pengajuannya sendiri, bisa mengajukan ulang setelah
--     ditolak, dan mendapat notifikasi saat diproses.
--   * Halaman "Lengkapi data diri" sekali setelah disetujui (update_my_profile).
--     Ganti nomor WA dikirim sebagai pengajuan ke pengurus.

ALTER TABLE registration_requests
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS house_status TEXT CHECK (house_status IS NULL OR house_status IN ('occupied', 'rented')),
  ADD COLUMN IF NOT EXISTS owner_conflict BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS emergency_contact_name TEXT,
  ADD COLUMN IF NOT EXISTS emergency_contact_phone TEXT,
  ADD COLUMN IF NOT EXISTS pending_phone TEXT,
  ADD COLUMN IF NOT EXISTS pending_phone_requested_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS profile_completed_at TIMESTAMPTZ;

-- Pengurus yang sudah ada tidak perlu melewati halaman data diri lagi.
UPDATE users u SET profile_completed_at = NOW()
WHERE profile_completed_at IS NULL
  AND (is_approved = TRUE OR EXISTS (
    SELECT 1 FROM committee_terms ct WHERE ct.user_id = u.id AND ct.is_active = TRUE));

-- ---------------------------------------------------------------------------
-- 1. Daftar rumah versi 2
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION submit_registration_v2(
  p_join_code TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT,
  p_house_status TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_email TEXT := app.current_email();
  v_complex_id UUID;
  v_user_id UUID;
  v_user_approved BOOLEAN;
  v_house_id UUID;
  v_request_id UUID;
  v_conflict BOOLEAN := FALSE;
  v_name TEXT := trim(coalesce(p_full_name, ''));
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_block TEXT := upper(trim(coalesce(p_block, '')));
  v_number TEXT := ltrim(upper(trim(coalesce(p_number, ''))), '0');
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT id INTO v_complex_id FROM complexes WHERE join_code = upper(trim(p_join_code));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF length(v_name) < 3 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Isi nama lengkap.';
  END IF;
  IF v_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_block = '' OR v_number = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF p_member_type NOT IN ('owner', 'tenant', 'family') THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Pilih status Anda di rumah.';
  END IF;
  IF p_house_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Pilih apakah rumah dihuni pemilik atau disewa.';
  END IF;
  IF p_member_type = 'tenant' AND p_house_status <> 'rented' THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Penyewa berarti rumahnya disewa.';
  END IF;

  SELECT id, is_approved INTO v_user_id, v_user_approved
  FROM users WHERE complex_id = v_complex_id AND auth_uid = v_sub;

  IF v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM registration_requests
    WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'REGISTRATION_PENDING'
      USING HINT = 'Pendaftaran Anda masih menunggu persetujuan pengurus.';
  END IF;

  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_complex_id, v_sub, v_name, v_phone, v_email, 'warga', FALSE);
  ELSIF NOT v_user_approved THEN
    -- Belum disetujui: data diri boleh diperbaiki lewat pengajuan ulang.
    UPDATE users SET full_name = v_name, phone = v_phone, email = coalesce(v_email, email)
    WHERE id = v_user_id;
  END IF;

  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND upper(block) = v_block
    AND ltrim(upper(number), '0') = v_number;

  IF p_member_type = 'owner' AND v_house_id IS NOT NULL THEN
    v_conflict := EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = v_house_id AND hm.member_type = 'owner'
        AND hm.is_active = TRUE AND hm.user_id <> v_user_id);
  END IF;

  INSERT INTO registration_requests (
    complex_id, user_id, house_id, proposed_block, proposed_number, member_type,
    email, house_status, owner_conflict)
  VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number, p_member_type,
          v_email, p_house_status, v_conflict)
  RETURNING id INTO v_request_id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO notification_outbox (complex_id, recipient_role, channel, title, body, payload)
  VALUES (v_complex_id, 'ketua', 'umum', 'Pendaftaran warga baru',
          format('%s mendaftar untuk rumah %s-%s.', v_name, v_block, v_number),
          jsonb_build_object('type', 'registration_submitted', 'request_id', v_request_id));

  RETURN jsonb_build_object('request_id', v_request_id, 'owner_conflict', v_conflict);
END;
$$;

-- Ajukan ulang setelah ditolak: memakai komplek dan akun yang sedang aktif.
CREATE OR REPLACE FUNCTION resubmit_registration(
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT,
  p_house_status TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_join_code TEXT;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT c.join_code INTO v_join_code
  FROM complexes c WHERE c.id = current_user_complex_id();
  IF v_join_code IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Komplek tidak ditemukan. Masukkan kode komplek lagi.';
  END IF;
  RETURN submit_registration_v2(v_join_code, p_full_name, p_phone, p_block, p_number,
                                p_member_type, p_house_status);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Persetujuan versi 2
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION approve_registration(p_request_id UUID, p_approve BOOLEAN, p_note TEXT DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_label TEXT;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT * INTO v_req FROM registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_req.complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;
  v_label := v_req.proposed_block || '-' || v_req.proposed_number;

  IF NOT p_approve THEN
    IF length(trim(coalesce(p_note, ''))) < 5 THEN
      RAISE EXCEPTION 'REJECT_REASON_REQUIRED'
        USING HINT = 'Tulis alasan penolakan supaya warga tahu yang harus diperbaiki.';
    END IF;
    UPDATE registration_requests
    SET status = 'rejected', reviewed_by = current_app_user_id(), reviewed_at = NOW(),
        rejection_note = trim(p_note)
    WHERE id = v_req.id;
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah ditolak',
            format('Rumah %s: %s', v_label, trim(p_note)),
            jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id));
    RETURN NULL;
  END IF;

  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND upper(block) = upper(v_req.proposed_block)
      AND ltrim(upper(number), '0') = ltrim(upper(v_req.proposed_number), '0');
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, v_req.proposed_block, v_req.proposed_number, v_req.proposed_block, v_code,
            CASE WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant'
                 THEN 'rented' ELSE 'occupied' END)
    RETURNING id INTO v_house_id;
  ELSE
    -- Rumah kosong menjadi dihuni; status sewa mengikuti pengajuan terbaru.
    UPDATE houses
    SET status = CASE
      WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
      WHEN status = 'vacant' OR coalesce(v_req.house_status, '') = 'occupied' THEN 'occupied'
      ELSE status END
    WHERE id = v_house_id AND status IN ('vacant', 'occupied', 'rented');
  END IF;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE users SET is_approved = TRUE WHERE id = v_req.user_id;

  UPDATE registration_requests
  SET status = 'approved', house_id = v_house_id, reviewed_by = current_app_user_id(), reviewed_at = NOW()
  WHERE id = v_req.id;

  -- Keputusan 2: warga langsung membayar bulan berjalan (aman dipanggil ulang).
  PERFORM issue_house_bills_for_month(v_house_id, v_month);

  INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah disetujui',
          format('Rumah %s sudah aktif. Buka aplikasi untuk melihat tagihan bulan ini.', v_label),
          jsonb_build_object('type', 'registration_approved', 'request_id', v_req.id,
                             'house_id', v_house_id));

  RETURN v_house_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Status untuk warga sendiri dan data diri
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION get_my_onboarding_state()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user users%ROWTYPE;
  v_req registration_requests%ROWTYPE;
  v_has_house BOOLEAN := FALSE;
  v_missing JSONB := '[]'::jsonb;
BEGIN
  IF app.current_sub() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_user FROM users WHERE id = current_app_user_id();
  IF NOT FOUND THEN
    RETURN jsonb_build_object('registration', NULL, 'profile_completed', FALSE,
                              'missing', '[]'::jsonb);
  END IF;

  SELECT * INTO v_req FROM registration_requests
  WHERE user_id = v_user.id AND complex_id = v_user.complex_id
  ORDER BY created_at DESC LIMIT 1;

  v_has_house := EXISTS (
    SELECT 1 FROM house_members hm WHERE hm.user_id = v_user.id AND hm.is_active = TRUE);

  IF length(trim(coalesce(v_user.full_name, ''))) < 3 THEN
    v_missing := v_missing || '["full_name"]'::jsonb;
  END IF;
  IF coalesce(v_user.phone, '') !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    v_missing := v_missing || '["phone"]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'registration', CASE WHEN v_req.id IS NULL THEN NULL ELSE jsonb_build_object(
      'request_id', v_req.id,
      'status', v_req.status,
      'block', v_req.proposed_block,
      'number', v_req.proposed_number,
      'member_type', v_req.member_type,
      'house_status', v_req.house_status,
      'rejection_note', v_req.rejection_note,
      'owner_conflict', v_req.owner_conflict,
      'submitted_at', v_req.created_at,
      'reviewed_at', v_req.reviewed_at) END,
    'is_approved', v_user.is_approved,
    'has_house', v_has_house,
    'profile_completed', v_user.profile_completed_at IS NOT NULL,
    'missing', v_missing,
    'full_name', v_user.full_name,
    'phone', v_user.phone,
    'email', v_user.email,
    'emergency_contact_name', v_user.emergency_contact_name,
    'emergency_contact_phone', v_user.emergency_contact_phone,
    'pending_phone', v_user.pending_phone,
    'whatsapp_reminder_enabled', v_user.whatsapp_reminder_enabled
  );
END;
$$;

CREATE OR REPLACE FUNCTION update_my_profile(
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
    ELSE
      UPDATE users SET pending_phone = v_new_phone, pending_phone_requested_at = NOW()
      WHERE id = v_user.id;
      v_phone_requested := TRUE;
      INSERT INTO notification_outbox (complex_id, recipient_role, channel, title, body, payload)
      VALUES (v_user.complex_id, 'sekretaris', 'umum', 'Permintaan ganti nomor WA',
              format('%s minta nomor WA diganti.', v_user.full_name),
              jsonb_build_object('type', 'phone_change_requested', 'user_id', v_user.id));
    END IF;
  END IF;

  RETURN jsonb_build_object('phone_change_requested', v_phone_requested);
END;
$$;

-- Pengurus menyetujui atau menolak ganti nomor WA.
CREATE OR REPLACE FUNCTION review_phone_change(p_user_id UUID, p_approve BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user users%ROWTYPE;
BEGIN
  SELECT * INTO v_user FROM users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR v_user.pending_phone IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_user.complex_id, ARRAY['ketua', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_user.id = current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Nomor Anda sendiri harus disetujui pengurus lain.';
  END IF;
  UPDATE users SET
    phone = CASE WHEN p_approve THEN pending_phone ELSE phone END,
    pending_phone = NULL,
    pending_phone_requested_at = NULL
  WHERE id = v_user.id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Hak akses
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION approve_registration(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION get_my_onboarding_state() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION update_my_profile(TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION review_phone_change(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION submit_registration_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION resubmit_registration(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION get_my_onboarding_state() TO authenticated;
GRANT EXECUTE ON FUNCTION update_my_profile(TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION review_phone_change(UUID, BOOLEAN) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0021', 'Alur warga: daftar v2, persetujuan menerbitkan tagihan bulan berjalan, status pengajuan, data diri')
ON CONFLICT (version) DO NOTHING;
