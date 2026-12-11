-- Semua tabel komplek yang didengar aplikasi terdaftar di Realtime.
\set ON_ERROR_STOP 1
RESET request.jwt.claims;
DROP PUBLICATION IF EXISTS supabase_realtime;
CREATE PUBLICATION supabase_realtime;
DO $$
DECLARE n INTEGER;
BEGIN
  n := ensure_realtime_complex_tables();
  ASSERT n = 25, 'tabel terdaftar: ' || n;
  ASSERT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'bills');
  ASSERT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND tablename = 'house_members');
  -- diulang tidak menambah apa-apa
  ASSERT ensure_realtime_complex_tables() = 0;
END $$;
DROP PUBLICATION supabase_realtime;
SELECT 'ensure_realtime_complex_tables OK';
