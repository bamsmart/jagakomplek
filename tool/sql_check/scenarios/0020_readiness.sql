-- Tahap 4: kesiapan komplek dihitung di server.
\set ON_ERROR_STOP 1
SET request.jwt.claims = '{"sub":"uid-ketua-0020","email":"ketua20@example.com"}';
CREATE TEMP TABLE c20 AS SELECT * FROM create_complex_v2('Komplek Dua Puluh','Pak Ketua','081200002020','A','03','occupied','BCA','2020202020','Pak Ketua',100000,50000,'op_0020');
DO $$
DECLARE v JSONB; v_acc UUID; v_acc2 UUID; v_link UUID;
BEGIN
  v := get_complex_readiness();
  ASSERT (v->>'rekening')::boolean, v::text;
  ASSERT NOT (v->>'pengurus_bergabung')::boolean AND NOT (v->>'saldo_awal')::boolean, v::text;
  ASSERT NOT (v->>'satpam_terdaftar')::boolean AND NOT (v->>'link_warga_dibagikan')::boolean, v::text;

  SELECT id INTO v_acc FROM bank_accounts WHERE complex_id = (SELECT complex_id FROM c20);
  -- rekening satu-satunya tidak bisa dinonaktifkan
  BEGIN
    PERFORM deactivate_bank_account(v_acc);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'LAST_ACCOUNT', SQLERRM; END;
  v_acc2 := upsert_bank_account(NULL, 'mandiri', '1300-0123-4567', 'Bu Sari', 'Bendahara');
  BEGIN
    PERFORM upsert_bank_account(NULL, 'BRI', '130001234567', 'Bu Sari');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'DUPLICATE_ACCOUNT', SQLERRM; END;
  PERFORM upsert_bank_account(v_acc, 'BCA', '2020202021', 'Pak Ketua Baru');
  ASSERT (SELECT holder_name FROM bank_accounts WHERE id = v_acc) = 'Pak Ketua Baru';
  PERFORM deactivate_bank_account(v_acc2);

  PERFORM set_opening_balance(v_acc, 2500000, NULL, TRUE);
  PERFORM set_opening_balance(v_acc, 2750000);
  ASSERT (SELECT amount_idr FROM opening_balances WHERE bank_account_id = v_acc) = 2750000;
  BEGIN
    PERFORM set_opening_balance(v_acc, -1);
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_AMOUNT', SQLERRM; END;

  BEGIN
    PERFORM upsert_complex_link(NULL, 'whatsapp', 'Grup WA', 'http://chat.whatsapp.com/x');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_LINK', SQLERRM; END;
  v_link := upsert_complex_link(NULL, 'whatsapp', 'Grup WA Warga', 'https://chat.whatsapp.com/abc');
  PERFORM upsert_complex_link(NULL, 'emergency_number', 'Polsek', '(021) 110');

  BEGIN
    PERFORM set_setup_item_dismissed('saldo_awal');
    RAISE EXCEPTION 'harusnya ditolak';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'INVALID_SETUP_ITEM', SQLERRM; END;
  PERFORM set_setup_item_dismissed('tunggakan_lama');
  PERFORM set_setup_item_dismissed('tunggakan_lama');
  PERFORM set_setup_item_dismissed('impor_excel');
  PERFORM set_setup_item_dismissed('impor_excel', FALSE);
  PERFORM mark_resident_link_shared();

  v := get_complex_readiness();
  ASSERT (v->>'saldo_awal')::boolean AND (v->>'info_komplek')::boolean, v::text;
  ASSERT (v->>'link_warga_dibagikan')::boolean, v::text;
  ASSERT v->'dismissed' = '["tunggakan_lama"]'::jsonb, v::text;
  PERFORM delete_complex_link(v_link);
END $$;

-- warga biasa tidak bisa membaca kesiapan
SET request.jwt.claims = '{"sub":"uid-orang-lain-0020","email":"x@example.com"}';
DO $$ BEGIN
  PERFORM get_complex_readiness();
  RAISE EXCEPTION 'harusnya ditolak';
EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'FORBIDDEN', SQLERRM; END $$;
SELECT 'readiness OK';
