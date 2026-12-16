-- 0116_perapian_sinkron_perubahan.sql
-- Perapian TA-02: get_changes_since (dipakai aplikasi saat kembali online atau
-- dibuka lagi) hanya memeriksa sebagian tabel. Perubahan pada tawaran shift,
-- jadwal shift, titik patroli, tarif iuran, penghuni rumah, akun, foto patroli,
-- aktivitas tambahan, poin, jabatan pengurus, undangan, tautan komunitas dan
-- saldo awal tidak terlihat sampai aplikasi memuat ulang penuh.
--
-- Sekarang semua tabel yang dipakai aplikasi diperiksa, dengan aturan peran
-- yang sama seperti sebelumnya. Batas waktu juga dimundurkan 2 menit supaya
-- perubahan yang tersimpan tepat saat sinkron sebelumnya tidak terlewat
-- (aplikasi sudah membuang data ganda).

CREATE OR REPLACE FUNCTION public.get_changes_since(p_since TIMESTAMPTZ)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_is_committee BOOLEAN;
  v_is_guard BOOLEAN;
  v_since TIMESTAMPTZ := COALESCE(p_since, to_timestamp(0)) - INTERVAL '2 minutes';
  v_tables TEXT[] := ARRAY[]::TEXT[];
  v_slices TEXT[] := ARRAY[]::TEXT[];
  v_has_row BOOLEAN;
  v_check RECORD;
  v_col TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_is_committee := app.is_any_committee(v_complex_id);
  v_is_guard := app.is_guard_session(v_complex_id);

  -- Pembayaran warga: hanya rumah sendiri, kecuali pengurus.
  IF NOT v_is_guard OR v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.complex_id = v_complex_id
        AND p.updated_at > v_since
        AND (
          v_is_committee
          OR EXISTS (
            SELECT 1 FROM public.house_members hm
            WHERE hm.house_id = p.house_id
              AND hm.user_id = v_user_id
              AND hm.is_active = TRUE
          )
        )
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'payments');
      v_slices := array_append(v_slices, 'paymentsAndBills');
    END IF;
  END IF;

  -- Tabel lain: (tabel, slice aplikasi, siapa yang perlu tahu).
  --   all       : semua sesi di komplek
  --   no_guard  : warga dan pengurus (bukan HP Pos / satpam murni)
  --   guard     : satpam, HP Pos, dan pengurus
  --   committee : pengurus saja
  FOR v_check IN
    SELECT * FROM (VALUES
      ('attendance', 'attendance', 'all'),
      ('emergency_alerts', 'emergency', 'all'),
      ('bills', 'paymentsAndBills', 'no_guard'),
      ('transactions', 'finance', 'no_guard'),
      ('bank_accounts', 'finance', 'no_guard'),
      ('opening_balances', 'finance', 'no_guard'),
      ('fee_components', 'finance', 'no_guard'),
      ('fee_rates', 'finance', 'no_guard'),
      ('houses', 'residents', 'all'),
      ('house_members', 'residents', 'all'),
      ('users', 'residents', 'all'),
      ('registration_requests', 'residents', 'committee'),
      ('shifts', 'schedule', 'all'),
      ('shift_assignments', 'schedule', 'all'),
      ('shift_offers', 'schedule', 'all'),
      ('patrol_rounds', 'patrol', 'guard'),
      ('patrol_photos', 'patrol', 'guard'),
      ('extra_activities', 'patrol', 'guard'),
      ('point_ledger', 'patrol', 'guard'),
      ('house_watches', 'houseWatch', 'guard'),
      ('house_watch_checks', 'houseWatch', 'guard'),
      ('announcements', 'community', 'all'),
      ('complaints', 'community', 'all'),
      ('links', 'community', 'all'),
      ('guards', 'governance', 'all'),
      ('checkpoints', 'governance', 'all'),
      ('configurations', 'governance', 'all'),
      ('committee_terms', 'governance', 'all'),
      ('complex_invites', 'governance', 'committee')
    ) AS t(tbl, slice, audience)
  LOOP
    CONTINUE WHEN v_check.slice = ANY(v_slices);
    CONTINUE WHEN v_check.audience = 'no_guard' AND v_is_guard AND NOT v_is_committee;
    CONTINUE WHEN v_check.audience = 'guard' AND NOT (v_is_guard OR v_is_committee);
    CONTINUE WHEN v_check.audience = 'committee' AND NOT v_is_committee;

    SELECT c.column_name INTO v_col
    FROM information_schema.columns c
    WHERE c.table_schema = 'public' AND c.table_name = v_check.tbl
      AND c.column_name IN ('updated_at', 'created_at')
    ORDER BY (c.column_name = 'updated_at') DESC
    LIMIT 1;
    CONTINUE WHEN v_col IS NULL;

    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.%I WHERE complex_id = $1 AND %I > $2)',
      v_check.tbl, v_col
    ) INTO v_has_row USING v_complex_id, v_since;
    IF v_has_row THEN
      v_tables := array_append(v_tables, v_check.tbl);
      v_slices := array_append(v_slices, v_check.slice);
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'server_time', NOW(),
    'changed_tables', to_jsonb(v_tables),
    'changed_slices', (
      SELECT COALESCE(jsonb_agg(DISTINCT s ORDER BY s), '[]'::jsonb)
      FROM unnest(v_slices) AS s
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_changes_since(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_changes_since(TIMESTAMPTZ) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0116', 'Perapian TA-02: get_changes_since memeriksa semua tabel yang dipakai aplikasi')
ON CONFLICT (version) DO NOTHING;
