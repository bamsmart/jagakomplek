-- Komplek lama (tarif mulai bulan depan) mendapat tagihan bulan berjalan.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0029","email":"ketua29@example.com"}';
CREATE TEMP TABLE c29 AS SELECT * FROM create_complex('Komplek Dua Sembilan','Pak Ketua','081200002929',100000,50000);
CREATE TEMP TABLE h29 AS SELECT set_my_house('G3', '03', 'occupied') AS v;
GRANT SELECT ON c29, h29 TO PUBLIC;
RESET request.jwt.claims;
DO $$
DECLARE
  v_house UUID := ((SELECT v FROM h29) ->> 'house_id')::uuid;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  n INTEGER;
BEGIN
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house AND billing_month = v_month) = 0, 'sebelum perbaikan belum ada tagihan bulan ini';
  n := fix_future_first_fee_rates();
  ASSERT n >= 2, 'tagihan keamanan dan kebersihan terbit: ' || n;
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house AND billing_month = v_month) = 2;
  ASSERT (SELECT min(effective_month) FROM fee_rates WHERE complex_id = (SELECT complex_id FROM c29)) = v_month;
  -- diulang tidak menggandakan
  n := fix_future_first_fee_rates();
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house AND billing_month = v_month) = 2;
END $$;
SELECT 'fix_future_first_fee_rates OK';
