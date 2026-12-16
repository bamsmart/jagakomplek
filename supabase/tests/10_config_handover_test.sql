-- supabase/tests/10_config_handover_test.sql
-- pgTAP regression tests for migration 0045 (T32).

BEGIN;
SELECT plan(4);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('c10_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T32', 'Ketua 10', '0811000100', 100000, 50000) \gset

-- 1. Update complex config & feature flags
SELECT lives_ok(
  $$SELECT update_complex_config('{"late_tolerance_minutes":20,"featureFlags":{"bukuTamu":true}}'::jsonb)$$,
  'ketua dapat memperbarui konfigurasi dan featureFlags'
);

-- 2. Lock initial setup
SELECT lives_ok(
  $$SELECT lock_initial_setup()$$,
  'ketua dapat mengunci setup awal'
);

-- 3. Initiate and complete handover
SELECT initiate_committee_handover('Ketua Baru', 'Ketua', 5000000, 'Cocok') AS ho_id \gset
SELECT lives_ok(
  format($$SELECT complete_committee_handover('%s')$$, :'ho_id'),
  'ketua dapat menyelesaikan serah terima pengurus'
);

-- 4. Update notification preferences & submit feedback
SELECT lives_ok(
  $$SELECT update_notification_preferences(FALSE)$$,
  'pengguna dapat memperbarui preferensi notifikasi'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
