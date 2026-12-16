-- Data di aplikasi langsung mengikuti server (laporan uji HP, 11 Des 2026).
--
-- Aplikasi berlangganan perubahan tabel lewat Supabase Realtime, tetapi tabel
-- yang tidak terdaftar di publikasi `supabase_realtime` tidak pernah
-- mengirim perubahan. Fungsi ini mendaftarkan semua tabel komplek yang
-- didengar aplikasi (lihat SupabaseDataGateway.liveDataTables). RLS tetap
-- berlaku: tiap HP hanya menerima baris yang boleh ia baca.

CREATE OR REPLACE FUNCTION ensure_realtime_complex_tables()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_table TEXT;
  v_added INTEGER := 0;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RETURN 0;
  END IF;
  -- Publikasi "FOR ALL TABLES" sudah mencakup semuanya.
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND puballtables) THEN
    RETURN 0;
  END IF;
  FOREACH v_table IN ARRAY ARRAY[
    'attendance', 'emergency_alerts', 'payments',
    'houses', 'house_members', 'users', 'registration_requests',
    'bank_accounts', 'opening_balances', 'fee_components', 'fee_rates',
    'bills', 'transactions', 'announcements', 'complaints',
    'guards', 'shifts', 'shift_assignments', 'shift_offers',
    'patrol_rounds', 'checkpoints', 'links', 'configurations',
    'committee_terms', 'complex_invites'
  ] LOOP
    IF to_regclass('public.' || v_table) IS NULL THEN
      CONTINUE;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = v_table
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
      v_added := v_added + 1;
    END IF;
  END LOOP;
  RETURN v_added;
END;
$$;

REVOKE ALL ON FUNCTION ensure_realtime_complex_tables() FROM PUBLIC, anon, authenticated;

SELECT ensure_realtime_complex_tables();

INSERT INTO schema_migrations (version, description)
VALUES ('0030', 'Tabel komplek terdaftar di Supabase Realtime')
ON CONFLICT (version) DO NOTHING;
