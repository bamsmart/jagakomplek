-- 0141_celah_pendaftaran_rumah.sql
-- Celah pendaftaran rumah yang ditemukan 25 Des 2026:
--   1. Alamat rumah yang sudah digabung membuat Setujui selalu gagal
--      (duplicate key). Sekarang pendaftar masuk ke rumah tujuannya.
--   2. "Blok F" dan "F" menjadi dua rumah berbeda. Kata "Blok" dibuang.
--   3. Jawaban anggota keluarga mengubah rumah sewa menjadi dihuni pemilik
--      padahal penyewanya masih ada.
--   4. Setelah membatalkan pengajuan ulang, penolakan lama muncul lagi.
--   5. Pendaftaran yang dibatalkan meninggalkan permintaan persetujuan kedua
--      yang tidak bisa disetujui.
--   6. Hanya ketua yang dikabari, dan pendaftaran yang terlewat tidak pernah
--      diingatkan. Sekarang semua pengurus inti, dengan pengingat.
--   7. Pengurus yang menyewakan rumahnya tercatat sebagai penyewa.
--   8. Nama, blok, dan nomor tanpa batas panjang di server; dua kiriman
--      bersamaan bisa berakhir dengan pesan error mentah.
--   9. Penyewa yang diajukan pemilik dan rumah yang diajukan pengurus tidak
--      mengabari siapa pun; perpanjangan sewa tidak memperbarui masa sewa.
--  10. Dua pengurus yang menyetujui dua pemilik untuk rumah yang sama pada
--      saat bersamaan melewati persetujuan kedua.

ALTER TABLE public.committee_join_requests
  ADD COLUMN IF NOT EXISTS member_type TEXT
  CHECK (member_type IS NULL OR member_type IN ('owner', 'tenant', 'family'));

-- ---------------------------------------------------------------------------
-- 1. Fungsi bantu
-- ---------------------------------------------------------------------------

-- "Blok F", "BLK.F", dan "BlokF" adalah blok F. "BLOKIR" tidak diubah.
CREATE OR REPLACE FUNCTION app.strip_block_word(p_block TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app
AS $$
  SELECT regexp_replace(
    upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g')),
    '^(BLOK|BLOCK|BLK)([\s.:\-]+(?=[^\s.:\-])|(?=[A-Z][0-9]*$)|(?=[0-9]+$))', '');
$$;

-- Rumah aktif untuk sebuah alamat. Rumah yang sudah digabung menunjuk ke
-- rumah tujuannya.
CREATE OR REPLACE FUNCTION app.find_house_by_address(p_complex_id UUID, p_block TEXT, p_number TEXT)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(h.merged_into_house_id, h.id)
  FROM public.houses h
  WHERE h.complex_id = p_complex_id
    AND app.normalize_house_number(h.number) = app.normalize_house_number(p_number)
    AND app.normalize_house_block(app.strip_block_word(h.block))
      = app.normalize_house_block(app.strip_block_word(p_block))
  ORDER BY
    h.merged_into_house_id IS NULL DESC,
    app.normalize_house_block(h.block) = app.normalize_house_block(p_block) DESC,
    h.created_at
  LIMIT 1;
$$;

-- Status rumah yang sudah terdaftar setelah seseorang bergabung. Penyewa yang
-- masih aktif menentukan "disewa"; keluarga tidak mengubah rumah yang sudah
-- berpenghuni.
CREATE OR REPLACE FUNCTION app.house_status_after_join(
  p_house_id UUID, p_user_id UUID, p_member_type TEXT, p_house_status TEXT)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT CASE
    WHEN h.status NOT IN ('vacant', 'occupied', 'rented') THEN h.status
    WHEN p_member_type = 'tenant' THEN 'rented'
    WHEN h.status <> 'vacant' AND o.has_tenant THEN 'rented'
    WHEN h.status <> 'vacant' AND p_member_type = 'family' AND o.has_member THEN h.status
    WHEN p_house_status = 'rented' THEN 'rented'
    WHEN h.status = 'vacant' OR p_house_status = 'occupied' THEN 'occupied'
    ELSE h.status
  END
  FROM public.houses h
  CROSS JOIN LATERAL (
    SELECT count(*) > 0 AS has_member,
           COALESCE(bool_or(
             hm.member_type = 'tenant'
             AND (hm.lease_end IS NULL OR hm.lease_end >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
           ), FALSE) AS has_tenant
    FROM public.house_members hm
    WHERE hm.house_id = h.id AND hm.is_active AND hm.user_id IS DISTINCT FROM p_user_id
  ) o
  WHERE h.id = p_house_id;
$$;

-- Kabar untuk semua yang bisa menyetujui (pengurus inti).
CREATE OR REPLACE FUNCTION app.notify_executives(
  p_complex_id UUID, p_exclude UUID, p_title TEXT, p_body TEXT, p_payload JSONB)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  SELECT p_complex_id, x.user_id, 'umum', p_title, p_body, p_payload
  FROM (SELECT DISTINCT ct.user_id FROM public.committee_terms ct
        WHERE ct.complex_id = p_complex_id AND ct.is_active) x
  WHERE x.user_id IS DISTINCT FROM p_exclude
    AND app.is_executive_member(p_complex_id, x.user_id);
$$;

-- AB-09: paling banyak satu kabar pendaftaran per 15 menit per komplek. Yang
-- terlewat ikut diingatkan app.job_remind_pending_registrations().
CREATE OR REPLACE FUNCTION app.notify_registration_submitted(
  p_complex_id UUID, p_exclude UUID, p_request_id UUID, p_name TEXT, p_label TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_pending INTEGER;
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.complex_id = p_complex_id
      AND o.payload->>'type' = 'registration_submitted'
      AND NOT (o.payload ? 'reminder')
      AND o.created_at > NOW() - INTERVAL '15 minutes'
  ) THEN
    RETURN;
  END IF;
  SELECT count(*) INTO v_pending
  FROM public.registration_requests
  WHERE complex_id = p_complex_id AND status = 'pending';
  PERFORM app.notify_executives(
    p_complex_id, p_exclude, 'Pendaftaran warga baru',
    CASE WHEN v_pending > 1
      THEN format('%s pendaftaran menunggu persetujuan. Terbaru: %s untuk rumah %s.',
                  v_pending, p_name, p_label)
      ELSE format('%s mendaftar untuk rumah %s.', p_name, p_label)
    END,
    jsonb_build_object('type', 'registration_submitted', 'request_id', p_request_id)
  );
END;
$$;

REVOKE ALL ON FUNCTION app.strip_block_word(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.find_house_by_address(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.house_status_after_join(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.notify_executives(UUID, UUID, TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.notify_registration_submitted(UUID, UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Mengirim pendaftaran
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app._submit_registration_v2_impl(p_join_code text, p_full_name text, p_phone text, p_block text, p_number text, p_member_type text, p_house_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_sub TEXT := app.current_sub();
  v_email TEXT := app.current_email();
  v_complex_id UUID;
  v_user_id UUID;
  v_user_approved BOOLEAN;
  v_house_id UUID;
  v_request_id UUID;
  v_existing_req RECORD;
  v_other_req RECORD;
  v_conflict BOOLEAN := FALSE;
  v_name TEXT := trim(coalesce(p_full_name, ''));
  v_attempts INTEGER := 0;
  v_owner RECORD;
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_raw_block TEXT := app.strip_block_word(p_block);
  v_norm_block TEXT := app.normalize_house_block(v_raw_block);
  v_norm_number TEXT := app.normalize_house_number(p_number);
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  -- Ketuk dua kali atau dua HP: kiriman kedua menunggu yang pertama.
  PERFORM pg_advisory_xact_lock(hashtext('registration:' || v_sub));
  SELECT id INTO v_complex_id
  FROM public.complexes
  WHERE join_code = upper(trim(coalesce(p_join_code, '')));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF length(v_name) < 3 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Isi nama lengkap.';
  END IF;
  IF length(v_name) > 100 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Nama paling panjang 100 huruf.';
  END IF;
  IF v_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_norm_block = '' OR v_norm_number = ''
     OR length(v_raw_block) > 20 OR length(v_norm_number) > 10 THEN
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
  FROM public.users
  WHERE complex_id = v_complex_id AND auth_uid = v_sub;

  -- Idempoten: jika sudah ada pendaftaran pending milik identitas yang sama di komplek yang sama,
  -- kembalikan pendaftaran tersebut, jangan error.
  IF v_user_id IS NOT NULL THEN
    SELECT id, owner_conflict INTO v_existing_req
    FROM public.registration_requests
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND status = 'pending'
    ORDER BY created_at DESC
    LIMIT 1;
    IF FOUND THEN
      IF NOT COALESCE(v_user_approved, FALSE) THEN
        UPDATE public.users SET is_active = TRUE WHERE id = v_user_id;
      END IF;
      INSERT INTO public.user_active_complex (auth_uid, complex_id)
      VALUES (v_sub, v_complex_id)
      ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();
      RETURN jsonb_build_object(
        'request_id', v_existing_req.id,
        'owner_conflict', v_existing_req.owner_conflict,
        'already_pending', TRUE
      );
    END IF;
  END IF;

  -- Jika masih ada pendaftaran pending di komplek lain, minta user membatalkan dulu.
  SELECT rr.id, c.name AS complex_name INTO v_other_req
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  JOIN public.complexes c ON c.id = rr.complex_id
  WHERE u.auth_uid = v_sub
    AND rr.complex_id <> v_complex_id
    AND rr.status = 'pending'
  ORDER BY rr.created_at DESC
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'OTHER_REGISTRATION_PENDING'
      USING HINT = format(
        'Anda masih memiliki pendaftaran menunggu di %s. Batalkan pendaftaran tersebut terlebih dahulu.',
        v_other_req.complex_name
      );
  END IF;

  -- AB-09: paling banyak 3 pendaftaran per akun per hari (termasuk yang dibatalkan sendiri).
  IF (
    SELECT count(*) FROM public.registration_requests rr
    JOIN public.users u ON u.id = rr.user_id
    WHERE u.auth_uid = v_sub AND rr.created_at > NOW() - INTERVAL '1 day'
      AND rr.reviewed_at IS NULL  -- yang ditolak pengurus boleh diperbaiki
  ) >= 3 THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Anda sudah mendaftar 3 kali hari ini. Coba lagi besok, atau hubungi pengurus.';
  END IF;

  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();
    INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, email, primary_role, is_approved, is_active)
    VALUES (v_user_id, v_complex_id, v_sub, v_name, v_phone, v_email, 'warga', FALSE, TRUE);
  ELSIF NOT v_user_approved THEN
    UPDATE public.users
    SET full_name = v_name,
        phone = v_phone,
        email = coalesce(v_email, email),
        is_active = TRUE
    WHERE id = v_user_id;
  END IF;

  v_house_id := app.find_house_by_address(v_complex_id, v_raw_block, v_norm_number);

  IF p_member_type = 'owner' AND v_house_id IS NOT NULL THEN
    v_conflict := EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = v_house_id
        AND hm.member_type = 'owner'
        AND hm.is_active = TRUE
        AND hm.user_id <> v_user_id
    );
  END IF;

  SELECT count(*) INTO v_attempts
  FROM public.registration_requests
  WHERE complex_id = v_complex_id AND user_id = v_user_id
    AND created_at > NOW() - INTERVAL '30 days';

  INSERT INTO public.registration_requests (
    complex_id, user_id, house_id, proposed_block, proposed_number, member_type,
    email, house_status, owner_conflict, attempt_count
  )
  VALUES (
    v_complex_id, v_user_id, v_house_id, v_raw_block, v_norm_number, p_member_type,
    v_email, p_house_status, v_conflict, v_attempts + 1
  )
  RETURNING id INTO v_request_id;

  -- AB-09: pemilik yang sudah terdaftar diberi tahu.
  IF v_conflict THEN
    FOR v_owner IN
      SELECT DISTINCT hm.user_id FROM public.house_members hm
      WHERE hm.house_id = v_house_id AND hm.member_type = 'owner'
        AND hm.is_active = TRUE AND hm.user_id <> v_user_id
    LOOP
      PERFORM app.notify_user(
        v_complex_id, v_owner.user_id,
        'Ada yang mendaftar sebagai pemilik rumah Anda',
        format('%s mendaftar sebagai pemilik Rumah %s-%s. Kalau Anda tidak mengenalnya, beri tahu pengurus.',
               v_name, v_raw_block, v_norm_number),
        jsonb_build_object('type', 'owner_claim', 'request_id', v_request_id)
      );
    END LOOP;
  END IF;

  INSERT INTO public.user_active_complex (auth_uid, complex_id)
  VALUES (v_sub, v_complex_id)
  ON CONFLICT (auth_uid) DO UPDATE SET complex_id = EXCLUDED.complex_id, updated_at = NOW();

  PERFORM app.notify_registration_submitted(
    v_complex_id, v_user_id, v_request_id, v_name, v_raw_block || '-' || v_norm_number);

  RETURN jsonb_build_object('request_id', v_request_id, 'owner_conflict', v_conflict);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Memutuskan pendaftaran
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.approve_registration(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_name TEXT;
  v_approval UUID;
  v_house_id UUID;
BEGIN
  -- Dua pengurus bisa memutuskan dua pemilik untuk rumah yang sama bersamaan:
  -- yang kedua menunggu, supaya pemilik pertama sudah terlihat di bawah. Kunci
  -- diambil sebelum baris pendaftaran, urutan yang sama dengan set_my_house.
  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || rr.complex_id::text))
  FROM public.registration_requests rr WHERE rr.id = p_request_id;

  SELECT * INTO v_req FROM public.registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = public.current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  -- AB-09: daftar sebagai pemilik untuk rumah yang sudah punya pemilik aktif
  -- perlu pengurus kedua (kalau komplek punya lebih dari satu pengurus inti).
  -- Rumah dicari lagi dari alamatnya: rumah baru bisa saja sudah dibuat untuk
  -- pendaftar lain setelah pendaftaran ini dikirim.
  v_house_id := COALESCE(
    (SELECT COALESCE(h.merged_into_house_id, h.id) FROM public.houses h WHERE h.id = v_req.house_id),
    app.find_house_by_address(v_req.complex_id, v_req.proposed_block, v_req.proposed_number)
  );
  IF COALESCE(p_approve, FALSE)
     AND v_req.member_type = 'owner'
     AND v_house_id IS NOT NULL
     AND app.executive_committee_count(v_req.complex_id) > 1
     AND EXISTS (
       SELECT 1 FROM public.house_members hm
       WHERE hm.house_id = v_house_id AND hm.member_type = 'owner'
         AND hm.is_active = TRUE AND hm.user_id IS DISTINCT FROM v_req.user_id
     )
  THEN
    SELECT coalesce(nullif(trim(full_name), ''), 'Pendaftar') INTO v_name
    FROM public.users WHERE id = v_req.user_id;
    v_approval := app.queue_finance_approval(
      v_req.complex_id, 'owner_registration', v_req.id::text,
      jsonb_build_object('request_id', v_req.id),
      format('%s mendaftar sebagai pemilik Rumah %s-%s, padahal rumah itu sudah punya pemilik.',
             coalesce(v_name, 'Pendaftar'), v_req.proposed_block, v_req.proposed_number)
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval);
  END IF;

  RETURN jsonb_build_object(
    'house_id', app.ab09_approve_registration_impl(p_request_id, COALESCE(p_approve, FALSE), p_note)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION app.ab09_approve_registration_impl(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_norm_number TEXT;
  v_label TEXT;
  v_note TEXT;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT * INTO v_req FROM public.registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = public.current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
  v_label := v_req.proposed_block || '-' || v_req.proposed_number;

  IF NOT p_approve THEN
    v_note := COALESCE(nullif(trim(coalesce(p_note, '')), ''), 'Ditolak pengurus');
    UPDATE public.registration_requests
    SET status = 'rejected',
        reviewed_by = public.current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = v_note
    WHERE id = v_req.id;

    -- KA-01: biarkan users.is_active tetap TRUE agar warga bisa membaca alasan & mengajukan ulang,
    -- sementara is_approved tetap FALSE sehingga tidak bisa mengakses data komplek.
    UPDATE public.users
    SET is_active = TRUE
    WHERE id = v_req.user_id AND is_approved = FALSE;

    IF v_req.user_id IS NULL THEN
      PERFORM app.notify_house_owners(
        v_req.complex_id, v_req.house_id, 'Pengajuan penyewa ditolak',
        format('Penyewa %s untuk Rumah %s: %s', COALESCE(v_req.tenant_name, ''), v_label, v_note),
        jsonb_build_object('type', 'tenant_registration_rejected', 'request_id', v_req.id));
      RETURN NULL;
    END IF;

    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah ditolak',
      format('Rumah %s: %s', v_label, v_note),
      jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id)
    );
    RETURN NULL;
  END IF;

  v_norm_number := app.normalize_house_number(v_req.proposed_number);
  -- Rumah yang digabung (sebelum atau sesudah mendaftar) ikut rumah tujuannya.
  v_house_id := COALESCE(
    (SELECT COALESCE(h.merged_into_house_id, h.id) FROM public.houses h WHERE h.id = v_req.house_id),
    app.find_house_by_address(v_req.complex_id, v_req.proposed_block, v_req.proposed_number)
  );
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM public.houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (
      v_req.complex_id,
      upper(trim(v_req.proposed_block)),
      v_norm_number,
      upper(trim(v_req.proposed_block)),
      v_code,
      CASE
        WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
        ELSE 'occupied'
      END
    )
    RETURNING id INTO v_house_id;
  ELSE
    UPDATE public.houses
    SET status = app.house_status_after_join(v_house_id, v_req.user_id, v_req.member_type, v_req.house_status)
    WHERE id = v_house_id;
  END IF;

  -- Penyewa yang diajukan pemilik belum punya akun. Persetujuan mencatat
  -- rumahnya disewa; keanggotaan dibuat saat penyewa mendaftar sendiri.
  IF v_req.user_id IS NULL THEN
    UPDATE public.registration_requests
    SET status = 'approved', house_id = v_house_id,
        reviewed_by = public.current_app_user_id(), reviewed_at = NOW()
    WHERE id = v_req.id;
    PERFORM public.issue_house_bills_for_month(v_house_id, v_month);
    -- Penyewa yang sudah punya akun: pengajuan baru berarti sewanya diperpanjang.
    UPDATE public.house_members hm
    SET lease_end = v_req.lease_end_date
    FROM public.users u
    WHERE u.id = hm.user_id AND hm.house_id = v_house_id
      AND hm.is_active AND hm.member_type = 'tenant'
      AND app.phone_key(u.phone) = app.phone_key(v_req.tenant_phone);
    IF FOUND THEN
      PERFORM app.notify_house_owners(
        v_req.complex_id, v_house_id, 'Masa sewa diperbarui',
        format('Masa sewa %s di Rumah %s berlaku sampai %s.',
               COALESCE(NULLIF(v_req.tenant_name, ''), 'penyewa'), v_label,
               COALESCE(to_char(v_req.lease_end_date, 'DD-MM-YYYY'), 'tanpa batas')),
        jsonb_build_object('type', 'tenant_registration_approved', 'request_id', v_req.id, 'house_id', v_house_id));
      RETURN v_house_id;
    END IF;
    PERFORM app.notify_house_owners(
      v_req.complex_id, v_house_id, 'Penyewa disetujui',
      format('Minta %s memasang aplikasi, lalu mendaftar dengan kode komplek %s untuk Rumah %s sebagai penyewa.',
             COALESCE(NULLIF(v_req.tenant_name, ''), 'penyewa'),
             (SELECT join_code FROM public.complexes WHERE id = v_req.complex_id), v_label),
      jsonb_build_object('type', 'tenant_registration_approved', 'request_id', v_req.id, 'house_id', v_house_id));
    RETURN v_house_id;
  END IF;

  INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, public.current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  -- Masa sewa ikut dari pengajuan pemilik untuk nomor HP yang sama.
  IF v_req.member_type = 'tenant' THEN
    UPDATE public.house_members hm
    SET lease_end = r.lease_end_date
    FROM (
      SELECT rr.lease_end_date FROM public.registration_requests rr
      WHERE rr.house_id = v_house_id AND rr.is_owner_invited AND rr.status = 'approved'
        AND app.phone_key(rr.tenant_phone)
          = app.phone_key((SELECT phone FROM public.users WHERE id = v_req.user_id))
      ORDER BY rr.reviewed_at DESC LIMIT 1
    ) r
    WHERE hm.house_id = v_house_id AND hm.user_id = v_req.user_id;
  END IF;

  UPDATE public.users SET is_approved = TRUE, is_active = TRUE WHERE id = v_req.user_id;

  UPDATE public.registration_requests
  SET status = 'approved',
      house_id = v_house_id,
      reviewed_by = public.current_app_user_id(),
      reviewed_at = NOW()
  WHERE id = v_req.id;

  PERFORM public.issue_house_bills_for_month(v_house_id, v_month);

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah disetujui',
    format('Rumah %s sudah aktif. Buka aplikasi untuk melihat tagihan bulan ini.', v_label),
    jsonb_build_object('type', 'registration_approved', 'request_id', v_req.id, 'house_id', v_house_id)
  );

  RETURN v_house_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Membatalkan pendaftaran
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.cancel_my_registration(p_registration_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_sub TEXT := app.current_sub();
  v_req RECORD;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT rr.id, rr.complex_id, rr.user_id, rr.status, u.is_approved
  INTO v_req
  FROM public.registration_requests rr
  JOIN public.users u ON u.id = rr.user_id
  WHERE rr.id = p_registration_id
    AND u.auth_uid = v_sub
  FOR UPDATE OF rr;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Pengajuan pendaftaran tidak ditemukan.';
  END IF;

  IF v_req.status NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'CANNOT_CANCEL' USING HINT = 'Pendaftaran yang sudah diproses tidak bisa dibatalkan.';
  END IF;

  UPDATE public.registration_requests
  SET status = 'cancelled'
  WHERE id = v_req.id;

  -- Penolakan lama di komplek yang sama ikut ditutup, supaya aplikasi tidak
  -- kembali ke "Pendaftaran ditolak" setelah orangnya membatalkan.
  UPDATE public.registration_requests
  SET status = 'cancelled'
  WHERE complex_id = v_req.complex_id
    AND user_id = v_req.user_id
    AND status = 'rejected';

  IF NOT COALESCE(v_req.is_approved, FALSE) THEN
    DELETE FROM public.user_active_complex
    WHERE auth_uid = v_sub
      AND complex_id = v_req.complex_id;
  END IF;

  RETURN jsonb_build_object(
    'request_id', v_req.id,
    'status', 'cancelled'
  );
END;
$function$;

-- Persetujuan pengurus kedua (AB-09) ikut ditutup begitu pendaftarannya
-- dibatalkan atau ditolak. Dulu kartunya tertinggal dan selalu gagal.
CREATE OR REPLACE FUNCTION app.trg_close_owner_registration_approval()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  UPDATE app.finance_approvals
  SET status = 'rejected', decided_at = NOW()
  WHERE complex_id = NEW.complex_id
    AND kind = 'owner_registration'
    AND target_key = NEW.id::text
    AND status = 'pending';
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_close_owner_registration_approval() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_registration_closes_owner_approval ON public.registration_requests;
CREATE TRIGGER trg_registration_closes_owner_approval
AFTER UPDATE OF status ON public.registration_requests
FOR EACH ROW
WHEN (OLD.status = 'pending' AND NEW.status IN ('cancelled', 'rejected'))
EXECUTE FUNCTION app.trg_close_owner_registration_approval();

-- Kartu yang sudah terlanjur tertinggal.
UPDATE app.finance_approvals fa
SET status = 'rejected', decided_at = NOW()
FROM public.registration_requests rr
WHERE fa.kind = 'owner_registration' AND fa.status = 'pending'
  AND fa.target_key = rr.id::text AND rr.status IN ('cancelled', 'rejected');

-- ---------------------------------------------------------------------------
-- 5. Pengingat pendaftaran yang belum diputuskan
-- ---------------------------------------------------------------------------

-- Lebih dari sehari belum diputuskan: semua pengurus inti diingatkan, paling
-- sering sekali tiga hari per komplek.
CREATE OR REPLACE FUNCTION app.job_remind_pending_registrations()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_row RECORD;
  v_sent INTEGER := 0;
BEGIN
  FOR v_row IN
    SELECT rr.complex_id, count(*) AS n, ((NOW() AT TIME ZONE 'Asia/Jakarta')::date
            - (min(rr.created_at) AT TIME ZONE 'Asia/Jakarta')::date) AS days
    FROM public.registration_requests rr
    WHERE rr.status = 'pending' AND rr.created_at < NOW() - INTERVAL '1 day'
    GROUP BY rr.complex_id
  LOOP
    CONTINUE WHEN EXISTS (
      SELECT 1 FROM public.notification_outbox o
      WHERE o.complex_id = v_row.complex_id
        AND o.payload ->> 'type' = 'registration_submitted'
        AND o.payload ? 'reminder'
        AND o.created_at > NOW() - INTERVAL '3 days' + INTERVAL '1 hour'
    );
    PERFORM app.notify_executives(
      v_row.complex_id, NULL, 'Pendaftaran warga belum diputuskan',
      format('%s pendaftaran rumah menunggu keputusan, paling lama %s hari. Buka Pendaftaran warga untuk menyetujui atau menolak.',
             v_row.n, greatest(v_row.days, 1)),
      jsonb_build_object('type', 'registration_submitted', 'reminder', TRUE)
    );
    v_sent := v_sent + 1;
  END LOOP;
  RETURN v_sent;
END;
$$;
REVOKE ALL ON FUNCTION app.job_remind_pending_registrations() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ensure_cron_schedules()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_has_cron BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron');
  v_has_net BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net');
  v_missing_vault TEXT[] := ARRAY[]::TEXT[];
  v_job_count INTEGER := 0;
  v_req_secret TEXT;
  v_has_secret BOOLEAN;
BEGIN
  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    v_missing_vault := ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt'];
    RAISE WARNING 'T-04: Supabase Vault belum tersedia; send-push tidak akan terpicu dari database.';
  ELSE
    FOREACH v_req_secret IN ARRAY ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt']
    LOOP
      EXECUTE $q$
        SELECT EXISTS (
          SELECT 1
          FROM vault.decrypted_secrets
          WHERE name = $1
            AND coalesce(trim(decrypted_secret), '') <> ''
        )
      $q$ INTO v_has_secret USING v_req_secret;
      IF NOT coalesce(v_has_secret, FALSE) THEN
        v_missing_vault := array_append(v_missing_vault, v_req_secret);
      END IF;
    END LOOP;

    IF array_length(v_missing_vault, 1) IS NOT NULL THEN
      RAISE WARNING 'T-04: Vault secret belum lengkap untuk send-push: %. Isi lewat SQL Editor (vault.create_secret).', array_to_string(v_missing_vault, ', ');
    END IF;
  END IF;

  IF NOT v_has_cron THEN
    RAISE WARNING 'T-04: pg_cron tidak aktif; 20 jadwal (termasuk jk-invoke-send-push) belum terpasang.';
    RETURN jsonb_build_object(
      'ok', FALSE,
      'pg_cron', FALSE,
      'pg_net', v_has_net,
      'missing_vault_secrets', to_jsonb(v_missing_vault),
      'scheduled_jobs', 0
    );
  END IF;

  -- Push & Edge Function schedules (`0010`, `0082`)
  PERFORM cron.schedule(
    'jk-invoke-send-push',
    '* * * * *',
    $cron$SELECT app.dispatch_pending_notifications();$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-archive-photos',
    '0 20 * * *',
    $cron$SELECT app.invoke_edge_function('archive-photos');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-quota-check',
    '0 23 * * *',
    $cron$SELECT app.invoke_edge_function('quota-check');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-cleanup-uploads',
    '0 21 * * *',
    $cron$SELECT app.invoke_edge_function('cleanup-uploads');$cron$
  );

  -- Billing, patrol, and maintenance schedules (`0009`, `0014`, `0070`, `0107`)
  PERFORM cron.schedule(
    'jk-generate-monthly-bills',
    '5 17 28-31 * *',
    $cron$SELECT CASE WHEN extract(day FROM (NOW() AT TIME ZONE 'Asia/Jakarta')) = 1 THEN job_generate_monthly_bills() END;$cron$
  );
  PERFORM cron.schedule(
    'jk-check-patrol-late',
    '*/5 * * * *',
    $cron$SELECT job_check_patrol_and_late_guards();$cron$
  );
  PERFORM cron.schedule(
    'jk-daily-maintenance',
    '0 17 * * *',
    $cron$SELECT job_daily_maintenance();$cron$
  );
  PERFORM cron.schedule(
    'jk-monthly-rating-reminder',
    '0 1 20 * *',
    $cron$SELECT job_monthly_rating_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-daily-noon-unpaid-reminder',
    '30 5 * * *',
    $cron$SELECT job_daily_unpaid_noon_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-house-watch-daily',
    '0 23 * * *',
    $cron$SELECT app.job_house_watch_daily();$cron$
  );

  -- Security & lifecycle cleanup schedules (`0073`, `0074`, `0080`, `0091`, `0103`..`0105`, `0118`)
  PERFORM cron.schedule(
    'jk-rate-limit-cleanup',
    '0 20 * * *',
    $cron$SELECT app.job_cleanup_rate_limits();$cron$
  );
  PERFORM cron.schedule(
    'jk-client-errors-cleanup',
    '15 20 * * *',
    $cron$SELECT app.job_cleanup_client_errors();$cron$
  );
  PERFORM cron.schedule(
    'jk-apply-bank-account-changes',
    '*/10 * * * *',
    $cron$SELECT app.apply_due_bank_account_changes();$cron$
  );
  PERFORM cron.schedule(
    'ab26_weekly_finance_summary',
    '0 1 * * 1',
    $cron$SELECT app.send_weekly_finance_summary();$cron$
  );
  PERFORM cron.schedule(
    'jk-growing-tables-cleanup',
    '30 20 * * *',
    $cron$SELECT app.job_cleanup_growing_tables();$cron$
  );
  PERFORM cron.schedule(
    'jk-dormant-complexes',
    '45 20 * * *',
    $cron$SELECT app.job_mark_dormant_complexes();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-removals',
    '*/15 * * * *',
    $cron$SELECT app.apply_due_committee_removals();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-join-requests-expire',
    '20 * * * *',
    $cron$SELECT app.expire_committee_join_requests();$cron$
  );

  -- 0133: 09.00 WIB, jadwal satpam yang hampir habis
  PERFORM cron.schedule(
    'jk-schedule-ending',
    '0 2 * * *',
    $cron$SELECT app.job_remind_schedule_ending();$cron$
  );

  -- 0141: 08.30 WIB, pendaftaran warga yang belum diputuskan
  PERFORM cron.schedule(
    'jk-pending-registrations',
    '30 1 * * *',
    $cron$SELECT app.job_remind_pending_registrations();$cron$
  );

  SELECT count(*)
  INTO v_job_count
  FROM cron.job
  WHERE jobname LIKE 'jk-%'
     OR jobname = 'ab26_weekly_finance_summary';

  RETURN jsonb_build_object(
    'ok', v_has_net AND array_length(v_missing_vault, 1) IS NULL,
    'pg_cron', v_has_cron,
    'pg_net', v_has_net,
    'missing_vault_secrets', to_jsonb(v_missing_vault),
    'scheduled_jobs', v_job_count
  );
END;
$function$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM app.ensure_cron_schedules();
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Rumah pengurus: pemilik yang menyewakan bukan penyewa
-- ---------------------------------------------------------------------------

-- p_member_type kosong berarti aplikasi versi lama: "Disewakan" tetap dibaca
-- sebagai penyewa seperti sebelumnya.
DROP FUNCTION IF EXISTS public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.accept_committee_invite_v2(p_code text, p_full_name text, p_phone text, p_house_block text, p_house_number text, p_house_status text, p_member_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
#variable_conflict use_column
DECLARE
  v_sub TEXT := app.current_sub();
  v_ip TEXT := app.client_ip();
  v_invite complex_invites%ROWTYPE;
  v_req committee_join_requests%ROWTYPE;
  v_block TEXT := app.strip_block_word(p_house_block);
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_house_number, '')), '\s+', '', 'g'));
  v_phone TEXT;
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

  v_phone := regexp_replace(
    coalesce(nullif(trim(coalesce(p_phone, '')), ''), v_invite.target_phone, ''),
    '[^0-9+]', '', 'g'
  );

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
    IF length(v_block) > 20 OR length(v_number) > 10 THEN
      RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah Anda di komplek ini.';
    END IF;
    IF p_house_status NOT IN ('occupied', 'rented') THEN
      RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih dihuni sendiri atau disewa.';
    END IF;
    IF p_member_type NOT IN ('owner', 'tenant', 'family')
       OR (p_member_type = 'tenant' AND p_house_status <> 'rented') THEN
      RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status Anda di rumah ini.';
    END IF;
  END IF;
  IF v_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.user_id = v_user_id AND cr.complex_id = v_invite.complex_id
      AND cr.code = v_invite.committee_role_code AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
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
    house_block, house_number, house_status, member_type
  )
  VALUES (
    v_invite.id, v_invite.complex_id, v_invite.committee_role_code, v_sub, app.current_email(),
    trim(p_full_name), v_phone,
    CASE WHEN v_has_house THEN NULL ELSE v_block END,
    CASE WHEN v_has_house THEN NULL ELSE v_number END,
    CASE WHEN v_has_house THEN NULL ELSE p_house_status END,
    CASE WHEN v_has_house THEN NULL ELSE p_member_type END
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
$function$;
REVOKE ALL ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_committee_invite_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_committee_join_request(p_request_id uuid, p_approve boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_me UUID := current_app_user_id();
  v_req committee_join_requests%ROWTYPE;
  v_user_id UUID;
  v_role_id UUID;
  v_role_label TEXT;
  v_house_id UUID;
  v_member_type TEXT;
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
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
  ) THEN
    RAISE EXCEPTION 'ALREADY_MEMBER' USING HINT = 'Orang ini sudah memegang jabatan tersebut.';
  END IF;

  INSERT INTO committee_terms (complex_id, user_id, role_id, start_date)
  VALUES (v_req.complex_id, v_user_id, v_role_id, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  -- Rumah langsung aktif saat disetujui ketua: tidak perlu antrean persetujuan
  -- pendaftaran warga/pengurus lain lagi.
  IF v_req.house_block IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
    v_member_type := COALESCE(v_req.member_type,
                              CASE WHEN v_req.house_status = 'rented' THEN 'tenant' ELSE 'owner' END);
    v_norm_number := app.normalize_house_number(v_req.house_number);
    v_clean_block := upper(regexp_replace(trim(v_req.house_block), '\s+', ' ', 'g'));

    v_house_id := app.find_house_by_address(v_req.complex_id, v_req.house_block, v_req.house_number);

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
      SET status = app.house_status_after_join(v_house_id, v_user_id, v_member_type, v_req.house_status)
      WHERE id = v_house_id;
    END IF;

    INSERT INTO public.house_members (
      complex_id, house_id, user_id, member_type, approved_by, approved_at
    )
    VALUES (
      v_req.complex_id,
      v_house_id,
      v_user_id,
      v_member_type,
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
$function$;

DROP FUNCTION IF EXISTS public.set_my_house(TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.set_my_house(p_block text, p_number text, p_status text DEFAULT 'occupied'::text, p_member_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_block TEXT := app.strip_block_word(p_block);
  v_number TEXT := app.normalize_house_number(p_number);
  v_status TEXT := coalesce(nullif(trim(coalesce(p_status, '')), ''), 'occupied');
  v_member_type TEXT;
  v_current_house_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_code INTEGER;
  v_conflict BOOLEAN;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Warga mendaftarkan rumah lewat pendaftaran warga.';
  END IF;
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;
  IF p_member_type NOT IN ('owner', 'tenant', 'family')
     OR (p_member_type = 'tenant' AND v_status <> 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status Anda di rumah ini.';
  END IF;

  v_member_type := COALESCE(p_member_type, CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END);

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_complex_id::text));

  SELECT hm.house_id INTO v_current_house_id
  FROM house_members hm
  WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ORDER BY hm.created_at
  LIMIT 1;

  IF v_current_house_id IS NOT NULL THEN
    IF NOT app.is_executive_committee(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Minta pengurus aktif lain mengubah data rumah Anda.';
    END IF;
    -- Mengaku pemilik rumah yang sudah punya pemilik lain bukan keputusan sendiri.
    IF p_member_type = 'owner' AND EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = v_current_house_id AND hm.is_active
        AND hm.member_type = 'owner' AND hm.user_id <> v_user_id
    ) AND NOT EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = v_current_house_id AND hm.user_id = v_user_id AND hm.member_type = 'owner'
    ) THEN
      RAISE EXCEPTION 'OWNER_EXISTS'
        USING HINT = 'Rumah ini sudah punya pemilik terdaftar. Pilih Penyewa atau Anggota keluarga.';
    END IF;
    PERFORM update_house_details(v_current_house_id, v_block, v_number, v_status);
    UPDATE house_members
    SET member_type = p_member_type
    WHERE house_id = v_current_house_id AND user_id = v_user_id
      AND p_member_type IS NOT NULL AND member_type <> p_member_type;
    RETURN jsonb_build_object('result', 'updated', 'house_id', v_current_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  -- Pengurus eksekutif dapat menautkan langsung bila belum ada pengurus eksekutif lain;
  -- jika sudah ada pengurus eksekutif lain, ajukan permintaan agar disetujui pengurus lain.
  IF app.is_executive_committee(v_complex_id)
     AND NOT app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    v_house_id := app.find_house_by_address(v_complex_id, v_block, v_number);
    IF v_house_id IS NULL THEN
      SELECT min(s) INTO v_code FROM generate_series(1, 999) s
      WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_complex_id AND h.unique_code = s);
      IF v_code IS NULL THEN
        RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
      END IF;
      INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
      VALUES (v_complex_id, v_block, v_number, v_block, v_code, v_status)
      RETURNING id INTO v_house_id;
    ELSE
      UPDATE houses
      SET status = app.house_status_after_join(v_house_id, v_user_id, v_member_type, v_status)
      WHERE id = v_house_id;
    END IF;
    INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
    VALUES (v_complex_id, v_house_id, v_user_id,
            v_member_type, v_user_id, NOW())
    ON CONFLICT (house_id, user_id) DO UPDATE
      SET is_active = TRUE, member_type = EXCLUDED.member_type,
          approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;
    UPDATE registration_requests
    SET status = 'approved', house_id = v_house_id, reviewed_by = v_user_id, reviewed_at = NOW()
    WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending';
    PERFORM issue_house_bills_for_month(v_house_id, v_month);
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Isi rumah pengurus ' || v_block || '-' || v_number,
            'houses', v_house_id, jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));
    RETURN jsonb_build_object('result', 'linked', 'house_id', v_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  v_house_id := app.find_house_by_address(v_complex_id, v_block, v_number);
  v_conflict := v_member_type = 'owner' AND EXISTS (
    SELECT 1 FROM house_members hm
    WHERE hm.house_id = v_house_id AND hm.is_active
      AND hm.member_type = 'owner' AND hm.user_id <> v_user_id
  );
  SELECT id INTO v_request_id FROM registration_requests
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending'
  LIMIT 1 FOR UPDATE;
  IF v_request_id IS NULL THEN
    INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number,
                                       member_type, house_status, owner_conflict)
    VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number,
            v_member_type, v_status, v_conflict)
    RETURNING id INTO v_request_id;
    PERFORM app.notify_registration_submitted(
      v_complex_id, v_user_id, v_request_id,
      COALESCE((SELECT NULLIF(trim(u.full_name), '') FROM users u WHERE u.id = v_user_id), 'Pengurus'),
      v_block || '-' || v_number);
  ELSE
    UPDATE registration_requests
    SET house_id = v_house_id, proposed_block = v_block, proposed_number = v_number,
        member_type = v_member_type,
        house_status = v_status,
        owner_conflict = v_conflict
    WHERE id = v_request_id;
    -- Persetujuan kedua yang sudah diminta berlaku untuk isian sebelumnya.
    UPDATE app.finance_approvals
    SET status = 'rejected', decided_at = NOW()
    WHERE complex_id = v_complex_id AND kind = 'owner_registration'
      AND target_key = v_request_id::text AND status = 'pending';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Ajukan rumah ' || v_block || '-' || v_number,
          'registration_requests', v_request_id,
          jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));
  RETURN jsonb_build_object('result', 'pending', 'request_id', v_request_id,
                            'block', v_block, 'number', v_number, 'status', v_status);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_my_house(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_house(TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Penyewa dari pemilik, dan satu rumah satu pengurus
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.register_tenant(p_house_id uuid, p_tenant_name text, p_tenant_phone text, p_lease_end_date date, p_tenant_email text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house RECORD;
  v_new_id UUID;
  v_clean_name TEXT;
  v_clean_phone TEXT;
  v_clean_email TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  SELECT id, block, number INTO v_house FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = p_house_id AND hm.user_id = v_user_id
        AND hm.is_active = TRUE AND hm.member_type = 'owner'
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemilik rumah atau pengurus yang dapat mendaftarkan penyewa.';
  END IF;
  v_clean_name := left(btrim(COALESCE(p_tenant_name, '')), 60);
  v_clean_phone := regexp_replace(COALESCE(p_tenant_phone, ''), '[^0-9+]', '', 'g');
  v_clean_email := NULLIF(btrim(COALESCE(p_tenant_email, '')), '');
  IF length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_TENANT: Nama penyewa minimal 2 karakter.';
  END IF;
  -- Penyewa mendaftar sendiri dengan nomor ini, jadi aturannya sama.
  IF v_clean_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE: Nomor HP penyewa tidak valid.';
  END IF;
  IF p_lease_end_date < (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'INVALID_LEASE_END: Tanggal akhir sewa tidak boleh di masa lalu.';
  END IF;
  -- Ketuk dua kali atau kirim ulang: pakai pengajuan yang masih menunggu.
  PERFORM pg_advisory_xact_lock(hashtext('tenant_reg:' || p_house_id::text));
  SELECT id INTO v_new_id FROM public.registration_requests
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND is_owner_invited
    AND status = 'pending' AND app.phone_key(tenant_phone) = app.phone_key(v_clean_phone)
  LIMIT 1;
  IF FOUND THEN
    RETURN v_new_id;
  END IF;
  INSERT INTO public.registration_requests (
    complex_id, user_id, house_id, proposed_block, proposed_number, member_type,
    house_status, email, tenant_name, tenant_phone, lease_end_date, is_owner_invited, status
  ) VALUES (
    v_complex_id, NULL, p_house_id, v_house.block, v_house.number, 'tenant',
    'rented', v_clean_email, v_clean_name, v_clean_phone, p_lease_end_date, TRUE, 'pending'
  )
  RETURNING id INTO v_new_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pemilik/Pengurus', 'houses',
          'Ajukan penyewa rumah ' || v_house.block || '-' || v_house.number,
          'registration_requests', v_new_id, to_jsonb(v_clean_name));
  PERFORM app.notify_registration_submitted(
    v_complex_id, v_user_id, v_new_id, v_clean_name || ' (penyewa)', v_house.block || '-' || v_house.number);
  RETURN v_new_id;
END;
$function$;

-- "BLOK F" dan "F" adalah rumah yang sama.
CREATE OR REPLACE FUNCTION app.house_committee_holder(p_complex_id uuid, p_block text, p_number text, p_skip_user uuid DEFAULT NULL::uuid, p_skip_auth_uid text DEFAULT NULL::text, p_skip_request uuid DEFAULT NULL::uuid)
 RETURNS TABLE(holder_name text, holder_role text, is_candidate boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
  WITH target AS (
    SELECT app.normalize_house_block(app.strip_block_word(p_block)) AS b,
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
          AND app.normalize_house_block(app.strip_block_word(h.block)) = t.b
          AND app.normalize_house_number(h.number) = t.n
      )
      OR EXISTS (
        SELECT 1 FROM registration_requests rr
        LEFT JOIN houses h ON h.id = rr.house_id
        WHERE rr.user_id = o.user_id AND rr.complex_id = p_complex_id AND rr.status = 'pending'
          AND app.normalize_house_block(app.strip_block_word(coalesce(h.block, rr.proposed_block))) = t.b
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
    AND app.normalize_house_block(app.strip_block_word(r.house_block)) = t.b
    AND app.normalize_house_number(r.house_number) = t.n
  LIMIT 1;
$function$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0141', 'Celah pendaftaran rumah: rumah gabungan, status rumah, pembatalan, pengingat, status pengurus')
ON CONFLICT (version) DO NOTHING;
