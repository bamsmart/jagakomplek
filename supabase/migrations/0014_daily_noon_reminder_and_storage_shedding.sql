-- ============================================================================
-- Jaga Komplek — Migration 0014: Daily 12:30 WIB Unpaid Reminder & Storage Shedding
-- - #15: Automated daily 12:30 WIB (05:30 UTC) payment reminder for unpaid houses
--        until the house pays or submits payment proof (stops automatically once
--        status leaves 'unpaid'). Deduplicated per user per Jakarta calendar day.
-- - #4:  Helper RPC returning current Supabase Storage byte usage for emergency
--        shedding in the `archive-photos` Edge Function (85% -> 14d, 95% -> 7d).
-- Zero references to legacy auth helpers; uses service-role/pg_cron execution.
-- ============================================================================

CREATE OR REPLACE FUNCTION job_daily_unpaid_noon_reminder(
  p_target_date DATE DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_today_wib DATE := COALESCE(p_target_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_billing_month DATE := date_trunc('month', v_today_wib)::date;
  v_notified INTEGER := 0;
BEGIN
  WITH unpaid_houses AS (
    SELECT
      b.complex_id,
      b.house_id,
      h.block,
      h.number,
      SUM(b.amount_idr) AS total_unpaid_idr,
      COUNT(DISTINCT b.billing_month) AS unpaid_month_count
    FROM bills b
    JOIN houses h ON h.id = b.house_id
    WHERE b.status = 'unpaid'
      AND b.billing_month <= v_billing_month
      AND h.status IN ('occupied', 'rented')
    GROUP BY b.complex_id, b.house_id, h.block, h.number
    HAVING SUM(b.amount_idr) > 0
  ),
  recipients AS (
    SELECT DISTINCT
      uh.complex_id,
      uh.house_id,
      hm.user_id,
      uh.block || '-' || uh.number AS house_label,
      uh.total_unpaid_idr,
      uh.unpaid_month_count
    FROM unpaid_houses uh
    JOIN house_members hm
      ON hm.house_id = uh.house_id
     AND hm.complex_id = uh.complex_id
     AND hm.is_active = TRUE
    WHERE NOT EXISTS (
      SELECT 1
      FROM notification_outbox nox
      WHERE nox.recipient_user_id = hm.user_id
        AND nox.complex_id = uh.complex_id
        AND nox.payload->>'type' = 'bill_daily_noon_reminder'
        AND nox.payload->>'reminder_date' = v_today_wib::text
    )
  ),
  inserted AS (
    INSERT INTO notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload
    )
    SELECT
      r.complex_id,
      r.user_id,
      'iuran',
      format('Pengingat Iuran · Rumah %s', r.house_label),
      format(
        'Halo warga Rumah %s, tagihan iuran sebesar Rp%s (%s bulan) belum tercatat lunas. Ketuk untuk bayar atau kirim bukti transfer.',
        r.house_label,
        trim(to_char(r.total_unpaid_idr, 'FM999,999,999,990')),
        r.unpaid_month_count
      ),
      jsonb_build_object(
        'type', 'bill_daily_noon_reminder',
        'reminder_date', v_today_wib::text,
        'billing_month', v_billing_month::text,
        'house_id', r.house_id,
        'total_unpaid_idr', r.total_unpaid_idr
      )
    FROM recipients r
    RETURNING 1
  )
  SELECT count(*) INTO v_notified FROM inserted;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'daily_unpaid_noon_reminder',
    'success',
    jsonb_build_object(
      'reminder_date_wib', v_today_wib::text,
      'billing_month', v_billing_month::text,
      'notified_recipients', v_notified
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'reminder_date_wib', v_today_wib::text,
    'billing_month', v_billing_month::text,
    'notified_recipients', v_notified
  );
END;
$$;

REVOKE ALL ON FUNCTION job_daily_unpaid_noon_reminder(DATE) FROM PUBLIC, anon, authenticated;

-- Service-role storage usage helper for `archive-photos` emergency shedding (#4).
CREATE OR REPLACE FUNCTION get_storage_usage_bytes()
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, storage
AS $$
DECLARE
  v_bytes BIGINT := 0;
BEGIN
  SELECT COALESCE(SUM(COALESCE((metadata->>'size')::bigint, 0)), 0)
  INTO v_bytes
  FROM storage.objects;
  RETURN v_bytes;
EXCEPTION WHEN OTHERS THEN
  RETURN 0;
END;
$$;

REVOKE ALL ON FUNCTION get_storage_usage_bytes() FROM PUBLIC, anon, authenticated;

-- Schedule daily 12:30 WIB (= 05:30 UTC) payment reminder via pg_cron (#15).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-daily-noon-unpaid-reminder',
      '30 5 * * *',
      $cron$SELECT job_daily_unpaid_noon_reminder();$cron$
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron noon reminder registration skipped: %', SQLERRM;
END;
$$;
