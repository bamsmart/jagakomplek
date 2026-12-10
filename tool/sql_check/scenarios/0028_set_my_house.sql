-- Pengurus mengisi atau memperbaiki rumahnya sendiri dari profil.
\set ON_ERROR_STOP 1
-- Komplek lama dibuat tanpa langkah rumah (create_complex versi 1).
SET request.jwt.claims = '{"sub":"uid-ketua-0028","email":"ketua28@example.com"}';
CREATE TEMP TABLE c28 AS SELECT * FROM create_complex('Komplek Dua Delapan','Pak Ketua','081200002828',100000,50000);
CREATE TEMP TABLE inv28 AS SELECT create_committee_invite('bendahara') AS code;
GRANT SELECT ON c28, inv28 TO PUBLIC;
DO $$
DECLARE res JSONB; v_house UUID;
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM house_members WHERE user_id = current_app_user_id());
  res := set_my_house(' a ', '07', 'occupied');
  ASSERT res ->> 'result' = 'linked' AND res ->> 'block' = 'A' AND res ->> 'number' = '7', res::text;
  v_house := (res ->> 'house_id')::uuid;
  ASSERT EXISTS (SELECT 1 FROM house_members WHERE house_id = v_house AND user_id = current_app_user_id() AND is_active);
  -- kedua kali: ubah rumah yang sama, bukan rumah baru
  res := set_my_house('A', '8', 'rented');
  ASSERT res ->> 'result' = 'updated' AND (res ->> 'house_id')::uuid = v_house, res::text;
  ASSERT (SELECT block || '-' || number || ':' || status FROM houses WHERE id = v_house) = 'A-8:rented';
  BEGIN
    PERFORM set_my_house('', '1', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_ADDRESS', SQLERRM; END;
  BEGIN
    PERFORM set_my_house('A', '1', 'vacant');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_HOUSE_STATUS', SQLERRM; END;
END $$;

-- Bendahara baru: rumahnya diajukan dan bisa diperbaiki sebelum disetujui.
SET request.jwt.claims = '{"sub":"uid-bendahara-0028","email":"bendahara28@example.com"}';
DO $$
DECLARE res JSONB; v_req UUID;
BEGIN
  PERFORM accept_committee_invite_v2((SELECT code FROM inv28), 'Bu Bendahara', '081233332828', 'B', '3', 'occupied');
  res := set_my_house('b', '05', 'rented');
  ASSERT res ->> 'result' = 'pending', res::text;
  v_req := (res ->> 'request_id')::uuid;
  ASSERT (SELECT count(*) FROM registration_requests WHERE user_id = current_app_user_id() AND status = 'pending') = 1;
  ASSERT (SELECT proposed_block || '-' || proposed_number || ':' || house_status FROM registration_requests WHERE id = v_req) = 'B-5:rented';
END $$;

-- Ketua menyetujui, lalu bendahara bisa mengubah rumahnya sendiri.
SET request.jwt.claims = '{"sub":"uid-ketua-0028","email":"ketua28@example.com"}';
DO $$ BEGIN
  PERFORM approve_registration((SELECT id FROM registration_requests WHERE status = 'pending'
    AND complex_id = (SELECT complex_id FROM c28)), TRUE, NULL);
END $$;
SET request.jwt.claims = '{"sub":"uid-bendahara-0028","email":"bendahara28@example.com"}';
DO $$
DECLARE res JSONB;
BEGIN
  res := set_my_house('B', '6', 'occupied');
  ASSERT res ->> 'result' = 'updated', res::text;
  -- bentrok dengan rumah ketua
  BEGIN
    PERFORM set_my_house('A', '8', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'HOUSE_EXISTS', SQLERRM; END;
END $$;

-- Warga biasa tidak memakai jalur ini.
SET request.jwt.claims = '{"sub":"uid-warga-0028","email":"warga28@example.com"}';
DO $$ BEGIN
  PERFORM submit_registration_v2((SELECT join_code FROM c28), 'Bu Warga', '081299992828', 'C', '1', 'owner', 'occupied');
  BEGIN
    PERFORM set_my_house('C', '2', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;
SELECT 'set_my_house OK';
