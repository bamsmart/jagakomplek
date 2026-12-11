-- Migration 0042: House, tenant registration, merge, and Excel/CSV import RPCs
-- Closes T29: register_tenant, update_house_status, merge_houses, import_houses.

ALTER TABLE public.registration_requests
  ADD COLUMN IF NOT EXISTS tenant_name TEXT,
  ADD COLUMN IF NOT EXISTS tenant_phone TEXT,
  ADD COLUMN IF NOT EXISTS lease_end_date DATE,
  ADD COLUMN IF NOT EXISTS is_owner_invited BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.registration_requests
  ALTER COLUMN user_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION public.register_tenant(
  p_house_id UUID,
  p_tenant_name TEXT,
  p_tenant_phone TEXT,
  p_lease_end_date DATE,
  p_tenant_email TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_house RECORD;
  v_new_id UUID;
  v_clean_name TEXT;
  v_clean_phone TEXT;
  v_clean_email TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;

  SELECT id, block, number INTO v_house
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan.';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris'])
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
        AND hm.member_type = 'owner'
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemilik rumah atau pengurus yang dapat mendaftarkan penyewa.';
  END IF;

  v_clean_name := left(btrim(COALESCE(p_tenant_name, '')), 60);
  v_clean_phone := regexp_replace(COALESCE(p_tenant_phone, ''), '\s+', '', 'g');
  v_clean_email := NULLIF(btrim(COALESCE(p_tenant_email, '')), '');
  IF length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_TENANT: Nama penyewa minimal 2 karakter.';
  END IF;
  IF length(v_clean_phone) < 8 THEN
    RAISE EXCEPTION 'INVALID_PHONE: Nomor HP penyewa tidak valid.';
  END IF;
  IF p_lease_end_date < (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'INVALID_LEASE_END: Tanggal akhir sewa tidak boleh di masa lalu.';
  END IF;

  INSERT INTO public.registration_requests (
    complex_id,
    user_id,
    house_id,
    proposed_block,
    proposed_number,
    member_type,
    house_status,
    email,
    tenant_name,
    tenant_phone,
    lease_end_date,
    is_owner_invited,
    status
  )
  VALUES (
    v_complex_id,
    NULL,
    p_house_id,
    v_house.block,
    v_house.number,
    'tenant',
    'rented',
    v_clean_email,
    v_clean_name,
    v_clean_phone,
    p_lease_end_date,
    TRUE,
    'pending'
  )
  RETURNING id INTO v_new_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pemilik/Pengurus', 'houses',
    'Ajukan penyewa rumah ' || v_house.block || '-' || v_house.number,
    'registration_requests', v_new_id, to_jsonb(v_clean_name)
  );

  RETURN v_new_id;
END;
$$;

REVOKE ALL ON FUNCTION public.register_tenant(UUID, TEXT, TEXT, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_tenant(UUID, TEXT, TEXT, DATE, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_house_status(
  p_house_id UUID,
  p_status TEXT,
  p_vacant_fee_mode TEXT DEFAULT NULL,
  p_heir_process BOOLEAN DEFAULT NULL,
  p_agreement_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_old_status TEXT;
  v_label TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengubah status rumah.';
  END IF;
  IF p_status NOT IN ('occupied', 'rented', 'vacant') THEN
    RAISE EXCEPTION 'INVALID_STATUS: Status rumah tidak valid.';
  END IF;

  SELECT status, block || '-' || number
  INTO v_old_status, v_label
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tidak ditemukan.';
  END IF;

  UPDATE public.houses
  SET status = p_status,
      heir_process = COALESCE(p_heir_process, heir_process),
      agreement_note = COALESCE(NULLIF(btrim(p_agreement_note), ''), agreement_note)
  WHERE id = p_house_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'houses',
    'Ubah status rumah ' || v_label,
    'houses', p_house_id, to_jsonb(v_old_status), to_jsonb(p_status)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_house_status(UUID, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_house_status(UUID, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.merge_houses(
  p_child_house_id UUID,
  p_target_house_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_child_label TEXT;
  v_target_label TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menggabungkan rumah.';
  END IF;
  IF p_child_house_id = p_target_house_id THEN
    RAISE EXCEPTION 'SAME_HOUSE: Pilih dua rumah yang berbeda untuk digabung.';
  END IF;

  SELECT block || '-' || number INTO v_child_label
  FROM public.houses WHERE id = p_child_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;

  SELECT block || '-' || number INTO v_target_label
  FROM public.houses WHERE id = p_target_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;

  UPDATE public.houses
  SET merged_into_house_id = p_target_house_id,
      agreement_note = 'Digabung dengan ' || v_target_label || ' (bayar 1 iuran)'
  WHERE id = p_child_house_id AND complex_id = v_complex_id;

  UPDATE public.bills
  SET status = 'exempt'
  WHERE complex_id = v_complex_id
    AND house_id = p_child_house_id
    AND status = 'unpaid';

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'houses',
    'Gabungkan rumah ' || v_child_label || ' ke ' || v_target_label,
    'houses', p_child_house_id, to_jsonb(v_child_label), to_jsonb(v_target_label)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.merge_houses(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_houses(UUID, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.import_houses(
  p_rows JSONB
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_row JSONB;
  v_block TEXT;
  v_number TEXT;
  v_gang TEXT;
  v_status TEXT;
  v_next_code INTEGER;
  v_inserted INTEGER := 0;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengimpor data rumah.';
  END IF;
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) = 0 THEN
    RAISE EXCEPTION 'EMPTY_IMPORT: Data rumah masih kosong.';
  END IF;
  IF jsonb_array_length(p_rows) > 1000 THEN
    RAISE EXCEPTION 'IMPORT_TOO_LARGE: Maksimal 1.000 rumah per impor.';
  END IF;

  SELECT COALESCE(MAX(unique_code), 0) + 1 INTO v_next_code
  FROM public.houses
  WHERE complex_id = v_complex_id;

  FOR v_row IN SELECT * FROM jsonb_array_elements(p_rows)
  LOOP
    v_block := upper(regexp_replace(btrim(COALESCE(v_row->>'block', '')), '\s+', ' ', 'g'));
    v_number := upper(regexp_replace(btrim(COALESCE(v_row->>'number', '')), '\s+', '', 'g'));
    v_number := regexp_replace(v_number, '^0+(?=[0-9])', '');
    v_gang := btrim(COALESCE(v_row->>'gang', v_block));
    v_status := COALESCE(NULLIF(btrim(v_row->>'status'), ''), 'occupied');
    IF v_status NOT IN ('occupied', 'rented', 'vacant') THEN
      v_status := 'occupied';
    END IF;

    IF v_block = '' OR v_number = '' THEN
      RAISE EXCEPTION 'INVALID_ROW: Blok dan nomor rumah wajib diisi.';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.houses h
      WHERE h.complex_id = v_complex_id
        AND upper(h.block) = v_block
        AND upper(regexp_replace(h.number, '^0+(?=[0-9])', '')) = v_number
    ) THEN
      CONTINUE;
    END IF;

    WHILE EXISTS (
      SELECT 1 FROM public.houses h
      WHERE h.complex_id = v_complex_id AND h.unique_code = v_next_code
    ) LOOP
      v_next_code := v_next_code + 1;
    END LOOP;
    IF v_next_code > 999 THEN
      RAISE EXCEPTION 'CODE_EXHAUSTED: Kode unik rumah (1-999) penuh.';
    END IF;

    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_complex_id, v_block, v_number, v_gang, v_next_code, v_status);

    v_next_code := v_next_code + 1;
    v_inserted := v_inserted + 1;
  END LOOP;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'houses',
    'Impor data rumah (' || v_inserted || ' rumah baru)',
    'houses', to_jsonb(v_inserted)
  );

  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION public.import_houses(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.import_houses(JSONB) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0042', 'Add register_tenant, update_house_status, merge_houses, and import_houses RPCs (T29)')
ON CONFLICT (version) DO NOTHING;
