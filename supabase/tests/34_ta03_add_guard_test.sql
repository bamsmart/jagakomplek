-- pgTAP tests for Migration 0072 (TA-03 tambah satpam atomik).

BEGIN;
SELECT plan(8);

CREATE OR REPLACE FUNCTION pg_temp.as_sub(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub, 'role', 'authenticated',
      'email', p_sub || '@example.com',
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_sub(TEXT) TO PUBLIC;

SELECT pg_temp.as_sub('t34_ketua');
SELECT complex_id AS cx FROM public.create_complex_v2(
  'Komplek T34', 'Ketua T34', '081200003401',
  'A', '01', 'occupied', 'BCA', '3412223334', 'Ketua T34',
  100000, 50000, 'op-t34-create'
) \gset

SELECT guard_id AS g1, initial_pin AS pin1, replayed AS r1
FROM public.add_guard('Budi Santoso', '081299990001', 'post_shared', 'permanent',
                      NULL, 3000000, 150000, 'op-t34-g1') \gset

SELECT ok(:'pin1' IS NOT NULL AND NOT :'r1'::boolean, '1. Satpam baru mendapat PIN');

SELECT is(
  (SELECT base_salary_idr FROM public.guard_rates WHERE guard_id = :'g1'::uuid),
  3000000::bigint,
  '2. Gaji tersimpan dalam panggilan yang sama'
);

SELECT guard_id AS g1b
FROM public.add_guard('Budi Santoso', '081299990001', 'post_shared', 'permanent',
                      NULL, 3000000, 150000, 'op-t34-g1') \gset

SELECT is(:'g1b'::uuid, :'g1'::uuid, '3. Kunci operasi yang sama mengembalikan satpam yang sama');
SELECT ok(
  (SELECT replayed AND initial_pin IS NULL FROM public.add_guard(
     'Budi Santoso', '081299990001', 'post_shared', 'permanent',
     NULL, 3000000, 150000, 'op-t34-g1')),
  '4. Kirim ulang ditandai replayed tanpa PIN'
);
SELECT is(
  (SELECT count(*)::int FROM public.guards WHERE complex_id = :'cx'::uuid),
  1,
  '5. Tidak ada satpam ganda'
);

SELECT throws_ok(
  $q$SELECT * FROM public.add_guard('budi santoso ', '0812-9999-0001', 'post_shared', 'permanent', NULL, NULL, NULL, 'op-t34-g2')$q$,
  'P0001', 'GUARD_EXISTS',
  '6. Nama + nomor HP yang sama ditolak'
);

SELECT throws_ok(
  $q$SELECT * FROM public.add_guard('Andi Wijaya', '', 'post_shared', 'permanent', NULL, -5, 0, 'op-t34-g3')$q$,
  'P0001', 'INVALID_RATE',
  '7. Gaji tidak wajar ditolak'
);
SELECT is(
  (SELECT count(*)::int FROM public.guards g JOIN public.users u ON u.id = g.user_id
   WHERE g.complex_id = :'cx'::uuid AND u.full_name = 'Andi Wijaya'),
  0,
  '8. Gaji gagal = satpam juga batal (satu transaksi)'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
