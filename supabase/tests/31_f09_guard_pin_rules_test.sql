-- pgTAP F-09: aturan PIN satpam yang diatur pengurus (0069).
BEGIN;
SELECT plan(16);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub,
      'role', 'authenticated',
      'email', p_sub || '@example.com',
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

-- Aturan PIN lemah
SELECT ok(app.is_weak_pin('234567'), '1. urut naik ditolak');
SELECT ok(app.is_weak_pin('987654'), '2. urut turun ditolak');
SELECT ok(app.is_weak_pin('454545'), '3. pola dua angka berulang ditolak');
SELECT ok(app.is_weak_pin('739739'), '4. pola tiga angka berulang ditolak');
SELECT ok(app.is_weak_pin('556677', '0812-3355-6677'), '5. 6 angka terakhir nomor HP ditolak');
SELECT ok(NOT app.is_weak_pin('739204', '081233556677'), '6. PIN biasa diterima');

SELECT pg_temp.as_user('t31_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T31', 'Ketua T31', '081231000101',
  'A', '01', 'occupied', 'BCA', '3112223334', 'Ketua T31',
  100000, 50000, 'op-t31-create'
) \gset

SELECT guard_id AS g1, initial_pin AS pin1
FROM public.add_guard_quick('Pak Satu', '081231000201', 'post_shared', 'permanent', '739204') \gset
SELECT is(:'pin1'::text, '739204', '7. PIN pilihan pengurus dipakai');

SELECT throws_ok(
  $q$SELECT * FROM public.add_guard_quick('Pak Dua', '081231000202', 'post_shared', 'permanent', '739204')$q$,
  'P0001', 'PIN_IN_USE',
  '8. PIN yang sudah dipakai satpam lain ditolak'
);
SELECT throws_ok(
  $q$SELECT * FROM public.add_guard_quick('Pak Dua', '081231000202', 'post_shared', 'permanent', '000202')$q$,
  'P0001', 'WEAK_PIN',
  '9. PIN sama dengan 6 angka terakhir HP satpam ditolak'
);
SELECT throws_ok(
  $q$SELECT * FROM public.add_guard_quick('Pak Dua', '081231000202', 'post_shared', 'permanent', '12a456')$q$,
  'P0001', 'INVALID_PIN_FORMAT',
  '10. PIN bukan angka ditolak'
);

SELECT guard_id AS g2, initial_pin AS pin2
FROM public.add_guard_quick('Pak Dua', '081231000202', 'post_shared', 'permanent', NULL) \gset
SELECT ok(:'pin2' <> '739204' AND NOT app.is_weak_pin(:'pin2'), '11. PIN acak tidak lemah dan tidak sama dengan satpam lain');

SELECT throws_ok(
  format('SELECT public.reset_guard_pin(%L::uuid, %L)', :'g2', '739204'),
  'P0001', 'PIN_IN_USE',
  '12. reset_guard_pin juga menolak PIN satpam lain'
);
SELECT is(
  public.reset_guard_pin(:'g1'::uuid, '739204'),
  '739204',
  '13. Satpam boleh diatur ulang ke PIN-nya sendiri (buka kunci)'
);
RESET ROLE;

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM public.audit_logs
    WHERE complex_id = :'cx'::uuid
      AND (coalesce(old_value::text, '') LIKE '%739204%' OR coalesce(new_value::text, '') LIKE '%739204%')
  ),
  '14. PIN tidak tercatat di audit_logs'
);

-- Batas 10 kali per jam per pengurus, dihitung dari nol.
DELETE FROM public.rpc_rate_limits WHERE bucket_key LIKE 'reset_guard_pin:%';
SELECT pg_temp.as_user('t31_ketua');
SELECT public.reset_guard_pin(:'g2'::uuid) FROM generate_series(1, 10);
SELECT throws_ok(
  format('SELECT public.reset_guard_pin(%L::uuid)', :'g2'),
  'P0001', 'RATE_LIMITED',
  '15. Atur/reset PIN dibatasi 10 kali per jam'
);
RESET ROLE;

SELECT pg_temp.as_user('t31_orang_luar');
SELECT throws_ok(
  format('SELECT public.reset_guard_pin(%L::uuid, %L)', :'g1', '582913'),
  'P0001', 'FORBIDDEN',
  '16. Bukan pengurus tidak bisa mengatur PIN'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
