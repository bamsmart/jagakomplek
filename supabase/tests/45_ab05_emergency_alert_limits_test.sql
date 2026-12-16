-- supabase/tests/45_ab05_emergency_alert_limits_test.sql
-- AB-05: tombol darurat digabung per rumah, dibatasi per akun, dan
-- memanggil push darurat sekali per transaksi.
BEGIN;
SELECT plan(10);

-- Catat panggilan Edge Function tanpa jaringan.
CREATE TABLE pg_temp.t45_calls (fn TEXT, body JSONB);
GRANT ALL ON pg_temp.t45_calls TO PUBLIC;
CREATE OR REPLACE FUNCTION app.invoke_edge_function(p_function_name TEXT, p_body JSONB DEFAULT '{}'::jsonb)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO pg_temp.t45_calls VALUES (p_function_name, p_body);
  RETURN 1;
END;
$$;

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

SELECT pg_temp.as_user('t45_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T45', 'Ketua T45', '081245000101',
  'A', '01', 'occupied', 'BCA', '4512223334', 'Ketua T45',
  100000, 50000, 'op-t45-create'
) \gset
RESET ROLE;
SELECT id AS ketua_id FROM public.users WHERE auth_uid = 't45_ketua' \gset
SELECT house_id AS house FROM public.house_members WHERE user_id = :'ketua_id'::uuid LIMIT 1 \gset

-- Pengurus kedua untuk menerima ringkasan.
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('45000000-0000-0000-0000-000000000002', :'cx', 't45_sekre', 'Sekre T45', '081245000102', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '45000000-0000-0000-0000-000000000002', r.id, CURRENT_DATE
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'sekretaris';

-- 1-3. Tekanan pertama: alarm dibuat, beberapa baris outbox, satu panggilan push.
SELECT set_config('app.urgent_push_dispatched', '', TRUE);
SELECT pg_temp.as_user('t45_ketua');
SELECT public.trigger_emergency_alert(:'house'::uuid, 'maling',
  '45000000-0000-0000-0000-00000000a001'::uuid) ->> 'alert_id' AS alert1 \gset
RESET ROLE;
SELECT ok(:'alert1' IS NOT NULL, '1. Alarm pertama dibuat');
SELECT cmp_ok(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE channel = 'darurat' AND payload ->> 'alert_id' = :'alert1'),
  '>=', 2,
  '2. Alarm pertama mengirim ke HP Pos dan pengurus'
);
SELECT is(
  (SELECT count(*)::int FROM pg_temp.t45_calls WHERE fn = 'send-push'),
  1,
  '3. Push darurat dipanggil sekali untuk satu alarm'
);

-- 4-5. Tekanan ulang rumah yang sama dalam 10 menit memakai alarm yang sama.
SELECT set_config('app.urgent_push_dispatched', '', TRUE);
SELECT pg_temp.as_user('t45_ketua');
SELECT is(
  public.trigger_emergency_alert(:'house'::uuid, 'maling',
    '45000000-0000-0000-0000-00000000a002'::uuid) ->> 'alert_id',
  :'alert1'::text,
  '4. Tekanan ulang dalam 10 menit mengembalikan alarm yang sama'
);
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox WHERE channel = 'darurat'),
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE channel = 'darurat' AND payload ->> 'alert_id' = :'alert1'),
  '5. Tekanan ulang tidak menambah alarm baru'
);

-- 6. Setelah alarm selesai, alarm baru boleh dibuat (masih di bawah batas).
UPDATE public.emergency_alerts SET status = 'resolved', resolved_at = now() WHERE id = :'alert1'::uuid;
SELECT pg_temp.as_user('t45_ketua');
SELECT public.trigger_emergency_alert(:'house'::uuid, 'medis',
  '45000000-0000-0000-0000-00000000a003'::uuid) ->> 'alert_id' AS alert2 \gset
RESET ROLE;
SELECT isnt(:'alert2'::text, :'alert1'::text, '6. Alarm baru dibuat setelah yang lama selesai');

UPDATE public.emergency_alerts SET status = 'resolved', resolved_at = now() WHERE id = :'alert2'::uuid;
SELECT pg_temp.as_user('t45_ketua');
SELECT public.trigger_emergency_alert(:'house'::uuid, 'medis',
  '45000000-0000-0000-0000-00000000a004'::uuid) ->> 'alert_id' AS alert3 \gset
RESET ROLE;
UPDATE public.emergency_alerts SET status = 'resolved', resolved_at = now() WHERE id = :'alert3'::uuid;

-- 7-9. Alarm ke-4 dalam satu jam dicatat tetapi tidak membunyikan alarm.
SELECT pg_temp.as_user('t45_ketua');
SELECT public.trigger_emergency_alert(:'house'::uuid, 'medis',
  '45000000-0000-0000-0000-00000000a005'::uuid) AS alert4_json \gset
RESET ROLE;
SELECT is(
  (:'alert4_json'::jsonb ->> 'needs_confirmation')::boolean,
  TRUE,
  '7. Alarm ke-4 dalam satu jam perlu konfirmasi'
);
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE channel = 'darurat' AND payload ->> 'alert_id' = (:'alert4_json'::jsonb ->> 'alert_id')),
  0,
  '8. Alarm yang perlu konfirmasi tidak membunyikan HP Pos'
);
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE channel = 'umum' AND payload ->> 'type' = 'emergency_needs_confirmation'
     AND recipient_user_id = '45000000-0000-0000-0000-000000000002'),
  1,
  '9. Pengurus lain mendapat satu ringkasan'
);

-- 10. Alarm ke-5 tidak menambah ringkasan dalam jam yang sama.
UPDATE public.emergency_alerts SET status = 'resolved', resolved_at = now()
WHERE id = (:'alert4_json'::jsonb ->> 'alert_id')::uuid;
SELECT pg_temp.as_user('t45_ketua');
SELECT public.trigger_emergency_alert(:'house'::uuid, 'medis',
  '45000000-0000-0000-0000-00000000a006'::uuid) IS NOT NULL AS ignored \gset
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
   WHERE channel = 'umum' AND payload ->> 'type' = 'emergency_needs_confirmation'),
  1,
  '10. Ringkasan dikirim sekali per jam'
);

SELECT * FROM finish();
ROLLBACK;
