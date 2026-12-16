-- supabase/tests/71_ab24_announcement_sensitive_content_test.sql
-- AB-24: pengumuman berisi link/nomor panjang perlu persetujuan pengurus lain.
BEGIN;
SELECT plan(20);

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

-- 1-6. Deteksi.
SELECT ok(app.has_sensitive_content('Rekening baru BCA 1234567890 a.n. Budi'), '1. Nomor rekening terdeteksi');
SELECT ok(app.has_sensitive_content('Hubungi 0812-3456-7890'), '2. Nomor bertanda hubung terdeteksi');
SELECT ok(app.has_sensitive_content('Daftar di https://bit.ly/abc'), '3. Link https terdeteksi');
SELECT ok(app.has_sensitive_content('Bayar lewat iuranku.com ya'), '4. Nama situs tanpa https terdeteksi');
SELECT ok(NOT app.has_sensitive_content('Iuran naik jadi Rp1.500.000 mulai 15-12-2026'),
  '5. Nominal bertitik dan tanggal tidak dianggap nomor rekening');
SELECT ok(NOT app.has_sensitive_content('Kerja bakti Minggu jam 07.00 di lapangan'),
  '6. Pengumuman biasa tidak bertanda');

SELECT pg_temp.as_user('t71_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T71', 'Ketua T71', '081271000101',
  'A', '01', 'occupied', 'BCA', '7112223334', 'Ketua T71',
  100000, 50000, 'op-t71-create'
) \gset
RESET ROLE;
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('71000000-0000-0000-0000-000000000101', :'cx', 't71_warga', 'Warga T71', '081271000102', 'warga', TRUE),
  ('71000000-0000-0000-0000-000000000102', :'cx', 't71_bendahara', 'Bendahara T71', '081271000103', 'warga', TRUE);

-- 7-8. Satu pengurus: langsung terbit, tetap bertanda.
SELECT pg_temp.as_user('t71_ketua');
SELECT public.publish_announcement('Info rekening', 'Transfer ke BCA 1234567890', FALSE) AS r1 \gset
RESET ROLE;
SELECT is((:'r1'::jsonb ->> 'needs_approval')::boolean, FALSE, '7. Komplek satu pengurus: tidak perlu persetujuan');
SELECT ok(
  (SELECT has_sensitive_content AND NOT is_held FROM public.announcements WHERE id = (:'r1'::jsonb ->> 'announcement_id')::uuid),
  '8. Pengumuman tetap ditandai berisi nomor');

-- Tambah bendahara sebagai pengurus kedua.
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '71000000-0000-0000-0000-000000000102', r.id, CURRENT_DATE
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';

-- 9-12. Dua pengurus: ditahan sampai disetujui.
SELECT pg_temp.as_user('t71_ketua');
SELECT public.publish_announcement('Rekening iuran pindah', 'Mulai bulan ini transfer ke BRI 9876543210123', TRUE) AS r2 \gset
SELECT (:'r2'::jsonb ->> 'announcement_id') AS held_id \gset
SELECT is((:'r2'::jsonb ->> 'needs_approval')::boolean, TRUE, '9. Pengumuman bertanda menunggu persetujuan pengurus lain');
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'held_id'),
  0, '10. Belum ada notifikasi ke warga');
SELECT pg_temp.as_user('t71_warga');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'held_id'::uuid), 0,
  '11. Warga belum bisa melihat pengumuman yang ditahan');
RESET ROLE;
SELECT pg_temp.as_user('t71_bendahara');
SELECT is((SELECT kind FROM public.list_finance_approvals() WHERE kind = 'announcement'), 'announcement',
  '12. Pengurus lain melihat permintaan persetujuan');
RESET ROLE;

-- 13-16. Persetujuan.
SELECT id AS appr_id FROM app.finance_approvals WHERE kind = 'announcement' AND target_key = :'held_id' \gset
SELECT pg_temp.as_user('t71_ketua');
SELECT throws_ok(format('SELECT public.decide_finance_approval(%L, TRUE)', :'appr_id'),
  'P0001', 'SELF_APPROVAL', '13. Pengurus yang membuat tidak bisa menyetujui sendiri');
RESET ROLE;
SELECT pg_temp.as_user('t71_bendahara');
SELECT lives_ok(format('SELECT public.decide_finance_approval(%L, TRUE)', :'appr_id'),
  '14. Pengurus lain menyetujui');
RESET ROLE;
SELECT ok(
  (SELECT count(*) > 0 FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'held_id'),
  '15. Setelah disetujui, notifikasi dikirim ke warga');
SELECT pg_temp.as_user('t71_warga');
SELECT is((SELECT has_sensitive_content FROM public.announcements WHERE id = :'held_id'::uuid), TRUE,
  '16. Warga melihat pengumuman dengan tanda peringatan');
RESET ROLE;

-- 17-18. Penolakan menghapus pengumuman yang ditahan.
SELECT pg_temp.as_user('t71_ketua');
SELECT (public.publish_announcement('Promo', 'Daftar di www.promo-palsu.com', FALSE) ->> 'announcement_id') AS held2 \gset
RESET ROLE;
SELECT id AS appr2 FROM app.finance_approvals WHERE kind = 'announcement' AND target_key = :'held2' \gset
SELECT pg_temp.as_user('t71_bendahara');
SELECT lives_ok(format('SELECT public.decide_finance_approval(%L, FALSE)', :'appr2'), '17. Pengurus lain menolak');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'held2'::uuid), 0,
  '18. Pengumuman yang ditolak dihapus');

-- 19. Pengumuman biasa tetap langsung terbit walau ada dua pengurus.
SELECT pg_temp.as_user('t71_ketua');
SELECT is((public.publish_announcement('Kerja bakti', 'Minggu jam 07.00 di lapangan', FALSE) ->> 'needs_approval')::boolean,
  FALSE, '19. Pengumuman tanpa link/nomor langsung terbit');

-- 20. Perubahan Info Komplek diberitahukan ke pengurus lain.
SELECT public.upsert_complex_link(NULL, 'whatsapp', 'Grup WA Warga', 'https://chat.whatsapp.com/abc123');
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM public.notification_outbox
          WHERE recipient_user_id = '71000000-0000-0000-0000-000000000102'
            AND payload ->> 'type' = 'complex_link_changed'),
  '20. Pengurus lain diberi tahu saat link Info Komplek berubah');

SELECT * FROM finish();
ROLLBACK;
