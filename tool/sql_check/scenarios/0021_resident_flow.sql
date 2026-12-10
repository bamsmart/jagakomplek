-- Tahap 5: warga daftar sampai Beranda.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0021","email":"ketua21@example.com"}';
CREATE TEMP TABLE c21 AS SELECT * FROM create_complex_v2('Komplek Dua Satu','Pak Ketua','081200002121','A','01','occupied','BCA','2121212121','Pak Ketua',100000,50000,'op_0021');
GRANT SELECT ON c21 TO PUBLIC;

-- warga mendaftar
SET request.jwt.claims = '{"sub":"uid-warga-0021","email":"warga21@example.com"}';
DO $$
DECLARE v JSONB;
BEGIN
  BEGIN
    PERFORM submit_registration_v2((SELECT join_code FROM c21), 'Bu Warga', '12345', 'B', '2', 'owner', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_PHONE', SQLERRM; END;
  BEGIN
    PERFORM submit_registration_v2((SELECT join_code FROM c21), 'Bu Warga', '081299990000', 'B', '2', 'tenant', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_REGISTRATION', SQLERRM; END;
  v := submit_registration_v2((SELECT join_code FROM c21), 'Bu Warga', '0812-9999-0000', 'b', '02', 'owner', 'occupied');
  ASSERT NOT (v->>'owner_conflict')::boolean, v::text;
  ASSERT (SELECT email FROM registration_requests WHERE id = (v->>'request_id')::uuid) = 'warga21@example.com';
  BEGIN
    PERFORM submit_registration_v2((SELECT join_code FROM c21), 'Bu Warga', '081299990000', 'B', '3', 'owner', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'REGISTRATION_PENDING', SQLERRM; END;
  v := get_my_onboarding_state();
  ASSERT v->'registration'->>'status' = 'pending' AND NOT (v->>'is_approved')::boolean, v::text;
END $$;

-- ketua menolak tanpa alasan (ditolak), lalu dengan alasan
SET request.jwt.claims = '{"sub":"uid-ketua-0021","email":"ketua21@example.com"}';
DO $$
DECLARE v_req UUID := (SELECT id FROM registration_requests WHERE complex_id = (SELECT complex_id FROM c21) AND status = 'pending');
BEGIN
  BEGIN
    PERFORM approve_registration(v_req, FALSE, '');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'REJECT_REASON_REQUIRED', SQLERRM; END;
  PERFORM approve_registration(v_req, FALSE, 'Nomor rumah salah, cek lagi.');
  ASSERT EXISTS (SELECT 1 FROM notification_outbox WHERE payload->>'type' = 'registration_rejected');
END $$;

-- warga melihat alasan lalu mengajukan ulang
SET request.jwt.claims = '{"sub":"uid-warga-0021","email":"warga21@example.com"}';
DO $$
DECLARE v JSONB;
BEGIN
  v := get_my_onboarding_state();
  ASSERT v->'registration'->>'status' = 'rejected', v::text;
  ASSERT v->'registration'->>'rejection_note' = 'Nomor rumah salah, cek lagi.', v::text;
  PERFORM resubmit_registration('Bu Warga Sari', '081299990000', 'B', '12', 'tenant', 'rented');
  ASSERT get_my_onboarding_state()->'registration'->>'status' = 'pending';
END $$;

-- disetujui: rumah disewa, tagihan bulan berjalan terbit sekali
SET request.jwt.claims = '{"sub":"uid-ketua-0021","email":"ketua21@example.com"}';
DO $$
DECLARE
  v_req UUID := (SELECT id FROM registration_requests WHERE complex_id = (SELECT complex_id FROM c21) AND status = 'pending');
  v_house UUID;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_n INT;
BEGIN
  v_house := approve_registration(v_req, TRUE);
  ASSERT (SELECT status FROM houses WHERE id = v_house) = 'rented';
  SELECT count(*) INTO v_n FROM bills WHERE house_id = v_house AND billing_month = v_month;
  ASSERT v_n = 2, v_n::text;
  PERFORM issue_house_bills_for_month(v_house, v_month);
  SELECT count(*) INTO v_n FROM bills WHERE house_id = v_house AND billing_month = v_month;
  ASSERT v_n = 2, 'dobel: ' || v_n;
END $$;

-- data diri: sekali setelah disetujui, ganti WA jadi pengajuan
SET request.jwt.claims = '{"sub":"uid-warga-0021","email":"warga21@example.com"}';
DO $$
DECLARE v JSONB;
BEGIN
  v := get_my_onboarding_state();
  ASSERT (v->>'is_approved')::boolean AND (v->>'has_house')::boolean, v::text;
  ASSERT NOT (v->>'profile_completed')::boolean, v::text;
  ASSERT v->'missing' = '[]'::jsonb, v::text;
  v := update_my_profile(NULL, '081311112222', 'Pak Adi', '0813-0000-1111', FALSE);
  ASSERT (v->>'phone_change_requested')::boolean, v::text;
  v := get_my_onboarding_state();
  ASSERT (v->>'profile_completed')::boolean AND v->>'pending_phone' = '081311112222', v::text;
  ASSERT v->>'phone' = '081299990000' AND v->>'emergency_contact_name' = 'Pak Adi', v::text;
  ASSERT NOT (v->>'whatsapp_reminder_enabled')::boolean, v::text;
END $$;

-- ketua menyetujui ganti WA
SET request.jwt.claims = '{"sub":"uid-ketua-0021","email":"ketua21@example.com"}';
DO $$ BEGIN
  PERFORM review_phone_change((SELECT id FROM users WHERE auth_uid = 'uid-warga-0021'), TRUE);
  ASSERT (SELECT phone FROM users WHERE auth_uid = 'uid-warga-0021') = '081311112222';
END $$;

-- pemilik kedua untuk rumah yang sama ditandai bentrok
SET request.jwt.claims = '{"sub":"uid-warga2-0021","email":"w2@example.com"}';
DO $$
DECLARE v JSONB;
BEGIN
  v := submit_registration_v2((SELECT join_code FROM c21), 'Pak Lain', '081255550000', 'A', '1', 'owner', 'occupied');
  ASSERT (v->>'owner_conflict')::boolean, v::text;
END $$;
SELECT 'resident_flow OK';
