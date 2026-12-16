BEGIN;
SELECT plan(5);

-- 1. R-01: app.normalize_house_number treats A-01 / 01 / -1 consistently
SELECT is(
  app.normalize_house_number('01'),
  '1',
  'R-01: leading zeros stripped in house number'
);
SELECT is(
  app.normalize_house_number('-01'),
  '1',
  'R-01: dash + leading zero normalized to 1'
);

-- 2. T-22: create_complex rejects anonymous Firebase session
SELECT set_config('request.jwt.claims', '{"sub":"anon-test-uid","role":"authenticated","firebase":{"sign_in_provider":"anonymous"}}', true);
SELECT throws_ok(
  $$SELECT public.create_complex('Komplek Anon', 'Budi', '08123456789', 100000, 100000)$$,
  'P0001',
  'ANONYMOUS_NOT_ALLOWED',
  'T-22: anonymous user cannot create complex'
);

-- 3. T-22: lookup_complex_server enforces a rate limit. Since TA-04 (0073)
-- wrong codes are limited sooner: 10 per hour per caller.
SELECT set_config('request.jwt.claims', '{"sub":"rate-limit-uid","role":"authenticated"}', true);
DO $$
DECLARE
  i INTEGER;
BEGIN
  FOR i IN 1..10 LOOP
    PERFORM public.lookup_complex_server('NOPE00');
  END LOOP;
END $$;

SELECT throws_ok(
  $$SELECT public.lookup_complex_server('NOPE00')$$,
  'P0001',
  'RATE_LIMITED',
  'T-22/TA-04: lookup_complex_server rate-limits wrong codes'
);

-- 4. S-06: patrol_photos has archive_failed_at & archive_error columns
SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'patrol_photos' AND column_name = 'archive_failed_at'
  ),
  'S-06: patrol_photos.archive_failed_at column exists'
);

SELECT * FROM finish();
ROLLBACK;
