-- supabase/tests/80_kelola_satpam_test.sql
-- pgTAP: ubah, nonaktifkan, aktifkan lagi, dan hapus satpam di server (0128).

BEGIN;
SELECT plan(14);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('g80_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek Satpam 80', 'Ketua 80', '0811000080', 100000, 50000) \gset
RESET ROLE;

INSERT INTO users (id, complex_id, auth_uid, full_name, phone, primary_role, is_approved) VALUES
  ('80800000-0000-0000-0000-000000000101', :'cx', 'g80_warga', 'Warga 80', '08120080', 'warga', TRUE),
  ('80800000-0000-0000-0000-000000000102', :'cx', NULL, 'Satpam Lama', '081300800001', 'satpam', TRUE),
  ('80800000-0000-0000-0000-000000000103', :'cx', NULL, 'Satpam Baru', '081300800002', 'satpam', TRUE),
  ('80800000-0000-0000-0000-000000000104', :'cx', NULL, 'Satpam Lain', '081300800003', 'satpam', TRUE);

INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date) VALUES
  ('80800000-0000-0000-0000-000000000201', :'cx', '80800000-0000-0000-0000-000000000102', 'permanent', 'post_shared', 'hash', DATE '2026-01-01'),
  ('80800000-0000-0000-0000-000000000202', :'cx', '80800000-0000-0000-0000-000000000103', 'reserve', 'post_shared', 'hash', DATE '2026-01-01'),
  ('80800000-0000-0000-0000-000000000203', :'cx', '80800000-0000-0000-0000-000000000104', 'permanent', 'post_shared', 'hash', DATE '2026-01-01');

INSERT INTO shifts (complex_id, code, label, start_hour, end_hour)
VALUES (:'cx', 'pagi', 'Pagi', 7, 15)
ON CONFLICT (complex_id, code) DO NOTHING;
SELECT id AS shift_id FROM shifts WHERE complex_id = :'cx' AND code = 'pagi' \gset

-- Satpam Lama punya jadwal terbit besok.
INSERT INTO shift_assignments (id, complex_id, shift_date, shift_id, guard_id, is_published) VALUES
  ('80800000-0000-0000-0000-000000000301', :'cx',
   (NOW() AT TIME ZONE 'Asia/Jakarta')::date + 1, :'shift_id',
   '80800000-0000-0000-0000-000000000201', TRUE);

-- 1. Warga biasa tidak boleh.
SELECT pg_temp.as_user('g80_warga');
SELECT throws_ok(
  $$SELECT set_guard_active('80800000-0000-0000-0000-000000000201', FALSE)$$,
  'P0001', 'FORBIDDEN',
  'warga tidak bisa menonaktifkan satpam'
);
RESET ROLE;

SELECT pg_temp.as_user('g80_ketua');

-- 2-4. Ubah data satpam tersimpan di server.
SELECT lives_ok(
  $$SELECT update_guard_profile('80800000-0000-0000-0000-000000000202',
      'Satpam Baru Sekali', '081300800009', 'post_shared', 'permanent', 3000000, 150000)$$,
  'ketua bisa mengubah data satpam'
);
SELECT is(
  (SELECT u.full_name FROM guards g JOIN users u ON u.id = g.user_id
   WHERE g.id = '80800000-0000-0000-0000-000000000202'),
  'Satpam Baru Sekali',
  'nama satpam berubah di server'
);
SELECT is(
  (SELECT guard_type FROM guards WHERE id = '80800000-0000-0000-0000-000000000202'),
  'permanent',
  'jenis satpam berubah di server'
);

-- 5. Nomor HP satpam aktif lain ditolak.
SELECT throws_ok(
  $$SELECT update_guard_profile('80800000-0000-0000-0000-000000000202',
      'Satpam Baru Sekali', '081300800003', 'post_shared', 'permanent')$$,
  'P0001', 'DUPLICATE_PHONE',
  'nomor HP satpam lain ditolak'
);

-- 6. Pindah ke HP pribadi membuat link undangan.
SELECT isnt(
  update_guard_profile('80800000-0000-0000-0000-000000000202',
    'Satpam Baru Sekali', '081300800009', 'personal', 'permanent') ->> 'invite_code',
  NULL,
  'pindah ke HP pribadi membuat link undangan'
);

-- 7-9. Nonaktifkan: tersimpan, jadwal besok dikosongkan.
SELECT is(
  (set_guard_active('80800000-0000-0000-0000-000000000201', FALSE) ->> 'released_shifts')::int,
  1,
  'jadwal mulai besok dikosongkan'
);
SELECT is(
  (SELECT is_active FROM guards WHERE id = '80800000-0000-0000-0000-000000000201'),
  FALSE,
  'satpam nonaktif di server'
);
SELECT is(
  (SELECT guard_id FROM shift_assignments WHERE id = '80800000-0000-0000-0000-000000000301'),
  NULL,
  'slot jadwal menunggu pengganti'
);

-- 10. Aktifkan lagi.
SELECT lives_ok(
  $$SELECT set_guard_active('80800000-0000-0000-0000-000000000201', TRUE)$$,
  'ketua bisa mengaktifkan satpam lagi'
);
SELECT is(
  (SELECT is_active AND end_date IS NULL FROM guards WHERE id = '80800000-0000-0000-0000-000000000201'),
  TRUE,
  'satpam aktif lagi tanpa tanggal berhenti'
);

-- 12. Satpam dengan jadwal terbit tidak bisa dihapus permanen.
RESET ROLE;
UPDATE shift_assignments SET guard_id = '80800000-0000-0000-0000-000000000201'
WHERE id = '80800000-0000-0000-0000-000000000301';
SELECT pg_temp.as_user('g80_ketua');
SELECT throws_ok(
  $$SELECT delete_guard('80800000-0000-0000-0000-000000000201')$$,
  'P0001', 'GUARD_HAS_HISTORY',
  'satpam dengan jadwal tidak bisa dihapus'
);

-- 13-14. Satpam tanpa riwayat bisa dihapus.
SELECT lives_ok(
  $$SELECT delete_guard('80800000-0000-0000-0000-000000000203')$$,
  'satpam tanpa riwayat bisa dihapus'
);
SELECT is(
  (SELECT count(*)::int FROM guards WHERE id = '80800000-0000-0000-0000-000000000203'),
  0,
  'satpam terhapus dari server'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
