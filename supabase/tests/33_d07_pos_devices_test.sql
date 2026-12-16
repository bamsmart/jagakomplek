-- pgTAP tests for Migration 0071 (D-07 halaman HP Pos).

BEGIN;
SELECT plan(13);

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

CREATE OR REPLACE FUNCTION pg_temp.pair(p_sub TEXT)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
  v_code TEXT;
  v_id UUID;
BEGIN
  PERFORM pg_temp.as_sub('t33_ketua');
  SELECT code INTO v_code FROM public.create_pos_pairing_code();
  RESET ROLE;
  PERFORM pg_temp.as_sub(p_sub);
  SELECT pos_device_id INTO v_id FROM public.pair_pos_device(v_code, 'fp-' || p_sub, 'HP ' || p_sub);
  RESET ROLE;
  -- AB-11: HP Pos baru aktif setelah disetujui pengurus.
  PERFORM pg_temp.as_sub('t33_ketua');
  PERFORM public.approve_pos_device(v_id);
  RESET ROLE;
  RETURN v_id;
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.pair(TEXT) TO PUBLIC;

SELECT pg_temp.as_sub('t33_ketua');
SELECT complex_id AS cx FROM public.create_complex_v2(
  'Komplek T33', 'Ketua T33', '081200003301',
  'A', '01', 'occupied', 'BCA', '3312223334', 'Ketua T33',
  100000, 50000, 'op-t33-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('33330000-0000-0000-0000-000000000111'::uuid, :'cx'::uuid, 't33_warga', 'Warga T33', '081200003311', 'warga', TRUE);

SELECT pg_temp.pair('t33_pos_1') AS pos_1 \gset
SELECT pg_temp.pair('t33_pos_2') AS pos_2 \gset
SELECT pg_temp.pair('t33_pos_3') AS pos_3 \gset
SELECT pg_temp.pair('t33_pos_4') AS pos_4 \gset
SELECT pg_temp.pair('t33_pos_5') AS pos_5 \gset

SELECT throws_ok(
  $q$SELECT pg_temp.pair('t33_pos_6')$q$,
  'P0001', 'POS_LIMIT',
  '1. HP Pos keenam ditolak selama sudah ada 5 yang aktif'
);
RESET ROLE;

SELECT lives_ok(
  $q$SELECT pg_temp.pair('t33_pos_1')$q$,
  '2. HP Pos yang sama dipasang ulang tidak dihitung dua kali'
);

SELECT pg_temp.as_sub('t33_ketua');
SELECT is((SELECT count(*)::int FROM public.list_pos_devices()), 5, '3. Pengurus melihat 5 HP Pos');
SELECT is(
  (SELECT r->>'paired_by_name' FROM public.list_pos_devices() r WHERE r->>'id' = :'pos_2'),
  'Ketua T33',
  '4. Daftar menampilkan siapa yang memasang'
);
SELECT is(
  public.rename_pos_device(:'pos_2'::uuid, '  Pos   Gerbang Utara ')->>'label',
  'Pos Gerbang Utara',
  '5. Ganti nama merapikan spasi'
);
SELECT throws_ok(
  format($q$SELECT public.rename_pos_device(%L::uuid, 'x')$q$, :'pos_2'),
  'P0001', 'INVALID_LABEL',
  '6. Nama terlalu pendek ditolak'
);
SELECT lives_ok(
  format($q$SELECT public.revoke_pos_device(%L::uuid)$q$, :'pos_3'),
  '7. Pengurus mencabut HP Pos'
);
RESET ROLE;

SELECT pg_temp.as_sub('t33_warga');
SELECT throws_ok('SELECT * FROM public.list_pos_devices()', 'P0001', 'FORBIDDEN', '8. Warga tidak bisa melihat daftar HP Pos');
RESET ROLE;

SELECT pg_temp.as_sub('t33_pos_4');
SELECT is(public.touch_pos_device(), FALSE, '9. Heartbeat tidak menulis kalau baru saja aktif');
RESET ROLE;
UPDATE public.pos_devices SET last_seen_at = NOW() - INTERVAL '20 minutes' WHERE id = :'pos_4'::uuid;
SELECT pg_temp.as_sub('t33_pos_4');
SELECT is(public.touch_pos_device(), TRUE, '10. Heartbeat menulis setelah 10 menit');
RESET ROLE;

SELECT pg_temp.as_sub('t33_pos_3');
SELECT throws_ok('SELECT public.touch_pos_device()', 'P0001', 'POS_REVOKED', '11. HP Pos yang dicabut langsung ditolak');
RESET ROLE;

SELECT lives_ok($q$SELECT pg_temp.pair('t33_pos_6')$q$, '12. Setelah satu dicabut, HP Pos baru bisa dipasang');
SELECT pg_temp.as_sub('t33_ketua');
SELECT public.revoke_pos_device(id) FROM public.pos_devices WHERE firebase_anon_sub = 't33_pos_6';
RESET ROLE;
SELECT pg_temp.pair('t33_pos_3') AS pos_3b \gset
SELECT ok(
  (SELECT is_active AND revoked_at IS NULL FROM public.pos_devices WHERE id = :'pos_3'::uuid),
  '13. HP Pos yang dicabut bisa dipasang ulang dengan QR baru dan statusnya bersih'
);

SELECT * FROM finish();
ROLLBACK;
