-- supabase/tests/91_pengumuman_waktu_blok_status_baca_test.sql
-- 0138: waktu acara, penerima per blok, status dibaca, notifikasi.
BEGIN;
SELECT plan(21);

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

SELECT pg_temp.as_user('t91_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T91', 'Ketua T91', '081291000101',
  'A', '01', 'occupied', 'BCA', '9112223334', 'Ketua T91',
  100000, 50000, 'op-t91-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('91000000-0000-0000-0000-000000000121', :'cx', 't91_b', 'Warga B', '081291000121', 'warga', TRUE),
  ('91000000-0000-0000-0000-000000000122', :'cx', 't91_c', 'Warga C', '081291000122', 'warga', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, status, unique_code) VALUES
  ('91000000-0000-0000-0000-000000000301', :'cx', 'B', '01', '-', 'occupied', 911),
  ('91000000-0000-0000-0000-000000000302', :'cx', 'C', '02', '-', 'occupied', 912);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx', '91000000-0000-0000-0000-000000000301', '91000000-0000-0000-0000-000000000121', 'owner', TRUE),
  (:'cx', '91000000-0000-0000-0000-000000000302', '91000000-0000-0000-0000-000000000122', 'owner', TRUE);
DELETE FROM public.notification_outbox WHERE complex_id = :'cx';

-- Bawaan: seluruh warga, tanpa waktu, dipanggil seperti aplikasi versi lama.
SELECT pg_temp.as_user('t91_ketua');
SELECT public.publish_announcement(p_title => 'Info biasa', p_body => 'Untuk semua.', p_is_important => FALSE) ->> 'announcement_id' AS semua \gset
RESET ROLE;
SELECT ok((SELECT event_at IS NULL AND target_blocks IS NULL FROM public.announcements WHERE id = :'semua'),
  '1. Bawaan: seluruh warga dan tanpa waktu');
SELECT is((SELECT count(*)::int FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'semua'),
  2, '2. Semua warga lain dikirimi notifikasi');
SELECT is((SELECT DISTINCT body FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'semua'),
  'Untuk semua.', '3. Tanpa waktu, isi notifikasi apa adanya');

-- Blok B dengan waktu acara.
SELECT pg_temp.as_user('t91_ketua');
SELECT public.publish_announcement('Kerja bakti', 'Bawa sapu.', FALSE,
  '2099-12-27 07:30+07'::timestamptz, ARRAY['B', 'B']) ->> 'announcement_id' AS blokb \gset
SELECT is((SELECT target_blocks FROM public.announcements WHERE id = :'blokb'), ARRAY['B'],
  '4. Blok tersimpan tanpa kembar, dan pengurus tetap melihatnya');
RESET ROLE;
SELECT is((SELECT array_agg(recipient_user_id::text) FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'blokb'),
  ARRAY['91000000-0000-0000-0000-000000000121'], '5. Hanya warga blok B yang dikirimi');
SELECT is((SELECT body FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'blokb'),
  E'Minggu, 27 Des · 07.30 WIB\nBawa sapu.', '6. Waktu acara (WIB) ikut di notifikasi');

SELECT pg_temp.as_user('t91_b');
SELECT is((SELECT count(*)::int FROM public.announcements), 2, '7. Warga blok B melihat keduanya');
SELECT pg_temp.as_user('t91_c');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'blokb'), 0,
  '8. Warga blok C tidak melihat pengumuman blok B');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'semua'), 1,
  '9. Warga blok C melihat pengumuman seluruh warga');

-- Status dibaca.
SELECT is((SELECT count(*)::int FROM public.list_announcement_reads()), 0, '10. Belum ada yang membaca');
SELECT public.mark_announcement_read(:'semua');
SELECT is((SELECT house_ids FROM public.list_announcement_reads() WHERE announcement_id = :'semua'),
  ARRAY['91000000-0000-0000-0000-000000000302'::uuid], '11. Rumah yang membaca ikut dimuat');
SELECT pg_temp.as_user('t91_b');
SELECT public.mark_announcement_read(:'blokb');
SELECT pg_temp.as_user('t91_ketua');
SELECT is((SELECT count(*)::int FROM public.list_announcement_reads()), 2,
  '12. Pengurus melihat status dibaca semua pengumuman');
SELECT pg_temp.as_user('t91_c');
SELECT is((SELECT count(*)::int FROM public.list_announcement_reads() WHERE announcement_id = :'blokb'), 0,
  '13. Warga blok lain tidak melihat status dibaca pengumuman blok B');

-- Isian yang salah.
SELECT pg_temp.as_user('t91_ketua');
SELECT throws_ok($$SELECT public.publish_announcement('Lewat', 'Isi', FALSE, NOW() - INTERVAL '1 minute')$$,
  'P0001', 'ANNOUNCEMENT_TIME_PAST', '14. Waktu yang sudah lewat ditolak');
SELECT throws_ok($$SELECT public.publish_announcement('Blok', 'Isi', FALSE, NULL, ARRAY['Z'])$$,
  'P0001', 'ANNOUNCEMENT_BLOCK_UNKNOWN', '15. Blok yang tidak ada ditolak');
SELECT public.publish_announcement('Kosong', 'Isi', FALSE, NULL, ARRAY[]::text[]) ->> 'announcement_id' AS kosong \gset
SELECT ok((SELECT target_blocks IS NULL FROM public.announcements WHERE id = :'kosong'),
  '16. Daftar blok kosong berarti seluruh warga');
SELECT pg_temp.as_user('t91_b');
SELECT throws_ok($$SELECT public.publish_announcement('Warga', 'Isi', FALSE, NULL, ARRAY['B'])$$,
  'P0001', 'FORBIDDEN', '17. Warga biasa tidak bisa menerbitkan');
RESET ROLE;

-- Disetujui setelah acaranya lewat: terbit, tetapi HP warga tidak berbunyi.
INSERT INTO public.announcements (id, complex_id, title, body, published_by, is_held, event_at)
SELECT '91000000-0000-0000-0000-000000000801', :'cx', 'Telat', 'Isi', u.id, TRUE, NOW() - INTERVAL '1 hour'
FROM public.users u WHERE u.auth_uid = 't91_ketua';
SELECT app.ab24_release_announcement(:'cx', '91000000-0000-0000-0000-000000000801');
SELECT ok((SELECT NOT is_held FROM public.announcements WHERE id = '91000000-0000-0000-0000-000000000801'),
  '18. Pengumuman yang disetujui terlambat tetap terbit');
SELECT is((SELECT count(*)::int FROM public.notification_outbox
  WHERE payload ->> 'announcement_id' = '91000000-0000-0000-0000-000000000801'), 0,
  '19. Tanpa notifikasi karena acaranya sudah lewat');

SELECT ok(pg_get_triggerdef(t.oid) LIKE '%announcement%', '20. Pengumuman langsung dikirim, tidak menunggu jadwal')
FROM pg_trigger t WHERE t.tgname = 'trg_notification_outbox_urgent_dispatch';
SELECT ok(NOT has_function_privilege('anon', 'public.list_announcement_reads()', 'EXECUTE'),
  '21. Tanpa login tidak bisa melihat status dibaca');

SELECT * FROM finish();
ROLLBACK;
