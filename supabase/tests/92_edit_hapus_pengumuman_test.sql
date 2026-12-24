-- supabase/tests/92_edit_hapus_pengumuman_test.sql
-- 0139: pengurus mengubah dan menghapus pengumuman.
BEGIN;
SELECT plan(36);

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

SELECT pg_temp.as_user('t92_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T92', 'Ketua T92', '081292000101',
  'A', '01', 'occupied', 'BCA', '9212223334', 'Ketua T92',
  100000, 50000, 'op-t92-create'
) \gset
RESET ROLE;

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('92000000-0000-0000-0000-000000000121', :'cx', 't92_b', 'Warga B', '081292000121', 'warga', TRUE),
  ('92000000-0000-0000-0000-000000000122', :'cx', 't92_c', 'Warga C', '081292000122', 'warga', TRUE);
INSERT INTO public.houses (id, complex_id, block, number, gang, status, unique_code) VALUES
  ('92000000-0000-0000-0000-000000000301', :'cx', 'B', '01', '-', 'occupied', 921),
  ('92000000-0000-0000-0000-000000000302', :'cx', 'C', '02', '-', 'occupied', 922);
INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active) VALUES
  (:'cx', '92000000-0000-0000-0000-000000000301', '92000000-0000-0000-0000-000000000121', 'owner', TRUE),
  (:'cx', '92000000-0000-0000-0000-000000000302', '92000000-0000-0000-0000-000000000122', 'owner', TRUE);
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('92000000-0000-0000-0000-000000000102', :'cx', 't92_bendahara', 'Bendahara T92', '081292000102', 'warga', TRUE);
DELETE FROM public.notification_outbox WHERE complex_id = :'cx';

CREATE OR REPLACE FUNCTION pg_temp.push_count(p_id TEXT)
RETURNS INT LANGUAGE sql SECURITY DEFINER AS $$
  SELECT count(*)::int FROM public.notification_outbox WHERE payload ->> 'announcement_id' = p_id;
$$;
CREATE OR REPLACE FUNCTION pg_temp.pending_approval(p_id TEXT)
RETURNS UUID LANGUAGE sql SECURITY DEFINER AS $$
  SELECT id FROM app.finance_approvals WHERE target_key = p_id AND status = 'pending';
$$;
GRANT EXECUTE ON FUNCTION pg_temp.push_count(TEXT), pg_temp.pending_approval(TEXT) TO PUBLIC;

-- Satu pengurus: ubah diam-diam.
SELECT pg_temp.as_user('t92_ketua');
SELECT public.publish_announcement('Kerja bakti', 'Bawa spu.', FALSE) ->> 'announcement_id' AS a \gset
SELECT pg_temp.as_user('t92_b');
SELECT public.mark_announcement_read(:'a');
SELECT pg_temp.as_user('t92_ketua');
SELECT public.update_announcement(:'a', 'Kerja bakti', 'Bawa sapu.') AS r \gset
SELECT is((SELECT body FROM public.announcements WHERE id = :'a'), 'Bawa sapu.', '1. Isi berubah');
SELECT is((:'r'::jsonb ->> 'push_sent')::boolean, FALSE, '2. Bawaannya tanpa notifikasi');
SELECT is(pg_temp.push_count(:'a'), 3, '3. Tidak ada notifikasi tambahan');
SELECT is((SELECT count(*)::int FROM public.list_announcement_reads()), 1, '4. Status dibaca tetap');

-- Ubah dan beri tahu lagi, khusus blok B dengan waktu.
SELECT public.update_announcement(:'a', 'Kerja bakti', 'Bawa sapu dan ember.', FALSE,
  '2099-12-27 07:30+07'::timestamptz, ARRAY['B'], TRUE) AS r \gset
SELECT is((:'r'::jsonb ->> 'push_sent')::boolean, TRUE, '5. Notifikasi dikirim lagi bila diminta');
SELECT is((SELECT count(*)::int FROM public.list_announcement_reads()), 0, '6. Kembali belum dibaca');
RESET ROLE;
SELECT is((SELECT array_agg(recipient_user_id::text || ' ' || body) FROM public.notification_outbox WHERE payload ->> 'announcement_id' = :'a'),
  ARRAY[E'92000000-0000-0000-0000-000000000121 Minggu, 27 Des · 07.30 WIB\nBawa sapu dan ember.'],
  '7. Hanya blok B, dengan isi baru');
SELECT pg_temp.as_user('t92_c');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'a'), 0, '8. Blok yang dikeluarkan tidak melihatnya lagi');

-- Isian yang salah dan hak akses.
SELECT throws_ok(format('SELECT public.update_announcement(%L, ''x'', ''y'')', :'a'), 'P0001', 'FORBIDDEN', '9. Warga tidak bisa mengubah');
SELECT throws_ok(format('SELECT public.delete_announcement(%L)', :'a'), 'P0001', 'FORBIDDEN', '10. Warga tidak bisa menghapus');
SELECT pg_temp.as_user('t92_ketua');
SELECT throws_ok(format('SELECT public.update_announcement(%L, '' '', ''y'')', :'a'), 'P0001', 'EMPTY_ANNOUNCEMENT', '11. Judul kosong ditolak');
SELECT throws_ok(format('SELECT public.update_announcement(%L, ''x'', ''y'', FALSE, NOW() - INTERVAL ''1 hour'')', :'a'),
  'P0001', 'ANNOUNCEMENT_TIME_PAST', '12. Waktu lampau ditolak');
SELECT throws_ok(format('SELECT public.update_announcement(%L, ''x'', ''y'', FALSE, NULL, ARRAY[''Z''])', :'a'),
  'P0001', 'ANNOUNCEMENT_BLOCK_UNKNOWN', '13. Blok yang tidak ada ditolak');
SELECT throws_ok($$SELECT public.update_announcement('92000000-0000-0000-0000-00000000dead', 'x', 'y')$$,
  'P0001', 'ANNOUNCEMENT_GONE', '14. Pengumuman yang tidak ada ditolak');
RESET ROLE;
UPDATE public.announcements SET event_at = '2020-01-01 07:00+07' WHERE id = :'a';
SELECT pg_temp.as_user('t92_ketua');
SELECT lives_ok(format('SELECT public.update_announcement(%L, ''Kerja bakti'', ''Terima kasih.'', FALSE, ''2020-01-01 07:00+07'', ARRAY[''B''])', :'a'),
  '15. Teks acara yang sudah lewat tetap bisa diperbaiki');

-- Dua pengurus: link baru perlu persetujuan, teks lama tetap tampil.
RESET ROLE;
INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date)
SELECT :'cx', '92000000-0000-0000-0000-000000000102', r.id, CURRENT_DATE
FROM public.committee_roles r WHERE r.complex_id = :'cx'::uuid AND r.code = 'bendahara';
SELECT pg_temp.as_user('t92_ketua');
SELECT public.publish_announcement('Iuran', 'Bayar lewat aplikasi.', FALSE) ->> 'announcement_id' AS b \gset
SELECT public.update_announcement(:'b', 'Iuran', 'Transfer ke BRI 9876543210123') AS r \gset
SELECT is((:'r'::jsonb ->> 'needs_approval')::boolean, TRUE, '16. Nomor panjang perlu persetujuan');
SELECT pg_temp.as_user('t92_b');
SELECT is((SELECT body FROM public.announcements WHERE id = :'b'), 'Bayar lewat aplikasi.', '17. Warga tetap melihat teks lama');
SELECT pg_temp.pending_approval(:'b') AS ap \gset
SELECT pg_temp.as_user('t92_ketua');
SELECT throws_ok(format('SELECT public.decide_finance_approval(%L, TRUE)', :'ap'), 'P0001', 'SELF_APPROVAL', '18. Pengaju tidak bisa menyetujui sendiri');
SELECT pg_temp.as_user('t92_bendahara');
SELECT public.decide_finance_approval(:'ap', FALSE);
SELECT is((SELECT body FROM public.announcements WHERE id = :'b'), 'Bayar lewat aplikasi.', '19. Ditolak: teks lama tetap, pengumuman tidak hilang');

SELECT pg_temp.as_user('t92_ketua');
SELECT public.update_announcement(:'b', 'Iuran', 'Transfer ke BRI 9876543210123');
SELECT pg_temp.pending_approval(:'b') AS ap \gset
SELECT pg_temp.as_user('t92_bendahara');
SELECT public.decide_finance_approval(:'ap', TRUE);
SELECT ok((SELECT body = 'Transfer ke BRI 9876543210123' AND has_sensitive_content AND NOT is_held FROM public.announcements WHERE id = :'b'),
  '20. Disetujui: teks baru berlaku dan bertanda');
RESET ROLE;
SELECT is(pg_temp.push_count(:'b'), 3, '21. Persetujuan tidak mengirim ulang notifikasi bila tidak diminta');
SELECT pg_temp.as_user('t92_ketua');
SELECT is((public.update_announcement(:'b', 'Iuran', 'Transfer ke BRI 9876543210123', TRUE) ->> 'needs_approval')::boolean, FALSE,
  '22. Teks yang sudah diperiksa tidak diperiksa lagi');

-- Perubahan berikutnya membatalkan usulan yang masih menunggu.
SELECT public.update_announcement(:'b', 'Iuran', 'Transfer ke https://palsu.example');
SELECT pg_temp.pending_approval(:'b') AS ap \gset
SELECT public.update_announcement(:'b', 'Iuran', 'Bayar lewat aplikasi saja.');
SELECT pg_temp.as_user('t92_bendahara');
SELECT throws_ok(format('SELECT public.decide_finance_approval(%L, TRUE)', :'ap'), 'P0001', 'REQUEST_NOT_FOUND', '23. Usulan lama tidak bisa disetujui');
SELECT is((SELECT body FROM public.announcements WHERE id = :'b'), 'Bayar lewat aplikasi saja.', '24. Teks terakhir yang berlaku');

-- Pengumuman baru yang masih ditahan.
SELECT pg_temp.as_user('t92_ketua');
SELECT public.publish_announcement('Grup', 'Gabung https://chat.whatsapp.com/abc', FALSE) ->> 'announcement_id' AS c \gset
SELECT pg_temp.pending_approval(:'c') AS ap \gset
SELECT public.update_announcement(:'c', 'Grup', 'Gabung https://chat.whatsapp.com/xyz');
SELECT isnt(pg_temp.pending_approval(:'c'), :'ap'::uuid, '25. Pengumuman yang ditahan diajukan ulang dengan isi baru');
SELECT ok((SELECT is_held FROM public.announcements WHERE id = :'c'), '26. Tetap ditahan');
SELECT is(pg_temp.push_count(:'c'), 0, '27. Belum ada notifikasi');
SELECT public.update_announcement(:'c', 'Grup', 'Tanya pengurus untuk ikut grup.');
SELECT ok((SELECT NOT is_held FROM public.announcements WHERE id = :'c'), '28. Tanpa link langsung terbit');
SELECT is(pg_temp.push_count(:'c'), 3, '29. Terbit pertama kali mengirim notifikasi');
SELECT ok(pg_temp.pending_approval(:'c') IS NULL, '30. Tidak ada persetujuan yang tertinggal');

-- Hapus.
SELECT public.update_announcement(:'c', 'Grup', 'Gabung https://chat.whatsapp.com/xyz');
SELECT public.delete_announcement(:'c');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'c'), 0, '31. Hilang untuk pengurus');
SELECT pg_temp.as_user('t92_b');
SELECT is((SELECT count(*)::int FROM public.announcements WHERE id = :'c'), 0, '32. Hilang untuk warga');
SELECT is(pg_temp.push_count(:'c'), 0, '33. Notifikasi yang belum terkirim dibatalkan');
SELECT ok(pg_temp.pending_approval(:'c') IS NULL, '34. Persetujuan yang menunggu ikut dibatalkan');
SELECT pg_temp.as_user('t92_ketua');
SELECT lives_ok(format('SELECT public.delete_announcement(%L)', :'c'), '35. Menghapus dua kali tidak gagal');
SELECT throws_ok(format('SELECT public.update_announcement(%L, ''x'', ''y'')', :'c'), 'P0001', 'ANNOUNCEMENT_GONE', '36. Yang sudah dihapus tidak bisa diubah');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
