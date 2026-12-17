-- supabase/tests/76_audit_log_terbaca_test.sql
-- 0119: riwayat perubahan pengurus tanpa catatan ganda, hanya kolom yang berubah,
-- nama pelaku, dan nomor HP disamarkan.
BEGIN;
SELECT plan(14);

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
      'email_verified', TRUE,
      'firebase', jsonb_build_object('sign_in_provider', 'google.com')
    )::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t76_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T76', 'Ketua T76', '081276000101',
  'A', '01', 'occupied', 'BCA', '4112227776', 'Ketua T76',
  100000, 50000, 'op-t76-create'
) \gset
SELECT public.create_committee_invite('bendahara', '081276000102') AS inv_b \gset
RESET ROLE;

SELECT id AS house FROM houses WHERE complex_id = :'cx' AND block = 'A' \gset
SELECT id AS ketua FROM users WHERE complex_id = :'cx' AND full_name = 'Ketua T76' \gset

-- 1-2. Nomor HP undangan pengurus disamarkan.
SELECT is(
  (SELECT new_value ->> 'target_phone' FROM audit_logs
   WHERE complex_id = :'cx' AND module = 'committee' AND new_value ? 'target_phone'
   ORDER BY created_at DESC LIMIT 1),
  '••••0102',
  '1. Nomor HP calon pengurus di audit hanya 4 digit terakhir'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM audit_logs WHERE complex_id = :'cx'
              AND (coalesce(old_value::text, '') LIKE '%081276000102%'
                   OR coalesce(new_value::text, '') LIKE '%081276000102%')),
  '2. Nomor HP lengkap tidak tersimpan di audit'
);

-- 3-6. Ubah alamat rumah lewat RPC: satu catatan terbaca, tanpa "UPDATE" mentah.
SELECT count(*)::int AS before_house FROM audit_logs WHERE target_id = :'house' \gset
SELECT pg_temp.as_user('t76_ketua');
SELECT public.update_house_details(:'house', 'G', '3');
RESET ROLE;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT is(
  (SELECT count(*)::int FROM audit_logs WHERE target_id = :'house') - :before_house,
  1,
  '3. Satu perubahan rumah tercatat satu kali saja'
);
SELECT is(
  (SELECT string_agg(action, ' | ') FROM audit_logs WHERE target_id = :'house' AND action LIKE 'Ubah data rumah%'),
  'Ubah data rumah A-01 → G-3',
  '4. Judul menyebut alamat lama dan baru'
);
SELECT is(
  (SELECT actor_label FROM audit_logs WHERE target_id = :'house' AND action LIKE 'Ubah data rumah%'),
  'Ketua T76',
  '5. Pelaku tertulis dengan namanya, bukan "Pengurus"'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM audit_logs WHERE complex_id = :'cx' AND action IN ('INSERT', 'UPDATE', 'DELETE')),
  '6. Tidak ada judul mentah INSERT/UPDATE/DELETE'
);

-- 7-9. Perubahan langsung tanpa RPC: hanya kolom yang berubah, judul terbaca.
SELECT set_config('app.audited_targets', '', TRUE);
UPDATE houses SET status = 'rented' WHERE id = :'house';
SET CONSTRAINTS ALL IMMEDIATE;
SELECT ok(
  EXISTS (SELECT 1 FROM audit_logs WHERE target_id = :'house'
          AND new_value = '{"status": "rented"}'::jsonb),
  '7. Catatan otomatis hanya berisi kolom yang berubah'
);
SELECT is(
  (SELECT old_value FROM audit_logs WHERE target_id = :'house' AND new_value = '{"status": "rented"}'::jsonb),
  '{"status": "occupied"}'::jsonb,
  '8. Nilai lamanya juga hanya kolom yang berubah'
);
SELECT is(
  (SELECT action FROM audit_logs WHERE target_id = :'house' AND new_value = '{"status": "rented"}'::jsonb),
  'Ubah data rumah G-3',
  '9. Catatan otomatis memakai judul berbahasa Indonesia'
);

-- 10. UPDATE tanpa perubahan apa pun tidak menulis catatan.
SELECT count(*)::int AS before_noop FROM audit_logs WHERE target_id = :'house' \gset
UPDATE houses SET block = block WHERE id = :'house';
SET CONSTRAINTS ALL IMMEDIATE;
SELECT is(
  (SELECT count(*)::int FROM audit_logs WHERE target_id = :'house'),
  :before_noop,
  '10. UPDATE tanpa perubahan tidak dicatat'
);

-- 11-13. Catatan RPC lama dengan label umum dan HP bersarang dirapikan.
INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
VALUES (:'cx', :'ketua', 'Pengurus', 'committee', 'Uji T76', 'users',
        '{"detail": {"phone": "0812-7600-0109"}, "phone_mode": "own"}'::jsonb);
SELECT is(
  (SELECT actor_label FROM audit_logs WHERE complex_id = :'cx' AND action = 'Uji T76'),
  'Ketua T76',
  '11. Label "Pengurus" diganti nama pelakunya'
);
SELECT is(
  (SELECT new_value #>> '{detail,phone}' FROM audit_logs WHERE complex_id = :'cx' AND action = 'Uji T76'),
  '••••0109',
  '12. Nomor HP di dalam objek bersarang juga disamarkan'
);
SELECT is(
  (SELECT new_value ->> 'phone_mode' FROM audit_logs WHERE complex_id = :'cx' AND action = 'Uji T76'),
  'own',
  '13. Nilai berkunci phone yang bukan nomor tidak diubah'
);

-- 14. Fungsi pembantu tidak bisa dipanggil aplikasi.
SELECT ok(
  NOT has_function_privilege('authenticated', 'app.audit_mask_phones(jsonb)', 'EXECUTE'),
  '14. Fungsi penyamar HP hanya untuk server'
);

SELECT * FROM finish();
ROLLBACK;
