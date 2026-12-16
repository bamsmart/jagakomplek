-- supabase/tests/59_ab13_edge_function_jwt_test.sql
-- AB-13: pemanggil jadwal fungsi server memakai JWT di Authorization.
BEGIN;
SELECT plan(3);

SELECT ok(
  pg_get_functiondef('app.invoke_edge_function(text, jsonb)'::regprocedure) LIKE '%edge_gateway_jwt%',
  'AB-13: pemanggil jadwal membaca JWT gateway dari Vault'
);
SELECT ok(
  pg_get_functiondef('app.invoke_edge_function(text, jsonb)'::regprocedure) LIKE '%x-cron-secret%',
  'AB-13: rahasia cron tetap dikirim terpisah'
);
SELECT ok(
  NOT has_function_privilege('authenticated', 'app.invoke_edge_function(text, jsonb)', 'EXECUTE'),
  'AB-13: aplikasi tidak bisa memanggil fungsi server lewat database'
);

SELECT * FROM finish();
ROLLBACK;
