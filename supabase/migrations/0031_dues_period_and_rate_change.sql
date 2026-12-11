-- IPL punya masa berlaku, dan kenaikan iuran tidak bisa mundur (keputusan Bams, 11 Des 2026).
--
-- 1. Masa berlaku iuran: complexes.dues_issued_until adalah bulan terakhir yang
--    tagihannya sudah diterbitkan. Normalnya 12 bulan: bulan berjalan sampai
--    11 bulan sesudahnya. Warga bisa langsung bayar di muka.
-- 2. issue_house_bills_for_month(rumah, bulan) sekarang menerbitkan tagihan dari
--    bulan itu sampai akhir masa berlaku. Semua pemanggil lama (buat komplek,
--    setujui pendaftaran, isi rumah ketua) ikut mendapat 12 bulan tanpa diubah.
-- 3. set_dues_period: pengurus memilih masa berlaku 3, 6, atau 12 bulan, atau
--    memperpanjangnya (maksimal 24 bulan ke depan). Dipendekkan hanya bila
--    bulan yang dibuang belum ada pembayaran; tagihannya dihapus.
-- 4. set_fee_rate: tarif baru hanya untuk bulan depan atau sesudahnya. Tagihan yang
--    belum dibayar mulai bulan itu ikut berubah. Tagihan yang sudah dibayar atau
--    sedang diperiksa tidak diubah; selisihnya terbit sebagai tagihan tambahan.

ALTER TABLE complexes ADD COLUMN IF NOT EXISTS dues_issued_until DATE;

UPDATE complexes
SET dues_issued_until = (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '11 months')::date
WHERE dues_issued_until IS NULL;

ALTER TABLE complexes
  ALTER COLUMN dues_issued_until
  SET DEFAULT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '11 months')::date;

-- ---------------------------------------------------------------------------
-- 1. Tagihan satu rumah untuk tepat satu bulan (isi lama dari 0017).
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION issue_house_bills_single_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_month DATE := date_trunc('month', p_month)::date;
  v_inserted INTEGER := 0;
BEGIN
  WITH house AS (
    SELECT h.id, h.complex_id
    FROM houses h
    WHERE h.id = p_house_id
      AND h.status IN ('occupied', 'rented')
      AND h.merged_into_house_id IS NULL
  ),
  active_rates AS (
    SELECT DISTINCT ON (fr.component_id)
      fr.component_id,
      fr.amount_idr,
      fc.name AS component_name
    FROM fee_rates fr
    JOIN fee_components fc ON fc.id = fr.component_id
    JOIN house ON house.complex_id = fr.complex_id
    WHERE fr.effective_month <= v_month
      AND fc.is_routine = TRUE
      AND fc.is_active = TRUE
    ORDER BY fr.component_id, fr.effective_month DESC
  ),
  inserted_rows AS (
    INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
    SELECT house.complex_id, house.id, v_month, ar.component_id, ar.component_name, ar.amount_idr, 'unpaid'
    FROM house
    CROSS JOIN active_rates ar
    WHERE ar.amount_idr > 0
      AND NOT EXISTS (
        SELECT 1 FROM bills b
        WHERE b.house_id = house.id
          AND b.component_id = ar.component_id
          AND b.billing_month = v_month
      )
    ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO v_inserted FROM inserted_rows;
  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION issue_house_bills_single_month(UUID, DATE) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Dari bulan p_month sampai akhir masa berlaku komplek.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION issue_house_bills_for_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_month DATE := date_trunc('month', p_month)::date;
  v_until DATE;
  v_total INTEGER := 0;
BEGIN
  SELECT coalesce(c.dues_issued_until, v_month)
  INTO v_until
  FROM houses h JOIN complexes c ON c.id = h.complex_id
  WHERE h.id = p_house_id;
  IF NOT FOUND THEN
    RETURN 0;
  END IF;
  v_until := greatest(date_trunc('month', v_until)::date, v_month);
  WHILE v_month <= v_until LOOP
    v_total := v_total + issue_house_bills_single_month(p_house_id, v_month);
    v_month := (v_month + INTERVAL '1 month')::date;
  END LOOP;
  RETURN v_total;
END;
$$;

REVOKE ALL ON FUNCTION issue_house_bills_for_month(UUID, DATE) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Pengurus memperpanjang masa berlaku iuran.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_dues_period(p_complex_id UUID, p_until_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_until DATE := date_trunc('month', p_until_month)::date;
  v_old DATE;
  v_house RECORD;
  v_bills INTEGER := 0;
BEGIN
  IF NOT has_committee_role(p_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau bendahara yang bisa mengatur masa berlaku iuran.';
  END IF;
  SELECT dues_issued_until INTO v_old FROM complexes WHERE id = p_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komplek tidak ditemukan.';
  END IF;
  IF v_until IS NULL OR v_until < v_this_month THEN
    RAISE EXCEPTION 'DUES_PERIOD_INVALID' USING HINT = 'Pilih bulan terakhir mulai bulan ini.';
  END IF;
  IF v_until > (v_this_month + INTERVAL '23 months')::date THEN
    RAISE EXCEPTION 'DUES_PERIOD_TOO_LONG' USING HINT = 'Masa berlaku iuran paling lama 24 bulan.';
  END IF;
  IF v_old IS NOT NULL AND v_until < v_old THEN
    IF EXISTS (
      SELECT 1 FROM bills b
      WHERE b.complex_id = p_complex_id
        AND b.billing_month > v_until
        AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0)
    ) THEN
      RAISE EXCEPTION 'DUES_PERIOD_SHORTER'
        USING HINT = 'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.';
    END IF;
    DELETE FROM bills b
    WHERE b.complex_id = p_complex_id
      AND b.billing_month > v_until
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0;
  END IF;

  UPDATE complexes SET dues_issued_until = v_until WHERE id = p_complex_id;

  FOR v_house IN
    SELECT h.id FROM houses h
    WHERE h.complex_id = p_complex_id
      AND h.status IN ('occupied', 'rented')
      AND h.merged_into_house_id IS NULL
  LOOP
    v_bills := v_bills + issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah masa berlaku iuran sampai ' || to_char(v_until, 'MM/YYYY'), 'complexes', p_complex_id,
          jsonb_build_object('dues_issued_until', v_old),
          jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills));

  RETURN jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills);
END;
$$;

REVOKE ALL ON FUNCTION set_dues_period(UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_dues_period(UUID, DATE) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Ubah tarif iuran, hanya untuk bulan depan atau sesudahnya.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_fee_rate(p_component_id UUID, p_amount_idr BIGINT, p_effective_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_component fee_components%ROWTYPE;
  v_old_amount BIGINT;
  v_updated INTEGER := 0;
  v_diffs INTEGER := 0;
BEGIN
  SELECT * INTO v_component FROM fee_components WHERE id = p_component_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komponen iuran tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_component.complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau bendahara yang bisa mengubah tarif iuran.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi tarif iuran yang benar.';
  END IF;
  IF v_month IS NULL OR v_month <= v_this_month THEN
    RAISE EXCEPTION 'RATE_BACKDATE'
      USING HINT = 'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.';
  END IF;

  SELECT amount_idr INTO v_old_amount
  FROM fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_month
  ORDER BY effective_month DESC
  LIMIT 1;

  INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month, approved_by, approved_at)
  VALUES (v_component.complex_id, p_component_id, p_amount_idr, v_month, current_app_user_id(), NOW())
  ON CONFLICT (component_id, effective_month)
  DO UPDATE SET amount_idr = EXCLUDED.amount_idr,
                approved_by = EXCLUDED.approved_by,
                approved_at = EXCLUDED.approved_at;

  -- Tagihan belum dibayar mengikuti tarif yang berlaku di bulannya.
  WITH target AS (
    SELECT b.id,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id
      AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0
  ),
  changed AS (
    UPDATE bills b SET amount_idr = t.rate
    FROM target t
    WHERE b.id = t.id AND t.rate IS NOT NULL AND b.amount_idr <> t.rate
    RETURNING 1
  )
  SELECT count(*) INTO v_updated FROM changed;

  -- Bulan yang sudah dibayar di muka atau sedang diperiksa: selisihnya ditagih terpisah.
  WITH paid AS (
    SELECT b.complex_id, b.house_id, b.billing_month, b.amount_idr,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id
      AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE
      AND b.status IN ('paid', 'pending_verification')
  ),
  diffs AS (
    INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, is_rate_hike_diff, amount_idr, status)
    SELECT p.complex_id, p.house_id, p.billing_month, p_component_id,
           'Selisih kenaikan ' || v_component.name, TRUE, p.rate - p.amount_idr, 'unpaid'
    FROM paid p
    WHERE p.rate > p.amount_idr
    ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff)
    DO UPDATE SET amount_idr = EXCLUDED.amount_idr
      WHERE bills.status = 'unpaid' AND bills.paid_amount_idr = 0
    RETURNING 1
  )
  SELECT count(*) INTO v_diffs FROM diffs;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_component.complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah tarif ' || v_component.name || ' mulai ' || to_char(v_month, 'MM/YYYY'),
          'fee_rates', p_component_id,
          jsonb_build_object('amount_idr', v_old_amount),
          jsonb_build_object('amount_idr', p_amount_idr, 'effective_month', v_month,
                             'bills_updated', v_updated, 'diff_bills', v_diffs));

  RETURN jsonb_build_object(
    'component_id', p_component_id,
    'amount_idr', p_amount_idr,
    'effective_month', v_month,
    'bills_updated', v_updated,
    'diff_bills', v_diffs
  );
END;
$$;

REVOKE ALL ON FUNCTION set_fee_rate(UUID, BIGINT, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION set_fee_rate(UUID, BIGINT, DATE) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Terbitkan sekarang untuk rumah yang sudah ada (masa berlaku 12 bulan).
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_house RECORD;
BEGIN
  FOR v_house IN
    SELECT h.id FROM houses h
    WHERE h.status IN ('occupied', 'rented')
      AND h.merged_into_house_id IS NULL
  LOOP
    PERFORM issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;
END $$;

INSERT INTO schema_migrations (version, description)
VALUES ('0031', 'Masa berlaku IPL 12 bulan dan kenaikan iuran tanpa mundur')
ON CONFLICT (version) DO NOTHING;
