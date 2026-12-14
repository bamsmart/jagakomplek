-- 0071_d07_pos_device_management.sql
-- D-07 — Halaman HP Pos: pengurus bisa melihat, mengganti nama, dan mencabut
-- HP Pos dari aplikasi.
--
--   1. `list_pos_devices()`  : daftar HP Pos komplek (semua pengurus).
--   2. `rename_pos_device()` : ganti nama (pengurus eksekutif), tercatat di audit.
--   3. `touch_pos_device()`  : heartbeat dari HP Pos, menulis paling sering sekali
--                              per 10 menit.
--   4. Pemasangan: maksimal 5 HP Pos aktif per komplek (`POS_LIMIT`), dan HP
--      yang dipasang ulang setelah dicabut membersihkan `revoked_at`.

ALTER TABLE public.pos_devices
  ADD COLUMN IF NOT EXISTS revoked_at TIMESTAMPTZ;

-- =============================================================================
-- 1. Daftar HP Pos
-- =============================================================================

CREATE OR REPLACE FUNCTION public.list_pos_devices()
RETURNS SETOF JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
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
    'is_active', pd.is_active,
    'revoked_at', pd.revoked_at
  )
  FROM public.pos_devices pd
  LEFT JOIN public.users u ON u.id = pd.paired_by
  WHERE pd.complex_id = v_complex_id
  ORDER BY pd.is_active DESC, pd.last_seen_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.list_pos_devices() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_pos_devices() TO authenticated, service_role;

-- =============================================================================
-- 2. Ganti nama
-- =============================================================================

CREATE OR REPLACE FUNCTION public.rename_pos_device(p_pos_device_id UUID, p_label TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor_id UUID := current_app_user_id();
  v_label TEXT := regexp_replace(btrim(COALESCE(p_label, '')), '\s+', ' ', 'g');
  v_old TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat mengganti nama HP Pos.';
  END IF;
  IF length(v_label) < 2 OR length(v_label) > 40 THEN
    RAISE EXCEPTION 'INVALID_LABEL' USING HINT = 'Nama HP Pos 2 sampai 40 huruf.';
  END IF;

  SELECT label INTO v_old
  FROM public.pos_devices
  WHERE id = p_pos_device_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'POS_NOT_FOUND' USING HINT = 'Perangkat HP Pos tidak ditemukan.';
  END IF;

  UPDATE public.pos_devices SET label = v_label WHERE id = p_pos_device_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id, v_actor_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_actor_id), 'Pengurus'),
    'pos_devices', 'pos_devices', p_pos_device_id, 'Ganti nama HP Pos',
    to_jsonb(v_old), to_jsonb(v_label)
  );
  RETURN jsonb_build_object('ok', TRUE, 'label', v_label);
END;
$$;

REVOKE ALL ON FUNCTION public.rename_pos_device(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rename_pos_device(UUID, TEXT) TO authenticated, service_role;

-- =============================================================================
-- 3. Heartbeat
-- =============================================================================

CREATE OR REPLACE FUNCTION public.touch_pos_device()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_rows INT;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED' USING HINT = 'HP Pos ini sudah dicabut pengurus. Pasang ulang dengan QR baru.';
  END IF;
  UPDATE public.pos_devices
  SET last_seen_at = NOW()
  WHERE firebase_anon_sub = app.current_sub()
    AND is_active = TRUE
    AND (last_seen_at IS NULL OR last_seen_at < NOW() - INTERVAL '10 minutes');
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows > 0;
END;
$$;

REVOKE ALL ON FUNCTION public.touch_pos_device() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.touch_pos_device() TO authenticated, service_role;

-- =============================================================================
-- 4. Pemasangan: batas 5 HP Pos aktif, bersihkan revoked_at saat pasang ulang
-- =============================================================================

CREATE OR REPLACE FUNCTION app._pair_pos_device_impl(
  p_code TEXT,
  p_device_fingerprint TEXT,
  p_label TEXT DEFAULT 'HP Pos'
)
RETURNS TABLE (out_pos_device_id UUID, out_complex_id UUID, out_complex_name TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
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
    RAISE EXCEPTION 'PAIR_CODE_EXPIRED' USING HINT = 'Kode QR sudah kedaluwarsa (10 menit). Buat kode baru.';
  END IF;

  -- Kunci per komplek supaya dua HP yang memindai bersamaan tidak melewati batas.
  PERFORM pg_advisory_xact_lock(hashtext('pos_devices:' || v_pair.complex_id::text));
  IF (
    SELECT count(*) FROM pos_devices pd
    WHERE pd.complex_id = v_pair.complex_id
      AND pd.is_active = TRUE
      AND pd.firebase_anon_sub <> v_sub
  ) >= 5 THEN
    RAISE EXCEPTION 'POS_LIMIT'
      USING HINT = 'Sudah ada 5 HP Pos aktif. Cabut HP Pos yang tidak dipakai dulu.';
  END IF;

  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by, is_active)
  VALUES (v_pair.complex_id, coalesce(nullif(trim(p_label), ''), 'HP Pos'), p_device_fingerprint, TRUE, v_pair.created_by, TRUE)
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, user_id = NULL, is_active = TRUE, approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_device_id;

  INSERT INTO pos_devices (complex_id, device_id, firebase_anon_sub, label, paired_by, is_active)
  VALUES (v_pair.complex_id, v_device_id, v_sub, coalesce(nullif(trim(p_label), ''), 'HP Pos'), v_pair.created_by, TRUE)
  ON CONFLICT (firebase_anon_sub)
  DO UPDATE SET complex_id = EXCLUDED.complex_id,
                device_id = EXCLUDED.device_id,
                paired_by = EXCLUDED.paired_by,
                paired_at = NOW(),
                is_active = TRUE,
                revoked_at = NULL,
                last_seen_at = NOW()
  RETURNING id INTO v_pos_id;

  UPDATE device_pairing_codes dpc
  SET used_by_sub = v_sub, used_at = NOW()
  WHERE dpc.id = v_pair.id;

  SELECT c.name INTO v_name FROM complexes c WHERE c.id = v_pair.complex_id;

  RETURN QUERY SELECT v_pos_id, v_pair.complex_id, v_name;
END;
$$;
