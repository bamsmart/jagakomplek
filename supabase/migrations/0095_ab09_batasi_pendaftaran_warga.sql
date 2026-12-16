-- 0095_ab09_batasi_pendaftaran_warga.sql
-- AB-09: pendaftaran warga dibatasi, pemberitahuan ke ketua digabung,
-- pemilik rumah diberi tahu bila ada yang mendaftar sebagai pemilik rumahnya,
-- dan pendaftaran pemilik untuk rumah yang sudah punya pemilik perlu dua pengurus.
-- Fungsi pendaftaran lama tetap tertutup dan kini memakai pemeriksaan yang sama dengan versi baru.

ALTER TABLE public.registration_requests
  ADD COLUMN IF NOT EXISTS attempt_count INTEGER NOT NULL DEFAULT 1;

ALTER TABLE app.finance_approvals DROP CONSTRAINT IF EXISTS finance_approvals_kind_check;
ALTER TABLE app.finance_approvals ADD CONSTRAINT finance_approvals_kind_check
  CHECK (kind IN ('merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee',
                  'overpayment_credit', 'revision_reset', 'owner_registration'));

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
  v_pending INTEGER := 0;
  v_owner RECORD;
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  v_raw_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_norm_block TEXT := app.normalize_house_block(p_block);
  v_norm_number TEXT := app.normalize_house_number(p_number);
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT id INTO v_complex_id
  FROM public.complexes
  WHERE join_code = upper(trim(coalesce(p_join_code, '')));
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'COMPLEX_NOT_FOUND' USING HINT = 'Kode komplek tidak ditemukan.';
  END IF;
  IF length(v_name) < 3 THEN
    RAISE EXCEPTION 'INVALID_REGISTRATION' USING HINT = 'Isi nama lengkap.';
  END IF;
  IF v_phone !~ '^(\+62|62|0)8[0-9]{7,12}$' THEN
    RAISE EXCEPTION 'INVALID_PHONE' USING HINT = 'Isi nomor WhatsApp yang aktif.';
  END IF;
  IF v_norm_block = '' OR v_norm_number = '' THEN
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
      AND rr.status <> 'rejected'  -- yang ditolak pengurus boleh diperbaiki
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

  SELECT id INTO v_house_id
  FROM public.houses
  WHERE complex_id = v_complex_id
    AND merged_into_house_id IS NULL
    AND app.normalize_house_block(block) = v_norm_block
    AND app.normalize_house_number(number) = v_norm_number
  LIMIT 1;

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

  -- AB-09: paling banyak satu pemberitahuan ke ketua per 15 menit per komplek.
  IF NOT EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.complex_id = v_complex_id
      AND o.payload->>'type' = 'registration_submitted'
      AND o.created_at > NOW() - INTERVAL '15 minutes'
  ) THEN
    SELECT count(*) INTO v_pending
    FROM public.registration_requests
    WHERE complex_id = v_complex_id AND status = 'pending';
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_complex_id, 'ketua', 'umum', 'Pendaftaran warga baru',
      CASE WHEN v_pending > 1
        THEN format('%s pendaftaran menunggu persetujuan. Terbaru: %s untuk rumah %s-%s.',
                    v_pending, v_name, v_raw_block, v_norm_number)
        ELSE format('%s mendaftar untuk rumah %s-%s.', v_name, v_raw_block, v_norm_number)
      END,
      jsonb_build_object('type', 'registration_submitted', 'request_id', v_request_id)
    );
  END IF;

  RETURN jsonb_build_object('request_id', v_request_id, 'owner_conflict', v_conflict);
END;
$function$;
REVOKE ALL ON FUNCTION app._submit_registration_v2_impl(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- Fungsi lama: kini lewat pemeriksaan yang sama dengan submit_registration_v2.
CREATE OR REPLACE FUNCTION public.submit_registration_by_address(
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
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_res JSONB;
BEGIN
  v_res := public.submit_registration_v2(
    p_join_code, p_full_name, p_phone, p_block, p_number, p_member_type,
    CASE WHEN p_member_type = 'tenant' THEN 'rented' ELSE 'occupied' END
  );
  IF v_res ? 'error' THEN
    RAISE EXCEPTION '%', v_res->>'error' USING HINT = coalesce(v_res->>'hint', '');
  END IF;
  RETURN (v_res->>'request_id')::uuid;
END;
$$;
-- Aplikasi sudah tidak memakai fungsi ini; tetap tertutup untuk aplikasi.
REVOKE ALL ON FUNCTION public.submit_registration_by_address(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- Persetujuan pendaftaran: isi lama dipindah ke app, versi publik mengembalikan JSON.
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
  v_norm_block TEXT;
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

    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah ditolak',
      format('Rumah %s: %s', v_label, v_note),
      jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id)
    );
    RETURN NULL;
  END IF;

  v_norm_block := app.normalize_house_block(v_req.proposed_block);
  v_norm_number := app.normalize_house_number(v_req.proposed_number);
  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM public.houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;
  END IF;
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
    SET status = CASE
      WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
      WHEN status = 'vacant' OR coalesce(v_req.house_status, '') = 'occupied' THEN 'occupied'
      ELSE status
    END
    WHERE id = v_house_id AND status IN ('vacant', 'occupied', 'rented');
  END IF;

  INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, public.current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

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
REVOKE ALL ON FUNCTION app.ab09_approve_registration_impl(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.approve_registration(UUID, BOOLEAN, TEXT);
CREATE FUNCTION public.approve_registration(p_request_id UUID, p_approve BOOLEAN, p_note TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_name TEXT;
  v_approval UUID;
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

  -- AB-09: daftar sebagai pemilik untuk rumah yang sudah punya pemilik aktif
  -- perlu pengurus kedua (kalau komplek punya lebih dari satu pengurus inti).
  IF COALESCE(p_approve, FALSE)
     AND v_req.member_type = 'owner'
     AND v_req.house_id IS NOT NULL
     AND app.executive_committee_count(v_req.complex_id) > 1
     AND EXISTS (
       SELECT 1 FROM public.house_members hm
       WHERE hm.house_id = v_req.house_id AND hm.member_type = 'owner'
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
    'house_id', app.ab09_approve_registration_impl(p_request_id, p_approve, p_note)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_registration(UUID, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_finance_approval(p_approval_id uuid, p_approve boolean, p_writeoff_unpaid boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_req app.finance_approvals%ROWTYPE;
  v_p JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memberi persetujuan.';
  END IF;
  SELECT * INTO v_req FROM app.finance_approvals
  WHERE id = p_approval_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Permintaan ini sudah diproses atau tidak ada.';
  END IF;
  IF NOT app.finance_approval_is_live(v_req.requested_at) THEN
    UPDATE app.finance_approvals SET status = 'rejected', decided_at = NOW() WHERE id = v_req.id;
    RAISE EXCEPTION 'APPROVAL_EXPIRED' USING HINT = 'Permintaan ini sudah lewat 7 hari. Minta diajukan ulang.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengajukan.';
  END IF;
  v_p := v_req.payload;

  IF COALESCE(p_approve, FALSE) THEN
    IF v_req.kind = 'merge_houses' THEN
      IF app.is_own_house((v_p->>'child_house_id')::uuid) OR app.is_own_house((v_p->>'target_house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_merge_houses(v_complex_id, (v_p->>'child_house_id')::uuid,
                                         (v_p->>'target_house_id')::uuid, COALESCE(p_writeoff_unpaid, FALSE));
    ELSIF v_req.kind = 'house_vacant' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_house_status(v_complex_id, (v_p->>'house_id')::uuid, 'vacant',
                                         (v_p->>'heir_process')::boolean, v_p->>'agreement_note');
    ELSIF v_req.kind = 'fee_rate' THEN
      PERFORM app.ab26_exec_fee_rate((v_p->>'component_id')::uuid, (v_p->>'amount_idr')::bigint,
                                     (v_p->>'effective_month')::date);
    ELSIF v_req.kind = 'overpayment_credit' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab08_apply_overpayment_credit(v_complex_id, v_p);
    ELSIF v_req.kind = 'owner_registration' THEN
      PERFORM app.ab09_approve_registration_impl((v_p->>'request_id')::uuid, TRUE, NULL);
    ELSIF v_req.kind = 'revision_reset' THEN
      PERFORM app.ab08_exec_revision_reset(v_complex_id, (v_p->>'house_id')::uuid, (v_p->>'billing_month')::date);
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
  END IF;

  UPDATE app.finance_approvals
  SET status = CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END,
      decided_by = v_user_id, decided_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'approvals',
          CASE WHEN COALESCE(p_approve, FALSE) THEN 'Setujui: ' ELSE 'Tolak: ' END || v_req.summary,
          'finance_approvals', v_req.id,
          jsonb_build_object('hapus_tagihan_lama', COALESCE(p_writeoff_unpaid, FALSE)));

  PERFORM app.notify_user(
    v_complex_id, v_req.requested_by,
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Permintaan disetujui' ELSE 'Permintaan ditolak' END,
    v_req.summary || CASE WHEN COALESCE(p_approve, FALSE)
      THEN ' Sudah disetujui pengurus lain dan sudah berlaku.'
      ELSE ' Ditolak pengurus lain.' END,
    jsonb_build_object('type', 'finance_approval_decided', 'approval_id', v_req.id)
  );

  RETURN jsonb_build_object('approval_id', v_req.id, 'approved', COALESCE(p_approve, FALSE));
END;
$function$;
