-- TA-06: laporan error aplikasi (`client_errors`, `log_client_error`,
-- `ClientErrorReporter`) sudah ada sejak 0007/0009. Yang kurang: tabelnya
-- tidak pernah dibersihkan. Job ini menghapus laporan lebih dari 30 hari.

CREATE OR REPLACE FUNCTION app.job_cleanup_client_errors()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_rows INTEGER;
BEGIN
  DELETE FROM public.client_errors WHERE created_at < NOW() - INTERVAL '30 days';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION app.job_cleanup_client_errors() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.job_cleanup_client_errors() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 20.15 UTC = 03.15 WIB
    PERFORM cron.schedule(
      'jk-client-errors-cleanup',
      '15 20 * * *',
      $cron$SELECT app.job_cleanup_client_errors();$cron$
    );
  END IF;
END;
$$;
