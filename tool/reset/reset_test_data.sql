-- Mengosongkan SEMUA data uji coba (komplek, warga, tagihan, satpam, dll).
-- Struktur database, fungsi, RLS, dan riwayat migrasi TIDAK disentuh.
-- Dipanggil oleh tool/reset/reset_test_data.sh; jangan dijalankan di
-- database yang sudah berisi data warga sungguhan.
\set ON_ERROR_STOP 1
BEGIN;
DO $$
DECLARE
  v_tables TEXT;
BEGIN
  SELECT string_agg(format('public.%I', tablename), ', ' ORDER BY tablename)
  INTO v_tables
  FROM pg_tables
  WHERE schemaname = 'public'
    AND tablename NOT IN ('schema_migrations', 'job_runs');
  IF v_tables IS NULL THEN
    RAISE NOTICE 'Tidak ada tabel untuk dikosongkan.';
    RETURN;
  END IF;
  EXECUTE 'TRUNCATE TABLE ' || v_tables || ' RESTART IDENTITY CASCADE';
  RAISE NOTICE 'Dikosongkan: %', v_tables;
END $$;
COMMIT;
