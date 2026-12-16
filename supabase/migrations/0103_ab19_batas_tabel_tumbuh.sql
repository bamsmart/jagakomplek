-- 0103_ab19_batas_tabel_tumbuh.sql
-- AB-19: tabel yang tumbuh tanpa batas.
--
--   1. Job harian: hapus tanda terima sinkron (sync_queue_receipts) lebih dari
--      30 hari dan catatan percobaan buka undangan lebih dari 7 hari.
--   2. Sanggahan pembayaran: satu sanggahan per pembayaran -> DISPUTE_EXISTS.
--      Umpan balik aplikasi: 3 per hari per akun, nilai 1 sampai 5.
--   3. Laporan error aplikasi: akun tamu (anonim) yang belum terhubung ke
--      komplek diabaikan; batas seluruh server 1.000 laporan per jam; tulis
--      langsung lewat REST dicabut (hanya lewat RPC).
--   4. quota-check melaporkan 5 tabel terbesar.

-- ---------------------------------------------------------------------------
-- 1. Pembersihan harian
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS sync_queue_receipts_received_idx
  ON public.sync_queue_receipts (server_received_at);
CREATE INDEX IF NOT EXISTS invite_preview_attempts_at_idx
  ON public.invite_preview_attempts (attempted_at);
CREATE INDEX IF NOT EXISTS client_errors_created_idx
  ON public.client_errors (created_at);

CREATE OR REPLACE FUNCTION app.job_cleanup_growing_tables()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_receipts INTEGER;
  v_previews INTEGER;
BEGIN
  -- Antrean offline di HP dikirim dalam hitungan hari; 30 hari cukup untuk
  -- menolak kiriman ganda.
  DELETE FROM public.sync_queue_receipts
  WHERE server_received_at < NOW() - INTERVAL '30 days';
  GET DIAGNOSTICS v_receipts = ROW_COUNT;

  DELETE FROM public.invite_preview_attempts
  WHERE attempted_at < NOW() - INTERVAL '7 days';
  GET DIAGNOSTICS v_previews = ROW_COUNT;

  RETURN jsonb_build_object(
    'sync_queue_receipts_deleted', v_receipts,
    'invite_preview_attempts_deleted', v_previews
  );
END;
$$;
REVOKE ALL ON FUNCTION app.job_cleanup_growing_tables() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.job_cleanup_growing_tables() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 20.30 UTC = 03.30 WIB
    PERFORM cron.schedule(
      'jk-growing-tables-cleanup',
      '30 20 * * *',
      $cron$SELECT app.job_cleanup_growing_tables();$cron$
    );
  ELSE
    RAISE WARNING 'AB-19: pg_cron tidak ada; jadwalkan app.job_cleanup_growing_tables() tiap hari.';
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Sanggahan pembayaran dan umpan balik
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_payment_dispute(
  p_payment_id UUID,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pay RECORD;
  v_clean TEXT := left(btrim(COALESCE(p_reason, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF length(v_clean) < 10 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan sanggahan minimal 10 karakter.';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Pembayaran tidak ditemukan.';
  END IF;
  IF v_pay.status <> 'rejected' THEN
    RAISE EXCEPTION 'NOT_REJECTED: Hanya pembayaran yang ditolak yang dapat disanggah.';
  END IF;

  -- AB-19: satu sanggahan per pembayaran.
  IF EXISTS (
    SELECT 1 FROM public.payment_disputes d
    WHERE d.complex_id = v_complex_id AND d.payment_id = p_payment_id
  ) THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  INSERT INTO public.payment_disputes (complex_id, payment_id, user_id, reason)
  VALUES (v_complex_id, p_payment_id, v_user_id, v_clean)
  ON CONFLICT (complex_id, payment_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_payment_dispute(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_payment_dispute(UUID, TEXT) TO authenticated;

CREATE INDEX IF NOT EXISTS app_feedback_user_created_idx
  ON public.app_feedback (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.submit_app_feedback(
  p_rating INTEGER,
  p_category TEXT,
  p_message TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF p_rating IS NOT NULL AND (p_rating < 1 OR p_rating > 5) THEN
    RAISE EXCEPTION 'INVALID_RATING'
      USING HINT = 'Pilih nilai 1 sampai 5.';
  END IF;
  -- AB-19: paling banyak 3 umpan balik per hari per akun.
  PERFORM pg_advisory_xact_lock(hashtext('app_feedback:' || v_user_id::text));
  IF (
    SELECT count(*) FROM public.app_feedback f
    WHERE f.user_id = v_user_id
      AND f.created_at > NOW() - INTERVAL '1 day'
  ) >= 3 THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Terima kasih. Umpan balik paling banyak 3 kali sehari, coba lagi besok.';
  END IF;

  INSERT INTO public.app_feedback (complex_id, user_id, rating, category, message)
  VALUES (
    v_complex_id, v_user_id, p_rating,
    left(btrim(COALESCE(p_category, 'saran')), 40),
    left(btrim(COALESCE(p_message, '')), 1000)
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_app_feedback(INTEGER, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_app_feedback(INTEGER, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. Laporan error aplikasi
-- ---------------------------------------------------------------------------
-- Hanya lewat RPC log_client_error (yang punya batas).
DROP POLICY IF EXISTS rls_client_errors_insert ON public.client_errors;
REVOKE INSERT, UPDATE, DELETE ON public.client_errors FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.log_client_error(
  p_platform TEXT,
  p_app_version TEXT,
  p_route TEXT,
  p_error_message TEXT,
  p_stack_trace TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := COALESCE(current_user_complex_id(), app.current_registration_complex_id());
  v_platform TEXT := CASE
    WHEN lower(coalesce(p_platform, '')) IN ('android', 'web', 'ios') THEN lower(p_platform)
    ELSE 'other'
  END;
BEGIN
  IF v_sub IS NULL THEN
    RETURN;
  END IF;
  -- AB-19: akun tamu yang belum terhubung ke komplek mana pun tidak dicatat.
  IF v_complex_id IS NULL AND app.is_anonymous_identity() THEN
    RETURN;
  END IF;
  -- Batas per akun: 20 laporan per jam.
  IF (
    SELECT count(*) FROM client_errors
    WHERE auth_sub = v_sub AND created_at > NOW() - INTERVAL '1 hour'
  ) >= 20 THEN
    RETURN;
  END IF;
  -- AB-19: batas seluruh server: 1.000 laporan per jam.
  IF (
    SELECT count(*) FROM client_errors
    WHERE created_at > NOW() - INTERVAL '1 hour'
  ) >= 1000 THEN
    RETURN;
  END IF;

  INSERT INTO client_errors (
    complex_id, auth_sub, platform, app_version, error_message, stack_trace, context
  ) VALUES (
    v_complex_id,
    v_sub,
    v_platform,
    left(coalesce(p_app_version, ''), 32),
    left(coalesce(p_error_message, ''), 500),
    left(p_stack_trace, 2000),
    jsonb_build_object('route', left(coalesce(p_route, '/'), 120))
  );
END;
$$;
REVOKE ALL ON FUNCTION public.log_client_error(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_client_error(TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lima tabel terbesar untuk quota-check
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_system_capacity_metrics_service()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
BEGIN
  RETURN jsonb_build_object(
    'db_size_bytes', pg_database_size(current_database()),
    'db_free_limit_bytes', 524288000,
    'complex_count', (SELECT count(*) FROM complexes),
    'active_users_count', (SELECT count(*) FROM users WHERE is_active = TRUE),
    'pending_notifications', (
      SELECT count(*) FROM notification_outbox WHERE status = 'pending'
    ),
    'patrol_photos_unarchived', (
      SELECT count(*) FROM patrol_photos WHERE deleted_from_storage_at IS NULL
    ),
    'largest_tables', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('table', t.name, 'bytes', t.bytes) ORDER BY t.bytes DESC), '[]'::jsonb)
      FROM (
        SELECT n.nspname || '.' || c.relname AS name, pg_total_relation_size(c.oid) AS bytes
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relkind IN ('r', 'p')
          AND n.nspname IN ('public', 'app')
        ORDER BY pg_total_relation_size(c.oid) DESC
        LIMIT 5
      ) t
    ),
    'measured_at', NOW()
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_system_capacity_metrics_service() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_system_capacity_metrics_service() TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0103', 'AB-19: pembersihan tabel yang tumbuh, satu sanggahan per pembayaran, batas umpan balik dan laporan error')
ON CONFLICT (version) DO NOTHING;
