-- supabase/tests/98_sos_kabari_semua_warga_test.sql
-- SOS: HP Pos dan pengurus menerima alarm, warga lain menerima notifikasi
-- berisi nomor rumah, HP penekan tidak berbunyi.
BEGIN;
SELECT plan(10);

CREATE TABLE pg_temp.t98_calls (fn TEXT);
GRANT ALL ON pg_temp.t98_calls TO PUBLIC;
CREATE OR REPLACE FUNCTION app.invoke_edge_function(p_function_name TEXT, p_body JSONB DEFAULT '{}'::jsonb)
RETURNS BIGINT LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO pg_temp.t98_calls VALUES (p_function_name);
  RETURN 1;
END;
$$;

SELECT set_config('request.jwt.claims', jsonb_build_object(
  'sub', 't98_ketua', 'role', 'authenticated', 'email', 't98_ketua@example.com',
  'email_verified', TRUE,
  'firebase', jsonb_build_object('sign_in_provider', 'google.com'))::text, TRUE);
SET LOCAL ROLE authenticated;
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T98', 'Ketua T98', '081298000101',
  'A', '12', 'occupied', 'BCA', '9812223334', 'Ketua T98',
  100000, 50000, 'op-t98-create'
) \gset
RESET ROLE;
SELECT id AS ketua FROM public.users WHERE auth_uid = 't98_ketua' \gset
SELECT house_id AS house FROM public.house_members WHERE user_id = :'ketua'::uuid LIMIT 1 \gset

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved, is_active) VALUES
  ('98000000-0000-0000-0000-000000000001', :'cx', 't98_penekan', 'Penekan', '081298000001', 'warga', TRUE, TRUE),
  ('98000000-0000-0000-0000-000000000002', :'cx', 't98_warga', 'Tetangga', '081298000002', 'warga', TRUE, TRUE),
  ('98000000-0000-0000-0000-000000000003', :'cx', 't98_calon', 'Belum Disetujui', '081298000003', 'warga', FALSE, TRUE),
  ('98000000-0000-0000-0000-000000000004', :'cx', 't98_satpam', 'Satpam', '081298000004', 'satpam', TRUE, TRUE),
  ('98000000-0000-0000-0000-000000000005', :'cx', 't98_nonaktif', 'Nonaktif', '081298000005', 'warga', TRUE, FALSE);
INSERT INTO public.guards (complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES (:'cx', '98000000-0000-0000-0000-000000000004', 'permanent', 'personal', 'hash', CURRENT_DATE);
DELETE FROM public.notification_outbox;
DELETE FROM pg_temp.t98_calls;
SELECT set_config('app.urgent_push_dispatched', '', TRUE);

INSERT INTO public.emergency_alerts (id, complex_id, house_id, triggered_by, incident_type, status) VALUES
  ('98000000-0000-0000-0000-00000000e001', :'cx', :'house', '98000000-0000-0000-0000-000000000001', 'medis', 'sent');

SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE channel = 'darurat' AND recipient_role = 'pos'),
  1, '1. HP Pos dan satpam menerima alarm');
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE channel = 'darurat' AND recipient_user_id = :'ketua'::uuid),
  1, '2. Pengurus menerima alarm');
SELECT is((SELECT DISTINCT body FROM public.notification_outbox WHERE channel = 'darurat'),
  'Rumah A-12 menekan tombol darurat (medis). Segera cek lokasi!', '3. Alarm menyebut nomor rumah');
SELECT is((SELECT string_agg(recipient_user_id::text, ',') FROM public.notification_outbox WHERE payload ->> 'type' = 'emergency_neighbor'),
  '98000000-0000-0000-0000-000000000002', '4. Hanya warga lain yang aktif dan disetujui menerima notifikasi biasa');
SELECT is((SELECT title || '|' || channel FROM public.notification_outbox WHERE payload ->> 'type' = 'emergency_neighbor'),
  'SOS dari rumah A-12|umum', '5. Notifikasi warga berisi nomor rumah lewat kanal biasa');
SELECT ok((SELECT body !~ 'medis' FROM public.notification_outbox WHERE payload ->> 'type' = 'emergency_neighbor'),
  '6. Jenis kejadian tidak dibuka ke warga lain');
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE recipient_user_id = '98000000-0000-0000-0000-000000000001'),
  0, '7. HP penekan tidak berbunyi');
SELECT is((SELECT count(*)::int FROM pg_temp.t98_calls WHERE fn = 'send-push'),
  1, '8. Kiriman langsung dipanggil sekali');

DELETE FROM public.notification_outbox;
INSERT INTO public.emergency_alerts (complex_id, house_id, triggered_by, status) VALUES
  (:'cx', :'house', :'ketua', 'sent');
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE recipient_user_id = :'ketua'::uuid),
  0, '9. Pengurus yang menekan sendiri tidak ikut berdering');

DELETE FROM public.notification_outbox;
INSERT INTO public.emergency_alerts (complex_id, house_id, triggered_by, status, needs_confirmation) VALUES
  (:'cx', :'house', '98000000-0000-0000-0000-000000000001', 'sent', TRUE);
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE payload ->> 'type' IN ('emergency', 'emergency_neighbor')),
  0, '10. Tekanan berulang tidak mengganggu warga');

SELECT * FROM finish();
ROLLBACK;
