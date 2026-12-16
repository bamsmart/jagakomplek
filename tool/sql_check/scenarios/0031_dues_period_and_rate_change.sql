-- IPL berlaku 12 bulan, perpanjangan masa berlaku, dan kenaikan tarif tanpa mundur.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0031","email":"ketua31@example.com"}';
CREATE TEMP TABLE c31 AS SELECT * FROM create_complex('Komplek Tiga Satu','Pak Ketua','081200003131',100000,50000);
GRANT SELECT ON c31 TO PUBLIC;
RESET request.jwt.claims;
-- tarif pertama mulai bulan berjalan, seperti komplek baru
UPDATE fee_rates SET effective_month = date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
WHERE complex_id = (SELECT complex_id FROM c31);
SET request.jwt.claims = '{"sub":"uid-ketua-0031","email":"ketua31@example.com"}';
CREATE TEMP TABLE h31 AS SELECT set_my_house('C', '1', 'occupied') AS v;
GRANT SELECT ON h31 TO PUBLIC;
DO $$
DECLARE
  v_complex UUID := (SELECT complex_id FROM c31);
  v_house UUID := ((SELECT v FROM h31) ->> 'house_id')::uuid;
  v_this DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_next DATE := (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date;
  v_comp UUID;
  v_amount BIGINT;
  res JSONB;
BEGIN
  ASSERT (SELECT dues_issued_until FROM complexes WHERE id = v_complex) = (v_this + INTERVAL '11 months')::date;
  -- 12 bulan x 2 komponen langsung terbit
  ASSERT (SELECT count(DISTINCT billing_month) FROM bills WHERE house_id = v_house) = 12,
    (SELECT count(DISTINCT billing_month) FROM bills WHERE house_id = v_house)::text;
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house) = 24;

  -- perpanjang 3 bulan
  res := set_dues_period(v_complex, (v_this + INTERVAL '14 months')::date);
  ASSERT (res ->> 'bills_created')::int = 6, res::text;
  ASSERT (SELECT count(DISTINCT billing_month) FROM bills WHERE house_id = v_house) = 15;
  -- dipendekkan ke 6 bulan: tagihan bulan sesudahnya yang belum dibayar dihapus
  res := set_dues_period(v_complex, (v_this + INTERVAL '5 months')::date);
  ASSERT (SELECT count(DISTINCT billing_month) FROM bills WHERE house_id = v_house) = 6;
  -- kembali ke 15 bulan
  res := set_dues_period(v_complex, (v_this + INTERVAL '14 months')::date);
  ASSERT (SELECT count(DISTINCT billing_month) FROM bills WHERE house_id = v_house) = 15;
  -- bulan ke-10 sudah dibayar: tidak bisa dipendekkan ke 6 bulan
  UPDATE bills SET status = 'paid', paid_amount_idr = amount_idr
  WHERE house_id = v_house AND billing_month = (v_this + INTERVAL '9 months')::date;
  BEGIN
    PERFORM set_dues_period(v_complex, (v_this + INTERVAL '5 months')::date);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'DUES_PERIOD_SHORTER', SQLERRM; END;
  UPDATE bills SET status = 'unpaid', paid_amount_idr = 0
  WHERE house_id = v_house AND billing_month = (v_this + INTERVAL '9 months')::date;
  BEGIN
    PERFORM set_dues_period(v_complex, (v_this + INTERVAL '30 months')::date);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'DUES_PERIOD_TOO_LONG', SQLERRM; END;

  SELECT fc.id INTO v_comp FROM fee_components fc
  WHERE fc.complex_id = v_complex AND fc.is_routine ORDER BY fc.name LIMIT 1;
  SELECT amount_idr INTO v_amount FROM bills WHERE house_id = v_house AND component_id = v_comp AND billing_month = v_this;

  -- tidak bisa mundur: bulan ini dan bulan lalu ditolak
  BEGIN
    PERFORM set_fee_rate(v_comp, v_amount + 25000, v_this);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'RATE_BACKDATE', SQLERRM; END;
  BEGIN
    PERFORM set_fee_rate(v_comp, v_amount + 25000, (v_this - INTERVAL '1 month')::date);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'RATE_BACKDATE', SQLERRM; END;

  -- bulan depan sudah dibayar di muka: selisihnya ditagih terpisah
  UPDATE bills SET status = 'paid', paid_amount_idr = amount_idr
  WHERE house_id = v_house AND component_id = v_comp AND billing_month = v_next;

  res := set_fee_rate(v_comp, v_amount + 25000, v_next);
  ASSERT (res ->> 'bills_updated')::int = 13, res::text;
  ASSERT (res ->> 'diff_bills')::int = 1, res::text;
  -- bulan ini tetap tarif lama
  ASSERT (SELECT amount_idr FROM bills WHERE house_id = v_house AND component_id = v_comp
          AND billing_month = v_this AND NOT is_rate_hike_diff) = v_amount;
  -- bulan depan yang sudah dibayar tidak diubah, ada tagihan selisih 25.000
  ASSERT (SELECT amount_idr FROM bills WHERE house_id = v_house AND component_id = v_comp
          AND billing_month = v_next AND NOT is_rate_hike_diff) = v_amount;
  ASSERT (SELECT amount_idr FROM bills WHERE house_id = v_house AND component_id = v_comp
          AND billing_month = v_next AND is_rate_hike_diff) = 25000;
  -- dua bulan lagi pakai tarif baru
  ASSERT (SELECT amount_idr FROM bills WHERE house_id = v_house AND component_id = v_comp
          AND billing_month = (v_next + INTERVAL '1 month')::date AND NOT is_rate_hike_diff) = v_amount + 25000;
  -- diulang tidak menggandakan
  res := set_fee_rate(v_comp, v_amount + 25000, v_next);
  ASSERT (SELECT count(*) FROM bills WHERE house_id = v_house AND is_rate_hike_diff) = 1;
END $$;

-- Warga biasa tidak boleh mengubah tarif.
SET request.jwt.claims = '{"sub":"uid-orang-lain-0031","email":"lain31@example.com"}';
DO $$
BEGIN
  BEGIN
    PERFORM set_fee_rate((SELECT id FROM fee_components WHERE complex_id = (SELECT complex_id FROM c31) LIMIT 1),
                         1, (NOW() + INTERVAL '2 months')::date);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END;
END $$;
RESET request.jwt.claims;
SELECT 'dues period and rate change OK';
