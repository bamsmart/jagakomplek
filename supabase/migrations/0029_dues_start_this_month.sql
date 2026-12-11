-- Iuran komplek lama mulai bulan berjalan (keputusan 2).
--
-- Laporan uji HP (11 Des 2026): setelah ketua mengisi rumahnya, tagihan
-- Desember tidak terbit. Komplek itu dibuat lewat create_complex() versi
-- lama, yang memberi tarif iuran pertama mulai BULAN DEPAN. create_complex_v2
-- sudah memindahkannya ke bulan berjalan, tetapi komplek lama tertinggal,
-- sehingga issue_house_bills_for_month() tidak menemukan tarif yang berlaku.
--
-- Perbaikan: untuk komplek yang belum punya satu pun tarif berlaku bulan ini,
-- tarif pertama tiap komponen dipindah ke bulan berjalan, lalu tagihan bulan
-- berjalan diterbitkan untuk rumah yang dihuni atau disewa. Aman diulang.

CREATE OR REPLACE FUNCTION fix_future_first_fee_rates()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_complex RECORD;
  v_house RECORD;
  v_bills INTEGER := 0;
BEGIN
  FOR v_complex IN
    SELECT fr.complex_id
    FROM fee_rates fr
    GROUP BY fr.complex_id
    HAVING min(fr.effective_month) > v_month
  LOOP
    UPDATE fee_rates fr
    SET effective_month = v_month
    WHERE fr.complex_id = v_complex.complex_id
      AND fr.effective_month = (
        SELECT min(f2.effective_month) FROM fee_rates f2 WHERE f2.component_id = fr.component_id
      );

    FOR v_house IN
      SELECT h.id FROM houses h
      WHERE h.complex_id = v_complex.complex_id
        AND h.status IN ('occupied', 'rented')
        AND h.merged_into_house_id IS NULL
    LOOP
      v_bills := v_bills + issue_house_bills_for_month(v_house.id, v_month);
    END LOOP;
  END LOOP;
  RETURN v_bills;
END;
$$;

REVOKE ALL ON FUNCTION fix_future_first_fee_rates() FROM PUBLIC, anon, authenticated;

SELECT fix_future_first_fee_rates();

INSERT INTO schema_migrations (version, description)
VALUES ('0029', 'Iuran komplek lama mulai bulan berjalan')
ON CONFLICT (version) DO NOTHING;
