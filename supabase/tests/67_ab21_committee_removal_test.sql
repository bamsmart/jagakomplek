-- supabase/tests/67_ab21_committee_removal_test.sql
-- AB-21: penyetuju pemberhentian harus lama menjabat dan bukan undangan
-- pengusul; ketua butuh 2 penyetuju dan masa tunggu 48 jam.
BEGIN;
SELECT plan(17);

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

SELECT pg_temp.as_user('t67_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T67', 'Ketua T67', '081267000101',
  'A', '01', 'occupied', 'BCA', '6712223334', 'Ketua T67',
  100000, 50000, 'op-t67-create'
) \gset
RESET ROLE;

SELECT id AS u_ketua FROM public.users WHERE auth_uid = 't67_ketua' \gset
-- Ketua sudah lama menjabat.
UPDATE public.committee_terms SET start_date = start_date - 90 WHERE user_id = :'u_ketua';

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('67000000-0000-0000-0000-0000000000b1', :'cx', 't67_bend', 'Bendahara Lama', '081267000102', 'warga', TRUE),
  ('67000000-0000-0000-0000-0000000000b2', :'cx', 't67_sekre', 'Sekretaris Lama', '081267000103', 'warga', TRUE),
  ('67000000-0000-0000-0000-0000000000b3', :'cx', 't67_baru', 'Koordinator Baru', '081267000104', 'warga', TRUE),
  ('67000000-0000-0000-0000-0000000000b4', :'cx', 't67_undangan', 'Sekretaris Undangan', '081267000105', 'warga', TRUE);
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', v.uid, cr.id, CURRENT_DATE - v.days
FROM (VALUES
  ('67000000-0000-0000-0000-0000000000b1'::uuid, 'bendahara', 60),
  ('67000000-0000-0000-0000-0000000000b2'::uuid, 'sekretaris', 60),
  ('67000000-0000-0000-0000-0000000000b3'::uuid, 'koordinator_keamanan', 0),
  ('67000000-0000-0000-0000-0000000000b4'::uuid, 'sekretaris', 60)
) v(uid, code, days)
JOIN public.committee_roles cr ON cr.complex_id = :'cx' AND cr.code = v.code;
-- Sekretaris kedua diterima lewat undangan bendahara 5 hari lalu.
INSERT INTO public.complex_invites (complex_id, code, kind, committee_role_code, created_by, used_by, used_at, created_at, expires_at)
VALUES (:'cx', 'T67INV01', 'pengurus', 'sekretaris', '67000000-0000-0000-0000-0000000000b1',
        '67000000-0000-0000-0000-0000000000b4', NOW() - INTERVAL '5 days', NOW() - INTERVAL '5 days', NOW() - INTERVAL '4 days');

-- 1-3. Syarat penyetuju (usulan bukan untuk ketua).
SELECT pg_temp.as_user('t67_bend');
SELECT public.request_committee_removal('67000000-0000-0000-0000-0000000000b2', 'Lama tidak aktif') AS rq_s \gset
RESET ROLE;
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE recipient_user_id = '67000000-0000-0000-0000-0000000000b2'
    AND payload ->> 'type' = 'committee_removal_requested'),
  '1. Pengurus yang diusulkan langsung diberi tahu');
SELECT pg_temp.as_user('t67_baru');
SELECT throws_ok(format('SELECT public.approve_committee_removal(%L)', :'rq_s'), 'P0001', 'APPROVER_TOO_NEW',
  '2. Pengurus yang baru menjabat tidak bisa menyetujui');
SELECT pg_temp.as_user('t67_undangan');
SELECT throws_ok(format('SELECT public.approve_committee_removal(%L)', :'rq_s'), 'P0001', 'INVITED_BY_PROPOSER',
  '3. Pengurus yang baru diundang pengusul tidak bisa menyetujui');
SELECT pg_temp.as_user('t67_ketua');
SELECT lives_ok(format('SELECT public.approve_committee_removal(%L)', :'rq_s'),
  '4. Pengurus lama yang tidak terkait bisa menyetujui');
RESET ROLE;
SELECT is((SELECT status FROM public.committee_removal_requests WHERE id = :'rq_s'), 'approved',
  '5. Pengurus biasa langsung berhenti dengan satu persetujuan');

-- 6-17. Ketua.
SELECT pg_temp.as_user('t67_bend');
SELECT public.request_committee_removal(:'u_ketua', 'Tidak transparan soal kas') AS rq_k \gset
RESET ROLE;
SELECT is((SELECT approvals_required FROM public.committee_removal_requests WHERE id = :'rq_k'), 2,
  '6. Memberhentikan ketua butuh 2 penyetuju');
-- Koordinator dianggap sudah lama menjabat dan tidak diundang pengusul.
UPDATE public.committee_terms SET start_date = start_date - 40
WHERE user_id = '67000000-0000-0000-0000-0000000000b3';
UPDATE public.complex_invites SET used_at = NOW() - INTERVAL '40 days', created_at = NOW() - INTERVAL '40 days'
WHERE code = 'T67INV01';

SELECT pg_temp.as_user('t67_undangan');
SELECT public.approve_committee_removal(:'rq_k');
SELECT throws_ok(format('SELECT public.approve_committee_removal(%L)', :'rq_k'), 'P0001', 'ALREADY_APPROVED',
  '7. Satu pengurus hanya bisa menyetujui sekali');
RESET ROLE;
SELECT ok((SELECT status = 'pending' AND effective_at IS NULL FROM public.committee_removal_requests WHERE id = :'rq_k'),
  '8. Dengan satu persetujuan, usulan ketua tetap menunggu');

SELECT pg_temp.as_user('t67_baru');
SELECT public.approve_committee_removal(:'rq_k');
RESET ROLE;
SELECT ok((SELECT effective_at > NOW() + INTERVAL '47 hours' FROM public.committee_removal_requests WHERE id = :'rq_k'),
  '9. Dengan dua persetujuan, masa tunggu 48 jam dimulai');
SELECT ok(app.is_ketua_member(:'cx', :'u_ketua'), '10. Selama masa tunggu ketua masih menjabat');
SELECT ok(EXISTS (
  SELECT 1 FROM public.notification_outbox
  WHERE complex_id = :'cx' AND recipient_role = 'all_warga'
    AND payload ->> 'type' = 'committee_removal_scheduled'),
  '11. Semua warga diberi tahu');

SELECT pg_temp.as_user('t67_ketua');
SELECT throws_ok(format('SELECT public.cancel_committee_removal(%L)', :'rq_k'), 'P0001', 'INVALID_REASON',
  '12. Ketua membatalkan wajib dengan alasan');
SELECT lives_ok(format('SELECT public.cancel_committee_removal(%L, %L)', :'rq_k', 'Laporan kas sudah dibagikan'),
  '13. Ketua bisa membatalkan selama masa tunggu');
RESET ROLE;
SELECT is((SELECT status FROM public.committee_removal_requests WHERE id = :'rq_k'), 'cancelled',
  '14. Usulan ketua batal');

-- Usulan baru, masa tunggu lewat tanpa dibatalkan.
SELECT pg_temp.as_user('t67_bend');
SELECT public.request_committee_removal(:'u_ketua', 'Tetap tidak transparan') AS rq_k2 \gset
SELECT pg_temp.as_user('t67_ketua');
SELECT throws_ok(format('SELECT public.approve_committee_removal(%L)', :'rq_k2'), 'P0001', 'TARGET_CANNOT_DECIDE',
  '15. Ketua tidak bisa menyetujui usulan tentang dirinya');
SELECT pg_temp.as_user('t67_undangan');
SELECT public.approve_committee_removal(:'rq_k2');
SELECT pg_temp.as_user('t67_baru');
SELECT public.approve_committee_removal(:'rq_k2');
RESET ROLE;
UPDATE public.committee_removal_requests SET effective_at = NOW() - INTERVAL '1 minute' WHERE id = :'rq_k2';
SELECT is(app.apply_due_committee_removals(:'cx'), 1, '16. Pemberhentian yang masa tunggunya habis dijalankan');
SELECT ok(NOT app.is_ketua_member(:'cx', :'u_ketua'), '17. Ketua berhenti setelah masa tunggu');

SELECT * FROM finish();
ROLLBACK;
