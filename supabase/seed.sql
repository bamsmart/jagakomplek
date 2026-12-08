-- supabase/seed.sql
-- Development & staging seed for pilot complex (Komplek Melati Asri):
-- 40 houses, 3 gangs, 3 committee members, default configurations, routine fees, shifts, and 3 checkpoints.
-- Separated from migrations/ (F1.8) so production `supabase db push` stays 100% clean.

DO $$
DECLARE
  v_complex_id UUID := '11111111-1111-1111-1111-111111111111';
  v_ketua_id UUID := '22222222-2222-2222-2222-222222222201';
  v_bendahara_id UUID := '22222222-2222-2222-2222-222222222202';
  v_koor_id UUID := '22222222-2222-2222-2222-222222222203';
  v_warga_budi_id UUID := '22222222-2222-2222-2222-222222222204';
  v_comp_keamanan UUID := '33333333-3333-3333-3333-333333333301';
  v_comp_kebersihan UUID := '33333333-3333-3333-3333-333333333302';
  i INTEGER;
  v_block TEXT;
  v_num TEXT;
  v_gang TEXT;
BEGIN
  INSERT INTO complexes (id, name, address, is_setup_locked, join_code)
  VALUES (v_complex_id, 'Komplek Melati Asri', 'Jl. Melati Raya No. 1', TRUE, 'MELATI')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO committee_roles (complex_id, code, display_name)
  VALUES
    (v_complex_id, 'ketua', 'Ketua'),
    (v_complex_id, 'bendahara', 'Bendahara'),
    (v_complex_id, 'koordinator_keamanan', 'Koordinator Keamanan'),
    (v_complex_id, 'sekretaris', 'Sekretaris'),
    (v_complex_id, 'pemeriksa_kas', 'Pemeriksa Kas')
  ON CONFLICT (complex_id, code) DO NOTHING;

  -- Users: 3 Pengurus (also residents) + Warga Budi
  INSERT INTO users (id, complex_id, full_name, phone, email, primary_role, is_approved)
  VALUES
    (v_ketua_id, v_complex_id, 'Hendra Saputra', '081200000001', 'hendra@example.com', 'warga', TRUE),
    (v_bendahara_id, v_complex_id, 'Rina Wulandari', '081200000002', 'rina@example.com', 'warga', TRUE),
    (v_koor_id, v_complex_id, 'Yusuf Pratama', '081200000003', 'yusuf@example.com', 'warga', TRUE),
    (v_warga_budi_id, v_complex_id, 'Budi Santoso', '081200000012', 'budi@example.com', 'warga', TRUE)
  ON CONFLICT (id) DO NOTHING;

  -- 40 Pilot Houses: A-01..A-14 (Melati), B-01..B-13 (Mawar), C-01..C-13 (Kenanga)
  FOR i IN 1..40 LOOP
    IF i <= 14 THEN
      v_block := 'A';
      v_num := lpad(i::text, 2, '0');
      v_gang := 'Gang Melati';
    ELSIF i <= 27 THEN
      v_block := 'B';
      v_num := lpad((i - 14)::text, 2, '0');
      v_gang := 'Gang Mawar';
    ELSE
      v_block := 'C';
      v_num := lpad((i - 27)::text, 2, '0');
      v_gang := 'Gang Kenanga';
    END IF;

    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_complex_id, v_block, v_num, v_gang, i, 'occupied')
    ON CONFLICT (complex_id, block, number) DO NOTHING;
  END LOOP;

  -- Default Configurations (server-driven, no hardcoding)
  INSERT INTO configurations (complex_id, config_key, config_value, is_internal_only)
  VALUES
    (v_complex_id, 'patrol_interval_hours', '3'::jsonb, FALSE),
    (v_complex_id, 'patrol_tolerance_minutes', '15'::jsonb, FALSE),
    (v_complex_id, 'patrol_min_photos_per_checkpoint', '3'::jsonb, FALSE),
    (v_complex_id, 'patrol_photo_min_gap_seconds', '5'::jsonb, FALSE),
    (v_complex_id, 'points_per_patrol_round', '1'::jsonb, FALSE),
    (v_complex_id, 'points_per_extra_activity', '5'::jsonb, FALSE),
    (v_complex_id, 'max_extra_activities_per_day', '2'::jsonb, FALSE),
    (v_complex_id, 'idr_per_point', '2000'::jsonb, FALSE),
    (v_complex_id, 'missed_round_deduction_idr', '10000'::jsonb, FALSE),
    (v_complex_id, 'max_monthly_bonus_idr', '300000'::jsonb, FALSE),
    (v_complex_id, 'missed_round_deduction_cap_percent', '20'::jsonb, TRUE),
    (v_complex_id, 'expense_dual_approval_threshold_idr', '1000000'::jsonb, FALSE),
    (v_complex_id, 'cash_register_max_idr', '1000000'::jsonb, FALSE),
    (v_complex_id, 'feature_flags', '{"kegiatanVoting":false,"lombaGang":false,"tolongMenolong":false,"pinjamBarang":false,"usahaWarga":false,"rondaWarga":false,"hadiahWargaTeraktif":false,"qrCheckpoint":false,"apresiasiPengurus":false,"bukuTamu":false}'::jsonb, FALSE)
  ON CONFLICT (complex_id, config_key) DO NOTHING;

  -- Routine Fee Components & Rates
  INSERT INTO fee_components (id, complex_id, name, is_routine, billable_statuses)
  VALUES
    (v_comp_keamanan, v_complex_id, 'Keamanan', TRUE, ARRAY['occupied', 'rented']),
    (v_comp_kebersihan, v_complex_id, 'Kebersihan', TRUE, ARRAY['occupied', 'rented'])
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month)
  VALUES
    (v_complex_id, v_comp_keamanan, 100000, '2026-01-01'),
    (v_complex_id, v_comp_kebersihan, 100000, '2026-01-01')
  ON CONFLICT (component_id, effective_month) DO NOTHING;

  -- Shifts
  INSERT INTO shifts (complex_id, code, label, start_hour, end_hour)
  VALUES
    (v_complex_id, 'pagi', 'Pagi', 6, 14),
    (v_complex_id, 'siang', 'Siang', 14, 22),
    (v_complex_id, 'malam', 'Malam', 22, 6)
  ON CONFLICT (complex_id, code) DO NOTHING;

  -- 3 Checkpoints
  INSERT INTO checkpoints (complex_id, name, latitude, longitude, radius_meters, sort_order)
  SELECT v_complex_id, c.name, c.lat, c.lng, 30, c.sort_order
  FROM (VALUES
    ('Gang Melati', -6.208800, 106.845600, 1),
    ('Gang Mawar', -6.209100, 106.845900, 2),
    ('Gang Kenanga', -6.209400, 106.846200, 3)
  ) AS c(name, lat, lng, sort_order)
  WHERE NOT EXISTS (
    SELECT 1 FROM checkpoints existing
    WHERE existing.complex_id = v_complex_id AND existing.name = c.name
  );
END $$;
