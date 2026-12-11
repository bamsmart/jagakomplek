-- Migration 0041: Vehicle management RPCs (add_vehicle, remove_vehicle)
-- Closes T28: resident vehicles added from W04/W38 persist in Supabase.

CREATE OR REPLACE FUNCTION public.add_vehicle(
  p_house_id UUID DEFAULT NULL,
  p_plate_number TEXT DEFAULT NULL,
  p_vehicle_type TEXT DEFAULT 'Kendaraan',
  p_label TEXT DEFAULT ''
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
  v_plate TEXT;
  v_type TEXT;
  v_label TEXT;
  v_new_id UUID;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;

  v_plate := upper(regexp_replace(COALESCE(p_plate_number, ''), '\s+', '', 'g'));
  IF length(v_plate) < 3 OR length(v_plate) > 15 THEN
    RAISE EXCEPTION 'INVALID_PLATE: Nomor polisi tidak valid.';
  END IF;

  v_type := COALESCE(NULLIF(btrim(p_vehicle_type), ''), 'Kendaraan');
  v_label := left(btrim(COALESCE(p_label, '')), 60);
  IF length(v_label) < 2 THEN
    RAISE EXCEPTION 'INVALID_VEHICLE: Jenis & warna kendaraan minimal 2 karakter.';
  END IF;

  IF p_house_id IS NOT NULL THEN
    SELECT id INTO v_house_id
    FROM public.houses
    WHERE id = p_house_id AND complex_id = v_complex_id
    LIMIT 1;
  ELSE
    SELECT hm.house_id INTO v_house_id
    FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.user_id = v_user_id
      AND hm.is_active = TRUE
    ORDER BY hm.created_at ASC
    LIMIT 1;
  END IF;

  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'sekretaris'])
    OR EXISTS (
      SELECT 1
      FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = v_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak terdaftar sebagai penghuni rumah ini.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.vehicles
    WHERE complex_id = v_complex_id
      AND plate_normalized = v_plate
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PLATE: Nomor polisi ini sudah terdaftar.';
  END IF;

  INSERT INTO public.vehicles (
    complex_id,
    house_id,
    plate_normalized,
    vehicle_type,
    color
  )
  VALUES (
    v_complex_id,
    v_house_id,
    v_plate,
    v_type,
    v_label
  )
  RETURNING id INTO v_new_id;

  INSERT INTO public.audit_logs (
    complex_id,
    actor_user_id,
    actor_label,
    module,
    action,
    target_table,
    target_id,
    new_value
  )
  VALUES (
    v_complex_id,
    v_user_id,
    'Warga/Pengurus',
    'vehicles',
    'Tambah kendaraan ' || v_plate,
    'vehicles',
    v_new_id,
    to_jsonb(v_label)
  );

  RETURN v_new_id;
END;
$$;

REVOKE ALL ON FUNCTION public.add_vehicle(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_vehicle(UUID, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.remove_vehicle(
  p_vehicle_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_house_id UUID;
  v_plate TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;

  SELECT house_id, plate_normalized
  INTO v_house_id, v_plate
  FROM public.vehicles
  WHERE id = p_vehicle_id
    AND complex_id = v_complex_id;

  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Kendaraan tidak ditemukan.';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'sekretaris'])
    OR EXISTS (
      SELECT 1
      FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = v_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak berhak menghapus kendaraan ini.';
  END IF;

  DELETE FROM public.vehicles
  WHERE id = p_vehicle_id
    AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id,
    actor_user_id,
    actor_label,
    module,
    action,
    target_table,
    target_id,
    old_value
  )
  VALUES (
    v_complex_id,
    v_user_id,
    'Warga/Pengurus',
    'vehicles',
    'Hapus kendaraan ' || v_plate,
    'vehicles',
    p_vehicle_id,
    to_jsonb(v_plate)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.remove_vehicle(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.remove_vehicle(UUID) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0041', 'Add add_vehicle and remove_vehicle RPCs (T28)')
ON CONFLICT (version) DO NOTHING;
