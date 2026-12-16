-- 0084_ab30_daftar_kunci_pengaturan.sql
-- AB-30: pengaturan komplek hanya menerima kunci yang dikenal, dengan tipe
-- dan batas nilai per kunci.
--
-- 1. `app.config_key_rule(key)`: daftar kunci yang boleh diubah lewat
--    `update_complex_config`, beserta tipe dan batas nilainya. Kunci yang
--    dikirim aplikasi dalam camelCase ikut didaftar agar aplikasi lama tetap
--    bisa menyimpan.
-- 2. Kunci tak dikenal -> UNKNOWN_CONFIG_KEY. Nilai di luar batas ->
--    CONFIG_OUT_OF_RANGE. Nilai lebih dari 2 KB -> CONFIG_TOO_LARGE.
-- 3. Kunci yang punya jalur khusus (auditor_can_manage, locked_rating_months,
--    initial_setup_locked) -> RESERVED_CONFIG_KEY.
-- 4. Toleransi selisih serah terima maksimal Rp100.000 dan tidak bisa
--    dinaikkan selama ada serah terima berjalan.
-- 5. Perubahan nilai yang menyangkut uang dikabarkan ke semua pengurus.
-- 6. Penguncian penilaian hanya bisa bertambah (lock_monthly_guard_ratings
--    sudah begitu; kunci ini tidak bisa lagi ditimpa lewat update_complex_config).

CREATE OR REPLACE FUNCTION app.config_key_rule(p_key TEXT)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
SET search_path = public, app
AS $$
  SELECT CASE p_key
    -- Jalur khusus: tidak boleh lewat update_complex_config.
    WHEN 'auditor_can_manage' THEN '{"type":"reserved"}'
    WHEN 'locked_rating_months' THEN '{"type":"reserved"}'
    WHEN 'initial_setup_locked' THEN '{"type":"reserved"}'
    -- Dikirim aplikasi bersama pengaturan lain; tidak dipakai server.
    WHEN 'complexId' THEN '{"type":"ignore"}'
    WHEN 'complexName' THEN '{"type":"ignore"}'
    WHEN 'auditorCanManage' THEN '{"type":"ignore"}'
    -- Patroli.
    WHEN 'patrol_interval_hours' THEN '{"type":"int","min":1,"max":24}'
    WHEN 'patrolIntervalHours' THEN '{"type":"int","min":1,"max":24}'
    WHEN 'patrol_tolerance_minutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'patrolToleranceMinutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'patrol_min_photos_per_checkpoint' THEN '{"type":"int","min":1,"max":10}'
    WHEN 'patrolMinPhotosPerCheckpoint' THEN '{"type":"int","min":1,"max":10}'
    WHEN 'patrol_photo_min_gap_seconds' THEN '{"type":"int","min":0,"max":300}'
    WHEN 'patrolPhotoMinGapSeconds' THEN '{"type":"int","min":0,"max":300}'
    WHEN 'shiftCheckInEarlyMinutes' THEN '{"type":"int","min":0,"max":180}'
    WHEN 'late_tolerance_minutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'maxGpsAccuracyWarningMeters' THEN '{"type":"number","min":5,"max":500}'
    -- Poin dan bonus satpam.
    WHEN 'points_per_patrol_round' THEN '{"type":"int","min":0,"max":20}'
    WHEN 'pointsPerPatrolRound' THEN '{"type":"int","min":0,"max":20}'
    WHEN 'points_per_extra_activity' THEN '{"type":"int","min":0,"max":50}'
    WHEN 'pointsPerExtraActivity' THEN '{"type":"int","min":0,"max":50}'
    WHEN 'max_extra_activities_per_day' THEN '{"type":"int","min":0,"max":5}'
    WHEN 'maxExtraActivitiesPerDay' THEN '{"type":"int","min":0,"max":5}'
    WHEN 'idr_per_point' THEN '{"type":"int","min":0,"max":50000,"money":true}'
    WHEN 'idrPerPoint' THEN '{"type":"int","min":0,"max":50000,"money":true}'
    WHEN 'missed_round_deduction_idr' THEN '{"type":"int","min":0,"max":500000,"money":true}'
    WHEN 'missedRoundDeductionIdr' THEN '{"type":"int","min":0,"max":500000,"money":true}'
    WHEN 'missed_round_deduction_cap_percent' THEN '{"type":"int","min":0,"max":50,"money":true}'
    WHEN 'missedRoundDeductionCapPercent' THEN '{"type":"int","min":0,"max":50,"money":true}'
    WHEN 'max_monthly_bonus_idr' THEN '{"type":"int","min":0,"max":5000000,"money":true}'
    WHEN 'maxMonthlyBonusIdr' THEN '{"type":"int","min":0,"max":5000000,"money":true}'
    -- Kas.
    WHEN 'expense_dual_approval_threshold_idr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'expenseDualApprovalThresholdIdr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'cash_register_max_idr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'cashRegisterMaxIdr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'handover_variance_tolerance_idr' THEN '{"type":"int","min":0,"max":100000,"money":true,"handover":true}'
    -- Warga.
    WHEN 'maxAnonymousComplaintsPerMonth' THEN '{"type":"int","min":0,"max":10}'
    WHEN 'minCitizenVotesForWeightedRating' THEN '{"type":"int","min":1,"max":100}'
    WHEN 'citizenWinnerCooldownMonths' THEN '{"type":"int","min":0,"max":24}'
    -- Modul pelengkap: objek berisi true/false saja.
    WHEN 'feature_flags' THEN '{"type":"flags"}'
    WHEN 'featureFlags' THEN '{"type":"flags"}'
    ELSE NULL
  END::jsonb;
$$;

REVOKE ALL ON FUNCTION app.config_key_rule(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.update_complex_config(p_entries JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_key TEXT;
  v_val JSONB;
  v_rule JSONB;
  v_num NUMERIC;
  v_old JSONB;
  v_changed_money TEXT[] := ARRAY[]::TEXT[];
  v_saved JSONB := '{}'::jsonb;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengubah pengaturan komplek.';
  END IF;
  IF p_entries IS NULL OR jsonb_typeof(p_entries) <> 'object' THEN
    RAISE EXCEPTION 'INVALID_CONFIG' USING HINT = 'Pengaturan tidak terbaca.';
  END IF;
  IF octet_length(p_entries::text) > 16384 THEN
    RAISE EXCEPTION 'CONFIG_TOO_LARGE' USING HINT = 'Pengaturan terlalu besar.';
  END IF;

  -- Periksa semua kunci dulu, supaya tidak ada yang tersimpan setengah.
  FOR v_key, v_val IN SELECT key, value FROM jsonb_each(p_entries)
  LOOP
    v_rule := app.config_key_rule(v_key);
    IF v_rule IS NULL THEN
      RAISE EXCEPTION 'UNKNOWN_CONFIG_KEY'
        USING HINT = format('Pengaturan "%s" tidak dikenal.', left(v_key, 60));
    END IF;
    IF v_rule->>'type' = 'reserved' THEN
      RAISE EXCEPTION 'RESERVED_CONFIG_KEY'
        USING HINT = 'Pengaturan ini diubah dari menu khususnya.';
    END IF;
    IF octet_length(v_val::text) > 2048 THEN
      RAISE EXCEPTION 'CONFIG_TOO_LARGE'
        USING HINT = format('Nilai "%s" terlalu besar.', v_key);
    END IF;

    IF v_rule->>'type' IN ('int', 'number') THEN
      IF jsonb_typeof(v_val) = 'number' THEN
        v_num := (v_val #>> '{}')::numeric;
      ELSIF jsonb_typeof(v_val) = 'string' AND (v_val #>> '{}') ~ '^-?[0-9]+(\.[0-9]+)?$' THEN
        v_num := (v_val #>> '{}')::numeric;
      ELSE
        RAISE EXCEPTION 'CONFIG_OUT_OF_RANGE'
          USING HINT = format('Nilai "%s" harus berupa angka.', v_key);
      END IF;
      IF v_rule->>'type' = 'int' AND v_num <> trunc(v_num) THEN
        RAISE EXCEPTION 'CONFIG_OUT_OF_RANGE'
          USING HINT = format('Nilai "%s" harus bilangan bulat.', v_key);
      END IF;
      IF v_num < (v_rule->>'min')::numeric OR v_num > (v_rule->>'max')::numeric THEN
        RAISE EXCEPTION 'CONFIG_OUT_OF_RANGE'
          USING HINT = format('Nilai "%s" harus antara %s dan %s.', v_key, v_rule->>'min', v_rule->>'max');
      END IF;
    ELSIF v_rule->>'type' = 'flags' THEN
      IF jsonb_typeof(v_val) <> 'object' OR EXISTS (
        SELECT 1 FROM jsonb_each(v_val) f
        WHERE jsonb_typeof(f.value) <> 'boolean' OR length(f.key) > 40
      ) THEN
        RAISE EXCEPTION 'CONFIG_OUT_OF_RANGE'
          USING HINT = 'Modul pelengkap hanya bisa dinyalakan atau dimatikan.';
      END IF;
    END IF;

    IF COALESCE((v_rule->>'handover')::boolean, FALSE) THEN
      SELECT c.config_value INTO v_old FROM public.configurations c
      WHERE c.complex_id = v_complex_id AND c.config_key = v_key;
      IF v_num > app.handover_variance_tolerance(v_complex_id) AND EXISTS (
        SELECT 1 FROM public.committee_handovers h
        WHERE h.complex_id = v_complex_id
          AND h.status = ANY(app.handover_active_statuses())
      ) THEN
        RAISE EXCEPTION 'HANDOVER_IN_PROGRESS'
          USING HINT = 'Batas selisih serah terima tidak bisa dinaikkan selama ada serah terima berjalan.';
      END IF;
    END IF;
  END LOOP;

  FOR v_key, v_val IN SELECT key, value FROM jsonb_each(p_entries)
  LOOP
    v_rule := app.config_key_rule(v_key);
    CONTINUE WHEN v_rule->>'type' = 'ignore';

    SELECT c.config_value INTO v_old FROM public.configurations c
    WHERE c.complex_id = v_complex_id AND c.config_key = v_key;
    IF v_old IS NOT DISTINCT FROM v_val THEN
      CONTINUE;
    END IF;

    INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
    VALUES (v_complex_id, v_key, v_val, v_user_id)
    ON CONFLICT (complex_id, config_key)
    DO UPDATE SET config_value = EXCLUDED.config_value, updated_by = v_user_id, updated_at = NOW();
    v_saved := v_saved || jsonb_build_object(v_key, v_val);

    IF COALESCE((v_rule->>'money')::boolean, FALSE) AND v_old IS NOT NULL THEN
      v_changed_money := array_append(v_changed_money, v_key);
    END IF;
  END LOOP;

  IF v_saved <> '{}'::jsonb THEN
    INSERT INTO public.audit_logs (
      complex_id, actor_user_id, actor_label, module, action, target_table, new_value
    )
    VALUES (
      v_complex_id, v_user_id, 'Pengurus', 'config',
      'Perbarui pengaturan komplek', 'configurations', v_saved
    );
  END IF;

  IF coalesce(array_length(v_changed_money, 1), 0) > 0 THEN
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id],
      'Pengaturan keuangan diubah',
      format('%s mengubah pengaturan uang komplek (%s). Cek di menu Pengaturan.',
        COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
        array_to_string(v_changed_money, ', ')),
      jsonb_build_object('type', 'config_changed', 'keys', to_jsonb(v_changed_money))
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.update_complex_config(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_complex_config(JSONB) TO authenticated;

-- Nilai lama di luar batas (mis. sudah terlanjur dinaikkan) dikembalikan ke
-- batas atasnya, supaya serah terima tidak memakai angka lama.
UPDATE public.configurations
SET config_value = '100000'::jsonb, updated_at = NOW()
WHERE config_key = 'handover_variance_tolerance_idr'
  AND app.handover_variance_tolerance(complex_id) > 100000;

UPDATE public.configurations
SET config_value = '5'::jsonb, updated_at = NOW()
WHERE config_key = 'max_extra_activities_per_day'
  AND jsonb_typeof(config_value) = 'number'
  AND (config_value #>> '{}')::numeric > 5;
