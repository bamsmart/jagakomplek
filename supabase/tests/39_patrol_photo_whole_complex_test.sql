-- pgTAP tests for Migration 0077: foto patroli "Keliling komplek" (sebelum
-- ada titik patroli) disimpan dengan checkpoint_id NULL.

BEGIN;
SELECT plan(3);

SELECT col_is_null(
  'public', 'patrol_photos', 'checkpoint_id',
  '0077: patrol_photos.checkpoint_id boleh NULL untuk foto Keliling komplek'
);

SELECT fk_ok(
  'public', 'patrol_photos', 'checkpoint_id',
  'public', 'checkpoints', 'id',
  '0077: checkpoint_id yang diisi tetap harus titik patroli yang ada'
);

SELECT is(
  (SELECT count(*)::int FROM public.schema_migrations WHERE version = '0077'),
  1,
  '0077: migrasi tercatat'
);

SELECT * FROM finish();
ROLLBACK;
