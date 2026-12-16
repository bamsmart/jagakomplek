-- pgTAP tests for Migration 0075 (TA-08): terbit ulang jadwal mempertahankan
-- tukar shift dan pengganti untuk slot yang rencananya tidak berubah.

BEGIN;
SELECT plan(9);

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

SELECT pg_temp.as_user('t37_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T37', 'Ketua T37', '081200003701',
  'A', '01', 'occupied', 'BCA', '3712223334', 'Ketua T37',
  100000, 50000, 'op-t37-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('37370000-0000-0000-0000-000000000101'::uuid, :'cx'::uuid, 't37_g1', 'Satpam Satu', '081200003711', 'satpam', TRUE),
  ('37370000-0000-0000-0000-000000000102'::uuid, :'cx'::uuid, 't37_g2', 'Satpam Dua', '081200003712', 'satpam', TRUE),
  ('37370000-0000-0000-0000-000000000103'::uuid, :'cx'::uuid, 't37_g3', 'Satpam Tiga', '081200003713', 'satpam', TRUE);

INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES
  ('37370000-0000-0000-0000-000000000201'::uuid, :'cx'::uuid, '37370000-0000-0000-0000-000000000101'::uuid,
   'permanent', 'personal', crypt('739204', gen_salt('bf')), CURRENT_DATE),
  ('37370000-0000-0000-0000-000000000202'::uuid, :'cx'::uuid, '37370000-0000-0000-0000-000000000102'::uuid,
   'permanent', 'personal', crypt('739205', gen_salt('bf')), CURRENT_DATE),
  ('37370000-0000-0000-0000-000000000203'::uuid, :'cx'::uuid, '37370000-0000-0000-0000-000000000103'::uuid,
   'reserve', 'personal', crypt('739206', gen_salt('bf')), CURRENT_DATE);

-- Bulan depan: tanggal 1 (D1) dan 2 (D2), shift pagi.
SELECT (date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') + INTERVAL '1 month')::date AS m1 \gset
SELECT (:'m1'::date + 1) AS d2 \gset

CREATE OR REPLACE FUNCTION pg_temp.plan(p_m1 DATE, p_g1 TEXT, p_g2 TEXT)
RETURNS JSONB
LANGUAGE sql
AS $$
  SELECT jsonb_build_array(
    jsonb_build_object('shift_date', p_m1, 'shift_code', 'pagi', 'guard_id', p_g1),
    jsonb_build_object('shift_date', p_m1 + 1, 'shift_code', 'pagi', 'guard_id', p_g2)
  );
$$;
GRANT EXECUTE ON FUNCTION pg_temp.plan(DATE, TEXT, TEXT) TO PUBLIC;

CREATE OR REPLACE FUNCTION pg_temp.guard_on(p_cx UUID, p_date DATE)
RETURNS UUID
LANGUAGE sql
AS $$
  SELECT sa.guard_id FROM public.shift_assignments sa
  JOIN public.shifts s ON s.id = sa.shift_id
  WHERE sa.complex_id = p_cx AND sa.shift_date = p_date AND s.code = 'pagi';
$$;

-- 1. Terbit pertama: D1 dan D2 = Satpam Satu.
SELECT pg_temp.as_user('t37_ketua');
SELECT is(
  (public.publish_shift_schedule(:'m1'::date,
     pg_temp.plan(:'m1'::date, '37370000-0000-0000-0000-000000000201', '37370000-0000-0000-0000-000000000201')) ->> 'saved')::int,
  2, '1. Terbit pertama menyimpan 2 slot'
);
RESET ROLE;

-- 2. Tukar shift disetujui di D1 (Satpam Dua menggantikan).
UPDATE public.shift_assignments sa SET guard_id = '37370000-0000-0000-0000-000000000202'::uuid
FROM public.shifts s
WHERE s.id = sa.shift_id AND sa.complex_id = :'cx'::uuid AND sa.shift_date = :'m1'::date AND s.code = 'pagi';
SELECT is(
  (SELECT sa.planned_guard_id FROM public.shift_assignments sa JOIN public.shifts s ON s.id = sa.shift_id
   WHERE sa.complex_id = :'cx'::uuid AND sa.shift_date = :'m1'::date AND s.code = 'pagi'),
  '37370000-0000-0000-0000-000000000201'::uuid,
  '2. Penggantian mencatat satpam rencana semula'
);

-- 3-4. Terbit ulang dengan rencana sama: pengganti tetap.
SELECT pg_temp.as_user('t37_ketua');
SELECT public.publish_shift_schedule(:'m1'::date,
  pg_temp.plan(:'m1'::date, '37370000-0000-0000-0000-000000000201', '37370000-0000-0000-0000-000000000201')) AS r3 \gset
RESET ROLE;
SELECT is((:'r3'::jsonb ->> 'kept_overrides')::int, 1, '3. Terbit ulang menghitung 1 pengganti tetap');
SELECT is(pg_temp.guard_on(:'cx'::uuid, :'m1'::date), '37370000-0000-0000-0000-000000000202'::uuid,
  '4. Slot D1 tetap dijaga pengganti');

-- 5-7. Pengganti di D2, lalu pengurus mengubah rencana D2: pengganti batal.
UPDATE public.shift_assignments sa SET guard_id = '37370000-0000-0000-0000-000000000202'::uuid
FROM public.shifts s
WHERE s.id = sa.shift_id AND sa.complex_id = :'cx'::uuid AND sa.shift_date = :'d2'::date AND s.code = 'pagi';
SELECT pg_temp.as_user('t37_ketua');
SELECT public.publish_shift_schedule(:'m1'::date,
  pg_temp.plan(:'m1'::date, '37370000-0000-0000-0000-000000000201', '37370000-0000-0000-0000-000000000203')) AS r5 \gset
RESET ROLE;
SELECT is((:'r5'::jsonb ->> 'cancelled_overrides')::int, 1, '5. Rencana D2 berubah: 1 pengganti batal');
SELECT is(pg_temp.guard_on(:'cx'::uuid, :'d2'::date), '37370000-0000-0000-0000-000000000203'::uuid,
  '6. Slot D2 memakai rencana baru');
SELECT ok(
  (SELECT sa.planned_guard_id IS NULL FROM public.shift_assignments sa JOIN public.shifts s ON s.id = sa.shift_id
   WHERE sa.complex_id = :'cx'::uuid AND sa.shift_date = :'d2'::date AND s.code = 'pagi'),
  '7. Catatan penggantian D2 dihapus'
);

-- 8. Tukar balik ke satpam semula menghapus catatan penggantian.
UPDATE public.shift_assignments sa SET guard_id = '37370000-0000-0000-0000-000000000201'::uuid
FROM public.shifts s
WHERE s.id = sa.shift_id AND sa.complex_id = :'cx'::uuid AND sa.shift_date = :'m1'::date AND s.code = 'pagi';
SELECT ok(
  (SELECT sa.planned_guard_id IS NULL FROM public.shift_assignments sa JOIN public.shifts s ON s.id = sa.shift_id
   WHERE sa.complex_id = :'cx'::uuid AND sa.shift_date = :'m1'::date AND s.code = 'pagi'),
  '8. Kembali ke satpam semula: tidak ada penggantian'
);

-- 9. Pengganti yang sudah tidak aktif tidak dipertahankan.
UPDATE public.shift_assignments sa SET guard_id = '37370000-0000-0000-0000-000000000202'::uuid
FROM public.shifts s
WHERE s.id = sa.shift_id AND sa.complex_id = :'cx'::uuid AND sa.shift_date = :'m1'::date AND s.code = 'pagi';
UPDATE public.guards SET is_active = FALSE WHERE id = '37370000-0000-0000-0000-000000000202'::uuid;
SELECT pg_temp.as_user('t37_ketua');
SELECT public.publish_shift_schedule(:'m1'::date,
  pg_temp.plan(:'m1'::date, '37370000-0000-0000-0000-000000000201', '37370000-0000-0000-0000-000000000203')) AS r9 \gset
RESET ROLE;
SELECT is(pg_temp.guard_on(:'cx'::uuid, :'m1'::date), '37370000-0000-0000-0000-000000000201'::uuid,
  '9. Pengganti nonaktif: slot kembali ke rencana');

SELECT * FROM finish();
ROLLBACK;
