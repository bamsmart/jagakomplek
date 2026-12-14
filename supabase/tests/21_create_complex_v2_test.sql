BEGIN;
SELECT plan(9);

-- 1. Anonymous Firebase session is rejected by create_complex_v2
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"anon-v2-uid","role":"authenticated","firebase":{"sign_in_provider":"anonymous"}}',
  true
);
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT * FROM public.create_complex_v2(
    'Komplek Anon V2', 'Budi Santoso', '08123456789',
    'A', '1', 'occupied', 'BCA', '1234567890', 'Budi Santoso',
    100000, 100000, 'op-anon-v2'
  )$$,
  'P0001',
  'ANONYMOUS_NOT_ALLOWED',
  'create_complex_v2 rejects anonymous Firebase session'
);
RESET ROLE;

-- 2. Authenticated Google user creates complex, house, bank account, and current-month bills
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"google-v2-uid-01","role":"authenticated","email":"ratna@example.com","firebase":{"sign_in_provider":"google.com"}}',
  true
);
SET LOCAL ROLE authenticated;

SELECT complex_id AS c1, house_id AS h1
FROM public.create_complex_v2(
  'Griya Asri V2', 'Ibu Ratna', '0812-3456-7890',
  'b', '07', 'occupied', 'BCA', '1234 5678 90', 'Ratna Dewi',
  100000, 50000, 'op-v2-001'
) \gset

SELECT ok(
  :'c1'::uuid IS NOT NULL AND :'h1'::uuid IS NOT NULL,
  'create_complex_v2 returns non-null complex_id and house_id'
);

-- 3. Idempotent retry returns the exact same complex and house
SELECT complex_id AS c2, house_id AS h2
FROM public.create_complex_v2(
  'Griya Asri V2', 'Ibu Ratna', '081234567890',
  'B', '07', 'occupied', 'BCA', '1234567890', 'Ratna Dewi',
  100000, 50000, 'op-v2-001'
) \gset

SELECT is(
  :'c2'::uuid,
  :'c1'::uuid,
  'create_complex_v2 idempotent retry returns same complex_id'
);
RESET ROLE;

-- 4. Founder house and active owner membership are created
SELECT is(
  (SELECT count(*)::int FROM houses WHERE complex_id = :'c1'::uuid AND block = 'B' AND number = '07'),
  1,
  'create_complex_v2 creates founder house B-07'
);
SELECT is(
  (SELECT count(*)::int FROM house_members WHERE complex_id = :'c1'::uuid AND member_type = 'owner' AND is_active = TRUE),
  1,
  'create_complex_v2 registers founder as active house owner'
);

-- 5. Bank account stores full account number
SELECT is(
  (SELECT account_number_masked FROM bank_accounts WHERE complex_id = :'c1'::uuid),
  '1234567890',
  'create_complex_v2 stores normalized full bank account number'
);

-- 6. This month bills are issued for both routine fee components
SELECT is(
  (
    SELECT count(*)::int FROM bills
    WHERE complex_id = :'c1'::uuid
      AND billing_month = date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
  ),
  2,
  'create_complex_v2 issues current-month bills for both fee components'
);

-- 7. Direct create_complex RPC also works without 42702 ambiguity
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"google-v1-uid-01","role":"authenticated","email":"direct@example.com","firebase":{"sign_in_provider":"google.com"}}',
  true
);
SET LOCAL ROLE authenticated;
SELECT ok(
  (
    SELECT complex_id FROM public.create_complex(
      'Komplek Direct V1', 'Pak Direct', '081299998888', 100000, 100000
    )
  ) IS NOT NULL,
  'create_complex executes cleanly without complex_id ambiguity'
);
RESET ROLE;

-- 8. Internal app._*_impl helpers are not callable by anon or authenticated
SELECT is(
  has_function_privilege('anon', 'app._create_complex_impl(text, text, text, bigint, bigint)', 'EXECUTE')
  OR has_function_privilege('authenticated', 'app._create_complex_impl(text, text, text, bigint, bigint)', 'EXECUTE')
  OR has_function_privilege('anon', 'app._create_complex_v2_impl(text, text, text, text, text, text, text, text, text, bigint, bigint, text)', 'EXECUTE')
  OR has_function_privilege('authenticated', 'app._create_complex_v2_impl(text, text, text, text, text, text, text, text, text, bigint, bigint, text)', 'EXECUTE')
  OR has_function_privilege('anon', 'app._pair_pos_device_impl(text, text, text)', 'EXECUTE')
  OR has_function_privilege('authenticated', 'app._pair_pos_device_impl(text, text, text)', 'EXECUTE'),
  FALSE,
  'Internal app._*_impl helpers cannot be executed by anon or authenticated clients'
);

SELECT * FROM finish();
ROLLBACK;
