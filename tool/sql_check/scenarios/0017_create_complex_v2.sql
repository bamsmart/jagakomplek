-- Tahap 1: create_complex_v2 creates the ketua's house, bank account and this
-- month's bill; a resend with the same key returns the same complex.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"firebase-uid-ketua-0017","email":"ketua@example.com"}';
CREATE TEMP TABLE r1 AS SELECT * FROM create_complex_v2('Griya Asri','Ibu Ratna','0812-3456-7890','b','07','occupied','BCA','1234 5678 90','Ratna Dewi',100000,50000,'cx_op_0017');
CREATE TEMP TABLE r2 AS SELECT * FROM create_complex_v2('Griya Asri','Ibu Ratna','081234567890','B','07','occupied','BCA','1234567890','Ratna Dewi',100000,50000,'cx_op_0017');
DO $$
DECLARE v_c UUID := (SELECT complex_id FROM r1);
BEGIN
  ASSERT (SELECT complex_id FROM r2) = v_c, 'resend must return the same complex';
  ASSERT (SELECT count(*) FROM houses WHERE complex_id = v_c) = 1, 'one ketua house';
  ASSERT (SELECT count(*) FROM house_members WHERE complex_id = v_c AND member_type = 'owner') = 1, 'ketua is owner';
  ASSERT (SELECT account_number_masked FROM bank_accounts WHERE complex_id = v_c) = '1234567890', 'full account number';
  ASSERT (SELECT count(*) FROM bills WHERE complex_id = v_c
          AND billing_month = date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date) = 2, 'bills for this month';
  ASSERT issue_house_bills_for_month((SELECT house_id FROM r1), date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date) = 0, 'no duplicate bills';
END $$;
SELECT 'create_complex_v2 OK';
