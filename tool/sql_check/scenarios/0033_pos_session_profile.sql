-- 0033: HP pos yang sudah dipasangkan bisa membaca profil sesi dan daftar satpam.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0033","email":"ketua33@example.com"}';
CREATE TEMP TABLE c33 AS SELECT * FROM create_complex_v2('Komplek Tiga Tiga','Pak Ketua','081200003333','A','07','occupied','BCA','3333333333','Pak Ketua',100000,50000,'op_0033');
GRANT SELECT ON c33 TO PUBLIC;
SELECT guard_id FROM add_guard_quick('Pak Satpam Tiga Tiga', '', 'post_shared', 'permanent') \gset
DO $$ DECLARE v JSONB; BEGIN
  v := get_my_session_profile();
  ASSERT (v ->> 'is_pos_device')::boolean = FALSE, v::text;
  ASSERT v ->> 'full_name' = 'Pak Ketua', v::text;
END $$;

INSERT INTO pos_devices (complex_id, firebase_anon_sub, label)
SELECT complex_id, 'anon-pos-0033', 'HP Pos Gerbang' FROM c33;
SET request.jwt.claims = '{"sub":"anon-pos-0033"}';
DO $$ DECLARE v JSONB; BEGIN
  v := get_my_session_profile();
  ASSERT (v ->> 'has_active_complex')::boolean, v::text;
  ASSERT (v ->> 'is_pos_device')::boolean, v::text;
  ASSERT v ->> 'complex_id' = (SELECT complex_id FROM c33)::text, v::text;
  ASSERT v ->> 'full_name' = 'HP Pos Gerbang', v::text;
  ASSERT v ->> 'primary_role' = 'satpam', v::text;
  ASSERT v ->> 'user_id' IS NULL, v::text;
END $$;

-- Sesi yang belum punya komplek tetap mendapat jawaban, bukan error.
SET request.jwt.claims = '{"sub":"uid-baru-0033"}';
DO $$ BEGIN
  ASSERT NOT (get_my_session_profile() ->> 'has_active_complex')::boolean;
END $$;
SELECT 'pos_session_profile OK';
