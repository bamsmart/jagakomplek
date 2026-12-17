-- 0124: transfer sebesar tagihan tanpa kode unik tetap lunas, bukan kurang bayar.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0124","email":"ketua124@example.com"}';
CREATE TEMP TABLE c124 AS SELECT * FROM create_complex_v2('Komplek 124','Pak Ketua','081200001240','A','01','occupied','BCA','1240124012','Pak Ketua',100000,50000,'op_0124');
GRANT SELECT ON c124 TO PUBLIC;

SET request.jwt.claims = '{"sub":"uid-warga-0124","email":"warga124@example.com"}';
SELECT submit_registration_v2((SELECT join_code FROM c124), 'Bu Warga', '081299991240', 'B', '2', 'owner', 'occupied');
SET request.jwt.claims = '{"sub":"uid-ketua-0124","email":"ketua124@example.com"}';
SELECT approve_registration((SELECT id FROM registration_requests WHERE complex_id = (SELECT complex_id FROM c124) AND status = 'pending'), TRUE, NULL);

SET request.jwt.claims = '{"sub":"uid-warga-0124","email":"warga124@example.com"}';
DO $$
DECLARE
  v_cx UUID := (SELECT complex_id FROM c124);
  v_house UUID := (SELECT hm.house_id FROM house_members hm JOIN users u ON u.id = hm.user_id WHERE u.email = 'warga124@example.com');
  v_code INT := (SELECT unique_code FROM houses WHERE id = v_house);
  v_acc UUID := (SELECT id FROM bank_accounts WHERE complex_id = v_cx LIMIT 1);
  v_due BIGINT := (SELECT sum(amount_idr) FROM bills WHERE house_id = v_house AND billing_month = date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_path TEXT := v_cx::text || '/' || v_house::text || '/2026/12/bukti124.jpg';
BEGIN
  INSERT INTO storage.objects (bucket_id, name, owner_id) VALUES ('payment-proofs', v_path, 'uid-warga-0124');
  -- Aplikasi lama mengirim kode unik rumah walau nominal = tagihan.
  PERFORM submit_payment_idempotent(gen_random_uuid(), v_house, v_acc,
    ARRAY[date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date], v_due - v_code, v_code, v_due, v_path);
END $$;

SET request.jwt.claims = '{"sub":"uid-ketua-0124","email":"ketua124@example.com"}';
DO $$
DECLARE
  v_house UUID := (SELECT hm.house_id FROM house_members hm JOIN users u ON u.id = hm.user_id WHERE u.email = 'warga124@example.com');
  v_pay UUID := (SELECT id FROM payments WHERE house_id = v_house);
  v JSONB;
BEGIN
  v := verify_payment_idempotent(v_pay, TRUE, NULL);
  ASSERT (v->>'success')::boolean, v::text;
  ASSERT (SELECT status FROM payments WHERE id = v_pay) = 'approved', 'harusnya lunas, bukan kurang bayar';
  ASSERT NOT EXISTS (
    SELECT 1 FROM bills WHERE house_id = v_house
      AND billing_month = date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
      AND status <> 'paid'
  ), 'tagihan bulan ini harus lunas';
END $$;
