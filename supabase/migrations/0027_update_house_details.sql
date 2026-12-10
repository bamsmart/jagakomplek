-- Pengurus bisa memperbaiki blok, nomor, dan status rumah dari aplikasi.
-- Sebelumnya status rumah hanya berubah di HP pengurus (tidak tersimpan di
-- server) dan blok/nomor rumah yang salah ketik tidak bisa diperbaiki.
-- Riwayat tagihan dan pembayaran menempel ke id rumah, jadi tetap utuh.

CREATE OR REPLACE FUNCTION update_house_details(
  p_house_id UUID,
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_house houses%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_number, '')), '\s+', '', 'g'));
  v_status TEXT := nullif(trim(coalesce(p_status, '')), '');
BEGIN
  SELECT * INTO v_house FROM houses WHERE id = p_house_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rumah tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_house.complex_id, ARRAY['ketua', 'sekretaris', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua, sekretaris, atau bendahara yang bisa mengubah data rumah.';
  END IF;
  -- Nomor rumah boleh 0 di depan dihapus ("012" menjadi "12"), sama seperti pendaftaran.
  v_number := coalesce(nullif(regexp_replace(v_number, '^0+(?=[0-9])', ''), ''), v_number);
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status IS NOT NULL AND v_status NOT IN ('occupied', 'rented', 'vacant') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni, disewa, atau kosong.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM houses
    WHERE complex_id = v_house.complex_id AND id <> v_house.id
      AND upper(block) = v_block AND upper(number) = v_number
  ) THEN
    RAISE EXCEPTION 'HOUSE_EXISTS' USING HINT = 'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.';
  END IF;

  UPDATE houses SET
    block = v_block,
    number = v_number,
    gang = CASE WHEN gang = v_house.block THEN v_block ELSE gang END,
    status = coalesce(v_status, status)
  WHERE id = v_house.id;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_house.complex_id, current_app_user_id(), 'Pengurus', 'houses',
          'Ubah data rumah ' || v_house.block || '-' || v_house.number, 'houses', v_house.id,
          jsonb_build_object('block', v_house.block, 'number', v_house.number, 'status', v_house.status),
          jsonb_build_object('block', v_block, 'number', v_number, 'status', coalesce(v_status, v_house.status)));

  RETURN jsonb_build_object('house_id', v_house.id, 'block', v_block, 'number', v_number,
                            'status', coalesce(v_status, v_house.status));
END;
$$;

REVOKE ALL ON FUNCTION update_house_details(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION update_house_details(UUID, TEXT, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0027', 'Pengurus mengubah blok, nomor, dan status rumah')
ON CONFLICT (version) DO NOTHING;
