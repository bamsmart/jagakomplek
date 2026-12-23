-- supabase/migrations/0133_jadwal_habis_rating_dan_tutup_buku.sql
-- Temuan audit final sebelum UAT:
-- 1. Jadwal satpam habis tanpa peringatan, lalu satpam tidak bisa absen.
-- 2. Dua pengurus memberi nilai koordinator bersamaan menghasilkan dua nilai,
--    dan dua kunci bulan yang bersamaan saling menimpa.
-- 3. Kas yang dicatat tepat saat buku ditutup tidak ikut terhitung di laporan.

-- ===== 1. Peringatan jadwal hampir habis =====
CREATE OR REPLACE FUNCTION app.job_remind_schedule_ending()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_sent INTEGER := 0;
BEGIN
  WITH terakhir AS (
    SELECT sa.complex_id, max(sa.shift_date) AS last_date
    FROM public.shift_assignments sa
    JOIN public.guards g ON g.id = sa.guard_id AND g.is_active = TRUE
    WHERE sa.is_published = TRUE AND sa.is_weekly_off_slot = FALSE
    GROUP BY sa.complex_id
  ), dikirim AS (
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT t.complex_id, ct.user_id, 'jadwal',
      CASE WHEN t.last_date < v_today THEN 'Jadwal satpam sudah habis' ELSE 'Jadwal satpam hampir habis' END,
      format('Jadwal terakhir %s. Terbitkan jadwal berikutnya supaya satpam tetap bisa absen.',
             to_char(t.last_date, 'DD-MM-YYYY')),
      jsonb_build_object('type', 'schedule_ending', 'last_date', t.last_date, 'sent_on', v_today)
    FROM terakhir t
    JOIN public.committee_terms ct ON ct.complex_id = t.complex_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= v_today)
    JOIN public.committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
    -- Tiga hari sebelum habis sampai dua hari sesudahnya, sekali sehari.
    WHERE t.last_date BETWEEN v_today - 2 AND v_today + 3
      AND NOT EXISTS (
        SELECT 1 FROM public.notification_outbox o
        WHERE o.complex_id = t.complex_id
          AND o.payload ->> 'type' = 'schedule_ending'
          AND o.payload ->> 'sent_on' = v_today::text
      )
    RETURNING 1
  )
  SELECT count(*) INTO v_sent FROM dikirim;
  RETURN v_sent;
END;
$$;
REVOKE ALL ON FUNCTION app.job_remind_schedule_ending() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ensure_cron_schedules()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_has_cron BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron');
  v_has_net BOOLEAN := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net');
  v_missing_vault TEXT[] := ARRAY[]::TEXT[];
  v_job_count INTEGER := 0;
  v_req_secret TEXT;
  v_has_secret BOOLEAN;
BEGIN
  IF to_regclass('vault.decrypted_secrets') IS NULL THEN
    v_missing_vault := ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt'];
    RAISE WARNING 'T-04: Supabase Vault belum tersedia; send-push tidak akan terpicu dari database.';
  ELSE
    FOREACH v_req_secret IN ARRAY ARRAY['project_url', 'cron_secret', 'edge_gateway_jwt']
    LOOP
      EXECUTE $q$
        SELECT EXISTS (
          SELECT 1
          FROM vault.decrypted_secrets
          WHERE name = $1
            AND coalesce(trim(decrypted_secret), '') <> ''
        )
      $q$ INTO v_has_secret USING v_req_secret;
      IF NOT coalesce(v_has_secret, FALSE) THEN
        v_missing_vault := array_append(v_missing_vault, v_req_secret);
      END IF;
    END LOOP;

    IF array_length(v_missing_vault, 1) IS NOT NULL THEN
      RAISE WARNING 'T-04: Vault secret belum lengkap untuk send-push: %. Isi lewat SQL Editor (vault.create_secret).', array_to_string(v_missing_vault, ', ');
    END IF;
  END IF;

  IF NOT v_has_cron THEN
    RAISE WARNING 'T-04: pg_cron tidak aktif; 19 jadwal (termasuk jk-invoke-send-push) belum terpasang.';
    RETURN jsonb_build_object(
      'ok', FALSE,
      'pg_cron', FALSE,
      'pg_net', v_has_net,
      'missing_vault_secrets', to_jsonb(v_missing_vault),
      'scheduled_jobs', 0
    );
  END IF;

  -- Push & Edge Function schedules (`0010`, `0082`)
  PERFORM cron.schedule(
    'jk-invoke-send-push',
    '* * * * *',
    $cron$SELECT app.dispatch_pending_notifications();$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-archive-photos',
    '0 20 * * *',
    $cron$SELECT app.invoke_edge_function('archive-photos');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-quota-check',
    '0 23 * * *',
    $cron$SELECT app.invoke_edge_function('quota-check');$cron$
  );
  PERFORM cron.schedule(
    'jk-invoke-cleanup-uploads',
    '0 21 * * *',
    $cron$SELECT app.invoke_edge_function('cleanup-uploads');$cron$
  );

  -- Billing, patrol, and maintenance schedules (`0009`, `0014`, `0070`, `0107`)
  PERFORM cron.schedule(
    'jk-generate-monthly-bills',
    '5 17 28-31 * *',
    $cron$SELECT CASE WHEN extract(day FROM (NOW() AT TIME ZONE 'Asia/Jakarta')) = 1 THEN job_generate_monthly_bills() END;$cron$
  );
  PERFORM cron.schedule(
    'jk-check-patrol-late',
    '*/5 * * * *',
    $cron$SELECT job_check_patrol_and_late_guards();$cron$
  );
  PERFORM cron.schedule(
    'jk-daily-maintenance',
    '0 17 * * *',
    $cron$SELECT job_daily_maintenance();$cron$
  );
  PERFORM cron.schedule(
    'jk-monthly-rating-reminder',
    '0 1 20 * *',
    $cron$SELECT job_monthly_rating_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-daily-noon-unpaid-reminder',
    '30 5 * * *',
    $cron$SELECT job_daily_unpaid_noon_reminder();$cron$
  );
  PERFORM cron.schedule(
    'jk-house-watch-daily',
    '0 23 * * *',
    $cron$SELECT app.job_house_watch_daily();$cron$
  );

  -- Security & lifecycle cleanup schedules (`0073`, `0074`, `0080`, `0091`, `0103`..`0105`, `0118`)
  PERFORM cron.schedule(
    'jk-rate-limit-cleanup',
    '0 20 * * *',
    $cron$SELECT app.job_cleanup_rate_limits();$cron$
  );
  PERFORM cron.schedule(
    'jk-client-errors-cleanup',
    '15 20 * * *',
    $cron$SELECT app.job_cleanup_client_errors();$cron$
  );
  PERFORM cron.schedule(
    'jk-apply-bank-account-changes',
    '*/10 * * * *',
    $cron$SELECT app.apply_due_bank_account_changes();$cron$
  );
  PERFORM cron.schedule(
    'ab26_weekly_finance_summary',
    '0 1 * * 1',
    $cron$SELECT app.send_weekly_finance_summary();$cron$
  );
  PERFORM cron.schedule(
    'jk-growing-tables-cleanup',
    '30 20 * * *',
    $cron$SELECT app.job_cleanup_growing_tables();$cron$
  );
  PERFORM cron.schedule(
    'jk-dormant-complexes',
    '45 20 * * *',
    $cron$SELECT app.job_mark_dormant_complexes();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-removals',
    '*/15 * * * *',
    $cron$SELECT app.apply_due_committee_removals();$cron$
  );
  PERFORM cron.schedule(
    'jk-committee-join-requests-expire',
    '20 * * * *',
    $cron$SELECT app.expire_committee_join_requests();$cron$
  );

  -- 0133: 09.00 WIB, jadwal satpam yang hampir habis
  PERFORM cron.schedule(
    'jk-schedule-ending',
    '0 2 * * *',
    $cron$SELECT app.job_remind_schedule_ending();$cron$
  );

  SELECT count(*)
  INTO v_job_count
  FROM cron.job
  WHERE jobname LIKE 'jk-%'
     OR jobname = 'ab26_weekly_finance_summary';

  RETURN jsonb_build_object(
    'ok', v_has_net AND array_length(v_missing_vault, 1) IS NULL,
    'pg_cron', v_has_cron,
    'pg_net', v_has_net,
    'missing_vault_secrets', to_jsonb(v_missing_vault),
    'scheduled_jobs', v_job_count
  );
END;
$function$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM app.ensure_cron_schedules();
  END IF;
END;
$$;

-- ===== 2. Penilaian satpam =====
CREATE OR REPLACE FUNCTION public.update_coordinator_rating(p_guard_id uuid, p_month date, p_stars numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat memberi nilai koordinator.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.guards g WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Satpam tidak ditemukan di komplek ini.';
  END IF;
  IF p_stars IS NULL OR p_stars < 1 OR p_stars > 5 THEN
    RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
  END IF;
  -- Dua pengurus menekan simpan bersamaan tidak boleh menghasilkan dua nilai.
  PERFORM pg_advisory_xact_lock(hashtext('coordinator_rating:' || p_guard_id::text || ':' || v_month::text));
  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian bulan ini sudah dikunci.';
  END IF;
  DELETE FROM public.ratings
  WHERE complex_id = v_complex_id AND period_month = v_month AND guard_id = p_guard_id AND is_coordinator_rating = TRUE;
  INSERT INTO public.ratings (complex_id, period_month, guard_id, rater_user_id, is_coordinator_rating, stars)
  VALUES (v_complex_id, v_month, p_guard_id, v_user_id, TRUE, p_stars);
END;
$function$;

CREATE OR REPLACE FUNCTION public.lock_monthly_guard_ratings(p_month date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month_key TEXT := to_char(date_trunc('month', p_month)::DATE, 'YYYY-MM');
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mengunci penilaian.';
  END IF;
  INSERT INTO public.configurations AS cfg (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'locked_rating_months', jsonb_build_object(v_month_key, TRUE), v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = COALESCE(cfg.config_value, '{}'::jsonb) || EXCLUDED.config_value, updated_by = v_user_id, updated_at = NOW();
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'ratings', 'Kunci penilaian satpam ' || v_month_key,
          'configurations', to_jsonb('locked'::TEXT));
END;
$function$;

-- ===== 3. Tutup buku =====
CREATE OR REPLACE FUNCTION public.close_monthly_book(p_month date, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_totals RECORD;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menutup buku.';
  END IF;
  -- Menutup bulan berjalan menghalangi pencatatan iuran sampai akhir bulan.
  IF v_month IS NULL OR v_month >= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'MONTH_NOT_ENDED'
      USING HINT = 'Buku bulan ini baru bisa ditutup setelah bulannya selesai.';
  END IF;
  -- Tunggu pencatatan yang sedang berjalan supaya angkanya ikut terhitung.
  PERFORM pg_advisory_xact_lock(hashtext('close_book:' || v_complex_id::text));
  IF EXISTS (
    SELECT 1 FROM public.transactions t
    WHERE t.complex_id = v_complex_id
      AND t.requires_second_approval AND t.second_approved_by IS NULL
      AND date_trunc('month', t.tx_date)::DATE = v_month
  ) THEN
    RAISE EXCEPTION 'PENDING_APPROVALS'
      USING HINT = 'Masih ada pengeluaran bulan itu yang menunggu persetujuan kedua.';
  END IF;

  SELECT * INTO v_totals FROM app.month_cash_totals(v_complex_id, v_month);
  INSERT INTO public.published_reports AS pr (
    complex_id, period_month, notes, published_by,
    total_income_idr, total_expense_idr, ending_balance_idr
  ) VALUES (
    v_complex_id, v_month, NULLIF(left(btrim(COALESCE(p_notes, '')), 500), ''), v_user_id,
    v_totals.income_idr, v_totals.expense_idr, v_totals.ending_balance_idr
  )
  ON CONFLICT (complex_id, period_month) DO UPDATE
  SET notes = EXCLUDED.notes,
      published_by = EXCLUDED.published_by,
      total_income_idr = EXCLUDED.total_income_idr,
      total_expense_idr = EXCLUDED.total_expense_idr,
      ending_balance_idr = EXCLUDED.ending_balance_idr,
      -- Angka berubah berarti pemeriksaan kas lama tidak berlaku lagi.
      audited_by = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_by END,
      audited_at = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_at END
  RETURNING pr.id INTO v_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'reports', 'Tutup buku ' || to_char(v_month, 'YYYY-MM'),
          'published_reports', v_id,
          jsonb_build_object('masuk', v_totals.income_idr, 'keluar', v_totals.expense_idr, 'saldo', v_totals.ending_balance_idr));
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app.trg_transactions_book_closed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
BEGIN
  IF date_trunc('month', NEW.tx_date)::DATE < date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    -- Tutup buku memegang kunci yang sama: catatan ini masuk sebelum buku
    -- ditutup dan ikut terhitung, atau ditolak sesudahnya.
    PERFORM pg_advisory_xact_lock_shared(hashtext('close_book:' || NEW.complex_id::text));
    IF EXISTS (
      SELECT 1 FROM public.published_reports pr
      WHERE pr.complex_id = NEW.complex_id
        AND pr.period_month = date_trunc('month', NEW.tx_date)::DATE
    ) THEN
      RAISE EXCEPTION 'BOOK_CLOSED'
        USING HINT = 'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka.';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0133', 'Peringatan jadwal satpam habis; penilaian dan tutup buku aman ditekan bersamaan')
ON CONFLICT (version) DO NOTHING;
