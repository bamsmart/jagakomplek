-- Tahap 2: undangan pengurus & satpam HP pribadi.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0018","email":"ketua18@example.com"}';
CREATE TEMP TABLE c AS SELECT * FROM create_complex_v2('Komplek Delapan Belas','Pak Ketua','081211112222','A','01','occupied','BRI','9988776655','Pak Ketua',100000,50000,'op_0018');
CREATE TEMP TABLE inv AS SELECT create_committee_invite('bendahara') AS code;
GRANT SELECT ON c, inv TO PUBLIC;

-- ketua tidak bisa mengundang ketua kedua
DO $$ BEGIN
  PERFORM create_committee_invite('ketua');
  RAISE EXCEPTION 'harusnya ditolak';
EXCEPTION WHEN raise_exception THEN
  ASSERT SQLERRM = 'INVALID_ROLE', SQLERRM;
END $$;

-- calon bendahara
SET request.jwt.claims = '{"sub":"uid-bendahara-0018","email":"b18@example.com"}';
DO $$
DECLARE v JSONB; i INT;
BEGIN
  v := preview_invite((SELECT code FROM inv));
  ASSERT v->>'status' = 'active' AND v->>'kind' = 'pengurus' AND v->>'role_code' = 'bendahara', v::text;
  ASSERT v->>'complex_name' = 'Komplek Delapan Belas', v::text;
  v := preview_invite((SELECT join_code FROM c));
  ASSERT v->>'kind' = 'warga', v::text;
  v := preview_invite('ZZZZZZZZ');
  ASSERT v->>'status' = 'not_found' AND v->'complex_name' IS NULL, v::text;
  -- tanpa rumah ditolak
  BEGIN
    PERFORM accept_committee_invite_v2((SELECT code FROM inv), 'Bu Bendahara', '081233334444', '', '', 'occupied');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_ADDRESS', SQLERRM; END;
  v := accept_committee_invite_v2('https://jagakomplek.pages.dev/gabung/' || (SELECT code FROM inv), 'Bu Bendahara', '0812-3333-4444', 'b', '3', 'rented');
  ASSERT (v->>'house_pending')::boolean, v::text;
  v := preview_invite((SELECT code FROM inv));
  ASSERT v->>'status' = 'used' AND v->'complex_name' IS NULL, v::text;
  -- batas percobaan: sudah 1 salah, 9 lagi masih boleh, ke-11 ditolak
  FOR i IN 1..9 LOOP PERFORM preview_invite('SALAH' || i); END LOOP;
  BEGIN
    PERFORM preview_invite('SALAH99');
    RAISE EXCEPTION 'harusnya dibatasi';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'TOO_MANY_ATTEMPTS', SQLERRM; END;
  -- tidak bisa menyetujui rumah sendiri (bendahara punya hak approve)
  BEGIN
    PERFORM approve_registration(
      (SELECT id FROM registration_requests WHERE complex_id = (SELECT complex_id FROM c) AND status = 'pending'), TRUE);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'SELF_APPROVAL', SQLERRM; END;
  ASSERT jsonb_array_length(list_committee_members()) = 2, list_committee_members()::text;
END $$;

-- ketua menyetujui rumah bendahara, membatalkan undangan, menambah satpam HP pribadi
SET request.jwt.claims = '{"sub":"uid-ketua-0018","email":"ketua18@example.com"}';
CREATE TEMP TABLE inv2 AS SELECT create_committee_invite('sekretaris') AS code;
CREATE TEMP TABLE g AS SELECT * FROM add_guard_quick('Pak Satpam Budi', '081255556666', 'personal');
GRANT SELECT ON inv2, g TO PUBLIC;
DO $$
DECLARE v_house UUID; v JSONB;
BEGIN
  v_house := approve_registration(
    (SELECT id FROM registration_requests WHERE complex_id = (SELECT complex_id FROM c) AND status = 'pending'), TRUE);
  ASSERT (SELECT status FROM houses WHERE id = v_house) = 'rented';
  PERFORM revoke_invite((SELECT code FROM inv2));
  v := list_invites();
  ASSERT jsonb_array_length(v) = 3, v::text;
  ASSERT (SELECT bool_and(m->>'has_house' = 'true') FROM jsonb_array_elements(list_committee_members()) m);
END $$;

SET request.jwt.claims = '{"sub":"uid-sekretaris-0018","email":"s18@example.com"}';
DO $$ BEGIN
  ASSERT preview_invite((SELECT code FROM inv2))->>'status' = 'revoked';
  PERFORM accept_committee_invite_v2((SELECT code FROM inv2), 'Pak Sekretaris', '081277778888', 'C', '9', 'occupied');
  RAISE EXCEPTION 'harusnya ditolak';
EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVITE_REVOKED', SQLERRM; END $$;

-- satpam: tanpa login ditolak, dengan Google terikat ke akunnya
RESET request.jwt.claims;
DO $$ BEGIN
  PERFORM accept_guard_invite((SELECT invite_code FROM g), '258014', 'hp-budi');
  RAISE EXCEPTION 'harusnya ditolak';
EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'NOT_SIGNED_IN', SQLERRM; END $$;
SET request.jwt.claims = '{"sub":"uid-satpam-0018","email":"budi@example.com"}';
DO $$
DECLARE v JSONB;
BEGIN
  v := preview_invite((SELECT invite_code FROM g));
  ASSERT v->>'kind' = 'satpam' AND v->>'guard_name' = 'Pak Satpam Budi', v::text;
  PERFORM accept_guard_invite((SELECT invite_code FROM g), '258014', 'hp-budi');
  v := get_my_session_profile();
  ASSERT v->>'primary_role' = 'satpam' AND v->>'guard_id' = (SELECT guard_id FROM g)::text, v::text;
END $$;
SELECT 'invites_v2 OK';
