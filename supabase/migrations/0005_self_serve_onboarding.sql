-- 0005_self_serve_onboarding.sql
-- Jaga Komplek — satu server bersama untuk semua komplek + alur mulai pakai swalayan.
--
-- Alur yang didukung (lihat README, bagian "Mulai pakai: 4 langkah dari HP"):
--   1. Pengurus masuk dengan Google lalu memanggil create_complex(): komplek, jabatan
--      default, komponen iuran default, dan akun ketua terbentuk dalam satu transaksi.
--   2. Ketua membuat undangan pengurus (complex_invites, kind = 'pengurus') dan
--      membagikan link-nya lewat WhatsApp. Penerima memanggil accept_committee_invite().
--   3. Satpam:
--      a. HP pos (bawaan): pengurus menandai HP sebagai HP pos (register_post_device),
--         lalu menambah nama satpam (add_guard_quick). PIN dibuat otomatis.
--      b. HP pribadi (pilihan): undangan kind = 'satpam'; satpam memanggil
--         accept_guard_invite() dengan PIN buatannya sendiri dan HP itu terikat ke dia.
--   4. Warga membuka link undangan komplek (complexes.join_code), mengisi blok dan
--      nomor rumah sendiri (submit_registration_by_address). Saat pengurus menyetujui
--      (approve_registration), rumah dibuat otomatis kalau belum ada.
--
-- Satu akun Google bisa menjadi anggota beberapa komplek. Komplek yang sedang dibuka
-- disimpan di user_active_complex; semua policy RLS lama tetap memakai
-- current_user_complex_id() sehingga isolasi antar komplek tidak berubah.

-- ---------------------------------------------------------------------------
-- 1. Satu akun Google, banyak komplek
-- ---------------------------------------------------------------------------

ALTER TABLE users DROP CONSTRAINT IF EXISTS users_auth_uid_key;
ALTER TABLE users ADD CONSTRAINT users_complex_auth_uid_key UNIQUE (complex_id, auth_uid);

CREATE TABLE IF NOT EXISTS user_active_complex (
  auth_uid UUID PRIMARY KEY,
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE user_active_complex ENABLE ROW LEVEL SECURITY;

CREATE POLICY rls_user_active_complex_self ON user_active_complex
FOR SELECT USING (auth_uid = auth.uid());

-- Komplek aktif: pilihan terakhir pengguna, atau satu-satunya keanggotaannya.
CREATE OR REPLACE FUNCTION current_user_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (
      SELECT uac.complex_id
      FROM user_active_complex uac
      JOIN users u ON u.complex_id = uac.complex_id
                  AND u.auth_uid = uac.auth_uid
                  AND u.is_active = TRUE
      WHERE uac.auth_uid = auth.uid()
    ),
    (
      SELECT complex_id FROM users
      WHERE auth_uid = auth.uid() AND is_active = TRUE
      ORDER BY created_at
      LIMIT 1
    )
  );
$$;

CREATE OR REPLACE FUNCTION current_app_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT id FROM users
  WHERE auth_uid = auth.uid()
    AND complex_id = current_user_complex_id()
    AND is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION switch_active_complex(p_complex_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM users
    WHERE auth_uid = auth.uid() AND complex_id = p_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'NOT_A_MEMBER' USING HINT = 'Anda belum terdaftar di komplek ini.';
  END IF;
  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (auth.uid(), p_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();
END;
$$;

-- Komplek milik pengguna, untuk pemilih komplek di profil.
CREATE OR REPLACE FUNCTION my_complexes()
RETURNS TABLE (complex_id UUID, complex_name TEXT, is_active_choice BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT c.id, c.name, c.id = current_user_complex_id()
  FROM users u
  JOIN complexes c ON c.id = u.complex_id
  WHERE u.auth_uid = auth.uid() AND u.is_active = TRUE
  ORDER BY c.name;
$$;

-- ---------------------------------------------------------------------------
-- 2. Kode gabung komplek dan undangan
-- ---------------------------------------------------------------------------

-- Kode pendek tanpa huruf/angka yang mirip (0/O, 1/I/L), mudah dibacakan.
CREATE OR REPLACE FUNCTION generate_join_code(p_length INTEGER DEFAULT 6)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
  v_alphabet CONSTANT TEXT := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_code TEXT := '';
  i INTEGER;
BEGIN
  FOR i IN 1..p_length LOOP
    v_code := v_code || substr(v_alphabet, 1 + (get_byte(gen_random_bytes(1), 0) % length(v_alphabet)), 1);
  END LOOP;
  RETURN v_code;
END;
$$;

ALTER TABLE complexes
  ADD COLUMN IF NOT EXISTS join_code TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS created_by_auth_uid UUID,
  ADD COLUMN IF NOT EXISTS onboarding_dismissed JSONB NOT NULL DEFAULT '[]'::jsonb;

UPDATE complexes SET join_code = generate_join_code(6) WHERE join_code IS NULL;

CREATE TABLE IF NOT EXISTS complex_invites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  code TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL CHECK (kind IN ('pengurus', 'satpam')),
  committee_role_code TEXT CHECK (
    committee_role_code IS NULL
    OR committee_role_code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas')
  ),
  guard_id UUID REFERENCES guards(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT NOW() + INTERVAL '7 days',
  used_by UUID REFERENCES users(id),
  used_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  CHECK (kind <> 'pengurus' OR committee_role_code IS NOT NULL),
  CHECK (kind <> 'satpam' OR guard_id IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS complex_invites_complex_idx ON complex_invites (complex_id);

ALTER TABLE complex_invites ENABLE ROW LEVEL SECURITY;

CREATE POLICY rls_complex_invites_committee ON complex_invites
FOR SELECT USING (
  has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris'])
);

-- Pendaftaran warga dengan blok/nomor yang diketik sendiri (rumah belum tentu ada).
ALTER TABLE house_members ALTER COLUMN house_id DROP NOT NULL;

CREATE TABLE IF NOT EXISTS registration_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  house_id UUID REFERENCES houses(id),
  proposed_block TEXT NOT NULL,
  proposed_number TEXT NOT NULL,
  member_type TEXT NOT NULL CHECK (member_type IN ('owner', 'tenant', 'family', 'heir_representative')),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by UUID REFERENCES users(id),
  reviewed_at TIMESTAMPTZ,
  rejection_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS registration_requests_one_pending
ON registration_requests (complex_id, user_id, upper(proposed_block), upper(proposed_number))
WHERE status = 'pending';

ALTER TABLE registration_requests ENABLE ROW LEVEL SECURITY;

CREATE POLICY rls_registration_requests_read ON registration_requests
FOR SELECT USING (
  user_id = current_app_user_id()
  OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris'])
);

-- ---------------------------------------------------------------------------
-- 3. Langkah 1: buat komplek
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION create_complex(
  p_complex_name TEXT,
  p_founder_name TEXT,
  p_founder_phone TEXT DEFAULT '',
  p_security_fee_idr BIGINT DEFAULT 100000,
  p_cleaning_fee_idr BIGINT DEFAULT 100000
)
RETURNS TABLE (complex_id UUID, join_code TEXT, founder_user_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID := gen_random_uuid();
  v_code TEXT;
  v_role_ketua UUID;
  v_component_id UUID;
  v_first_month DATE := (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(trim(coalesce(p_complex_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Nama komplek minimal 3 huruf.';
  END IF;
  IF p_security_fee_idr < 0 OR p_cleaning_fee_idr < 0
     OR p_security_fee_idr + p_cleaning_fee_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_FEE' USING HINT = 'Iuran bulanan harus lebih dari Rp0.';
  END IF;
  -- Batas wajar: satu akun membuat paling banyak 3 komplek per hari (cegah spam).
  IF (
    SELECT count(*) FROM complexes
    WHERE created_by_auth_uid = auth.uid() AND created_at > NOW() - INTERVAL '1 day'
  ) >= 3 THEN
    RAISE EXCEPTION 'RATE_LIMITED' USING HINT = 'Coba lagi besok.';
  END IF;

  LOOP
    v_code := generate_join_code(6);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complexes c WHERE c.join_code = v_code);
  END LOOP;

  INSERT INTO complexes (name, join_code, created_by_auth_uid)
  VALUES (trim(p_complex_name), v_code, auth.uid())
  RETURNING id INTO v_complex_id;

  INSERT INTO committee_roles (complex_id, code, display_name) VALUES
    (v_complex_id, 'ketua', 'Ketua'),
    (v_complex_id, 'bendahara', 'Bendahara'),
    (v_complex_id, 'koordinator_keamanan', 'Koordinator Keamanan'),
    (v_complex_id, 'sekretaris', 'Sekretaris'),
    (v_complex_id, 'pemeriksa_kas', 'Pemeriksa Kas');

  SELECT id INTO v_role_ketua FROM committee_roles
  WHERE committee_roles.complex_id = v_complex_id AND code = 'ketua';

  INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
  VALUES (
    v_user_id, v_complex_id, auth.uid(), trim(p_founder_name), coalesce(p_founder_phone, ''),
    auth.jwt() ->> 'email', 'warga', TRUE
  );

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_complex_id, v_user_id, v_role_ketua, CURRENT_DATE);

  -- Komponen iuran default; tagihan pertama terbit bulan berikutnya.
  IF p_security_fee_idr > 0 THEN
    INSERT INTO fee_components (complex_id, name, is_routine)
    VALUES (v_complex_id, 'Keamanan', TRUE)
    RETURNING id INTO v_component_id;
    INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month)
    VALUES (v_complex_id, v_component_id, p_security_fee_idr, v_first_month);
  END IF;
  IF p_cleaning_fee_idr > 0 THEN
    INSERT INTO fee_components (complex_id, name, is_routine)
    VALUES (v_complex_id, 'Kebersihan', TRUE)
    RETURNING id INTO v_component_id;
    INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month)
    VALUES (v_complex_id, v_component_id, p_cleaning_fee_idr, v_first_month);
  END IF;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (auth.uid(), v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, trim(p_founder_name), 'setup', 'Buat komplek baru', 'complexes', v_complex_id,
          jsonb_build_object('name', trim(p_complex_name)));

  RETURN QUERY SELECT v_complex_id, v_code, v_user_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Langkah 2: undang pengurus
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION create_committee_invite(p_role_code TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua yang bisa mengundang pengurus.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (complex_id, code, kind, committee_role_code, created_by)
  VALUES (v_complex_id, v_code, 'pengurus', p_role_code, current_app_user_id());
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION accept_committee_invite(
  p_code TEXT,
  p_full_name TEXT,
  p_phone TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_invite complex_invites%ROWTYPE;
  v_user_id UUID;
  v_role_id UUID;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = upper(trim(p_code)) AND kind = 'pengurus'
  FOR UPDATE;
  IF NOT FOUND OR v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai. Minta link baru ke ketua.';
  END IF;
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_EXPIRED' USING HINT = 'Link sudah kedaluwarsa. Minta link baru ke ketua.';
  END IF;

  SELECT id INTO v_user_id FROM users
  WHERE complex_id = v_invite.complex_id AND auth_uid = auth.uid();
  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_invite.complex_id, auth.uid(), trim(p_full_name), coalesce(p_phone, ''),
            auth.jwt() ->> 'email', 'warga', TRUE);
  END IF;

  SELECT id INTO v_role_id FROM committee_roles
  WHERE complex_id = v_invite.complex_id AND code = v_invite.committee_role_code;

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_invite.complex_id, v_user_id, v_role_id, CURRENT_DATE);

  UPDATE complex_invites SET used_by = v_user_id, used_at = NOW() WHERE id = v_invite.id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (auth.uid(), v_invite.complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  RETURN v_invite.complex_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Langkah 3: HP pos dan satpam
-- ---------------------------------------------------------------------------

-- Pengurus (ketua / koordinator keamanan) menandai HP yang sedang dipegang sebagai HP pos.
CREATE OR REPLACE FUNCTION register_post_device(p_device_fingerprint TEXT, p_label TEXT DEFAULT 'HP pos')
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_device_id UUID;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by)
  VALUES (v_complex_id, p_label, p_device_fingerprint, TRUE, current_app_user_id())
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, user_id = NULL, is_active = TRUE, approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_device_id;
  RETURN v_device_id;
END;
$$;

-- Tambah satpam cukup dengan nama. PIN 6 angka dibuat server dan hanya dikembalikan
-- sekali ke pengurus untuk diberikan ke satpam; yang disimpan hanya hash-nya.
CREATE OR REPLACE FUNCTION add_guard_quick(
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent'
)
RETURNS TABLE (guard_id UUID, initial_pin TEXT, invite_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := gen_random_uuid();
  v_guard_id UUID := gen_random_uuid();
  v_pin TEXT := lpad(((get_byte(gen_random_bytes(1), 0) * 65536
                      + get_byte(gen_random_bytes(1), 0) * 256
                      + get_byte(gen_random_bytes(1), 0)) % 1000000)::text, 6, '0');
  v_code TEXT;
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;

  INSERT INTO users (id, complex_id, full_name, phone, primary_role, is_approved)
  VALUES (v_user_id, v_complex_id, trim(p_full_name), coalesce(p_phone, ''), 'satpam', TRUE);

  INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
  VALUES (v_guard_id, v_complex_id, v_user_id, p_guard_type, p_phone_mode,
          crypt(v_pin, gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF p_phone_mode = 'personal' THEN
    -- Satpam dengan HP pribadi membuat PIN sendiri lewat link; PIN sementara tidak dibagikan.
    LOOP
      v_code := generate_join_code(8);
      EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
    END LOOP;
    INSERT INTO complex_invites (complex_id, code, kind, guard_id, created_by)
    VALUES (v_complex_id, v_code, 'satpam', v_guard_id, current_app_user_id());
    RETURN QUERY SELECT v_guard_id, NULL::TEXT, v_code;
  ELSE
    RETURN QUERY SELECT v_guard_id, v_pin, NULL::TEXT;
  END IF;
END;
$$;

-- Satpam dengan HP pribadi: buka link, buat PIN sendiri, HP terikat ke satpam itu.
CREATE OR REPLACE FUNCTION accept_guard_invite(
  p_code TEXT,
  p_new_pin TEXT,
  p_device_fingerprint TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_invite complex_invites%ROWTYPE;
  v_guard guards%ROWTYPE;
BEGIN
  IF p_new_pin !~ '^\d{6}$' THEN
    RAISE EXCEPTION 'INVALID_PIN_FORMAT' USING HINT = 'PIN harus 6 angka.';
  END IF;
  IF p_new_pin IN ('000000', '111111', '123456', '654321', '121212') THEN
    RAISE EXCEPTION 'WEAK_PIN' USING HINT = 'PIN terlalu mudah ditebak.';
  END IF;
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = upper(trim(p_code)) AND kind = 'satpam'
  FOR UPDATE;
  IF NOT FOUND OR v_invite.revoked_at IS NOT NULL OR v_invite.used_at IS NOT NULL
     OR v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'INVITE_INVALID' USING HINT = 'Link tidak berlaku. Minta link baru ke koordinator keamanan.';
  END IF;
  SELECT * INTO v_guard FROM guards WHERE id = v_invite.guard_id;

  UPDATE guards
  SET pin_hash = crypt(p_new_pin, gen_salt('bf')), failed_pin_attempts = 0, pin_locked_until = NULL
  WHERE id = v_guard.id;

  -- Satu satpam hanya aktif di satu HP pribadi; HP lama dinonaktifkan.
  UPDATE devices SET is_active = FALSE
  WHERE complex_id = v_guard.complex_id AND user_id = v_guard.user_id AND is_post_shared = FALSE;

  INSERT INTO devices (complex_id, user_id, device_label, device_fingerprint, is_post_shared)
  VALUES (v_guard.complex_id, v_guard.user_id, 'HP pribadi', p_device_fingerprint, FALSE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET user_id = EXCLUDED.user_id, is_post_shared = FALSE, is_active = TRUE;

  UPDATE complex_invites SET used_by = v_guard.user_id, used_at = NOW() WHERE id = v_invite.id;
  RETURN v_guard.id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Langkah 4: warga daftar sendiri, rumah terbentuk otomatis
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION submit_registration_by_address(
  p_join_code TEXT,
  p_full_name TEXT,
  p_phone TEXT,
  p_block TEXT,
  p_number TEXT,
  p_member_type TEXT DEFAULT 'owner'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_block TEXT := upper(trim(p_block));
  v_number TEXT := ltrim(trim(p_number), '0');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT id INTO v_complex_id FROM complexes WHERE join_code = upper(trim(p_join_code));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF v_block = '' OR coalesce(v_number, '') = '' THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;

  SELECT id INTO v_user_id FROM users WHERE complex_id = v_complex_id AND auth_uid = auth.uid();
  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved)
    VALUES (v_user_id, v_complex_id, auth.uid(), trim(p_full_name), p_phone, auth.jwt() ->> 'email', 'warga', FALSE);
  END IF;

  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND upper(block) = v_block AND ltrim(number, '0') = v_number;

  INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number, member_type)
  VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number, p_member_type)
  RETURNING id INTO v_request_id;

  INSERT INTO user_active_complex (auth_uid, complex_id)
  VALUES (auth.uid(), v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  RETURN v_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION approve_registration(p_request_id UUID, p_approve BOOLEAN, p_note TEXT DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_req registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
BEGIN
  SELECT * INTO v_req FROM registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_req.complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  IF NOT p_approve THEN
    UPDATE registration_requests
    SET status = 'rejected', reviewed_by = current_app_user_id(), reviewed_at = NOW(), rejection_note = p_note
    WHERE id = v_req.id;
    RETURN NULL;
  END IF;

  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND upper(block) = upper(v_req.proposed_block)
      AND ltrim(number, '0') = ltrim(v_req.proposed_number, '0');
  END IF;
  IF v_house_id IS NULL THEN
    -- Kode unik 3 digit (1–999) dipakai untuk nominal transfer; ambil yang kosong terkecil.
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, v_req.proposed_block, v_req.proposed_number, v_req.proposed_block, v_code,
            CASE WHEN v_req.member_type = 'tenant' THEN 'rented' ELSE 'occupied' END)
    RETURNING id INTO v_house_id;
  END IF;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE users SET is_approved = TRUE WHERE id = v_req.user_id;

  UPDATE registration_requests
  SET status = 'approved', house_id = v_house_id, reviewed_by = current_app_user_id(), reviewed_at = NOW()
  WHERE id = v_req.id;

  RETURN v_house_id;
END;
$$;

-- Fungsi swalayan bisa dipanggil pengguna yang sudah masuk; aksesnya dicek di dalam fungsi.
REVOKE ALL ON FUNCTION create_complex(TEXT, TEXT, TEXT, BIGINT, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION accept_committee_invite(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION accept_guard_invite(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION submit_registration_by_address(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION create_complex(TEXT, TEXT, TEXT, BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION accept_committee_invite(TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION accept_guard_invite(TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION submit_registration_by_address(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION switch_active_complex(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION my_complexes() TO authenticated;
GRANT EXECUTE ON FUNCTION create_committee_invite(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION register_post_device(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION add_guard_quick(TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0005', 'Shared multi-complex server, self-serve complex creation, invites, post device, register by address')
ON CONFLICT (version) DO NOTHING;
