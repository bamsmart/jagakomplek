-- 0130_jaga_uang_kas_dan_pembayaran.sql
-- Audit uang sebelum rilis. Yang ditutup:
--   1. Kiriman ulang yang tiba bersamaan (sinyal lambat, ketuk dua kali)
--      mencatat pemasukan, transfer, dan iuran tunai sebagian dua kali.
--   2. Saldo awal terhitung dobel bila diisi setelah ada transaksi.
--   3. Rumah yang lunas pra-aplikasi ditagih lagi oleh tagihan otomatis.
--   4. Saldo rumah tidak pernah memotong tagihan yang sudah terbit, padahal
--      aplikasi sudah menguranginya dari nominal transfer warga.
--   5. Bukti yang masih menunggu tidak melunasi tagihannya bila tagihan itu
--      sempat kembali ke "belum lunas".
--   6. Kasbon aktif tanpa uang keluar, dan potongan kasbon di atas sisanya.

CREATE OR REPLACE FUNCTION app.lock_operation(p_operation_id UUID)
RETURNS VOID
LANGUAGE sql
SET search_path TO 'public'
AS $$
  SELECT pg_advisory_xact_lock(hashtextextended('op:' || p_operation_id::text, 0));
$$;
REVOKE ALL ON FUNCTION app.lock_operation(UUID) FROM PUBLIC;

-- Pemasukan lain: kiriman kedua dengan nomor operasi sama menunggu, lalu memakai hasil pertama.
CREATE OR REPLACE FUNCTION public.record_other_income(p_bank_account_id uuid, p_category text, p_amount_idr bigint, p_description text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_tx_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat pemasukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal harus lebih dari 0.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening tidak ditemukan atau nonaktif.';
  END IF;
  PERFORM app.lock_operation(v_op_id);
  SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'record_other_income'
    AND user_id = v_user_id AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'transaction_id') THEN
    RETURN (v_existing->>'transaction_id')::UUID;
  END IF;
  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    v_complex_id, p_bank_account_id, 'income', left(btrim(COALESCE(p_category, 'Pemasukan Lain')), 60),
    p_amount_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE, left(btrim(COALESCE(p_description, '')), 300), v_user_id
  )
  RETURNING id INTO v_tx_id;
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (v_op_id, v_complex_id, v_user_id, 'record_other_income', jsonb_build_object('transaction_id', v_tx_id))
  ON CONFLICT DO NOTHING;
  RETURN v_tx_id;
END;
$function$;

-- Transfer antar rekening: kunci nomor operasi dan kedua rekening.
CREATE OR REPLACE FUNCTION public.create_account_transfer(p_from_account_id uuid, p_to_account_id uuid, p_amount_idr bigint, p_note text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_clean_note TEXT := left(btrim(COALESCE(p_note, 'Transfer antar rekening')), 300);
  v_from_balance BIGINT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat melakukan transfer.';
  END IF;
  IF p_from_account_id = p_to_account_id THEN
    RAISE EXCEPTION 'SAME_ACCOUNT: Pilih rekening asal dan tujuan yang berbeda.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal transfer harus lebih dari 0.';
  END IF;
  PERFORM app.lock_operation(v_op_id);
  IF EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND operation_type = 'account_transfer'
      AND user_id = v_user_id AND client_operation_id = v_op_id
  ) THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_from_account_id AND complex_id = v_complex_id)
     OR NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_to_account_id AND complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening asal atau tujuan tidak ditemukan atau nonaktif.';
  END IF;
  -- Dua transfer berbeda tidak boleh membaca saldo yang sama lalu sama-sama lolos.
  PERFORM 1 FROM public.bank_accounts
  WHERE id IN (p_from_account_id, p_to_account_id) AND complex_id = v_complex_id
  ORDER BY id FOR UPDATE;
  v_from_balance := COALESCE(app.bank_account_balance(p_from_account_id), 0);
  IF v_from_balance < p_amount_idr THEN
    RAISE EXCEPTION 'INSUFFICIENT_BALANCE: Saldo rekening asal tidak mencukupi untuk transfer.';
  END IF;
  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES
    (v_complex_id, p_from_account_id, 'expense', 'Transfer Keluar', p_amount_idr, v_today, v_clean_note, v_user_id),
    (v_complex_id, p_to_account_id, 'income', 'Transfer Masuk', p_amount_idr, v_today, v_clean_note, v_user_id);
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (v_op_id, v_complex_id, v_user_id, 'account_transfer', jsonb_build_object('ok', TRUE))
  ON CONFLICT DO NOTHING;
END;
$function$;

-- Pengeluaran: kiriman ulang yang tiba bersamaan mendapat hasil yang sama, bukan galat.
CREATE OR REPLACE FUNCTION public.record_expense_idempotent(p_client_operation_id uuid, p_bank_account_id uuid, p_category text, p_amount_idr bigint, p_description text, p_tx_date date, p_proof_url text DEFAULT NULL::text, p_linked_component_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_acc RECORD;
  v_tx_id UUID;
  v_current_balance BIGINT := 0;
  v_new_balance BIGINT := 0;
  v_result JSONB;
  v_needs_second BOOLEAN := FALSE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang dapat mencatat pengeluaran kas.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 OR length(trim(COALESCE(p_description, ''))) = 0 THEN
    RAISE EXCEPTION 'INVALID_EXPENSE';
  END IF;
  IF p_client_operation_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_EXPENSE' USING HINT = 'Nomor kiriman tidak ada. Buka ulang formulir pengeluaran.';
  END IF;
  PERFORM app.lock_operation(p_client_operation_id);
  SELECT result_payload INTO v_existing FROM sync_queue_receipts
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND operation_type = 'record_expense'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;
  IF p_tx_date > (NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_DATE' USING HINT = 'Tanggal pengeluaran tidak boleh di masa depan.';
  END IF;
  v_needs_second := p_amount_idr > app.complex_config_int(v_complex_id, 'expenseDualApprovalThresholdIdr', 1000000);
  SELECT id INTO v_acc FROM bank_accounts
  WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND';
  END IF;
  v_current_balance :=
    COALESCE((SELECT ob.amount_idr FROM opening_balances ob WHERE ob.bank_account_id = v_acc.id), 0)
    + COALESCE((
      SELECT SUM(CASE WHEN t.tx_type = 'expense' THEN -t.amount_idr ELSE t.amount_idr END)
      FROM transactions t WHERE t.complex_id = v_complex_id AND t.bank_account_id = v_acc.id
        AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL)
    ), 0);
  INSERT INTO transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date,
    description, proof_url, linked_component_id, requires_second_approval, input_by
  ) VALUES (
    v_complex_id, v_acc.id, 'expense', left(trim(COALESCE(p_category, 'Operasional')), 80), p_amount_idr,
    COALESCE(p_tx_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date), left(trim(p_description), 500),
    app.assert_own_upload(v_complex_id, 'expense-receipts', p_proof_url), p_linked_component_id, v_needs_second, v_user_id
  )
  RETURNING id INTO v_tx_id;
  -- Saldo baru berkurang setelah disetujui pengurus kedua.
  v_new_balance := v_current_balance - CASE WHEN v_needs_second THEN 0 ELSE p_amount_idr END;
  IF v_needs_second THEN
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id], 'Pengeluaran menunggu persetujuan kedua',
      format('%s %s. Buka Kas untuk menyetujui.', app.rupiah(p_amount_idr), left(trim(p_description), 80)),
      jsonb_build_object('type', 'expense_second_approval', 'transaction_id', v_tx_id)
    );
  END IF;
  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'transactions', 'transactions', v_tx_id, 'Input pengeluaran kas',
    jsonb_build_object('balance_idr', v_current_balance),
    jsonb_build_object('balance_idr', v_new_balance, 'amount_idr', p_amount_idr, 'description', left(trim(p_description), 160))
  );
  v_result := jsonb_build_object('transaction_id', v_tx_id, 'new_balance_idr', v_new_balance);
  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_user_id, 'record_expense', v_result);
  RETURN v_result;
END;
$function$;

-- Pembayaran yang dicatat pengurus (tunai dan transfer). Satu-satunya perubahan: kunci nomor operasi.
CREATE OR REPLACE FUNCTION public.record_committee_payment(p_house_id uuid, p_billing_months date[], p_payment_method text, p_bank_account_id uuid DEFAULT NULL::uuid, p_amount_idr bigint DEFAULT NULL::bigint, p_paid_at_date date DEFAULT NULL::date, p_proof_url text DEFAULT NULL::text, p_proof_sha256 text DEFAULT NULL::text, p_proof_dhash text DEFAULT NULL::text, p_bank_reference text DEFAULT NULL::text, p_sender_name text DEFAULT NULL::text, p_receiver_label text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_sub TEXT := app.current_sub();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_method TEXT := lower(btrim(COALESCE(p_payment_method, '')));
  v_channel TEXT;
  v_today_wib DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_paid_date DATE := COALESCE(p_paid_at_date, v_today_wib);
  v_months DATE[];
  v_unpaid_months DATE[];
  v_start_month DATE;
  v_dues_until DATE;
  v_m DATE;
  v_house RECORD;
  v_acc RECORD;
  v_opening_date DATE;
  v_clean_proof TEXT := nullif(btrim(COALESCE(p_proof_url, '')), '');
  v_clean_ref TEXT := nullif(left(btrim(COALESCE(p_bank_reference, '')), 120), '');
  v_ref_norm TEXT := app.normalize_bank_reference(p_bank_reference);
  v_clean_sha256 TEXT := lower(nullif(btrim(COALESCE(p_proof_sha256, '')), ''));
  v_clean_dhash TEXT := lower(nullif(btrim(COALESCE(p_proof_dhash, '')), ''));
  v_storage_obj RECORD;
  v_etag TEXT;
  v_size BIGINT;
  v_similar RECORD;
  v_remaining_bill BIGINT := 0;
  v_paid_bill_count INTEGER := 0;
  v_pay_amount BIGINT := 0;
  v_surplus BIGINT := 0;
  v_credit_status TEXT := 'none';
  v_credit_approval_id UUID := NULL;
  v_status TEXT;
  v_receipt TEXT;
  v_pay_id UUID;
  v_actor_name TEXT;
  v_receiver TEXT;
  v_sender TEXT := nullif(left(btrim(COALESCE(p_sender_name, '')), 120), '');
  v_notes TEXT := nullif(left(btrim(COALESCE(p_notes, '')), 300), '');
  v_remaining_alloc BIGINT := 0;
  v_alloc BIGINT := 0;
  v_new_paid BIGINT := 0;
  v_new_bill_status TEXT;
  v_bill RECORD;
  v_paid_bill_ids UUID[] := ARRAY[]::UUID[];
  v_superseded RECORD;
  v_member RECORD;
  v_months_label TEXT;
  v_constraint TEXT;
  v_result JSONB;
BEGIN
  -- 1. Identitas & peran eksekutif.
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ROLE'
      USING HINT = 'Hanya pengurus komplek yang dapat mencatat pembayaran warga.';
  END IF;

  IF p_client_operation_id IS NOT NULL THEN
    PERFORM app.lock_operation(p_client_operation_id);
  END IF;

  -- 2. Idempotensi penuh via `p_client_operation_id`.
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'record_committee_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND AND (v_existing ? 'payment_id') THEN
      RETURN v_existing;
    END IF;
  END IF;

  -- Rate limit ramah bendahara (120 pencatatan/jam per komplek).
  PERFORM app.check_rate_limit('record_committee_payment:' || v_complex_id::text, 120, INTERVAL '1 hour');

  -- 3. Validasi rumah & anti konflik kepentingan (`SELF_HOUSE`).
  SELECT id, block, number, status, merged_into_house_id
  INTO v_house
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CROSS_COMPLEX'
      USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;
  IF v_house.merged_into_house_id IS NOT NULL THEN
    RAISE EXCEPTION 'HOUSE_MERGED'
      USING HINT = 'Rumah ini sudah digabungkan ke rumah lain.';
  END IF;
  IF app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus dicatat oleh pengurus lain.';
  END IF;

  -- 4. Validasi metode & daftar bulan.
  IF v_method NOT IN ('transfer', 'cash') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_METHOD'
      USING HINT = 'Pilih metode pembayaran transfer bank atau tunai.';
  END IF;
  v_channel := CASE WHEN v_method = 'cash' THEN 'committee_cash' ELSE 'committee_transfer' END;

  SELECT ARRAY(
    SELECT DISTINCT date_trunc('month', m)::DATE
    FROM unnest(COALESCE(p_billing_months, ARRAY[]::DATE[])) AS m
    WHERE m IS NOT NULL
    ORDER BY 1 ASC
  ) INTO v_months;

  IF COALESCE(array_length(v_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED'
      USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  IF array_length(v_months, 1) > 24 THEN
    RAISE EXCEPTION 'TOO_MANY_MONTHS'
      USING HINT = 'Maksimal 24 bulan dalam satu kali pencatatan.';
  END IF;

  -- 5. Validasi tanggal mutasi (WIB).
  IF v_paid_date > v_today_wib THEN
    RAISE EXCEPTION 'INVALID_DATE'
      USING HINT = 'Tanggal penerimaan dana tidak boleh di masa depan.';
  END IF;

  -- 6. Validasi & pemilihan rekening bank / kas tunai.
  IF v_method = 'transfer' THEN
    IF p_bank_account_id IS NULL THEN
      RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
        USING HINT = 'Pilih rekening bank tujuan transfer.';
    END IF;
    SELECT id, bank_name, is_cash_register, is_active INTO v_acc
    FROM public.bank_accounts
    WHERE id = p_bank_account_id AND complex_id = v_complex_id;
    IF NOT FOUND OR NOT v_acc.is_active OR v_acc.is_cash_register THEN
      RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
        USING HINT = 'Rekening tujuan tidak valid, tidak aktif, atau merupakan akun kas tunai.';
    END IF;
  ELSE
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id, bank_name, is_cash_register, is_active INTO v_acc
      FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id;
      IF NOT FOUND OR NOT v_acc.is_active OR NOT v_acc.is_cash_register THEN
        RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
          USING HINT = 'Akun kas tunai tidak valid atau sudah tidak aktif.';
      END IF;
    ELSE
      SELECT id, bank_name, is_cash_register, is_active INTO v_acc
      FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND is_active = TRUE
      ORDER BY is_cash_register DESC, created_at ASC
      LIMIT 1;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
          USING HINT = 'Rekening/kas komplek tidak ditemukan.';
      END IF;
    END IF;
  END IF;

  -- Pagar anti dobel hitung Saldo Awal (`DATE_BEFORE_OPENING_BALANCE`).
  SELECT ob.balance_date INTO v_opening_date
  FROM public.opening_balances ob
  WHERE ob.complex_id = v_complex_id AND ob.bank_account_id = v_acc.id
  LIMIT 1;
  IF v_opening_date IS NOT NULL AND v_paid_date < v_opening_date THEN
    RAISE EXCEPTION 'DATE_BEFORE_OPENING_BALANCE'
      USING HINT = 'Tanggal mutasi lebih awal dari tanggal Saldo Awal rekening ini. Jika dananya sudah masuk di Saldo Awal, tandai sebagai Lunas Pra-Aplikasi agar saldo tidak terhitung ganda.';
  END IF;

  -- Pagar bulan tutup buku (`BOOK_CLOSED`).
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = v_complex_id
      AND date_trunc('month', pr.period_month)::DATE = date_trunc('month', v_paid_date)::DATE
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka dan tuliskan tanggal transfer asli di catatan.';
  END IF;

  -- 7. Validasi bukti & referensi transfer (`KP-1` + `AB-07`).
  IF v_method = 'transfer' AND v_clean_proof IS NULL
     AND (v_clean_ref IS NULL OR length(v_clean_ref) < 3) THEN
    RAISE EXCEPTION 'PROOF_OR_REF_REQUIRED'
      USING HINT = 'Lampirkan foto bukti transfer dari warga atau isi nomor referensi mutasi bank.';
  END IF;

  IF v_clean_proof IS NOT NULL THEN
    IF v_clean_proof ~* '^[a-z][a-z0-9+.-]*://'
       OR v_clean_proof LIKE '/%'
       OR v_clean_proof LIKE '%\\%'
       OR position('..' in v_clean_proof) > 0
       OR length(v_clean_proof) > 300 THEN
      RAISE EXCEPTION 'INVALID_PROOF_URL'
        USING HINT = 'Path bukti transfer tidak valid.';
    END IF;

    IF split_part(v_clean_proof, '/', 1) <> v_complex_id::text
       OR split_part(v_clean_proof, '/', 2) <> p_house_id::text
       OR length(split_part(v_clean_proof, '/', 3)) = 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_PATH'
        USING HINT = 'Path bukti transfer harus berada di folder komplek dan rumah tujuan.';
    END IF;

    IF to_regclass('storage.objects') IS NOT NULL THEN
      SELECT o.id, o.owner_id::text AS owner_id, o.metadata
      INTO v_storage_obj
      FROM storage.objects o
      WHERE o.bucket_id = 'payment-proofs'
        AND o.name = v_clean_proof
      LIMIT 1;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'PROOF_NOT_FOUND'
          USING HINT = 'File bukti transfer belum ditemukan di penyimpanan server.';
      END IF;

      IF v_storage_obj.owner_id IS NOT NULL
         AND v_sub IS NOT NULL
         AND v_storage_obj.owner_id <> v_sub THEN
        RAISE EXCEPTION 'PROOF_OWNER_MISMATCH'
          USING HINT = 'File bukti transfer harus diunggah dari akun pengurus yang sedang mencatat.';
      END IF;

      v_etag := nullif(btrim(COALESCE(v_storage_obj.metadata->>'eTag', ''), '"'), '');
      v_size := CASE WHEN COALESCE(v_storage_obj.metadata->>'size', '') ~ '^[0-9]+$'
                     THEN (v_storage_obj.metadata->>'size')::BIGINT END;
    END IF;
  END IF;

  -- 8. Cek bentrok bukti transfer warga `pending` (`0112`).
  PERFORM 1 FROM public.payments
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending'
  FOR UPDATE;

  IF EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.complex_id = v_complex_id
      AND p.house_id = p_house_id
      AND p.status = 'pending'
      AND p.billing_months && v_months
      AND EXISTS (
        SELECT 1 FROM unnest(p.billing_months) AS pm
        WHERE NOT (pm = ANY(v_months))
      )
  ) THEN
    RAISE EXCEPTION 'PENDING_TRANSFER_OTHER_MONTHS'
      USING HINT = 'Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti di antrean verifikasi dulu.';
  END IF;

  -- Cek duplikasi bukti & referensi `AB-07` terhadap semua pembayaran aktif
  -- KECUALI kiriman warga `pending` untuk rumah & subset bulan yang sama
  -- (yang akan digantikan otomatis di transaksi ini).
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.proof_etag = v_etag
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.complex_id = v_complex_id
        AND p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
  END IF;

  IF v_clean_sha256 IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.complex_id = v_complex_id
      AND p.proof_sha256 = v_clean_sha256
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
  END IF;

  IF v_clean_dhash ~ '^[0-9a-f]{16}$' AND v_clean_dhash <> '0000000000000000' THEN
    SELECT p.id, h.block, h.number, p.billing_months INTO v_similar
    FROM (
      SELECT id, house_id, billing_months, proof_dhash
      FROM public.payments
      WHERE complex_id = v_complex_id
        AND status IN ('pending', 'approved', 'underpaid')
        AND proof_dhash ~ '^[0-9a-f]{16}$'
        AND NOT (
          house_id = p_house_id
          AND status = 'pending'
          AND billing_months <@ v_months
        )
      ORDER BY created_at DESC
      LIMIT 500
    ) p
    JOIN public.houses h ON h.id = p.house_id
    WHERE app.hex_hamming(p.proof_dhash, v_clean_dhash) <= 6
    LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = format(
          'Foto bukti mirip dengan bukti pembayaran Rumah %s-%s (%s).',
          v_similar.block, v_similar.number,
          COALESCE(to_char(v_similar.billing_months[1], 'MM/YYYY'), '-')
        );
    END IF;
  END IF;

  IF v_ref_norm IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.bank_account_id = v_acc.id
      AND p.bank_reference_norm = v_ref_norm
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.complex_id = v_complex_id
        AND p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
      USING HINT = 'Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut.';
  END IF;

  -- 9. Auto-materialisasi tagihan bulan aktif untuk rumah impor yang belum punya `bills`.
  SELECT COALESCE(c.dues_issued_until, v_this_month) INTO v_dues_until
  FROM public.complexes c WHERE c.id = v_complex_id;
  v_dues_until := GREATEST(date_trunc('month', v_dues_until)::DATE, v_this_month);

  SELECT COALESCE(
    (SELECT (cfg.config_value #>> '{}')::DATE FROM public.configurations cfg
     WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'app_start_month'
       AND (cfg.config_value #>> '{}') ~ '^\d{4}-\d{2}-\d{2}$' LIMIT 1),
    (SELECT ((cfg.config_value #>> '{}') || '-01')::DATE FROM public.configurations cfg
     WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'app_start_month'
       AND (cfg.config_value #>> '{}') ~ '^\d{4}-\d{2}$' LIMIT 1),
    v_this_month
  ) INTO v_start_month;
  v_start_month := date_trunc('month', v_start_month)::DATE;

  IF v_house.status IN ('occupied', 'rented') THEN
    FOREACH v_m IN ARRAY v_months LOOP
      IF v_m >= v_start_month AND v_m <= v_dues_until THEN
        IF NOT EXISTS (
          SELECT 1 FROM public.bills b
          WHERE b.complex_id = v_complex_id
            AND b.house_id = p_house_id
            AND b.billing_month = v_m
        ) THEN
          PERFORM public.issue_house_bills_single_month(p_house_id, v_m);
        END IF;
      END IF;
    END LOOP;
  END IF;

  -- 10. Kunci tagihan & hitung total sisa belum lunas.
  PERFORM 1 FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(v_months)
  FOR UPDATE;

  SELECT
    COALESCE(SUM(GREATEST(amount_idr - paid_amount_idr, 0)) FILTER (WHERE status IN ('unpaid', 'pending_verification')), 0),
    COUNT(*) FILTER (WHERE status = 'paid')
  INTO v_remaining_bill, v_paid_bill_count
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(v_months);

  IF v_remaining_bill <= 0 THEN
    IF v_paid_bill_count > 0 THEN
      RAISE EXCEPTION 'ALREADY_PAID'
        USING HINT = 'Seluruh tagihan pada bulan yang dipilih sudah lunas.';
    END IF;
    RAISE EXCEPTION 'NO_UNPAID_BILLS'
      USING HINT = 'Tidak ada tagihan belum lunas pada bulan yang dipilih.';
  END IF;

  v_pay_amount := COALESCE(p_amount_idr, v_remaining_bill);
  IF v_pay_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal pembayaran harus lebih dari Rp0.';
  END IF;
  IF v_pay_amount > GREATEST(v_remaining_bill, 100000) * 50 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal pembayaran jauh melebihi batas kewajaran tagihan.';
  END IF;

  SELECT ARRAY(
    SELECT DISTINCT b.billing_month
    FROM public.bills b
    WHERE b.complex_id = v_complex_id
      AND b.house_id = p_house_id
      AND b.billing_month = ANY(v_months)
      AND b.status IN ('unpaid', 'pending_verification')
      AND GREATEST(b.amount_idr - b.paid_amount_idr, 0) > 0
    ORDER BY 1 ASC
  ) INTO v_unpaid_months;
  IF COALESCE(array_length(v_unpaid_months, 1), 0) = 0 THEN
    v_unpaid_months := v_months;
  END IF;

  -- Gantikan bukti warga `pending` yang tercakup sepenuhnya di `v_months`
  -- sebelum insert agar indeks parsial AB-07 bebas dan warga diberi tahu.
  FOR v_superseded IN
    UPDATE public.payments
    SET status = 'rejected',
        rejection_reason = CASE
          WHEN v_method = 'cash' THEN 'Digantikan pembayaran tunai oleh pengurus'
          ELSE 'Digantikan pencatatan transfer oleh pengurus'
        END,
        verified_by = v_user_id,
        verified_at = NOW(),
        revision_limit_reset_at = NOW()
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND status = 'pending'
      AND billing_months && v_months
    RETURNING id, submitted_by, billing_months
  LOOP
    IF v_superseded.submitted_by IS NOT NULL THEN
      INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
      VALUES (
        v_complex_id,
        v_superseded.submitted_by,
        'iuran',
        CASE WHEN v_method = 'cash' THEN 'Iuran dibayar tunai' ELSE 'Iuran sudah dicatat pengurus' END,
        CASE WHEN v_method = 'cash' THEN
          'Pengurus mencatat iuran bulan ' || to_char(v_superseded.billing_months[1], 'MM/YYYY')
            || ' dibayar tunai, jadi bukti transfer Anda untuk bulan itu tidak dipakai. Bila Anda sudah mentransfer, hubungi bendahara.'
        ELSE
          'Pengurus sudah mencatat pembayaran transfer iuran bulan ' || to_char(v_superseded.billing_months[1], 'MM/YYYY')
            || ', jadi kiriman bukti sebelumnya ditutup otomatis.'
        END,
        jsonb_build_object(
          'type', CASE WHEN v_method = 'cash' THEN 'payment_superseded_by_cash' ELSE 'payment_superseded_by_committee' END,
          'payment_id', v_superseded.id,
          'month', v_superseded.billing_months[1]
        )
      );
    END IF;
  END LOOP;

  -- 11. Insert `public.payments` (`unique_code_idr = 0`).
  v_status := CASE WHEN v_pay_amount < v_remaining_bill THEN 'underpaid' ELSE 'approved' END;
  v_receipt := (CASE WHEN v_method = 'cash' THEN 'TUNAI-' ELSE 'TRF-MNL-' END)
    || to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYYMMDDHH24MISS')
    || '-' || upper(substring(gen_random_uuid()::text, 1, 4));
  SELECT COALESCE(full_name, 'Pengurus') INTO v_actor_name FROM public.users WHERE id = v_user_id;
  v_receiver := COALESCE(nullif(left(btrim(COALESCE(p_receiver_label, '')), 120), ''), v_actor_name);

  BEGIN
    INSERT INTO public.payments (
      complex_id, house_id, submitted_by, bank_account_id, billing_months,
      base_amount_idr, unique_code_idr, total_transfer_idr,
      proof_url, proof_sha256, proof_dhash, bank_reference,
      proof_etag, proof_size, bank_reference_norm,
      status, verified_by, verified_at, receipt_number,
      is_cash_payment, payment_channel, recorded_by_committee,
      sender_name, paid_at_date, receiver_label, notes
    ) VALUES (
      v_complex_id, p_house_id, v_user_id, v_acc.id, v_unpaid_months,
      v_pay_amount, 0, v_pay_amount,
      v_clean_proof, v_clean_sha256, v_clean_dhash, v_clean_ref,
      v_etag, v_size, v_ref_norm,
      v_status, v_user_id, NOW(), v_receipt,
      (v_method = 'cash'), v_channel, TRUE,
      v_sender, v_paid_date, v_receiver, v_notes
    )
    RETURNING id INTO v_pay_id;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'payments_bank_reference_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
        USING HINT = 'Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut.';
    ELSIF v_constraint = 'payments_proof_etag_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
    END IF;
    RAISE;
  END;

  -- 12. Alokasi nominal secara kronologis (`oldest-first`) ke tagihan & simpan rincian.
  v_remaining_alloc := LEAST(v_pay_amount, v_remaining_bill);
  FOR v_bill IN
    SELECT id, amount_idr, paid_amount_idr, status
    FROM public.bills
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND billing_month = ANY(v_unpaid_months)
      AND status IN ('unpaid', 'pending_verification')
    ORDER BY billing_month ASC, id ASC
    FOR UPDATE
  LOOP
    v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining_alloc);
    IF v_alloc > 0 THEN
      INSERT INTO public.payment_allocations (
        complex_id, payment_id, bill_id, applied_amount_idr, previous_status, previous_paid_amount_idr
      ) VALUES (
        v_complex_id, v_pay_id, v_bill.id, v_alloc,
        CASE WHEN v_bill.status = 'pending_verification' THEN 'unpaid' ELSE v_bill.status END,
        v_bill.paid_amount_idr
      );

      IF v_method = 'cash' THEN
        INSERT INTO public.cash_payment_allocations (complex_id, payment_id, bill_id, amount_idr)
        VALUES (v_complex_id, v_pay_id, v_bill.id, v_alloc)
        ON CONFLICT (payment_id, bill_id) DO NOTHING;
      END IF;

      v_new_paid := v_bill.paid_amount_idr + v_alloc;
      v_new_bill_status := CASE WHEN v_new_paid >= v_bill.amount_idr THEN 'paid' ELSE 'unpaid' END;

      UPDATE public.bills
      SET paid_amount_idr = v_new_paid,
          status = v_new_bill_status
      WHERE id = v_bill.id;

      IF v_new_bill_status = 'paid' THEN
        v_paid_bill_ids := array_append(v_paid_bill_ids, v_bill.id);
      END IF;

      v_remaining_alloc := v_remaining_alloc - v_alloc;
    ELSE
      UPDATE public.bills
      SET status = CASE WHEN status = 'pending_verification' THEN 'unpaid' ELSE status END
      WHERE id = v_bill.id;
    END IF;
  END LOOP;

  -- Tutup otomatis sanggahan data awal `pending` pada tagihan yang baru dilunasi (ML-01+).
  IF to_regclass('public.legacy_bill_disputes') IS NOT NULL
     AND COALESCE(array_length(v_paid_bill_ids, 1), 0) > 0 THEN
    EXECUTE $sql$
      UPDATE public.legacy_bill_disputes
      SET status = 'rejected',
          decided_by = $1,
          decided_at = NOW(),
          decision_note = 'Ditutup otomatis karena tagihan sudah dilunasi'
      WHERE complex_id = $2
        AND bill_id = ANY($3)
        AND status = 'pending'
    $sql$ USING v_user_id, v_complex_id, v_paid_bill_ids;
  END IF;

  -- 13. Kelebihan bayar (`house_credits` + pagar `AB-08`).
  v_surplus := GREATEST(v_pay_amount - v_remaining_bill, 0);
  IF v_surplus > 0 THEN
    IF app.overpayment_needs_second_approval(v_complex_id, v_surplus, v_remaining_bill) THEN
      v_credit_status := 'pending_approval';
      v_credit_approval_id := app.queue_overpayment_credit(
        v_complex_id, v_pay_id, p_house_id, v_surplus, v_user_id, 'with_bill'
      );
    ELSE
      v_credit_status := 'applied';
      INSERT INTO public.house_credits (
        complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
      ) VALUES (
        v_complex_id, p_house_id, v_surplus, v_surplus, v_pay_id,
        (CASE WHEN v_method = 'cash' THEN 'Kelebihan bayar tunai ' ELSE 'Kelebihan transfer ' END) || v_receipt,
        v_user_id
      )
      ON CONFLICT (source_payment_id) DO NOTHING;
    END IF;
  END IF;

  -- 14. Catat 1 baris `public.transactions` pada rekening/kas tujuan.
  SELECT string_agg(to_char(m, 'YYYY-MM'), ', ' ORDER BY m)
  INTO v_months_label
  FROM unnest(v_unpaid_months) AS m;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    v_complex_id,
    v_acc.id,
    'income',
    CASE WHEN v_method = 'cash' THEN 'Iuran Tunai' ELSE 'Iuran warga' END,
    v_pay_amount,
    v_paid_date,
    format(
      '%s Rumah %s-%s (%s)%s%s%s · %s',
      CASE WHEN v_method = 'cash' THEN 'Pembayaran tunai' ELSE 'Transfer warga (dicatat pengurus)' END,
      v_house.block, v_house.number, v_months_label,
      CASE
        WHEN v_method = 'cash' THEN ' · penerima: ' || v_receiver
        WHEN v_sender IS NOT NULL THEN ' · pengirim: ' || v_sender
        ELSE ''
      END,
      CASE WHEN v_notes IS NOT NULL THEN ' · ' || v_notes ELSE '' END,
      CASE
        WHEN v_credit_status = 'pending_approval' THEN
          format(' (kelebihan %s menunggu persetujuan pengurus lain)', app.rupiah(v_surplus))
        WHEN v_credit_status = 'applied' THEN
          format(' (kelebihan %s jadi saldo rumah)', app.rupiah(v_surplus))
        ELSE ''
      END,
      v_receipt
    ),
    v_user_id
  );

  -- 15. Audit log.
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    v_receiver,
    'payments',
    CASE WHEN v_method = 'cash' THEN 'Catat bayar tunai' ELSE 'Catat transfer warga' END,
    'payments',
    v_pay_id,
    jsonb_build_object(
      'house_id', p_house_id,
      'house_label', v_house.block || '-' || v_house.number,
      'billing_months', v_unpaid_months,
      'payment_channel', v_channel,
      'bank_account_id', v_acc.id,
      'amount_idr', v_pay_amount,
      'surplus_idr', v_surplus,
      'credit_status', v_credit_status,
      'paid_at_date', v_paid_date,
      'sender_name', v_sender,
      'receiver', v_receiver,
      'bank_reference', v_clean_ref,
      'notes', v_notes,
      'receipt_number', v_receipt
    )
  );

  -- 16. Notifikasi ke akun warga aktif penghuni rumah (jika sudah terdaftar, KP-2).
  FOR v_member IN
    SELECT DISTINCT hm.user_id
    FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.house_id = p_house_id
      AND hm.is_active = TRUE
      AND hm.user_id IS NOT NULL
      AND hm.user_id <> v_user_id
  LOOP
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_complex_id,
      v_member.user_id,
      'iuran',
      'Pembayaran iuran dicatat',
      format(
        'Pembayaran iuran Rumah %s-%s (%s) sebesar %s (%s) telah dicatat oleh %s. Kuitansi: %s.',
        v_house.block, v_house.number, v_months_label, app.rupiah(v_pay_amount),
        CASE WHEN v_method = 'cash' THEN 'Tunai' ELSE 'Transfer Bank' END,
        v_actor_name, v_receipt
      ),
      jsonb_build_object(
        'type', 'committee_payment_recorded',
        'payment_id', v_pay_id,
        'house_id', p_house_id,
        'payment_channel', v_channel,
        'receipt_number', v_receipt
      )
    );
  END LOOP;

  -- 17. Simpan hasil idempotensi.
  v_result := jsonb_build_object(
    'payment_id', v_pay_id,
    'status', v_status,
    'payment_channel', v_channel,
    'receipt_number', v_receipt,
    'amount_idr', v_pay_amount,
    'allocated_idr', v_pay_amount - v_surplus,
    'surplus_idr', v_surplus,
    'credit_status', v_credit_status,
    'credit_approval_id', v_credit_approval_id,
    'bank_account_id', v_acc.id,
    'paid_at_date', v_paid_date,
    'billing_months', to_jsonb(v_unpaid_months)
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    v_op_id, v_complex_id, v_user_id, 'record_committee_payment', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

-- Saldo awal: angka yang diisi adalah saldo hari itu, bukan ditambah lagi dengan transaksi yang sudah tercatat.
CREATE OR REPLACE FUNCTION app.ab26_set_opening_balance_impl(p_bank_account_id uuid, p_amount_idr bigint, p_balance_date date DEFAULT NULL::date, p_is_estimated boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_date DATE := coalesce(p_balance_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_id UUID;
  v_recorded BIGINT;
  v_opening BIGINT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengisi saldo awal.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 OR p_amount_idr > 100000000000 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi saldo 0 atau lebih.';
  END IF;
  IF v_date > (NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_DATE' USING HINT = 'Tanggal saldo tidak boleh di masa depan.';
  END IF;
  IF EXISTS (SELECT 1 FROM opening_balances WHERE bank_account_id = p_bank_account_id AND is_locked = TRUE) THEN
    RAISE EXCEPTION 'BALANCE_LOCKED' USING HINT = 'Saldo awal sudah dikunci dan tidak bisa diubah.';
  END IF;
  -- Yang diisi pengurus adalah saldo rekening per tanggal itu. Transaksi yang
  -- sudah tercatat sampai tanggal itu ada di dalamnya, jadi dikurangi dulu
  -- supaya tidak terhitung dua kali.
  PERFORM 1 FROM bank_accounts WHERE id = p_bank_account_id FOR UPDATE;
  SELECT COALESCE(SUM(CASE WHEN t.tx_type = 'expense' THEN -t.amount_idr ELSE t.amount_idr END), 0)
  INTO v_recorded
  FROM transactions t
  WHERE t.complex_id = v_complex_id AND t.bank_account_id = p_bank_account_id
    AND t.tx_date <= v_date
    AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL);
  v_opening := p_amount_idr - v_recorded;
  INSERT INTO opening_balances (complex_id, bank_account_id, balance_date, amount_idr, is_estimated, confirmed_by, confirmed_at)
  VALUES (v_complex_id, p_bank_account_id, v_date, v_opening, coalesce(p_is_estimated, FALSE), v_user_id, NOW())
  ON CONFLICT (bank_account_id) DO UPDATE
  SET balance_date = EXCLUDED.balance_date, amount_idr = EXCLUDED.amount_idr,
      is_estimated = EXCLUDED.is_estimated, confirmed_by = EXCLUDED.confirmed_by, confirmed_at = NOW()
  RETURNING id INTO v_id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'finance', 'Isi saldo awal', 'opening_balances', v_id,
          jsonb_build_object('rupiah', p_amount_idr, 'sudah_tercatat', v_recorded, 'perkiraan', coalesce(p_is_estimated, FALSE)));
  RETURN v_id;
END;
$function$;

-- Kasbon: tanpa rekening, kasbon dulu tetap aktif padahal uang keluarnya tidak tercatat.
CREATE OR REPLACE FUNCTION app.ab26_approve_cash_advance_impl(p_cash_advance_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_status TEXT;
  v_amount BIGINT;
  v_guard_name TEXT;
  v_guard_user UUID;
  v_account_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menyetujui kasbon.';
  END IF;
  SELECT ca.status, ca.amount_idr, u.full_name, g.user_id
  INTO v_status, v_amount, v_guard_name, v_guard_user
  FROM public.cash_advances ca
  JOIN public.guards g ON g.id = ca.guard_id
  LEFT JOIN public.users u ON u.id = g.user_id
  WHERE ca.id = p_cash_advance_id AND ca.complex_id = v_complex_id
  FOR UPDATE OF ca;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Data kasbon tidak ditemukan.';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Kasbon ini sudah diproses sebelumnya.';
  END IF;
  v_account_id := app.default_payout_account(v_complex_id);
  IF v_account_id IS NULL THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND'
      USING HINT = 'Tambahkan rekening atau kas tunai dulu, supaya uang kasbon tercatat keluar dari kas.';
  END IF;
  UPDATE public.cash_advances SET status = 'active', approved_by = v_user_id
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Kasbon Satpam', v_amount,
            (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Kasbon %s, dipotong dari gaji', COALESCE(v_guard_name, 'satpam')), v_user_id);
  PERFORM app.notify_user(v_complex_id, v_guard_user, 'Kasbon disetujui',
    'Kasbon Anda disetujui pengurus dan akan dipotong dari gaji.',
    jsonb_build_object('type', 'cash_advance_approved', 'cash_advance_id', p_cash_advance_id));
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll', 'Setujui kasbon satpam', 'cash_advances',
          p_cash_advance_id, to_jsonb('pending'::TEXT), to_jsonb('active'::TEXT));
END;
$function$;

-- Gaji: potongan kasbon dibatasi sisa kasbon yang tercatat.
CREATE OR REPLACE FUNCTION public.record_payroll_paid(p_guard_id uuid, p_month date, p_net_pay_idr bigint DEFAULT 0, p_base_salary_idr bigint DEFAULT 0, p_scheduled_shifts numeric DEFAULT 0, p_attended_shifts numeric DEFAULT 0, p_bonus_idr bigint DEFAULT 0, p_patrol_deduction_idr bigint DEFAULT 0, p_cash_advance_deduction_idr bigint DEFAULT 0, p_bank_account_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_existing RECORD;
  v_payslip_id UUID;
  v_guard_name TEXT;
  v_account_id UUID;
  v_tx_id UUID;
  v_remaining_deduct BIGINT := GREATEST(COALESCE(p_cash_advance_deduction_idr, 0), 0);
  v_adv RECORD;
  v_apply BIGINT;
  v_prorated BIGINT;
  v_extra BIGINT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat gaji dibayar.';
  END IF;
  IF COALESCE(p_net_pay_idr, -1) < 0 OR COALESCE(p_base_salary_idr, -1) < 0
     OR COALESCE(p_bonus_idr, -1) < 0 OR COALESCE(p_patrol_deduction_idr, -1) < 0
     OR COALESCE(p_cash_advance_deduction_idr, -1) < 0 THEN
    RAISE EXCEPTION 'INVALID_PAYROLL: Nominal slip gaji tidak boleh negatif.';
  END IF;
  IF v_month IS NULL OR v_month > date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'INVALID_MONTH' USING HINT = 'Gaji bulan depan belum bisa dicatat dibayar.';
  END IF;
  -- Dua pengurus yang menekan "Catat bayar" bersamaan tidak boleh membayar dua kali.
  PERFORM pg_advisory_xact_lock(hashtextextended('payroll:' || p_guard_id::text || ':' || v_month::text, 0));
  SELECT u.full_name INTO v_guard_name FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT id, is_locked, paid_transaction_id INTO v_existing FROM public.payslips
  WHERE guard_id = p_guard_id AND period_month = v_month AND complex_id = v_complex_id;
  IF v_existing.id IS NOT NULL AND (v_existing.is_locked OR v_existing.paid_transaction_id IS NOT NULL) THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;
  -- Potongan kasbon tidak boleh lebih besar dari sisa kasbon di server
  -- (misalnya layar pengurus belum dimuat ulang).
  IF v_remaining_deduct > 0 AND v_remaining_deduct > COALESCE((
    SELECT SUM(l.remaining_idr) FROM (
      SELECT remaining_idr FROM public.cash_advances
      WHERE complex_id = v_complex_id AND guard_id = p_guard_id
        AND status IN ('approved', 'active') AND remaining_idr > 0
      ORDER BY created_at ASC FOR UPDATE
    ) l), 0) THEN
    RAISE EXCEPTION 'ADVANCE_DEDUCTION_TOO_HIGH'
      USING HINT = 'Potongan kasbon lebih besar dari sisa kasbon satpam. Muat ulang halaman, lalu periksa slip gajinya lagi.';
  END IF;
  IF p_net_pay_idr > 0 THEN
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE;
    ELSE
      v_account_id := app.default_payout_account(v_complex_id);
    END IF;
    IF v_account_id IS NULL THEN
      RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening kas aktif untuk pembayaran gaji tidak ditemukan.';
    END IF;
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Gaji Satpam', p_net_pay_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Gaji %s (%s)', COALESCE(v_guard_name, 'Satpam'), to_char(v_month, 'YYYY-MM')), v_user_id)
    RETURNING id INTO v_tx_id;
  END IF;
  v_prorated := CASE
    WHEN COALESCE(p_scheduled_shifts, 0) > 0
      THEN round(p_base_salary_idr * LEAST(COALESCE(p_attended_shifts, 0) / p_scheduled_shifts, 1))::BIGINT
    ELSE 0
  END;
  v_extra := GREATEST(
    p_net_pay_idr + p_patrol_deduction_idr + p_cash_advance_deduction_idr - p_bonus_idr - v_prorated, 0);
  IF v_existing.id IS NOT NULL THEN
    UPDATE public.payslips
    SET is_locked = TRUE, paid_transaction_id = v_tx_id, net_pay_idr = p_net_pay_idr,
        base_salary_idr = p_base_salary_idr, scheduled_shifts = p_scheduled_shifts,
        attended_shifts = p_attended_shifts, prorated_base_idr = v_prorated, extra_shifts_idr = v_extra,
        bonus_idr = p_bonus_idr, patrol_deduction_idr = p_patrol_deduction_idr,
        cash_advance_deduction_idr = p_cash_advance_deduction_idr
    WHERE id = v_existing.id RETURNING id INTO v_payslip_id;
  ELSE
    INSERT INTO public.payslips (
      complex_id, guard_id, period_month, base_salary_idr, scheduled_shifts, attended_shifts,
      prorated_base_idr, extra_shifts_idr, bonus_idr, patrol_deduction_idr, cash_advance_deduction_idr,
      net_pay_idr, is_locked, paid_transaction_id
    ) VALUES (
      v_complex_id, p_guard_id, v_month, p_base_salary_idr, p_scheduled_shifts, p_attended_shifts,
      v_prorated, v_extra, p_bonus_idr, p_patrol_deduction_idr, p_cash_advance_deduction_idr,
      p_net_pay_idr, TRUE, v_tx_id
    )
    RETURNING id INTO v_payslip_id;
  END IF;
  IF v_remaining_deduct > 0 THEN
    FOR v_adv IN
      SELECT id, remaining_idr FROM public.cash_advances
      WHERE complex_id = v_complex_id AND guard_id = p_guard_id
        AND status IN ('approved', 'active') AND remaining_idr > 0
      ORDER BY created_at ASC FOR UPDATE
    LOOP
      EXIT WHEN v_remaining_deduct <= 0;
      v_apply := LEAST(v_adv.remaining_idr, v_remaining_deduct);
      UPDATE public.cash_advances
      SET remaining_idr = remaining_idr - v_apply,
          status = CASE WHEN remaining_idr - v_apply <= 0 THEN 'settled' ELSE status END
      WHERE id = v_adv.id;
      v_remaining_deduct := v_remaining_deduct - v_apply;
    END LOOP;
  END IF;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll',
          'Catat gaji dibayar ' || COALESCE(v_guard_name, '') || ' (' || to_char(v_month, 'YYYY-MM') || ')',
          'payslips', v_payslip_id, to_jsonb('Dibayar Rp' || p_net_pay_idr));
  RETURN v_payslip_id;
END;
$function$;

-- Tagihan bulanan otomatis: rumah yang bulannya sudah lunas pra-aplikasi dulu ditagih lagi.
CREATE OR REPLACE FUNCTION public.job_generate_monthly_bills(p_target_month date DEFAULT (date_trunc('month'::text, (now() AT TIME ZONE 'Asia/Jakarta'::text)))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
  v_complex RECORD;
  v_complex_inserted INTEGER := 0;
  v_bill_rec RECORD;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  FOR v_complex IN SELECT id FROM public.complexes WHERE dormant_at IS NULL LOOP
    BEGIN
      v_complex_inserted := 0;
      FOR v_bill_rec IN
        WITH active_rates AS (
          SELECT DISTINCT ON (fr.component_id)
            fr.component_id,
            fr.amount_idr,
            fc.name AS component_name
          FROM public.fee_rates fr
          JOIN public.fee_components fc ON fc.id = fr.component_id
          WHERE fr.complex_id = v_complex.id
            AND fc.complex_id = v_complex.id
            AND fr.effective_month <= p_target_month
            AND fc.is_routine = TRUE
            AND fc.is_active = TRUE
          ORDER BY fr.component_id, fr.effective_month DESC
        ),
        inserted_rows AS (
          INSERT INTO public.bills (
            complex_id, house_id, billing_month, component_id, item_label, amount_idr, status
          )
          SELECT
            h.complex_id,
            h.id,
            p_target_month,
            ar.component_id,
            ar.component_name,
            ar.amount_idr,
            'unpaid'
          FROM public.houses h
          JOIN active_rates ar ON TRUE
          WHERE h.complex_id = v_complex.id
            AND h.merged_into_house_id IS NULL
            AND h.status IN ('occupied', 'rented')
            AND ar.amount_idr > 0
            AND NOT EXISTS (
              SELECT 1 FROM public.bills b
              WHERE b.house_id = h.id
                AND b.component_id = ar.component_id
                AND b.billing_month = p_target_month
            )
            -- Bulan yang sudah lunas di muka sebelum aplikasi tidak ditagih lagi.
            AND NOT EXISTS (
              SELECT 1 FROM public.bills b
              WHERE b.house_id = h.id
                AND b.billing_month = p_target_month
                AND b.component_id IS NULL
                AND b.status = 'paid'
            )
          ON CONFLICT DO NOTHING
          RETURNING id, house_id
        )
        SELECT id FROM inserted_rows ORDER BY house_id, id
      LOOP
        v_complex_inserted := v_complex_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
      END LOOP;

      v_inserted := v_inserted + COALESCE(v_complex_inserted, 0);
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors || jsonb_build_object(
        'complex_id', v_complex.id,
        'error', SQLERRM
      );
    END;
  END LOOP;

  INSERT INTO public.job_runs (job_name, status, summary, started_at, finished_at, error_message)
  VALUES (
    'generate_monthly_bills',
    CASE WHEN jsonb_array_length(v_errors) > 0 THEN 'failed' ELSE 'success' END,
    jsonb_build_object(
      'billing_month', p_target_month,
      'bills_created', v_inserted,
      'errors', v_errors
    ),
    v_started,
    NOW(),
    CASE WHEN jsonb_array_length(v_errors) > 0
      THEN jsonb_array_length(v_errors) || ' komplek gagal dibuatkan tagihan' END
  );

  RETURN jsonb_build_object(
    'billing_month', p_target_month,
    'bills_created', v_inserted,
    'errors', v_errors
  );
END;
$function$;

-- Pembuat tagihan per komplek: aturan yang sama.
CREATE OR REPLACE FUNCTION app.generate_monthly_bills_impl(p_complex_id uuid, p_billing_month date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_month DATE := date_trunc('month', p_billing_month)::DATE;
  v_inserted INTEGER := 0;
  v_bill_id UUID;
  v_house RECORD;
  v_comp RECORD;
  v_rate BIGINT;
BEGIN
  FOR v_house IN
    SELECT h.id, h.status, COALESCE(r.vacant_mode, 'security_only') AS vacant_mode
    FROM public.houses h
    LEFT JOIN public.house_fee_rules r ON r.house_id = h.id
    WHERE h.complex_id = p_complex_id
      AND h.merged_into_house_id IS NULL
    ORDER BY h.id
  LOOP
    FOR v_comp IN
      SELECT fc.id, fc.name, fc.is_routine, fc.billable_statuses, fc.start_month, fc.installment_months
      FROM public.fee_components fc
      WHERE fc.complex_id = p_complex_id
        AND fc.is_active = TRUE
      ORDER BY fc.id
    LOOP
      IF NOT v_comp.is_routine AND v_comp.start_month IS NOT NULL AND v_comp.installment_months IS NOT NULL THEN
        IF v_month < date_trunc('month', v_comp.start_month)::DATE
           OR v_month >= (date_trunc('month', v_comp.start_month)::DATE + (v_comp.installment_months || ' months')::INTERVAL) THEN
          CONTINUE;
        END IF;
      END IF;

      IF v_house.status = 'vacant' THEN
        IF v_house.vacant_mode = 'exempt' THEN
          CONTINUE;
        ELSIF v_house.vacant_mode = 'security_only' AND lower(v_comp.name) NOT LIKE '%keamanan%' THEN
          CONTINUE;
        END IF;
      ELSIF NOT (v_house.status = ANY(v_comp.billable_statuses)) THEN
        CONTINUE;
      END IF;

      SELECT fr.amount_idr INTO v_rate
      FROM public.fee_rates fr
      WHERE fr.component_id = v_comp.id
        AND fr.effective_month <= v_month
      ORDER BY fr.effective_month DESC
      LIMIT 1;

      IF v_rate IS NULL OR v_rate <= 0 THEN
        CONTINUE;
      END IF;

      -- Lunas pra-aplikasi, atau komponen yang sama sudah ditagih dengan nama lama.
      IF EXISTS (
        SELECT 1 FROM public.bills b
        WHERE b.house_id = v_house.id AND b.billing_month = v_month
          AND ((b.component_id IS NULL AND b.status = 'paid')
            OR (b.component_id = v_comp.id AND b.is_rate_hike_diff = FALSE))
      ) THEN
        CONTINUE;
      END IF;

      v_bill_id := NULL;
      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      VALUES (p_complex_id, v_house.id, v_month, v_comp.id, v_comp.name, v_rate, 'unpaid')
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
      RETURNING id INTO v_bill_id;

      IF v_bill_id IS NOT NULL THEN
        v_inserted := v_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_id);
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_inserted;
END;
$function$;

-- Verifikasi bukti: tagihan yang sempat kembali ke belum lunas (kurang bayar atau tunai dibatalkan)
-- tetap dilunasi oleh bukti yang masih menunggu. Nomor kuitansi 12 angka supaya tidak bentrok.
CREATE OR REPLACE FUNCTION app.verify_payment_atomic_impl(p_payment_id uuid, p_verifier_user_id uuid, p_approve boolean, p_rejection_reason text DEFAULT NULL::text)
 RETURNS TABLE(success boolean, message text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_pay RECORD;
  v_caller_uid UUID := public.current_app_user_id();
  v_is_exec_verifier BOOLEAN := FALSE;
  v_is_own_house BOOLEAN := FALSE;
  v_receipt TEXT;
  v_expected_total BIGINT := 0;
  v_dues_paid BIGINT := 0;
  v_remaining BIGINT := 0;
  v_surplus BIGINT := 0;
  v_bill RECORD;
  v_alloc BIGINT := 0;
  v_credit_held BOOLEAN := FALSE;
BEGIN
  IF p_verifier_user_id IS NULL THEN
    RETURN QUERY SELECT FALSE, 'ID verifikator tidak valid';
    RETURN;
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran tidak ditemukan';
    RETURN;
  END IF;

  IF v_caller_uid IS NOT NULL AND p_verifier_user_id <> v_caller_uid THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi atas nama akun lain';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id
    WHERE ct.complex_id = v_pay.complex_id
      AND ct.user_id = p_verifier_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND u.complex_id = v_pay.complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND cr.code = ANY(app.executive_role_codes(v_pay.complex_id))
  ) INTO v_is_exec_verifier;

  IF NOT v_is_exec_verifier THEN
    RETURN QUERY SELECT FALSE, 'Hanya pengurus komplek yang berwenang memverifikasi pembayaran';
    RETURN;
  END IF;

  IF v_pay.status <> 'pending' THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran sudah diproses sebelumnya';
    RETURN;
  END IF;

  IF v_pay.submitted_by = p_verifier_user_id THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran yang dikirim sendiri';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = p_verifier_user_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;

  IF v_is_own_house THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri';
    RETURN;
  END IF;

  IF p_approve THEN
    v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(replace(p_payment_id::text, '-', ''), 1, 12));

    -- Lock matching pending_verification bills so concurrent actions cannot double-settle.
    PERFORM 1
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status IN ('pending_verification', 'unpaid')
      AND b.created_at <= v_pay.created_at
    FOR UPDATE;

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status IN ('pending_verification', 'unpaid')
      AND b.created_at <= v_pay.created_at;

    -- 0124: kode unik hanya penanda. Bagian kode unik hanya dipisahkan bila
    -- sisa transfer tetap menutup tagihan; transfer tanpa kode unik (nominal
    -- = tagihan) tidak lagi dicatat sebagai kurang bayar.
    v_dues_paid := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);
    IF v_pay.total_transfer_idr >= v_expected_total AND v_dues_paid < v_expected_total THEN
      v_dues_paid := v_pay.total_transfer_idr;
    END IF;

    -- Case 1: Zero expected total (bills already paid/exempted/missing).
    -- Never record phantom income or double-settle; require explicit decision.
    IF v_expected_total <= 0 THEN
      RETURN QUERY SELECT FALSE, 'NOTHING_TO_PAY: Semua tagihan pada bulan tersebut sudah lunas atau dibatalkan. Tolak bukti ini atau simpan sebagai saldo kredit rumah.';
      RETURN;
    END IF;

    -- Case 2: Underpaid -> allocate oldest-first; partially paid bills remain 'unpaid'.
    IF v_dues_paid < v_expected_total THEN
      UPDATE public.payments
      SET status = 'underpaid',
          verified_by = p_verifier_user_id,
          verified_at = NOW(),
          receipt_number = v_receipt
      WHERE id = p_payment_id;

      v_remaining := v_dues_paid;
      FOR v_bill IN
        SELECT b.id, b.amount_idr, b.paid_amount_idr
        FROM public.bills b
        WHERE b.complex_id = v_pay.complex_id
          AND b.house_id = v_pay.house_id
          AND b.billing_month = ANY(v_pay.billing_months)
          AND b.status IN ('pending_verification', 'unpaid')
          AND b.created_at <= v_pay.created_at
        ORDER BY b.billing_month ASC, b.id ASC
        FOR UPDATE
      LOOP
        v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining);
        UPDATE public.bills
        SET paid_amount_idr = v_bill.paid_amount_idr + v_alloc,
            status = CASE
              WHEN v_bill.paid_amount_idr + v_alloc >= v_bill.amount_idr THEN 'paid'
              ELSE 'unpaid'
            END
        WHERE id = v_bill.id;
        v_remaining := v_remaining - v_alloc;
      END LOOP;

      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES (
        v_pay.complex_id,
        v_pay.bank_account_id,
        'income',
        'Iuran warga',
        v_pay.total_transfer_idr,
        (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
        'Pembayaran kurang bayar · kuitansi ' || v_receipt,
        p_verifier_user_id
      );

      RETURN QUERY SELECT TRUE, 'Pembayaran dicatat sebagai kurang bayar';
      RETURN;
    END IF;

    -- Case 3 & 4: Exact payment or overpayment.
    v_surplus := GREATEST(v_dues_paid - v_expected_total, 0);

    UPDATE public.payments
    SET status = 'approved',
        verified_by = p_verifier_user_id,
        verified_at = NOW(),
        receipt_number = v_receipt
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'paid',
        paid_amount_idr = amount_idr
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status IN ('pending_verification', 'unpaid')
      AND created_at <= v_pay.created_at;

    -- AB-08: kelebihan besar menunggu persetujuan pengurus lain.
    IF v_surplus > 0 AND app.overpayment_needs_second_approval(v_pay.complex_id, v_surplus, v_expected_total) THEN
      v_credit_held := TRUE;
      PERFORM app.queue_overpayment_credit(v_pay.complex_id, p_payment_id, v_pay.house_id, v_surplus,
                                           p_verifier_user_id, 'with_bill');
    ELSIF v_surplus > 0 THEN
      INSERT INTO public.house_credits (
        complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
      ) VALUES (
        v_pay.complex_id,
        v_pay.house_id,
        v_surplus,
        v_surplus,
        p_payment_id,
        'Kelebihan bayar dari kuitansi ' || v_receipt,
        p_verifier_user_id
      )
      ON CONFLICT (source_payment_id) DO NOTHING;
    END IF;

    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (
      v_pay.complex_id,
      v_pay.bank_account_id,
      'income',
      'Iuran warga',
      v_pay.total_transfer_idr,
      (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
      CASE
        WHEN v_credit_held THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menunggu persetujuan pengurus lain)', v_receipt, v_surplus)
        WHEN v_surplus > 0 THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menjadi saldo kredit rumah)', v_receipt, v_surplus)
        ELSE
          'Pembayaran iuran rumah · kuitansi ' || v_receipt
      END,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, CASE
      WHEN v_credit_held THEN format('Pembayaran diterima; kelebihan Rp%s menunggu persetujuan pengurus lain sebelum jadi saldo rumah', v_surplus)
      WHEN v_surplus > 0 THEN format('Pembayaran diterima; kelebihan Rp%s disimpan ke saldo rumah', v_surplus)
      ELSE 'Pembayaran diterima'
    END;
  ELSE
    UPDATE public.payments
    SET status = 'rejected',
        rejection_reason = COALESCE(p_rejection_reason, 'Bukti tidak sesuai mutasi'),
        verified_by = p_verifier_user_id,
        verified_at = NOW()
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'unpaid'
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND NOT EXISTS (
        SELECT 1 FROM public.payments p2
        WHERE p2.id <> v_pay.id
          AND p2.house_id = v_pay.house_id
          AND p2.status = 'pending'
          AND billing_month = ANY(p2.billing_months)
      );

    RETURN QUERY SELECT TRUE, 'Pembayaran ditolak';
  END IF;
END;
$function$;

-- Simpan sebagai saldo rumah: hanya bila bulan itu memang tidak punya tagihan terbuka.
CREATE OR REPLACE FUNCTION app.ab08_credit_without_bill_impl(p_payment_id uuid, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_verifier_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_is_own_house BOOLEAN := FALSE;
  v_expected_total BIGINT := 0;
  v_credit_amount BIGINT := 0;
  v_receipt TEXT;
  v_credit_id UUID;
  v_result JSONB;
BEGIN
  IF v_verifier_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang dapat menyimpan kelebihan transfer sebagai saldo rumah.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND user_id = v_verifier_id
    AND operation_type = 'credit_overpayment_without_bill'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF v_pay.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_PROCESSED'
      USING HINT = 'Pembayaran ini sudah diproses sebelumnya.';
  END IF;
  IF v_pay.submitted_by = v_verifier_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL'
      USING HINT = 'Pengurus tidak dapat memverifikasi pembayaran yang dikirim sendiri.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = v_verifier_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;
  IF v_is_own_house THEN
    RAISE EXCEPTION 'SELF_APPROVAL'
      USING HINT = 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri.';
  END IF;

  SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
  INTO v_expected_total
  FROM public.bills b
  WHERE b.complex_id = v_pay.complex_id
    AND b.house_id = v_pay.house_id
    AND b.billing_month = ANY(v_pay.billing_months)
    AND b.status IN ('pending_verification', 'unpaid')
    AND b.created_at <= v_pay.created_at;

  IF v_expected_total > 0 THEN
    RAISE EXCEPTION 'HAS_PENDING_BILLS'
      USING HINT = 'Masih ada tagihan aktif pada bulan tersebut; gunakan verifikasi pembayaran normal.';
  END IF;

  v_credit_amount := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);
  IF v_credit_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal setelah kode unik harus lebih dari Rp0 untuk disimpan sebagai saldo.';
  END IF;

  v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(replace(p_payment_id::text, '-', ''), 1, 12));

  UPDATE public.payments
  SET status = 'approved',
      verified_by = v_verifier_id,
      verified_at = NOW(),
      receipt_number = v_receipt
  WHERE id = p_payment_id;

  INSERT INTO public.house_credits (
    complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
  ) VALUES (
    v_complex_id,
    v_pay.house_id,
    v_credit_amount,
    v_credit_amount,
    p_payment_id,
    'Simpanan saldo rumah tanpa tagihan aktif · kuitansi ' || v_receipt,
    v_verifier_id
  )
  ON CONFLICT (source_payment_id) DO NOTHING
  RETURNING id INTO v_credit_id;

  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES (
    v_complex_id,
    v_pay.bank_account_id,
    'income',
    'Saldo kredit rumah',
    v_pay.total_transfer_idr,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
    format('Simpan saldo kredit rumah · kuitansi %s (Rp%s)', v_receipt, v_credit_amount),
    v_verifier_id
  );

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id,
    v_pay.submitted_by,
    'iuran',
    'Transfer disimpan ke saldo rumah',
    format('Transfer Rp%s telah diterima dan disimpan sebagai saldo kredit rumah Anda.', v_credit_amount),
    jsonb_build_object('type', 'house_credit_added', 'payment_id', p_payment_id, 'credit_idr', v_credit_amount)
  );

  v_result := jsonb_build_object(
    'success', TRUE,
    'payment_id', p_payment_id,
    'credit_id', v_credit_id,
    'credit_amount_idr', v_credit_amount,
    'receipt_number', v_receipt
  );

  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'credit_overpayment_without_bill', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

-- Pemakaian saldo rumah: pemakaian kedua untuk tagihan yang sama ikut tercatat.
CREATE OR REPLACE FUNCTION app.apply_house_credits_to_bill_impl(p_bill_id uuid)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_bill RECORD;
  v_needed BIGINT;
  v_credit RECORD;
  v_apply BIGINT;
  v_total_applied BIGINT := 0;
BEGIN
  SELECT id, complex_id, house_id, amount_idr, paid_amount_idr, status
  INTO v_bill
  FROM public.bills
  WHERE id = p_bill_id
  FOR UPDATE;

  IF NOT FOUND OR v_bill.status <> 'unpaid' THEN
    RETURN 0;
  END IF;

  v_needed := GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0);
  IF v_needed <= 0 THEN
    RETURN 0;
  END IF;

  FOR v_credit IN
    SELECT id, remaining_idr
    FROM public.house_credits
    WHERE complex_id = v_bill.complex_id
      AND house_id = v_bill.house_id
      AND remaining_idr > 0
    ORDER BY created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_apply := LEAST(v_needed, v_credit.remaining_idr);
    IF v_apply <= 0 THEN
      CONTINUE;
    END IF;

    UPDATE public.house_credits
    SET remaining_idr = remaining_idr - v_apply
    WHERE id = v_credit.id;

    INSERT INTO public.house_credit_usages (
      complex_id, house_id, credit_id, bill_id, amount_idr
    ) VALUES (
      v_bill.complex_id, v_bill.house_id, v_credit.id, v_bill.id, v_apply
    )
    ON CONFLICT (credit_id, bill_id)
    DO UPDATE SET amount_idr = public.house_credit_usages.amount_idr + EXCLUDED.amount_idr;

    v_needed := v_needed - v_apply;
    v_total_applied := v_total_applied + v_apply;
  END LOOP;

  IF v_total_applied > 0 THEN
    UPDATE public.bills
    SET paid_amount_idr = paid_amount_idr + v_total_applied,
        status = CASE
          WHEN paid_amount_idr + v_total_applied >= amount_idr THEN 'paid'
          ELSE 'unpaid'
        END
    WHERE id = v_bill.id;
  END IF;

  RETURN v_total_applied;
END;
$function$;

-- Saldo rumah selalu memotong tagihan yang belum lunas, bulan tertua dulu.
CREATE OR REPLACE FUNCTION app.apply_house_credits_to_house(p_house_id UUID)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_bill RECORD;
  v_total BIGINT := 0;
BEGIN
  FOR v_bill IN
    SELECT id FROM public.bills
    WHERE house_id = p_house_id AND status = 'unpaid' AND amount_idr > paid_amount_idr
    ORDER BY billing_month ASC, id ASC
  LOOP
    EXIT WHEN NOT EXISTS (
      SELECT 1 FROM public.house_credits WHERE house_id = p_house_id AND remaining_idr > 0
    );
    v_total := v_total + app.apply_house_credits_to_bill_impl(v_bill.id);
  END LOOP;
  RETURN v_total;
END;
$$;
REVOKE ALL ON FUNCTION app.apply_house_credits_to_house(UUID) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app.trg_house_credit_added()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  PERFORM app.apply_house_credits_to_house(NEW.house_id);
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_house_credit_added() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_house_credits_apply ON public.house_credits;
CREATE TRIGGER trg_house_credits_apply
AFTER INSERT ON public.house_credits
FOR EACH ROW WHEN (NEW.remaining_idr > 0)
EXECUTE FUNCTION app.trg_house_credit_added();

CREATE OR REPLACE FUNCTION app.trg_bill_uses_house_credit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.house_credits
    WHERE complex_id = NEW.complex_id AND house_id = NEW.house_id AND remaining_idr > 0
  ) THEN
    PERFORM app.apply_house_credits_to_bill_impl(NEW.id);
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_bill_uses_house_credit() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_bills_use_credit_insert ON public.bills;
CREATE TRIGGER trg_bills_use_credit_insert
AFTER INSERT ON public.bills
FOR EACH ROW WHEN (NEW.status = 'unpaid')
EXECUTE FUNCTION app.trg_bill_uses_house_credit();

DROP TRIGGER IF EXISTS trg_bills_use_credit_reopen ON public.bills;
CREATE TRIGGER trg_bills_use_credit_reopen
AFTER UPDATE OF status ON public.bills
FOR EACH ROW WHEN (NEW.status = 'unpaid' AND OLD.status IS DISTINCT FROM 'unpaid')
EXECUTE FUNCTION app.trg_bill_uses_house_credit();

-- Pembayaran yang dibatalkan menarik kembali saldo yang sempat terpakai.
-- Pemanggil sudah menihilkan sisa saldonya, jadi saldo ini tidak terpakai lagi.
CREATE OR REPLACE FUNCTION app.release_house_credit(p_credit_id UUID, p_expected_idr BIGINT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_use RECORD;
  v_total BIGINT := 0;
BEGIN
  FOR v_use IN
    DELETE FROM public.house_credit_usages WHERE credit_id = p_credit_id
    RETURNING bill_id, amount_idr
  LOOP
    UPDATE public.bills
    SET paid_amount_idr = GREATEST(paid_amount_idr - v_use.amount_idr, 0),
        status = CASE WHEN status = 'paid' THEN 'unpaid' ELSE status END
    WHERE id = v_use.bill_id;
    v_total := v_total + v_use.amount_idr;
  END LOOP;
  IF v_total <> p_expected_idr THEN
    RAISE EXCEPTION 'CREDIT_ALREADY_USED'
      USING HINT = 'Sebagian saldo kredit dari pembayaran ini sudah terpakai tagihan lain sehingga tidak dapat dibatalkan otomatis.';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.release_house_credit(UUID, BIGINT) FROM PUBLIC;

-- Pembatalan pembayaran: saldo rumah yang sudah terpakai ditarik lagi.
CREATE OR REPLACE FUNCTION app.exec_reverse_committee_payment(p_complex_id uuid, p_payment_id uuid, p_reason text, p_actor_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_pay RECORD;
  v_credit RECORD;
  v_alloc RECORD;
  v_member RECORD;
  v_orig_tx_date DATE;
  v_actor_name TEXT;
BEGIN
  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = p_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF NOT (
    v_pay.recorded_by_committee
    OR v_pay.is_cash_payment
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TUNAI-%'
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TRF-MNL-%'
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE_PAYMENT'
      USING HINT = 'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.';
  END IF;
  IF v_pay.status = 'reversed' THEN
    RAISE EXCEPTION 'ALREADY_REVERSED'
      USING HINT = 'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.';
  END IF;
  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'INVALID_STATE'
      USING HINT = 'Status pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Tolak jika bulan transaksi asli atau bulan berjalan sudah tutup buku.
  v_orig_tx_date := COALESCE(v_pay.paid_at_date, (v_pay.created_at AT TIME ZONE 'Asia/Jakarta')::DATE);
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = p_complex_id
      AND date_trunc('month', pr.period_month)::DATE IN (
        date_trunc('month', v_orig_tx_date)::DATE,
        date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE)::DATE
      )
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan transaksi sudah ditutup sehingga pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Batalkan usulan `overpayment_credit` yang masih `pending` untuk pembayaran ini
  -- agar pengurus kedua tidak bisa menyetujui kredit dari pembayaran yang dibatalkan.
  UPDATE app.finance_approvals
  SET status = 'rejected',
      decided_by = p_actor_user_id,
      decided_at = NOW()
  WHERE complex_id = p_complex_id
    AND kind = 'overpayment_credit'
    AND target_key = p_payment_id::text
    AND status = 'pending';

  -- Tarik kembali saldo rumah yang dihasilkan pembayaran ini.
  SELECT * INTO v_credit
  FROM public.house_credits
  WHERE source_payment_id = p_payment_id
  FOR UPDATE;
  IF FOUND THEN
    UPDATE public.house_credits
    SET remaining_idr = 0,
        note = left(note || ' [Dibatalkan: ' || p_reason || ']', 300)
    WHERE id = v_credit.id;
    -- Saldo yang sudah terpakai ditarik lagi dari tagihannya.
    PERFORM app.release_house_credit(v_credit.id, v_credit.amount_idr - v_credit.remaining_idr);
  END IF;

  -- Kembalikan `bills.paid_amount_idr` & `bills.status` sesuai tabel alokasi.
  IF EXISTS (SELECT 1 FROM public.payment_allocations WHERE payment_id = p_payment_id) THEN
    FOR v_alloc IN
      SELECT bill_id, applied_amount_idr AS amount_idr
      FROM public.payment_allocations
      WHERE payment_id = p_payment_id
    LOOP
      UPDATE public.bills
      SET paid_amount_idr = GREATEST(paid_amount_idr - v_alloc.amount_idr, 0),
          status = CASE
            WHEN GREATEST(paid_amount_idr - v_alloc.amount_idr, 0) >= amount_idr THEN 'paid'
            ELSE 'unpaid'
          END
      WHERE id = v_alloc.bill_id;
    END LOOP;
  ELSE
    FOR v_alloc IN
      SELECT bill_id, amount_idr
      FROM public.cash_payment_allocations
      WHERE payment_id = p_payment_id
    LOOP
      UPDATE public.bills
      SET paid_amount_idr = GREATEST(paid_amount_idr - v_alloc.amount_idr, 0),
          status = CASE
            WHEN GREATEST(paid_amount_idr - v_alloc.amount_idr, 0) >= amount_idr THEN 'paid'
            ELSE 'unpaid'
          END
      WHERE id = v_alloc.bill_id;
    END LOOP;
  END IF;

  -- Tandai `reversed` (otomatis membebaskan indeks parsial bukti/referensi AB-07).
  UPDATE public.payments
  SET status = 'reversed',
      reversed_at = NOW(),
      reversed_by = p_actor_user_id,
      reversal_reason = p_reason
  WHERE id = p_payment_id;

  -- Buat transaksi pembalikan pada rekening/kas yang sama.
  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    p_complex_id,
    v_pay.bank_account_id,
    'expense',
    CASE WHEN v_pay.is_cash_payment THEN 'Pembatalan Iuran Tunai' ELSE 'Pembatalan Iuran Transfer' END,
    v_pay.total_transfer_idr,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
    format(
      'Pembatalan %s %s: %s',
      CASE WHEN v_pay.is_cash_payment THEN 'bayar tunai' ELSE 'transfer warga' END,
      COALESCE(v_pay.receipt_number, p_payment_id::text),
      p_reason
    ),
    p_actor_user_id
  );

  SELECT COALESCE(full_name, 'Pengurus') INTO v_actor_name
  FROM public.users WHERE id = p_actor_user_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    p_complex_id,
    p_actor_user_id,
    v_actor_name,
    'payments',
    CASE WHEN v_pay.is_cash_payment THEN 'Batalkan pencatatan bayar tunai' ELSE 'Batalkan pencatatan pembayaran' END,
    'payments',
    p_payment_id,
    jsonb_build_object(
      'status', v_pay.status,
      'payment_channel', v_pay.payment_channel,
      'amount_idr', v_pay.total_transfer_idr,
      'receipt_number', v_pay.receipt_number
    ),
    jsonb_build_object('status', 'reversed', 'reason', p_reason)
  );

  -- Kirim notifikasi koreksi ke akun warga aktif rumah terkait (jika terdaftar).
  FOR v_member IN
    SELECT DISTINCT hm.user_id
    FROM public.house_members hm
    WHERE hm.complex_id = p_complex_id
      AND hm.house_id = v_pay.house_id
      AND hm.is_active = TRUE
      AND hm.user_id IS NOT NULL
      AND hm.user_id <> p_actor_user_id
  LOOP
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      p_complex_id,
      v_member.user_id,
      'iuran',
      'Pencatatan pembayaran dibatalkan',
      format(
        'Pencatatan pembayaran %s (%s) dibatalkan pengurus. Alasan: %s.',
        COALESCE(v_pay.receipt_number, '-'),
        app.rupiah(v_pay.total_transfer_idr),
        p_reason
      ),
      jsonb_build_object(
        'type', 'committee_payment_reversed',
        'payment_id', p_payment_id,
        'reason', p_reason
      )
    );
  END LOOP;

  RETURN jsonb_build_object(
    'success', TRUE,
    'pending_approval', FALSE,
    'payment_id', p_payment_id,
    'status', 'reversed',
    'reversed_amount_idr', v_pay.total_transfer_idr
  );
END;
$function$;

-- Pembatalan tidak lagi ditolak hanya karena saldonya sudah terpakai.
CREATE OR REPLACE FUNCTION public.reverse_committee_payment(p_payment_id uuid, p_reason text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_reason TEXT := nullif(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_existing JSONB;
  v_pay RECORD;
  v_house RECORD;
  v_orig_tx_date DATE;
  v_approval_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ROLE'
      USING HINT = 'Hanya pengurus komplek yang dapat membatalkan pencatatan pembayaran.';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Isi alasan pembatalan minimal 3 huruf.';
  END IF;

  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'reverse_committee_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_existing;
    END IF;
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF app.is_own_house(v_pay.house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus diurus pengurus lain.';
  END IF;
  IF NOT (
    v_pay.recorded_by_committee
    OR v_pay.is_cash_payment
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TUNAI-%'
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TRF-MNL-%'
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE_PAYMENT'
      USING HINT = 'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.';
  END IF;
  IF v_pay.status = 'reversed' THEN
    RAISE EXCEPTION 'ALREADY_REVERSED'
      USING HINT = 'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.';
  END IF;
  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'INVALID_STATE'
      USING HINT = 'Status pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Cek tutup buku lebih awal sebelum membuat antrean AB-26.
  v_orig_tx_date := COALESCE(v_pay.paid_at_date, (v_pay.created_at AT TIME ZONE 'Asia/Jakarta')::DATE);
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = v_complex_id
      AND date_trunc('month', pr.period_month)::DATE IN (
        date_trunc('month', v_orig_tx_date)::DATE,
        date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE)::DATE
      )
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan transaksi sudah ditutup sehingga pembayaran tidak dapat dibatalkan.';
  END IF;

  IF NOW() <= v_pay.created_at + INTERVAL '24 hours' THEN
    v_result := app.exec_reverse_committee_payment(v_complex_id, p_payment_id, v_reason, v_user_id);
  ELSE
    -- Lewat 24 jam: wajib persetujuan pengurus inti kedua (`KP-4` / `AB-26`).
    IF app.executive_committee_count(v_complex_id) <= 1 THEN
      RAISE EXCEPTION 'SECOND_OFFICER_REQUIRED'
        USING HINT = 'Pembatalan lewat 24 jam butuh pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu.';
    END IF;

    SELECT block, number INTO v_house FROM public.houses WHERE id = v_pay.house_id;

    v_approval_id := app.queue_finance_approval(
      v_complex_id,
      'reverse_committee_payment',
      p_payment_id::text,
      jsonb_build_object(
        'payment_id', p_payment_id,
        'house_id', v_pay.house_id,
        'amount_idr', v_pay.total_transfer_idr,
        'receipt_number', v_pay.receipt_number,
        'reason', v_reason
      ),
      format(
        'Batalkan pencatatan pembayaran %s Rumah %s-%s (%s). Alasan: %s',
        COALESCE(v_pay.receipt_number, '-'),
        COALESCE(v_house.block, '?'), COALESCE(v_house.number, '?'),
        app.rupiah(v_pay.total_transfer_idr),
        v_reason
      )
    );

    v_result := jsonb_build_object(
      'success', TRUE,
      'pending_approval', TRUE,
      'approval_id', v_approval_id,
      'payment_id', p_payment_id,
      'status', v_pay.status,
      'reversed_amount_idr', 0
    );
  END IF;

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    v_op_id, v_complex_id, v_user_id, 'reverse_committee_payment', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

-- Saldo rumah yang selama ini menganggur dipakai untuk tagihan yang sudah terbit.
DO $$
DECLARE
  v_house RECORD;
BEGIN
  FOR v_house IN
    SELECT DISTINCT house_id FROM public.house_credits WHERE remaining_idr > 0
  LOOP
    PERFORM app.apply_house_credits_to_house(v_house.house_id);
  END LOOP;
END;
$$;
