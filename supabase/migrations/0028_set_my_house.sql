-- Pengurus mengisi atau memperbaiki rumahnya sendiri dari halaman profil.
--
-- Laporan uji HP (11 Des 2026): profil rumah ketua dan bendahara tampil
-- kosong. Ketua yang kompleknya dibuat sebelum langkah "Rumah Anda" ada, dan
-- pengurus yang rumahnya masih menunggu persetujuan, tidak punya cara untuk
-- mengisi atau mengubah rumahnya sendiri.
--
-- Aturan:
--   * Sudah punya rumah: ketua, sekretaris, atau bendahara langsung mengubah
--     blok, nomor, dan status rumahnya (riwayat tagihan tetap ikut rumah).
--   * Belum punya rumah, ketua: rumah langsung tercatat, sama seperti saat
--     membuat komplek, lalu tagihan bulan ini diterbitkan.
--   * Belum punya rumah, pengurus lain: pengajuan rumah dibuat atau diperbarui
--     dan tetap disetujui pengurus lain (aturan SELF_APPROVAL tidak berubah).

CREATE OR REPLACE FUNCTION set_my_house(
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT 'occupied'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_number, '')), '\s+', '', 'g'));
  v_status TEXT := coalesce(nullif(trim(coalesce(p_status, '')), ''), 'occupied');
  v_current_house_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_code INTEGER;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Warga mendaftarkan rumah lewat pendaftaran warga.';
  END IF;
  v_number := coalesce(nullif(regexp_replace(v_number, '^0+(?=[0-9])', ''), ''), v_number);
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;

  SELECT hm.house_id INTO v_current_house_id
  FROM house_members hm
  WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ORDER BY hm.created_at
  LIMIT 1;

  -- 1. Sudah punya rumah: perbaiki rumah itu.
  IF v_current_house_id IS NOT NULL THEN
    IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara']) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Minta ketua, sekretaris, atau bendahara mengubah data rumah Anda.';
    END IF;
    PERFORM update_house_details(v_current_house_id, v_block, v_number, v_status);
    RETURN jsonb_build_object('result', 'updated', 'house_id', v_current_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  -- 2. Belum punya rumah, ketua: langsung tercatat.
  IF has_committee_role(v_complex_id, ARRAY['ketua']) THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
      AND upper(block) = v_block AND ltrim(upper(number), '0') = ltrim(v_number, '0')
    LIMIT 1;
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
      UPDATE houses SET status = v_status WHERE id = v_house_id;
    END IF;

    INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
    VALUES (v_complex_id, v_house_id, v_user_id,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_user_id, NOW())
    ON CONFLICT (house_id, user_id) DO UPDATE
      SET is_active = TRUE, member_type = EXCLUDED.member_type,
          approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;

    -- Pengajuan lama yang masih menunggu tidak perlu ditinjau lagi.
    UPDATE registration_requests
    SET status = 'approved', house_id = v_house_id, reviewed_by = v_user_id, reviewed_at = NOW()
    WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending';

    PERFORM issue_house_bills_for_month(v_house_id, v_month);

    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, v_user_id, 'Ketua', 'houses', 'Isi rumah ketua ' || v_block || '-' || v_number,
            'houses', v_house_id, jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));

    RETURN jsonb_build_object('result', 'linked', 'house_id', v_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  -- 3. Pengurus lain tanpa rumah: ajukan, disetujui pengurus lain.
  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
    AND upper(block) = v_block AND ltrim(upper(number), '0') = ltrim(v_number, '0')
  LIMIT 1;

  SELECT id INTO v_request_id FROM registration_requests
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending'
  LIMIT 1
  FOR UPDATE;

  IF v_request_id IS NULL THEN
    INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number,
                                       member_type, house_status)
    VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_status)
    RETURNING id INTO v_request_id;
  ELSE
    UPDATE registration_requests
    SET house_id = v_house_id, proposed_block = v_block, proposed_number = v_number,
        member_type = CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END,
        house_status = v_status
    WHERE id = v_request_id;
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Ajukan rumah ' || v_block || '-' || v_number,
          'registration_requests', v_request_id,
          jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));

  RETURN jsonb_build_object('result', 'pending', 'request_id', v_request_id,
                            'block', v_block, 'number', v_number, 'status', v_status);
END;
$$;

REVOKE ALL ON FUNCTION set_my_house(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_my_house(TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0028', 'Pengurus mengisi atau mengubah rumahnya sendiri dari profil')
ON CONFLICT (version) DO NOTHING;
