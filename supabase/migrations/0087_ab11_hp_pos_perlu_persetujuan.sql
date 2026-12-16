-- AB-11: HP Pos lebih aman tanpa menambah langkah bagi satpam.
-- - QR pemasangan berlaku 3 menit. Setelah dipindai, HP baru menunggu persetujuan pengurus
--   ("Setujui HP ini" muncul di layar QR pengurus).
-- - HP Pos yang tidak dipakai 72 jam dianggap berakhir dan perlu dipasang ulang.
-- - HP Pos hanya dianggap "satpam bertugas" saat ada satpam yang masuk shift di HP itu.
-- - Pemasangan tidak lagi menimpa data perangkat milik akun pribadi.
-- - Pembacaan daftar titip rumah dari HP Pos dicatat ke log (paling sering sekali per jam per HP).
-- - RPC lama register_post_device ditutup.

ALTER TABLE public.pos_devices
  ADD COLUMN IF NOT EXISTS pending_approval BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS approved_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ;

ALTER TABLE public.device_pairing_codes
  ALTER COLUMN expires_at SET DEFAULT NOW() + INTERVAL '3 minutes';

-- HP Pos aktif = disetujui, belum dicabut, dan dipakai dalam 72 jam terakhir.
CREATE OR REPLACE FUNCTION app.is_pos_device(p_complex_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM pos_devices
    WHERE complex_id = p_complex_id
      AND firebase_anon_sub = app.current_sub()
      AND is_active = TRUE
      AND COALESCE(last_seen_at, approved_at, paired_at) > NOW() - INTERVAL '72 hours'
  );
$function$;

-- Dicabut, ditolak, atau lama tidak dipakai: aplikasi kembali ke layar pemasangan.
-- HP yang masih menunggu persetujuan tidak dianggap dicabut.
CREATE OR REPLACE FUNCTION app.is_revoked_pos_device()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM pos_devices pd
    WHERE pd.firebase_anon_sub = app.current_sub()
      AND pd.pending_approval = FALSE
      AND (
        pd.is_active = FALSE
        OR COALESCE(pd.last_seen_at, pd.approved_at, pd.paired_at) <= NOW() - INTERVAL '72 hours'
      )
  )
  AND NOT EXISTS (
    SELECT 1
    FROM pos_devices pd
    WHERE pd.firebase_anon_sub = app.current_sub()
      AND pd.is_active = TRUE
      AND COALESCE(pd.last_seen_at, pd.approved_at, pd.paired_at) > NOW() - INTERVAL '72 hours'
  )
  AND NOT EXISTS (
    SELECT 1
    FROM users u
    WHERE u.auth_uid = app.current_sub()
      AND u.is_active = TRUE
  );
$function$;

-- HP Pos baru dianggap bertugas hanya bila ada satpam yang masuk shift di HP itu.
CREATE OR REPLACE FUNCTION app.is_guard_on_duty(p_complex_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
  SELECT (
      app.is_pos_device(p_complex_id)
      AND EXISTS (
        SELECT 1
        FROM public.attendance a
        WHERE a.complex_id = p_complex_id
          AND a.session_sub = app.current_sub()
          AND a.logout_at IS NULL
          AND a.login_at > NOW() - INTERVAL '16 hours'
      )
    )
    OR EXISTS (
      SELECT 1
      FROM public.attendance a
      WHERE a.complex_id = p_complex_id
        AND a.guard_id = app.current_guard_id(p_complex_id)
        AND a.logout_at IS NULL
        AND a.login_at > NOW() - INTERVAL '16 hours'
    );
$function$;

CREATE OR REPLACE FUNCTION public.create_pos_pairing_code()
 RETURNS TABLE(code text, expires_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
  v_expires TIMESTAMPTZ := NOW() + INTERVAL '3 minutes';
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memasangkan HP pos.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM device_pairing_codes WHERE device_pairing_codes.code = v_code);
  END LOOP;
  INSERT INTO device_pairing_codes (complex_id, code, created_by, expires_at)
  VALUES (v_complex_id, v_code, current_app_user_id(), v_expires);
  RETURN QUERY SELECT v_code, v_expires;
END;
$function$;

CREATE OR REPLACE FUNCTION app._pair_pos_device_impl(p_code text, p_device_fingerprint text, p_label text DEFAULT 'HP Pos'::text)
 RETURNS TABLE(out_pos_device_id uuid, out_complex_id uuid, out_complex_name text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_sub TEXT := app.current_sub();
  v_pair device_pairing_codes%ROWTYPE;
  v_device_id UUID;
  v_pos_id UUID;
  v_name TEXT;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_pair FROM device_pairing_codes dpc
  WHERE dpc.code = upper(trim(p_code))
  FOR UPDATE;
  IF NOT FOUND OR v_pair.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_INVALID' USING HINT = 'Kode QR tidak dikenal.';
  END IF;
  IF v_pair.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'PAIR_CODE_USED' USING HINT = 'Kode QR sudah digunakan. Buat kode baru dari HP pengurus.';
  END IF;
  IF v_pair.expires_at < NOW() THEN
    RAISE EXCEPTION 'PAIR_CODE_EXPIRED' USING HINT = 'Kode QR sudah kedaluwarsa (3 menit). Buat kode baru dari HP pengurus.';
  END IF;

  -- Kunci per komplek supaya dua HP yang memindai bersamaan tidak melewati batas.
  PERFORM pg_advisory_xact_lock(hashtext('pos_devices:' || v_pair.complex_id::text));
  IF (
    SELECT count(*) FROM pos_devices pd
    WHERE pd.complex_id = v_pair.complex_id
      AND pd.firebase_anon_sub <> v_sub
      AND (
        (pd.is_active = TRUE AND COALESCE(pd.last_seen_at, pd.approved_at, pd.paired_at) > NOW() - INTERVAL '72 hours')
        OR (pd.pending_approval = TRUE AND pd.paired_at > NOW() - INTERVAL '10 minutes')
      )
  ) >= 5 THEN
    RAISE EXCEPTION 'POS_LIMIT'
      USING HINT = 'Sudah ada 5 HP Pos aktif. Cabut HP Pos yang tidak dipakai dulu.';
  END IF;

  -- Jangan menimpa perangkat milik akun pribadi.
  IF EXISTS (
    SELECT 1 FROM devices d
    WHERE d.complex_id = v_pair.complex_id
      AND d.device_fingerprint = p_device_fingerprint
      AND d.user_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'DEVICE_IN_USE'
      USING HINT = 'HP ini sudah dipakai akun pribadi. Gunakan HP lain sebagai HP Pos.';
  END IF;

  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by, is_active)
  VALUES (v_pair.complex_id, coalesce(nullif(trim(p_label), ''), 'HP Pos'), p_device_fingerprint, TRUE, v_pair.created_by, TRUE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, is_active = TRUE, approved_by = EXCLUDED.approved_by
  WHERE devices.user_id IS NULL
  RETURNING id INTO v_device_id;

  -- AB-11: HP baru menunggu persetujuan pengurus.
  INSERT INTO pos_devices (complex_id, device_id, firebase_anon_sub, label, paired_by, is_active, pending_approval)
  VALUES (v_pair.complex_id, v_device_id, v_sub, coalesce(nullif(trim(p_label), ''), 'HP Pos'), v_pair.created_by, FALSE, TRUE)
  ON CONFLICT (firebase_anon_sub)
  DO UPDATE SET complex_id = EXCLUDED.complex_id,
                device_id = EXCLUDED.device_id,
                paired_by = EXCLUDED.paired_by,
                paired_at = NOW(),
                is_active = FALSE,
                pending_approval = TRUE,
                approved_by = NULL,
                approved_at = NULL,
                revoked_at = NULL,
                last_seen_at = NOW()
  RETURNING id INTO v_pos_id;

  UPDATE device_pairing_codes dpc
  SET used_by_sub = v_sub, used_at = NOW()
  WHERE dpc.id = v_pair.id;

  SELECT c.name INTO v_name FROM complexes c WHERE c.id = v_pair.complex_id;

  RETURN QUERY SELECT v_pos_id, v_pair.complex_id, v_name;
END;
$function$;

-- Pengurus melihat apakah QR sudah dipindai, lalu menyetujui atau menolak.
CREATE OR REPLACE FUNCTION public.pos_pairing_code_status(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_pair device_pairing_codes%ROWTYPE;
  v_pos pos_devices%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memasangkan HP pos.';
  END IF;
  SELECT * INTO v_pair FROM device_pairing_codes
  WHERE code = upper(trim(p_code)) AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAIR_CODE_INVALID' USING HINT = 'Kode QR tidak dikenal.';
  END IF;
  IF v_pair.used_by_sub IS NULL THEN
    RETURN jsonb_build_object(
      'status', CASE WHEN v_pair.expires_at < NOW() OR v_pair.revoked_at IS NOT NULL THEN 'expired' ELSE 'waiting' END,
      'expires_at', v_pair.expires_at
    );
  END IF;
  SELECT * INTO v_pos FROM pos_devices
  WHERE firebase_anon_sub = v_pair.used_by_sub AND complex_id = v_complex_id;
  RETURN jsonb_build_object(
    'status', CASE
      WHEN NOT FOUND THEN 'expired'
      WHEN v_pos.pending_approval AND v_pos.paired_at <= NOW() - INTERVAL '10 minutes' THEN 'expired'
      WHEN v_pos.pending_approval THEN 'scanned'
      WHEN v_pos.is_active THEN 'approved'
      ELSE 'rejected'
    END,
    'pos_device_id', v_pos.id,
    'label', v_pos.label,
    'scanned_at', v_pair.used_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.pos_pairing_code_status(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pos_pairing_code_status(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.approve_pos_device(p_pos_device_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_pos pos_devices%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_actor IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa menyetujui HP pos.';
  END IF;
  SELECT * INTO v_pos FROM pos_devices
  WHERE id = p_pos_device_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'POS_NOT_FOUND' USING HINT = 'Perangkat HP Pos tidak ditemukan.';
  END IF;
  IF v_pos.is_active AND NOT v_pos.pending_approval THEN
    RETURN jsonb_build_object('ok', TRUE, 'pos_device_id', v_pos.id);
  END IF;
  IF NOT v_pos.pending_approval OR v_pos.paired_at <= NOW() - INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'POS_PAIRING_EXPIRED'
      USING HINT = 'Permintaan pemasangan sudah lewat. Buat QR baru dan pindai lagi.';
  END IF;

  UPDATE pos_devices
  SET is_active = TRUE,
      pending_approval = FALSE,
      approved_by = v_actor,
      approved_at = NOW(),
      last_seen_at = NOW()
  WHERE id = v_pos.id;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (
    v_complex_id, v_actor,
    COALESCE((SELECT full_name FROM users WHERE id = v_actor), 'Pengurus'),
    'pos_devices', 'Setujui HP Pos baru', 'pos_devices', v_pos.id,
    jsonb_build_object('label', v_pos.label, 'scanned_at', v_pos.paired_at)
  );

  RETURN jsonb_build_object('ok', TRUE, 'pos_device_id', v_pos.id);
END;
$$;

REVOKE ALL ON FUNCTION public.approve_pos_device(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_pos_device(UUID) TO authenticated;

-- HP Pos menanyakan apakah sudah disetujui.
CREATE OR REPLACE FUNCTION public.my_pos_pairing_status()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((
    SELECT CASE
      WHEN pd.pending_approval AND pd.paired_at <= NOW() - INTERVAL '10 minutes' THEN 'expired'
      WHEN pd.pending_approval THEN 'waiting'
      WHEN pd.is_active THEN 'approved'
      ELSE 'rejected'
    END
    FROM pos_devices pd
    WHERE pd.firebase_anon_sub = app.current_sub()
    ORDER BY pd.paired_at DESC
    LIMIT 1
  ), 'none');
$$;

REVOKE ALL ON FUNCTION public.my_pos_pairing_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_pos_pairing_status() TO authenticated;

CREATE OR REPLACE FUNCTION public.revoke_pos_device(p_pos_device_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor_id UUID := current_app_user_id();
  v_pos RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang dapat mencabut HP Pos.';
  END IF;
  SELECT id, label, is_active INTO v_pos
  FROM pos_devices WHERE id = p_pos_device_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'POS_NOT_FOUND' USING HINT = 'Perangkat HP Pos tidak ditemukan.';
  END IF;
  UPDATE pos_devices
  SET is_active = FALSE, pending_approval = FALSE, revoked_at = COALESCE(revoked_at, NOW())
  WHERE id = v_pos.id;
  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id, v_actor_id, COALESCE((SELECT full_name FROM users WHERE id = v_actor_id), 'Pengurus'),
    'pos_devices', 'pos_devices', v_pos.id, 'Cabut akses perangkat HP Pos',
    jsonb_build_object('label', v_pos.label, 'is_active', v_pos.is_active),
    jsonb_build_object('label', v_pos.label, 'is_active', FALSE)
  );
  RETURN jsonb_build_object('ok', TRUE, 'pos_device_id', v_pos.id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_pos_devices()
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR current_app_user_id() IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Daftar HP Pos hanya untuk pengurus.';
  END IF;

  RETURN QUERY
  SELECT jsonb_build_object(
    'id', pd.id,
    'label', pd.label,
    'paired_by_name', u.full_name,
    'paired_at', pd.paired_at,
    'last_seen_at', pd.last_seen_at,
    'is_active', pd.is_active
      AND COALESCE(pd.last_seen_at, pd.approved_at, pd.paired_at) > NOW() - INTERVAL '72 hours',
    'revoked_at', pd.revoked_at
  )
  FROM public.pos_devices pd
  LEFT JOIN public.users u ON u.id = pd.paired_by
  WHERE pd.complex_id = v_complex_id
    AND pd.pending_approval = FALSE
  ORDER BY pd.is_active DESC, pd.last_seen_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_active_house_watches()
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_committee BOOLEAN;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  v_committee := app.is_any_committee(v_complex_id);
  IF NOT (v_committee OR app.is_guard_on_duty(v_complex_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Daftar rumah titipan hanya untuk satpam yang sedang bertugas dan pengurus.';
  END IF;

  -- AB-11: catat pembacaan dari HP Pos (paling sering sekali per jam per HP).
  IF NOT v_committee AND app.is_pos_device(v_complex_id) AND NOT EXISTS (
    SELECT 1 FROM audit_logs al
    WHERE al.complex_id = v_complex_id
      AND al.module = 'house_watch'
      AND al.action = 'HP Pos membuka daftar titip rumah'
      AND al.new_value->>'pos_sub' = app.current_sub()
      AND al.created_at > NOW() - INTERVAL '1 hour'
  ) THEN
    INSERT INTO audit_logs (complex_id, actor_label, module, action, target_table, new_value)
    SELECT v_complex_id, 'HP Pos ' || pd.label, 'house_watch', 'HP Pos membuka daftar titip rumah',
           'house_watches', jsonb_build_object('pos_sub', app.current_sub(), 'pos_device_id', pd.id)
    FROM pos_devices pd
    WHERE pd.complex_id = v_complex_id AND pd.firebase_anon_sub = app.current_sub()
    LIMIT 1;
  END IF;

  RETURN QUERY
  SELECT jsonb_build_object(
    'id', hw.id,
    'complex_id', hw.complex_id,
    'house_id', hw.house_id,
    'submitted_by', hw.submitted_by,
    'start_date', hw.start_date,
    'end_date', hw.end_date,
    'notes', hw.notes,
    'emergency_contact', CASE WHEN v_committee THEN hw.emergency_contact ELSE '' END,
    'status', hw.status,
    'completed_at', hw.completed_at,
    'created_at', hw.created_at,
    'updated_at', hw.updated_at
  )
  FROM public.house_watches hw
  JOIN public.houses h ON h.id = hw.house_id
  WHERE hw.complex_id = v_complex_id
    AND hw.status = 'active'
    AND hw.start_date <= v_today
    AND hw.end_date >= v_today
  ORDER BY h.block, h.number;
END;
$function$;

-- RPC lama tanpa QR dan tanpa batas; aplikasi memakai pair_pos_device.
REVOKE ALL ON FUNCTION public.register_post_device FROM PUBLIC, anon, authenticated;
