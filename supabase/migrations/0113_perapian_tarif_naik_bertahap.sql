-- 0113_perapian_tarif_naik_bertahap.sql
-- Perapian AB-26: kenaikan tarif iuran lebih dari 2x butuh persetujuan
-- pengurus inti lain. Sebelumnya pembandingnya tarif terjadwal untuk bulan yang
-- sama, jadi tarif bisa dinaikkan x2 beberapa kali berturut-turut (100rb ->
-- 200rb -> 400rb -> 800rb) tanpa persetujuan. Sekarang pembandingnya tarif yang
-- berlaku bulan ini.

CREATE OR REPLACE FUNCTION public.set_fee_rate(p_component_id UUID, p_amount_idr BIGINT, p_effective_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_component public.fee_components%ROWTYPE;
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_old BIGINT;
  v_approval_id UUID;
BEGIN
  SELECT * INTO v_component FROM public.fee_components WHERE id = p_component_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komponen iuran tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_component.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah tarif iuran.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi tarif iuran yang benar.';
  END IF;
  IF v_month IS NULL OR v_month <= v_this_month THEN
    RAISE EXCEPTION 'RATE_BACKDATE'
      USING HINT = 'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.';
  END IF;
  -- Pembanding: tarif yang berlaku bulan ini (yang sedang ditagihkan ke
  -- warga), bukan tarif yang sudah dijadwalkan. Dengan begitu kenaikan
  -- bertahap (x2 lalu x2 lagi) tetap butuh persetujuan pengurus lain.
  SELECT amount_idr INTO v_old FROM public.fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_this_month
  ORDER BY effective_month DESC LIMIT 1;
  IF v_old IS NULL THEN
    SELECT amount_idr INTO v_old FROM public.fee_rates
    WHERE component_id = p_component_id AND effective_month < v_month
    ORDER BY effective_month ASC LIMIT 1;
  END IF;

  IF v_old IS NOT NULL AND v_old > 0 AND p_amount_idr > v_old * 2
     AND app.executive_committee_count(v_component.complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_component.complex_id, 'fee_rate', p_component_id::text || ':' || v_month::text,
      jsonb_build_object('component_id', p_component_id, 'amount_idr', p_amount_idr, 'effective_month', v_month),
      'Tarif ' || v_component.name || ' akan naik dari ' || app.rupiah(v_old) || ' menjadi '
        || app.rupiah(p_amount_idr) || ' mulai ' || to_char(v_month, 'MM/YYYY') || '.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id,
                              'component_id', p_component_id);
  END IF;
  RETURN app.ab26_exec_fee_rate(p_component_id, p_amount_idr, p_effective_month)
    || jsonb_build_object('pending_approval', FALSE);
END;
$$;
REVOKE ALL ON FUNCTION public.set_fee_rate(UUID, BIGINT, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_fee_rate(UUID, BIGINT, DATE) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0113', 'Perapian AB-26: kenaikan tarif bertahap tetap butuh persetujuan')
ON CONFLICT (version) DO NOTHING;
