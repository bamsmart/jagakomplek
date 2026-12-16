-- supabase/tests/44_ab04_storage_quota_test.sql
-- AB-04: batas unggahan Storage per akun/komplek, batas bucket dipaksa, dan
-- daftar file yang tidak dirujuk data mana pun.
BEGIN;
SELECT plan(12);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

GRANT SELECT, INSERT ON storage.objects TO authenticated;

SELECT pg_temp.as_user('t44_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T44', 'Ketua T44', '081244000101',
  'A', '01', 'occupied', 'BCA', '4412223334', 'Ketua T44',
  100000, 50000, 'op-t44-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't44_ketua' \gset

-- 1-2. Batas bucket dipasang ulang (privat, ukuran, tipe file).
SELECT is(
  (SELECT count(*)::int FROM storage.buckets
   WHERE id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
     AND public = FALSE),
  6,
  '1. Semua bucket unggahan privat'
);
SELECT is(
  (SELECT file_size_limit FROM storage.buckets WHERE id = 'payment-proofs'),
  1048576::bigint,
  '2. Batas ukuran bukti bayar 1 MB'
);

-- 3-4. Batas harian per akun: 30 file.
INSERT INTO storage.objects (bucket_id, name, owner_id)
SELECT 'payment-proofs', format('%s/%s/2027/01/p%s.jpg', :'cx', :'ketua_id', g), 't44_ketua'
FROM generate_series(1, 29) g;

SELECT pg_temp.as_user('t44_ketua');
SELECT lives_ok(
  format($q$INSERT INTO storage.objects (bucket_id, name, owner_id)
            VALUES ('payment-proofs', '%s/%s/2027/01/p30.jpg', 't44_ketua')$q$, :'cx', :'ketua_id'),
  '3. Unggahan ke-30 dalam sehari diterima'
);
SELECT throws_ok(
  format($q$INSERT INTO storage.objects (bucket_id, name, owner_id)
            VALUES ('payment-proofs', '%s/%s/2027/01/p31.jpg', 't44_ketua')$q$, :'cx', :'ketua_id'),
  'P0001', 'STORAGE_QUOTA',
  '4. Unggahan ke-31 dalam sehari ditolak'
);
RESET ROLE;

-- 5. Unggahan lebih dari 24 jam lalu tidak dihitung.
UPDATE storage.objects SET created_at = now() - interval '25 hours'
WHERE owner_id = 't44_ketua' AND name LIKE '%/p1.jpg';
SELECT pg_temp.as_user('t44_ketua');
SELECT lives_ok(
  format($q$INSERT INTO storage.objects (bucket_id, name, owner_id)
            VALUES ('payment-proofs', '%s/%s/2027/01/p32.jpg', 't44_ketua')$q$, :'cx', :'ketua_id'),
  '5. Kuota kembali setelah unggahan lama lewat 24 jam'
);
RESET ROLE;

-- 6. Batas harian per komplek.
UPDATE app.storage_quota_settings SET per_account_daily = 1000, per_complex_daily = 30;
SELECT pg_temp.as_user('t44_ketua');
SELECT throws_ok(
  format($q$INSERT INTO storage.objects (bucket_id, name, owner_id)
            VALUES ('avatars', '%s/%s/2027/01/a1.jpg', 't44_ketua')$q$, :'cx', :'ketua_id'),
  'P0001', 'STORAGE_QUOTA',
  '6. Batas harian komplek ditolak'
);
RESET ROLE;

-- 7. Batas byte komplek dalam 30 hari untuk bucket unggahan warga/pengurus.
UPDATE app.storage_quota_settings SET per_complex_daily = 1000, per_complex_30d_bytes = 1000000;
UPDATE storage.objects SET metadata = jsonb_build_object('size', 40000)
WHERE owner_id = 't44_ketua';
SELECT pg_temp.as_user('t44_ketua');
SELECT throws_ok(
  format($q$INSERT INTO storage.objects (bucket_id, name, owner_id)
            VALUES ('complaints', '%s/2027/01/c1.jpg', 't44_ketua')$q$, :'cx'),
  'P0001', 'STORAGE_QUOTA',
  '7. Ruang unggahan komplek 30 hari penuh ditolak'
);
RESET ROLE;
UPDATE app.storage_quota_settings SET per_account_daily = 30, per_complex_daily = 2000, per_complex_30d_bytes = 209715200;

-- 8. Akun tanpa login tidak lolos kuota.
SELECT set_config('request.jwt.claims', '{}', TRUE);
SELECT is(
  app.storage_quota_ok('avatars', :'cx' || '/x.jpg'),
  FALSE,
  '8. Tanpa identitas, kuota menolak'
);

-- 9-12. Daftar file yang tidak dirujuk.
INSERT INTO storage.objects (bucket_id, name, owner_id, created_at) VALUES
  ('avatars', :'cx' || '/logo/old-ref.jpg', 't44_ketua', now() - interval '10 days'),
  ('avatars', :'cx' || '/logo/old-orphan.jpg', 't44_ketua', now() - interval '10 days'),
  ('complaints', :'cx' || '/2027/01/new-orphan.jpg', 't44_ketua', now() - interval '1 day'),
  ('patrol-photos', :'cx' || '/2027/01/patrol-old.jpg', 't44_ketua', now() - interval '10 days');
UPDATE public.complexes SET logo_url = :'cx' || '/logo/old-ref.jpg' WHERE id = :'cx'::uuid;

SELECT ok(
  EXISTS (SELECT 1 FROM public.list_orphan_uploads(INTERVAL '7 days', 500)
          WHERE name = :'cx' || '/logo/old-orphan.jpg'),
  '9. File lama yang tidak dirujuk masuk daftar bersih-bersih'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.list_orphan_uploads(INTERVAL '7 days', 500)
              WHERE name IN (:'cx' || '/logo/old-ref.jpg', :'cx' || '/2027/01/patrol-old.jpg')),
  '10. File yang dirujuk dan foto patroli tidak masuk daftar'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.list_orphan_uploads(INTERVAL '1 hour', 500)
              WHERE name = :'cx' || '/2027/01/new-orphan.jpg'),
  '11. File yang belum 48 jam tidak masuk daftar walau diminta lebih cepat'
);
SELECT ok(
  NOT has_function_privilege('authenticated', 'public.list_orphan_uploads(interval, integer)', 'EXECUTE'),
  '12. Daftar file tidak terpakai hanya untuk service role'
);

SELECT * FROM finish();
ROLLBACK;
