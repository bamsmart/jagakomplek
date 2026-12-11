-- supabase/reset_remote_testing.sql
-- Script reset KHUSUS database staging / UAT untuk mengulang pengujian dari awal.
-- PERINGATAN: JANGAN jalankan di database produksi!
-- Script ini mengosongkan seluruh data transaksi & master komplek tanpa menghapus skema/migrasi.

DO $$
DECLARE
  v_tables TEXT;
BEGIN
  SELECT string_agg(format('%I.%I', schemaname, tablename), ', ')
  INTO v_tables
  FROM pg_tables
  WHERE schemaname = 'public';

  IF v_tables IS NOT NULL THEN
    EXECUTE 'TRUNCATE TABLE ' || v_tables || ' RESTART IDENTITY CASCADE';
  END IF;
END;
$$;
