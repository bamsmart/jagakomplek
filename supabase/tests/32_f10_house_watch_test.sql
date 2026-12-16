-- pgTAP tests for Migration 0070 (F-10 titip rumah):
--   privasi kontak darurat untuk satpam, satpam harus sedang bertugas,
--   hasil cek aman/kejanggalan, idempotensi dan batas 30 menit, aturan tanggal
--   kirim titipan, dan job harian.

BEGIN;
SELECT plan(26);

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

SELECT pg_temp.as_user('t32_ketua');
SELECT complex_id AS cx, house_id AS h_ketua
FROM public.create_complex_v2(
  'Komplek T32', 'Ketua T32', '081200003201',
  'A', '01', 'occupied', 'BCA', '3212223334', 'Ketua T32',
  100000, 50000, 'op-t32-create'
) \gset
RESET ROLE;
SELECT id AS uid_ketua FROM public.users WHERE auth_uid = 't32_ketua' \gset

INSERT INTO public.houses (id, complex_id, block, number, gang, unique_code, status)
VALUES
  ('32320000-0000-0000-0000-000000000011'::uuid, :'cx'::uuid, 'C', '11', 'C', 11, 'occupied'),
  ('32320000-0000-0000-0000-000000000012'::uuid, :'cx'::uuid, 'C', '12', 'C', 12, 'occupied');

INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES
  ('32320000-0000-0000-0000-000000000111'::uuid, :'cx'::uuid, 't32_warga_1', 'Warga Satu', '081200003211', 'warga', TRUE),
  ('32320000-0000-0000-0000-000000000112'::uuid, :'cx'::uuid, 't32_warga_1b', 'Warga Satu B', '081200003212', 'warga', TRUE),
  ('32320000-0000-0000-0000-000000000113'::uuid, :'cx'::uuid, 't32_warga_2', 'Warga Dua', '081200003213', 'warga', TRUE),
  ('32320000-0000-0000-0000-000000000121'::uuid, :'cx'::uuid, 't32_satpam', 'Satpam Libur', '081200003221', 'satpam', TRUE);

INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, is_active)
VALUES
  (:'cx'::uuid, '32320000-0000-0000-0000-000000000011'::uuid, '32320000-0000-0000-0000-000000000111'::uuid, 'owner', TRUE),
  (:'cx'::uuid, '32320000-0000-0000-0000-000000000011'::uuid, '32320000-0000-0000-0000-000000000112'::uuid, 'owner', TRUE),
  (:'cx'::uuid, '32320000-0000-0000-0000-000000000012'::uuid, '32320000-0000-0000-0000-000000000113'::uuid, 'owner', TRUE);

-- Satpam dengan akun sendiri tapi tidak sedang absen masuk.
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES (
  '32320000-0000-0000-0000-000000000221'::uuid, :'cx'::uuid,
  '32320000-0000-0000-0000-000000000121'::uuid, 'permanent', 'personal',
  crypt('739204', gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date
);

-- HP Pos aktif. AB-11: dianggap bertugas hanya saat ada satpam yang masuk shift di HP itu.
INSERT INTO public.pos_devices (complex_id, firebase_anon_sub, label, paired_by)
VALUES (:'cx'::uuid, 't32_pos', 'HP Pos T32', :'uid_ketua'::uuid);
INSERT INTO public.users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved)
VALUES ('32320000-0000-0000-0000-000000000122'::uuid, :'cx'::uuid, 't32_satpam_pos', 'Satpam Pos', '081200003222', 'satpam', TRUE);
INSERT INTO public.guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
VALUES (
  '32320000-0000-0000-0000-000000000222'::uuid, :'cx'::uuid,
  '32320000-0000-0000-0000-000000000122'::uuid, 'permanent', 'post_shared',
  crypt('615283', gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date
);
INSERT INTO public.shifts (id, complex_id, code, label, start_hour, end_hour)
VALUES ('32320000-0000-0000-0000-000000000501'::uuid, :'cx'::uuid, 'pagi', 'Shift Uji', 0, 8)
ON CONFLICT (complex_id, code) DO NOTHING;
INSERT INTO public.shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot, is_published)
SELECT '32320000-0000-0000-0000-000000000601'::uuid, :'cx'::uuid, (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
       s.id, '32320000-0000-0000-0000-000000000222'::uuid, FALSE, TRUE
FROM public.shifts s WHERE s.complex_id = :'cx'::uuid AND s.code = 'pagi';
INSERT INTO public.attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub)
VALUES (:'cx'::uuid, '32320000-0000-0000-0000-000000000601'::uuid,
        '32320000-0000-0000-0000-000000000222'::uuid, NOW(), 'selfies/t32.jpg', 't32_pos');

-- ---------------------------------------------------------------------------
-- Kirim titipan
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t32_warga_1');
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('32320000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 61)
  ),
  'P0001', 'DURATION_TOO_LONG',
  '1. Titipan lebih dari 60 hari ditolak'
);
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('32320000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date - 3),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 3)
  ),
  'P0001', 'INVALID_DATES',
  '2. Tanggal berangkat lebih dari sehari lalu ditolak'
);
SELECT public.submit_house_watch(
  '32320000-0000-0000-0000-000000000011'::uuid,
  ((NOW() AT TIME ZONE 'Asia/Jakarta')::date - 1),
  ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 5),
  'Ada kucing di dalam',
  '081299993201',
  '32320000-0000-0000-0000-000000000701'::uuid
) AS watch_1 \gset
SELECT ok(:'watch_1'::uuid IS NOT NULL, '3. Berangkat kemarin masih diterima');
RESET ROLE;

-- Anggota rumah kedua tidak bisa membuat titipan yang tumpang tindih.
SELECT pg_temp.as_user('t32_warga_1b');
SELECT throws_ok(
  format(
    $q$SELECT public.submit_house_watch('32320000-0000-0000-0000-000000000011'::uuid, %L::date, %L::date)$q$,
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 2),
    ((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 9)
  ),
  'P0001', 'WATCH_OVERLAP',
  '4. Anggota rumah lain kena WATCH_OVERLAP'
);
RESET ROLE;

-- ---------------------------------------------------------------------------
-- Akses satpam
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t32_pos');
SELECT is(
  (SELECT count(*)::int FROM public.house_watches),
  0,
  '5. HP Pos tidak membaca tabel house_watches langsung'
);
SELECT is(
  (SELECT count(*)::int FROM public.list_active_house_watches()),
  1,
  '6. HP Pos melihat titipan yang berlaku hari ini lewat list_active_house_watches'
);
SELECT is(
  (SELECT r->>'emergency_contact' FROM public.list_active_house_watches() r LIMIT 1),
  '',
  '7. Kontak darurat disembunyikan dari satpam'
);
SELECT throws_ok(
  format($q$SELECT public.get_house_watch_contact(%L::uuid)$q$, :'watch_1'),
  'P0001', 'CONTACT_LOCKED',
  '8. Satpam belum bisa membuka kontak sebelum ada kejanggalan'
);
RESET ROLE;

SELECT pg_temp.as_user('t32_satpam');
SELECT throws_ok(
  'SELECT * FROM public.list_active_house_watches()',
  'P0001', 'FORBIDDEN',
  '9. Satpam yang tidak sedang bertugas tidak bisa melihat daftar titipan'
);
SELECT throws_ok(
  $q$SELECT public.mark_entrusted_checked('32320000-0000-0000-0000-000000000011'::uuid, '', NULL)$q$,
  'P0001', 'NOT_ON_DUTY',
  '10. Satpam yang tidak bertugas tidak bisa mencatat cek'
);
RESET ROLE;

SELECT pg_temp.as_user('t32_warga_2');
SELECT throws_ok(
  'SELECT * FROM public.list_active_house_watches()',
  'P0001', 'FORBIDDEN',
  '11. Warga lain tidak bisa melihat daftar rumah kosong'
);
SELECT throws_ok(
  format($q$SELECT public.get_house_watch_contact(%L::uuid)$q$, :'watch_1'),
  'P0001', 'FORBIDDEN',
  '12. Warga lain tidak bisa membuka kontak darurat'
);
RESET ROLE;

-- ---------------------------------------------------------------------------
-- Catat cek
-- ---------------------------------------------------------------------------
SELECT pg_temp.as_user('t32_pos');
SELECT throws_ok(
  $q$SELECT public.mark_entrusted_checked('32320000-0000-0000-0000-000000000012'::uuid, '', NULL)$q$,
  'P0001', 'NO_ACTIVE_WATCH',
  '13. Rumah yang tidak dititipkan tidak bisa dicek'
);
SELECT throws_ok(
  $q$SELECT public.mark_entrusted_checked('32320000-0000-0000-0000-000000000011'::uuid, 'x', NULL, 'kejanggalan')$q$,
  'P0001', 'NOTE_REQUIRED',
  '14. Kejanggalan wajib dengan catatan'
);
SELECT public.mark_entrusted_checked(
  '32320000-0000-0000-0000-000000000011'::uuid, '', NULL, 'aman',
  '32320000-0000-0000-0000-000000000801'::uuid
) AS check_1 \gset
SELECT is(
  public.mark_entrusted_checked(
    '32320000-0000-0000-0000-000000000011'::uuid, '', NULL, 'aman',
    '32320000-0000-0000-0000-000000000801'::uuid
  ),
  :'check_1'::uuid,
  '15. Kirim ulang dengan id operasi sama mengembalikan cek yang sama'
);
SELECT is(
  public.mark_entrusted_checked('32320000-0000-0000-0000-000000000011'::uuid, '', NULL, 'aman'),
  :'check_1'::uuid,
  '16. Cek aman kedua dalam 30 menit tidak membuat baris baru'
);
SELECT public.mark_entrusted_checked(
  '32320000-0000-0000-0000-000000000011'::uuid, 'Pintu samping terbuka', NULL, 'kejanggalan'
) AS check_2 \gset
SELECT isnt(:'check_2'::uuid, :'check_1'::uuid, '17. Kejanggalan selalu tercatat walau baru dicek');
SELECT is(
  public.get_house_watch_contact(:'watch_1'::uuid),
  '081299993201',
  '18. Setelah kejanggalan, satpam bisa membuka kontak darurat'
);
RESET ROLE;

SELECT is(
  (SELECT count(*)::int FROM public.house_watch_checks WHERE house_watch_id = :'watch_1'::uuid),
  2,
  '19. Hanya dua cek yang tersimpan'
);
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
    WHERE complex_id = :'cx'::uuid AND payload->>'type' = 'house_watch_issue'
      AND recipient_user_id IN ('32320000-0000-0000-0000-000000000111'::uuid, '32320000-0000-0000-0000-000000000112'::uuid)),
  2,
  '20. Kedua penghuni langsung dikabari soal kejanggalan'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.audit_logs
    WHERE complex_id = :'cx'::uuid AND action = 'Lihat kontak darurat titip rumah'
  ),
  '21. Pembukaan kontak oleh satpam tercatat di audit log'
);

-- Penghuni tetap bisa membaca kontaknya sendiri.
SELECT pg_temp.as_user('t32_warga_1');
SELECT is(
  (SELECT emergency_contact FROM public.house_watches WHERE id = :'watch_1'::uuid),
  '081299993201',
  '22. Penghuni tetap membaca titipannya sendiri lengkap'
);
RESET ROLE;

-- ---------------------------------------------------------------------------
-- Job harian
-- ---------------------------------------------------------------------------
SELECT app.job_house_watch_daily(((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 1)) AS job_0 \gset
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
    WHERE payload->>'type' = 'house_watch_summary' AND payload->>'watch_id' = :'watch_1'
      AND recipient_user_id = '32320000-0000-0000-0000-000000000111'::uuid),
  1,
  '25. Pagi hari penghuni dapat ringkasan cek semalam'
);
SELECT app.job_house_watch_daily(((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 1));
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
    WHERE payload->>'type' = 'house_watch_summary' AND payload->>'watch_id' = :'watch_1'),
  1,
  '26. Job yang jalan dua kali di hari sama tidak mengirim ringkasan ganda'
);
SELECT app.job_house_watch_daily(((NOW() AT TIME ZONE 'Asia/Jakarta')::date + 7)) AS job_1 \gset
SELECT is(
  (SELECT status FROM public.house_watches WHERE id = :'watch_1'::uuid),
  'completed',
  '23. Job harian menyelesaikan titipan yang lewat tanggal pulang'
);
SELECT is(
  (SELECT count(*)::int FROM public.notification_outbox
    WHERE payload->>'type' = 'house_watch_ended' AND payload->>'watch_id' = :'watch_1'),
  1,
  '24. Penghuni disapa selamat datang kembali sekali'
);

SELECT * FROM finish();
ROLLBACK;
