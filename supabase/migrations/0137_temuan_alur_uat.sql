-- 0137: temuan penelusuran skenario UAT dari awal sampai akhir.
--
-- 1. Pengeluaran yang menunggu persetujuan kedua bisa ditolak/dibatalkan.
-- 2. Pilihan iuran rumah kosong benar-benar dipakai, dan tagihan bulan depan
--    mengikuti status rumah.
-- 3. Penyewa yang diajukan pemilik bisa disetujui.
-- 4. Sanggahan pembayaran hanya dari penghuni rumahnya.
-- 5. Rekening yang masih dipakai tidak bisa dinonaktifkan.
-- 6. Kirim ulang bukti bayar saat kiriman pertama masih berjalan.
-- 7. Ubah tarif tidak menagih rumah kosong, dan iuran yang dihentikan tidak
--    menyisakan tagihan Rp0.
-- 8. Tanggal masa jabatan memakai WIB.

-- ---------------------------------------------------------------------------
-- 1. Pengeluaran ditolak pengurus kedua atau dibatalkan pencatatnya
-- ---------------------------------------------------------------------------
-- Tanpa jalan ini, satu pengeluaran yang salah menahan tutup buku selamanya.
ALTER TABLE public.transactions
  ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejected_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

COMMENT ON COLUMN public.transactions.rejected_at IS
  'Terisi: pengeluaran ditolak pengurus kedua atau dibatalkan pencatatnya, tidak pernah mengurangi kas.';

-- Persetujuan mengubah baris lama; tanpa ini HP lain tidak tahu ada perubahan.
DROP TRIGGER IF EXISTS trg_transactions_updated_at ON public.transactions;
CREATE TRIGGER trg_transactions_updated_at
  BEFORE UPDATE ON public.transactions
  FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at();

CREATE OR REPLACE FUNCTION public.reject_second_expense(p_tx_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_reason TEXT := left(btrim(COALESCE(p_reason, '')), 300);
  v_tx RECORD;
  v_own BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus berwenang yang dapat menolak pengeluaran.';
  END IF;
  IF length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED' USING HINT = 'Isi alasannya minimal 3 huruf.';
  END IF;
  SELECT * INTO v_tx FROM public.transactions
  WHERE id = p_tx_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Transaksi tidak ditemukan.';
  END IF;
  IF NOT v_tx.requires_second_approval OR v_tx.second_approved_by IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_APPROVED' USING HINT = 'Pengeluaran ini sudah masuk kas, jadi tidak bisa ditolak.';
  END IF;
  IF v_tx.rejected_at IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_REJECTED' USING HINT = 'Pengeluaran ini sudah ditolak atau dibatalkan.';
  END IF;
  v_own := v_tx.input_by = v_user_id;
  UPDATE public.transactions
  SET rejected_at = NOW(), rejected_by = v_user_id, rejection_reason = v_reason
  WHERE id = p_tx_id;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value, reason
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'transactions',
    CASE WHEN v_own THEN 'Batalkan pengeluaran ' ELSE 'Tolak pengeluaran ' END || left(v_tx.description, 160),
    'transactions', p_tx_id, jsonb_build_object('amount_idr', v_tx.amount_idr), v_reason
  );
  IF NOT v_own THEN
    PERFORM app.notify_user(
      v_complex_id, v_tx.input_by, 'Pengeluaran ditolak',
      format('%s %s ditolak: %s', app.rupiah(v_tx.amount_idr), left(v_tx.description, 80), v_reason),
      jsonb_build_object('type', 'expense_rejected', 'transaction_id', p_tx_id)
    );
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_second_expense(p_tx_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_tx RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus berwenang yang dapat menyetujui.';
  END IF;
  SELECT * INTO v_tx FROM public.transactions WHERE id = p_tx_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Transaksi tidak ditemukan.';
  END IF;
  IF NOT v_tx.requires_second_approval THEN
    RAISE EXCEPTION 'INVALID_STATE' USING HINT = 'Pengeluaran ini tidak perlu persetujuan kedua.';
  END IF;
  IF v_tx.rejected_at IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_REJECTED' USING HINT = 'Pengeluaran ini sudah ditolak atau dibatalkan.';
  END IF;
  IF v_tx.input_by = v_user_id THEN
    RAISE EXCEPTION 'SAME_OFFICER: Persetujuan kedua harus dilakukan oleh pengurus lain.';
  END IF;
  IF v_tx.second_approved_by IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_APPROVED: Pengeluaran ini sudah disetujui.';
  END IF;
  UPDATE public.transactions SET second_approved_by = v_user_id, second_approved_at = NOW()
  WHERE id = p_tx_id AND complex_id = v_complex_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.close_monthly_book(p_month date, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_totals RECORD;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menutup buku.';
  END IF;
  -- Menutup bulan berjalan menghalangi pencatatan iuran sampai akhir bulan.
  IF v_month IS NULL OR v_month >= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'MONTH_NOT_ENDED'
      USING HINT = 'Buku bulan ini baru bisa ditutup setelah bulannya selesai.';
  END IF;
  -- Tunggu pencatatan yang sedang berjalan supaya angkanya ikut terhitung.
  PERFORM pg_advisory_xact_lock(hashtext('close_book:' || v_complex_id::text));
  IF EXISTS (
    SELECT 1 FROM public.transactions t
    WHERE t.complex_id = v_complex_id
      AND t.requires_second_approval AND t.second_approved_by IS NULL AND t.rejected_at IS NULL
      AND date_trunc('month', t.tx_date)::DATE = v_month
  ) THEN
    RAISE EXCEPTION 'PENDING_APPROVALS'
      USING HINT = 'Masih ada pengeluaran bulan itu yang menunggu persetujuan kedua.';
  END IF;

  SELECT * INTO v_totals FROM app.month_cash_totals(v_complex_id, v_month);
  INSERT INTO public.published_reports AS pr (
    complex_id, period_month, notes, published_by,
    total_income_idr, total_expense_idr, ending_balance_idr
  ) VALUES (
    v_complex_id, v_month, NULLIF(left(btrim(COALESCE(p_notes, '')), 500), ''), v_user_id,
    v_totals.income_idr, v_totals.expense_idr, v_totals.ending_balance_idr
  )
  ON CONFLICT (complex_id, period_month) DO UPDATE
  SET notes = EXCLUDED.notes,
      published_by = EXCLUDED.published_by,
      total_income_idr = EXCLUDED.total_income_idr,
      total_expense_idr = EXCLUDED.total_expense_idr,
      ending_balance_idr = EXCLUDED.ending_balance_idr,
      -- Angka berubah berarti pemeriksaan kas lama tidak berlaku lagi.
      audited_by = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_by END,
      audited_at = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_at END
  RETURNING pr.id INTO v_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'reports', 'Tutup buku ' || to_char(v_month, 'YYYY-MM'),
          'published_reports', v_id,
          jsonb_build_object('masuk', v_totals.income_idr, 'keluar', v_totals.expense_idr, 'saldo', v_totals.ending_balance_idr));
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app.handover_report_snapshot(p_complex_id uuid, p_user_id uuid, p_role_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_accounts UUID[];
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT COALESCE(array_agg(a), ARRAY[]::UUID[]) INTO v_accounts
  FROM app.handover_owned_accounts(p_complex_id, p_user_id, p_role_code) a;

  RETURN jsonb_build_object(
    'generated_at', NOW(),
    'role_code', p_role_code,
    'role_label', app.committee_role_label(p_complex_id, p_role_code),
    'accounts', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'account_id', ba.id,
        'label', app.bank_account_label(ba.id),
        'is_cash', ba.is_cash_register,
        'balance_idr', COALESCE(app.bank_account_balance(ba.id), 0)
      ) ORDER BY ba.is_cash_register, ba.created_at)
      FROM public.bank_accounts ba WHERE ba.id = ANY(v_accounts)
    ), '[]'::jsonb),
    'total_balance_idr', COALESCE((
      SELECT SUM(COALESCE(app.bank_account_balance(a), 0)) FROM unnest(v_accounts) a
    ), 0),
    'pending_payments_count', (
      SELECT count(*) FROM public.payments p
      WHERE p.complex_id = p_complex_id AND p.status = 'pending' AND p.bank_account_id = ANY(v_accounts)
    ),
    'pending_payments_idr', COALESCE((
      SELECT SUM(p.total_transfer_idr) FROM public.payments p
      WHERE p.complex_id = p_complex_id AND p.status = 'pending' AND p.bank_account_id = ANY(v_accounts)
    ), 0),
    'pending_expenses_count', (
      SELECT count(*) FROM public.transactions t
      WHERE t.complex_id = p_complex_id AND t.tx_type = 'expense'
        AND t.requires_second_approval = TRUE AND t.second_approved_by IS NULL AND t.rejected_at IS NULL
    ),
    'pending_cash_advances_count', (
      SELECT count(*) FROM public.cash_advances c
      WHERE c.complex_id = p_complex_id AND c.status = 'pending'
    ),
    'open_complaints_assigned_count', (
      SELECT count(*) FROM public.complaints c
      WHERE c.complex_id = p_complex_id AND c.assigned_to = p_user_id
        AND c.status IN ('received', 'in_progress')
    ),
    'houses_in_arrears_count', (
      SELECT count(DISTINCT b.house_id) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid' AND b.billing_month < v_month
    ),
    'legacy_arrears_houses_count', (
      SELECT count(DISTINCT b.house_id) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid'
        AND b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
    ),
    'legacy_arrears_months_count', (
      SELECT count(*) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid'
        AND b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
    ),
    'legacy_disputes_pending_count', (
      SELECT count(*) FROM public.legacy_bill_disputes d
      WHERE d.complex_id = p_complex_id AND d.status = 'pending'
    ),
    'last_reconciliation_at', (
      SELECT max(r.created_at) FROM public.reconciliations r
      WHERE r.complex_id = p_complex_id AND r.bank_account_id = ANY(v_accounts)
    ),
    'snapshot_date', v_today
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- 2. Iuran rumah kosong
-- ---------------------------------------------------------------------------
-- Pilihan "Keamanan saja / Bebas iuran / Penuh" sebelumnya tidak disimpan
-- server. Bawaannya bebas iuran, sama dengan perilaku server selama ini.
ALTER TABLE public.houses
  ADD COLUMN IF NOT EXISTS vacant_fee_mode TEXT NOT NULL DEFAULT 'exempt';
ALTER TABLE public.houses DROP CONSTRAINT IF EXISTS houses_vacant_fee_mode_check;
ALTER TABLE public.houses ADD CONSTRAINT houses_vacant_fee_mode_check
  CHECK (vacant_fee_mode IN ('exempt', 'security_only', 'full'));
COMMENT ON COLUMN public.houses.vacant_fee_mode IS
  'Iuran rutin yang ditagih saat rumah berstatus kosong.';

CREATE OR REPLACE FUNCTION app.house_pays_component(p_status text, p_vacant_mode text, p_component_name text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN p_status IN ('occupied', 'rented') THEN TRUE
    WHEN p_status = 'vacant' AND p_vacant_mode = 'full' THEN TRUE
    WHEN p_status = 'vacant' AND p_vacant_mode = 'security_only'
      THEN lower(COALESCE(p_component_name, '')) LIKE '%keamanan%'
    ELSE FALSE
  END;
$function$;

CREATE OR REPLACE FUNCTION public.issue_house_bills_single_month(p_house_id uuid, p_month date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
#variable_conflict use_column
DECLARE
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_inserted INTEGER := 0;
  v_bill_rec RECORD;
BEGIN
  -- Lewati bulan yang sudah memiliki catatan lunas pra-aplikasi (`legacy_prepaid`).
  IF EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.house_id = p_house_id
      AND b.billing_month = v_month
      AND b.component_id IS NULL
      AND b.status = 'paid'
  ) THEN
    RETURN 0;
  END IF;

  FOR v_bill_rec IN
    WITH house AS (
      SELECT h.id, h.complex_id, h.status, h.vacant_fee_mode
      FROM public.houses h
      WHERE h.id = p_house_id
        AND h.merged_into_house_id IS NULL
    ),
    active_rates AS (
      SELECT DISTINCT ON (fr.component_id)
        fr.component_id,
        fr.amount_idr,
        fc.name AS component_name
      FROM public.fee_rates fr
      JOIN public.fee_components fc ON fc.id = fr.component_id
      JOIN house ON house.complex_id = fr.complex_id
      WHERE fr.effective_month <= v_month
        AND fc.is_routine = TRUE
        AND fc.is_active = TRUE
      ORDER BY fr.component_id, fr.effective_month DESC
    ),
    inserted_rows AS (
      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      SELECT house.complex_id, house.id, v_month, ar.component_id, ar.component_name, ar.amount_idr, 'unpaid'
      FROM house
      CROSS JOIN active_rates ar
      WHERE ar.amount_idr > 0
        AND app.house_pays_component(house.status, house.vacant_fee_mode, ar.component_name)
        AND NOT EXISTS (
          SELECT 1 FROM public.bills b
          WHERE b.house_id = house.id
            AND b.component_id = ar.component_id
            AND b.billing_month = v_month
        )
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
      RETURNING id
    )
    SELECT id FROM inserted_rows ORDER BY id
  LOOP
    v_inserted := v_inserted + 1;
    PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
  END LOOP;

  RETURN v_inserted;
END;
$function$;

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
            AND app.house_pays_component(h.status, h.vacant_fee_mode, ar.component_name)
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
    SELECT h.id, h.status, h.vacant_fee_mode AS vacant_mode
    FROM public.houses h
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

CREATE OR REPLACE FUNCTION app.trg_fee_rates_issue_bills()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_is_routine_active BOOLEAN := FALSE;
  v_house RECORD;
BEGIN
  IF COALESCE(NEW.amount_idr, 0) <= 0 THEN
    RETURN NEW;
  END IF;
  IF NEW.effective_month > v_this_month THEN
    RETURN NEW;
  END IF;

  SELECT (fc.is_routine AND fc.is_active) INTO v_is_routine_active
  FROM public.fee_components fc
  WHERE fc.id = NEW.component_id;
  IF NOT COALESCE(v_is_routine_active, FALSE) THEN
    RETURN NEW;
  END IF;

  FOR v_house IN
    SELECT h.id
    FROM public.houses h
    WHERE h.complex_id = NEW.complex_id
      AND (h.status IN ('occupied', 'rented') OR h.vacant_fee_mode <> 'exempt')
      AND h.merged_into_house_id IS NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.bills b
        WHERE b.house_id = h.id
          AND b.billing_month = v_this_month
          AND (b.component_id = NEW.component_id OR (b.component_id IS NULL AND b.status = 'paid'))
      )
  LOOP
    PERFORM public.issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_dues_period(p_complex_id uuid, p_until_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_until DATE := date_trunc('month', p_until_month)::date;
  v_old DATE;
  v_house RECORD;
  v_bills INTEGER := 0;
BEGIN
  IF NOT app.is_executive_committee(p_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur masa berlaku iuran.';
  END IF;
  SELECT dues_issued_until INTO v_old FROM complexes WHERE id = p_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komplek tidak ditemukan.';
  END IF;
  IF v_until IS NULL OR v_until < v_this_month THEN
    RAISE EXCEPTION 'DUES_PERIOD_INVALID' USING HINT = 'Pilih bulan terakhir mulai bulan ini.';
  END IF;
  IF v_until > (v_this_month + INTERVAL '23 months')::date THEN
    RAISE EXCEPTION 'DUES_PERIOD_TOO_LONG' USING HINT = 'Masa berlaku iuran paling lama 24 bulan.';
  END IF;
  IF v_old IS NOT NULL AND v_until < v_old THEN
    IF EXISTS (
      SELECT 1 FROM bills b
      WHERE b.complex_id = p_complex_id
        AND b.billing_month > v_until
        AND NOT EXISTS (
          SELECT 1 FROM fee_components fc
          WHERE fc.id = b.component_id AND fc.is_routine = FALSE
        )
        AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0)
    ) THEN
      RAISE EXCEPTION 'DUES_PERIOD_SHORTER'
        USING HINT = 'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.';
    END IF;
    DELETE FROM bills b
    WHERE b.complex_id = p_complex_id
      AND b.billing_month > v_until
      AND NOT EXISTS (
        SELECT 1 FROM fee_components fc
        WHERE fc.id = b.component_id AND fc.is_routine = FALSE
      )
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0;
  END IF;
  UPDATE complexes SET dues_issued_until = v_until WHERE id = p_complex_id;
  FOR v_house IN
    SELECT h.id FROM houses h
    WHERE h.complex_id = p_complex_id AND (h.status IN ('occupied', 'rented') OR h.vacant_fee_mode <> 'exempt') AND h.merged_into_house_id IS NULL
  LOOP
    v_bills := v_bills + issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah masa berlaku iuran sampai ' || to_char(v_until, 'MM/YYYY'), 'complexes', p_complex_id,
          jsonb_build_object('dues_issued_until', v_old),
          jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills));
  RETURN jsonb_build_object('dues_issued_until', v_until, 'bills_created', v_bills);
END;
$function$;

-- Tagihan rutin diterbitkan sampai setahun ke depan. Saat rumah dikosongkan,
-- dihuni lagi, atau digabung, bulan-bulan depan yang belum dibayar harus ikut
-- berubah. Tagihan sampai bulan berjalan tetap seperti semula.
CREATE OR REPLACE FUNCTION app.sync_house_future_bills(p_house_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_house public.houses%ROWTYPE;
  v_removed INTEGER;
BEGIN
  SELECT * INTO v_house FROM public.houses WHERE id = p_house_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  DELETE FROM public.bills b
  USING public.fee_components fc
  WHERE b.house_id = p_house_id
    AND b.billing_month > v_month
    AND b.status = 'unpaid' AND b.paid_amount_idr = 0
    AND fc.id = b.component_id AND fc.is_routine
    AND (v_house.merged_into_house_id IS NOT NULL
         OR NOT app.house_pays_component(v_house.status, v_house.vacant_fee_mode, fc.name));
  GET DIAGNOSTICS v_removed = ROW_COUNT;
  IF v_removed > 0 THEN
    -- Baris yang dihapus tidak terlihat oleh pembaruan berkala di HP lain.
    UPDATE public.bills SET updated_at = NOW()
    WHERE id = (SELECT id FROM public.bills WHERE complex_id = v_house.complex_id LIMIT 1);
  END IF;
  IF v_house.merged_into_house_id IS NULL THEN
    PERFORM public.issue_house_bills_for_month(p_house_id, v_month);
  END IF;
END;
$function$;

DROP FUNCTION IF EXISTS app.ab26_exec_house_status(uuid, uuid, text, boolean, text);

CREATE OR REPLACE FUNCTION app.ab26_exec_house_status(p_complex_id uuid, p_house_id uuid, p_status text, p_heir_process boolean, p_agreement_note text, p_vacant_fee_mode text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_old_status TEXT;
  v_label TEXT;
BEGIN
  SELECT status, block || '-' || number INTO v_old_status, v_label
  FROM public.houses WHERE id = p_house_id AND complex_id = p_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tidak ditemukan.';
  END IF;
  UPDATE public.houses
  SET status = p_status,
      vacant_fee_mode = CASE WHEN p_status = 'vacant' THEN COALESCE(p_vacant_fee_mode, vacant_fee_mode)
                             ELSE vacant_fee_mode END,
      heir_process = COALESCE(p_heir_process, heir_process),
      agreement_note = COALESCE(NULLIF(btrim(p_agreement_note), ''), agreement_note)
  WHERE id = p_house_id AND complex_id = p_complex_id;
  PERFORM app.sync_house_future_bills(p_house_id);
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'houses',
          'Ubah status rumah ' || v_label, 'houses', p_house_id, to_jsonb(v_old_status), to_jsonb(p_status));
END;
$function$;

CREATE OR REPLACE FUNCTION app.ab26_exec_merge_houses(p_complex_id uuid, p_child_house_id uuid, p_target_house_id uuid, p_writeoff_unpaid boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_child_label TEXT;
  v_target_label TEXT;
  v_written_off INTEGER := 0;
BEGIN
  SELECT block || '-' || number INTO v_child_label FROM public.houses
  WHERE id = p_child_house_id AND complex_id = p_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;
  SELECT block || '-' || number INTO v_target_label FROM public.houses
  WHERE id = p_target_house_id AND complex_id = p_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;
  -- Diperiksa lagi saat disetujui: rumahnya bisa sudah digabung lebih dulu.
  PERFORM app.assert_houses_can_merge(p_complex_id, p_child_house_id, p_target_house_id);
  -- Rumah yang dulu digabung ke rumah asal ikut pindah ke rumah tujuan.
  UPDATE public.houses SET merged_into_house_id = p_target_house_id
  WHERE complex_id = p_complex_id AND merged_into_house_id = p_child_house_id;
  UPDATE public.houses
  SET merged_into_house_id = p_target_house_id,
      agreement_note = 'Digabung dengan ' || v_target_label || ' (bayar 1 iuran)'
  WHERE id = p_child_house_id AND complex_id = p_complex_id;
  IF COALESCE(p_writeoff_unpaid, FALSE) THEN
    WITH w AS (
      UPDATE public.bills SET status = 'exempt'
      WHERE complex_id = p_complex_id AND house_id = p_child_house_id AND status = 'unpaid'
      RETURNING 1
    )
    SELECT count(*) INTO v_written_off FROM w;
  END IF;
  -- Satu iuran untuk dua rumah: bulan depan rumah asal tidak ditagih lagi.
  PERFORM app.sync_house_future_bills(p_child_house_id);
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'houses',
          'Gabungkan rumah ' || v_child_label || ' ke ' || v_target_label,
          'houses', p_child_house_id, to_jsonb(v_child_label),
          jsonb_build_object('target', v_target_label, 'tagihan_dihapus', v_written_off));
END;
$function$;

CREATE OR REPLACE FUNCTION public.decide_finance_approval(p_approval_id uuid, p_approve boolean, p_writeoff_unpaid boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req app.finance_approvals%ROWTYPE;
  v_p JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memberi persetujuan.';
  END IF;
  SELECT * INTO v_req FROM app.finance_approvals
  WHERE id = p_approval_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Permintaan ini sudah diproses atau tidak ada.';
  END IF;
  IF NOT app.finance_approval_is_live(v_req.requested_at) THEN
    UPDATE app.finance_approvals SET status = 'rejected', decided_at = NOW() WHERE id = v_req.id;
    RAISE EXCEPTION 'APPROVAL_EXPIRED' USING HINT = 'Permintaan ini sudah lewat 7 hari. Minta diajukan ulang.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengajukan.';
  END IF;
  v_p := v_req.payload;

  -- Cek `SELF_HOUSE` pada penyetuju untuk pembatalan pembayaran pengurus
  -- (berlaku baik saat menyetujui maupun menolak).
  IF v_req.kind IN ('reverse_committee_payment', 'legacy_bill_adjust')
     AND app.is_own_house((v_p->>'house_id')::uuid) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
  END IF;

  IF COALESCE(p_approve, FALSE) THEN
    IF v_req.kind = 'merge_houses' THEN
      IF app.is_own_house((v_p->>'child_house_id')::uuid) OR app.is_own_house((v_p->>'target_house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_merge_houses(v_complex_id, (v_p->>'child_house_id')::uuid,
                                         (v_p->>'target_house_id')::uuid, COALESCE(p_writeoff_unpaid, FALSE));
    ELSIF v_req.kind = 'house_vacant' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_house_status(v_complex_id, (v_p->>'house_id')::uuid, 'vacant',
                                         (v_p->>'heir_process')::boolean, v_p->>'agreement_note',
                                         v_p->>'vacant_fee_mode');
    ELSIF v_req.kind = 'fee_rate' THEN
      PERFORM app.ab26_exec_fee_rate((v_p->>'component_id')::uuid, (v_p->>'amount_idr')::bigint,
                                     (v_p->>'effective_month')::date);
    ELSIF v_req.kind = 'overpayment_credit' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab08_apply_overpayment_credit(v_complex_id, v_p);
    ELSIF v_req.kind = 'owner_registration' THEN
      PERFORM app.ab09_approve_registration_impl((v_p->>'request_id')::uuid, TRUE, NULL);
    ELSIF v_req.kind = 'revision_reset' THEN
      PERFORM app.ab08_exec_revision_reset(v_complex_id, (v_p->>'house_id')::uuid, (v_p->>'billing_month')::date);
    ELSIF v_req.kind = 'announcement' THEN
      PERFORM app.ab24_release_announcement(v_complex_id, (v_p->>'announcement_id')::uuid);
    ELSIF v_req.kind = 'reverse_committee_payment' THEN
      PERFORM app.exec_reverse_committee_payment(
        v_complex_id,
        (v_p->>'payment_id')::uuid,
        COALESCE(v_p->>'reason', 'Pembatalan disetujui pengurus kedua'),
        v_user_id
      );
    ELSIF v_req.kind = 'legacy_bill_adjust' THEN
      PERFORM app.exec_legacy_bill_adjust(
        v_complex_id,
        (v_p->>'bill_id')::uuid,
        v_p->>'action',
        NULLIF(v_p->>'new_amount_idr', '')::bigint,
        COALESCE(v_p->>'reason', 'Koreksi disetujui pengurus kedua'),
        v_user_id
      );
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
  END IF;

  -- AB-24: pengumuman yang ditolak tidak pernah tampil ke warga, jadi dihapus.
  IF NOT COALESCE(p_approve, FALSE) AND v_req.kind = 'announcement' THEN
    DELETE FROM public.announcements
    WHERE id = (v_p->>'announcement_id')::uuid
      AND complex_id = v_complex_id
      AND is_held;
  END IF;

  UPDATE app.finance_approvals
  SET status = CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END,
      decided_by = v_user_id, decided_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'approvals',
          CASE WHEN COALESCE(p_approve, FALSE) THEN 'Setujui: ' ELSE 'Tolak: ' END || v_req.summary,
          'finance_approvals', v_req.id,
          jsonb_build_object('hapus_tagihan_lama', COALESCE(p_writeoff_unpaid, FALSE)));

  PERFORM app.notify_user(
    v_complex_id, v_req.requested_by,
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Permintaan disetujui' ELSE 'Permintaan ditolak' END,
    v_req.summary || CASE WHEN COALESCE(p_approve, FALSE)
      THEN ' Sudah disetujui pengurus lain dan sudah berlaku.'
      ELSE ' Ditolak pengurus lain.' END,
    jsonb_build_object('type', 'finance_approval_decided', 'approval_id', v_req.id)
  );

  RETURN jsonb_build_object('approval_id', v_req.id, 'approved', COALESCE(p_approve, FALSE));
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_house_status(p_house_id uuid, p_status text, p_vacant_fee_mode text DEFAULT NULL::text, p_heir_process boolean DEFAULT NULL::boolean, p_agreement_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_old_mode TEXT;
  v_mode TEXT := lower(NULLIF(btrim(COALESCE(p_vacant_fee_mode, '')), ''));
  v_label TEXT;
  v_approval_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengubah status rumah.';
  END IF;
  IF p_status NOT IN ('occupied', 'rented', 'vacant') THEN
    RAISE EXCEPTION 'INVALID_STATUS: Status rumah tidak valid.';
  END IF;
  -- Aplikasi mengirim nama pilihannya apa adanya.
  IF v_mode = 'securityonly' THEN
    v_mode := 'security_only';
  END IF;
  IF v_mode IS NOT NULL AND v_mode NOT IN ('exempt', 'security_only', 'full') THEN
    RAISE EXCEPTION 'INVALID_VACANT_MODE' USING HINT = 'Pilih iuran rumah kosong: keamanan saja, bebas iuran, atau penuh.';
  END IF;
  SELECT status, vacant_fee_mode, block || '-' || number INTO v_old_status, v_old_mode, v_label
  FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tidak ditemukan.';
  END IF;
  IF app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Status rumah Anda sendiri harus diubah pengurus lain.';
  END IF;

  v_mode := COALESCE(v_mode, v_old_mode);

  -- Mengosongkan rumah atau mengubah iuran rumah kosong mengurangi tagihan.
  IF p_status = 'vacant' AND (v_old_status <> 'vacant' OR v_mode <> v_old_mode)
     AND app.executive_committee_count(v_complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_complex_id, 'house_vacant', p_house_id::text,
      jsonb_build_object('house_id', p_house_id, 'status', p_status,
                         'heir_process', p_heir_process, 'agreement_note', p_agreement_note,
                         'vacant_fee_mode', v_mode),
      'Rumah ' || v_label || ' akan dijadikan kosong ('
        || CASE v_mode WHEN 'full' THEN 'iuran penuh' WHEN 'security_only' THEN 'bayar keamanan saja'
             ELSE 'bebas iuran' END || ' mulai bulan depan).'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  PERFORM app.ab26_exec_house_status(v_complex_id, p_house_id, p_status, p_heir_process, p_agreement_note, v_mode);
  RETURN jsonb_build_object('pending_approval', FALSE);
END;
$function$;

-- Layar "Data rumah" memakai fungsi ini. Sebelumnya status kosong langsung
-- berlaku tanpa pengurus kedua, juga untuk rumah pengurus itu sendiri.
DROP FUNCTION IF EXISTS public.update_house_details(uuid, text, text, text);

CREATE OR REPLACE FUNCTION public.update_house_details(p_house_id uuid, p_block text, p_number text, p_status text DEFAULT NULL::text, p_vacant_fee_mode text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_house houses%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_number, '')), '\s+', '', 'g'));
  v_status TEXT := nullif(trim(coalesce(p_status, '')), '');
  v_old_addr TEXT;
  v_new_addr TEXT;
  v_change JSONB := '{}'::jsonb;
BEGIN
  SELECT * INTO v_house FROM houses WHERE id = p_house_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rumah tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_house.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengubah data rumah.';
  END IF;
  v_number := coalesce(nullif(regexp_replace(v_number, '^0+(?=[0-9])', ''), ''), v_number);
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status IS NOT NULL AND v_status NOT IN ('occupied', 'rented', 'vacant') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni, disewa, atau kosong.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM houses
    WHERE complex_id = v_house.complex_id AND id <> v_house.id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = app.normalize_house_block(v_block)
      AND app.normalize_house_number(number) = app.normalize_house_number(v_number)
  ) THEN
    RAISE EXCEPTION 'HOUSE_EXISTS' USING HINT = 'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.';
  END IF;
  UPDATE houses SET
    block = v_block,
    number = v_number,
    gang = CASE WHEN gang = v_house.block THEN v_block ELSE gang END,
    status = CASE WHEN v_status IN ('occupied', 'rented') THEN v_status ELSE status END
  WHERE id = v_house.id;
  IF v_status = 'vacant' THEN
    IF v_house.status <> 'vacant'
       OR replace(lower(COALESCE(p_vacant_fee_mode, v_house.vacant_fee_mode)), 'securityonly', 'security_only')
          <> v_house.vacant_fee_mode THEN
      v_change := update_house_status(v_house.id, 'vacant', p_vacant_fee_mode);
    END IF;
  ELSIF v_status IS DISTINCT FROM v_house.status AND v_status IS NOT NULL THEN
    PERFORM app.sync_house_future_bills(v_house.id);
  END IF;
  SELECT status INTO v_status FROM houses WHERE id = v_house.id;

  v_old_addr := v_house.block || '-' || v_house.number;
  v_new_addr := v_block || '-' || v_number;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_house.complex_id, current_app_user_id(),
          coalesce((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Pengurus'),
          'houses',
          'Ubah data rumah ' || v_old_addr
            || CASE WHEN v_old_addr IS DISTINCT FROM v_new_addr THEN ' → ' || v_new_addr ELSE '' END,
          'houses', v_house.id,
          jsonb_build_object('block', v_house.block, 'number', v_house.number, 'status', v_house.status),
          jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));
  RETURN jsonb_build_object('house_id', v_house.id, 'block', v_block, 'number', v_number,
                            'status', v_status,
                            'pending_approval', COALESCE((v_change->>'pending_approval')::boolean, FALSE));
END;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Penyewa yang diajukan pemilik
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.register_tenant(p_house_id uuid, p_tenant_name text, p_tenant_phone text, p_lease_end_date date, p_tenant_email text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house RECORD;
  v_new_id UUID;
  v_clean_name TEXT;
  v_clean_phone TEXT;
  v_clean_email TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  SELECT id, block, number INTO v_house FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = p_house_id AND hm.user_id = v_user_id
        AND hm.is_active = TRUE AND hm.member_type = 'owner'
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemilik rumah atau pengurus yang dapat mendaftarkan penyewa.';
  END IF;
  v_clean_name := left(btrim(COALESCE(p_tenant_name, '')), 60);
  v_clean_phone := regexp_replace(COALESCE(p_tenant_phone, ''), '\s+', '', 'g');
  v_clean_email := NULLIF(btrim(COALESCE(p_tenant_email, '')), '');
  IF length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_TENANT: Nama penyewa minimal 2 karakter.';
  END IF;
  IF length(v_clean_phone) < 8 THEN
    RAISE EXCEPTION 'INVALID_PHONE: Nomor HP penyewa tidak valid.';
  END IF;
  IF p_lease_end_date < (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'INVALID_LEASE_END: Tanggal akhir sewa tidak boleh di masa lalu.';
  END IF;
  -- Ketuk dua kali atau kirim ulang: pakai pengajuan yang masih menunggu.
  PERFORM pg_advisory_xact_lock(hashtext('tenant_reg:' || p_house_id::text));
  SELECT id INTO v_new_id FROM public.registration_requests
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND is_owner_invited
    AND status = 'pending' AND app.phone_key(tenant_phone) = app.phone_key(v_clean_phone)
  LIMIT 1;
  IF FOUND THEN
    RETURN v_new_id;
  END IF;
  INSERT INTO public.registration_requests (
    complex_id, user_id, house_id, proposed_block, proposed_number, member_type,
    house_status, email, tenant_name, tenant_phone, lease_end_date, is_owner_invited, status
  ) VALUES (
    v_complex_id, NULL, p_house_id, v_house.block, v_house.number, 'tenant',
    'rented', v_clean_email, v_clean_name, v_clean_phone, p_lease_end_date, TRUE, 'pending'
  )
  RETURNING id INTO v_new_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pemilik/Pengurus', 'houses',
          'Ajukan penyewa rumah ' || v_house.block || '-' || v_house.number,
          'registration_requests', v_new_id, to_jsonb(v_clean_name));
  RETURN v_new_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app.phone_key(p_phone text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  -- 08…, 628…, dan +628… adalah nomor yang sama.
  SELECT NULLIF(regexp_replace(regexp_replace(COALESCE(p_phone, ''), '[^0-9]', '', 'g'), '^(62|0)', ''), '');
$function$;

CREATE OR REPLACE FUNCTION app.notify_house_owners(
  p_complex_id uuid, p_house_id uuid, p_title text, p_body text, p_payload jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
  SELECT app.notify_user(p_complex_id, hm.user_id, p_title, p_body, p_payload)
  FROM public.house_members hm
  WHERE hm.complex_id = p_complex_id AND hm.house_id = p_house_id
    AND hm.member_type = 'owner' AND hm.is_active;
$function$;

CREATE OR REPLACE FUNCTION app.ab09_approve_registration_impl(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_req public.registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_norm_block TEXT;
  v_norm_number TEXT;
  v_label TEXT;
  v_note TEXT;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT * INTO v_req FROM public.registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = public.current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
  v_label := v_req.proposed_block || '-' || v_req.proposed_number;

  IF NOT p_approve THEN
    v_note := COALESCE(nullif(trim(coalesce(p_note, '')), ''), 'Ditolak pengurus');
    UPDATE public.registration_requests
    SET status = 'rejected',
        reviewed_by = public.current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = v_note
    WHERE id = v_req.id;

    -- KA-01: biarkan users.is_active tetap TRUE agar warga bisa membaca alasan & mengajukan ulang,
    -- sementara is_approved tetap FALSE sehingga tidak bisa mengakses data komplek.
    UPDATE public.users
    SET is_active = TRUE
    WHERE id = v_req.user_id AND is_approved = FALSE;

    IF v_req.user_id IS NULL THEN
      PERFORM app.notify_house_owners(
        v_req.complex_id, v_req.house_id, 'Pengajuan penyewa ditolak',
        format('Penyewa %s untuk Rumah %s: %s', COALESCE(v_req.tenant_name, ''), v_label, v_note),
        jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id));
      RETURN NULL;
    END IF;

    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah ditolak',
      format('Rumah %s: %s', v_label, v_note),
      jsonb_build_object('type', 'registration_rejected', 'request_id', v_req.id)
    );
    RETURN NULL;
  END IF;

  v_norm_block := app.normalize_house_block(v_req.proposed_block);
  v_norm_number := app.normalize_house_number(v_req.proposed_number);
  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM public.houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM public.houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (
      v_req.complex_id,
      upper(trim(v_req.proposed_block)),
      v_norm_number,
      upper(trim(v_req.proposed_block)),
      v_code,
      CASE
        WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
        ELSE 'occupied'
      END
    )
    RETURNING id INTO v_house_id;
  ELSE
    UPDATE public.houses
    SET status = CASE
      WHEN coalesce(v_req.house_status, '') = 'rented' OR v_req.member_type = 'tenant' THEN 'rented'
      WHEN status = 'vacant' OR coalesce(v_req.house_status, '') = 'occupied' THEN 'occupied'
      ELSE status
    END
    WHERE id = v_house_id AND status IN ('vacant', 'occupied', 'rented');
  END IF;

  -- Penyewa yang diajukan pemilik belum punya akun. Persetujuan mencatat
  -- rumahnya disewa; keanggotaan dibuat saat penyewa mendaftar sendiri.
  IF v_req.user_id IS NULL THEN
    UPDATE public.registration_requests
    SET status = 'approved', house_id = v_house_id,
        reviewed_by = public.current_app_user_id(), reviewed_at = NOW()
    WHERE id = v_req.id;
    PERFORM public.issue_house_bills_for_month(v_house_id, v_month);
    PERFORM app.notify_house_owners(
      v_req.complex_id, v_house_id, 'Penyewa disetujui',
      format('Minta %s memasang aplikasi, lalu mendaftar dengan kode komplek %s untuk Rumah %s sebagai penyewa.',
             COALESCE(NULLIF(v_req.tenant_name, ''), 'penyewa'),
             (SELECT join_code FROM public.complexes WHERE id = v_req.complex_id), v_label),
      jsonb_build_object('type', 'registration_approved', 'request_id', v_req.id, 'house_id', v_house_id));
    RETURN v_house_id;
  END IF;

  INSERT INTO public.house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, public.current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  -- Masa sewa ikut dari pengajuan pemilik untuk nomor HP yang sama.
  IF v_req.member_type = 'tenant' THEN
    UPDATE public.house_members hm
    SET lease_end = r.lease_end_date
    FROM (
      SELECT rr.lease_end_date FROM public.registration_requests rr
      WHERE rr.house_id = v_house_id AND rr.is_owner_invited AND rr.status = 'approved'
        AND app.phone_key(rr.tenant_phone)
          = app.phone_key((SELECT phone FROM public.users WHERE id = v_req.user_id))
      ORDER BY rr.reviewed_at DESC LIMIT 1
    ) r
    WHERE hm.house_id = v_house_id AND hm.user_id = v_req.user_id;
  END IF;

  UPDATE public.users SET is_approved = TRUE, is_active = TRUE WHERE id = v_req.user_id;

  UPDATE public.registration_requests
  SET status = 'approved',
      house_id = v_house_id,
      reviewed_by = public.current_app_user_id(),
      reviewed_at = NOW()
  WHERE id = v_req.id;

  PERFORM public.issue_house_bills_for_month(v_house_id, v_month);

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, v_req.user_id, 'umum', 'Pendaftaran rumah disetujui',
    format('Rumah %s sudah aktif. Buka aplikasi untuk melihat tagihan bulan ini.', v_label),
    jsonb_build_object('type', 'registration_approved', 'request_id', v_req.id, 'house_id', v_house_id)
  );

  RETURN v_house_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Sanggahan pembayaran hanya dari pengirim bukti atau penghuni rumahnya
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.submit_payment_dispute(p_payment_id uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pay RECORD;
  v_clean TEXT := left(btrim(COALESCE(p_reason, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF length(v_clean) < 10 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan sanggahan minimal 10 karakter.';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Pembayaran tidak ditemukan.';
  END IF;
  IF v_pay.submitted_by <> v_user_id AND NOT app.is_own_house(v_pay.house_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Sanggahan hanya bisa dikirim penghuni rumah yang pembayarannya ditolak.';
  END IF;
  IF v_pay.status <> 'rejected' THEN
    RAISE EXCEPTION 'NOT_REJECTED: Hanya pembayaran yang ditolak yang dapat disanggah.';
  END IF;

  -- AB-19: satu sanggahan per pembayaran.
  IF EXISTS (
    SELECT 1 FROM public.payment_disputes d
    WHERE d.complex_id = v_complex_id AND d.payment_id = p_payment_id
  ) THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  INSERT INTO public.payment_disputes (complex_id, payment_id, user_id, reason)
  VALUES (v_complex_id, p_payment_id, v_user_id, v_clean)
  ON CONFLICT (complex_id, payment_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id], 'Sanggahan pembayaran iuran',
    'Warga menyanggah bukti bayar yang ditolak. Buka verifikasi pembayaran untuk menjawab.',
    jsonb_build_object('type', 'payment_dispute', 'payment_id', p_payment_id)
  );
  RETURN v_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Rekening yang masih dipakai tidak bisa dinonaktifkan
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.deactivate_bank_account(p_bank_account_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  -- Dua pengurus yang menonaktifkan rekening berbeda tidak boleh sama-sama
  -- lolos lalu menyisakan komplek tanpa rekening.
  PERFORM 1 FROM bank_accounts WHERE complex_id = v_complex_id ORDER BY id FOR UPDATE;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE
      AND id <> p_bank_account_id
  ) THEN
    RAISE EXCEPTION 'LAST_ACCOUNT'
      USING HINT = 'Ini satu-satunya rekening tujuan transfer. Tambah rekening lain dulu.';
  END IF;
  IF COALESCE(app.bank_account_balance(p_bank_account_id), 0) <> 0
     AND EXISTS (SELECT 1 FROM bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id) THEN
    RAISE EXCEPTION 'BALANCE_NOT_ZERO'
      USING HINT = 'Rekening ini masih bersaldo. Pindahkan dulu saldonya lewat transfer antar rekening.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM payments
    WHERE complex_id = v_complex_id AND bank_account_id = p_bank_account_id AND status = 'pending'
  ) OR EXISTS (
    SELECT 1 FROM transactions
    WHERE complex_id = v_complex_id AND bank_account_id = p_bank_account_id
      AND requires_second_approval AND second_approved_by IS NULL AND rejected_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_IN_USE'
      USING HINT = 'Masih ada bukti transfer atau pengeluaran di rekening ini yang menunggu diperiksa. Selesaikan dulu.';
  END IF;
  UPDATE bank_accounts SET is_active = FALSE WHERE id = p_bank_account_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'finance', 'Nonaktifkan rekening',
          'bank_accounts', p_bank_account_id);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Kirim ulang bukti bayar dengan nomor kiriman yang sama
-- ---------------------------------------------------------------------------
-- Tanpa kunci, kiriman ulang saat sinyal lambat menjawab ALREADY_SUBMITTED
-- padahal kiriman pertamanya berhasil.

CREATE OR REPLACE FUNCTION public.submit_payment_idempotent(p_client_operation_id uuid, p_house_id uuid, p_bank_account_id uuid, p_billing_months date[], p_base_amount_idr bigint, p_unique_code_idr integer, p_total_transfer_idr bigint, p_proof_url text DEFAULT NULL::text, p_proof_sha256 text DEFAULT NULL::text, p_proof_dhash text DEFAULT NULL::text, p_bank_reference text DEFAULT NULL::text, p_ocr_amount_idr bigint DEFAULT NULL::bigint, p_ocr_date date DEFAULT NULL::date, p_ocr_status_keyword text DEFAULT NULL::text, p_client_recorded_at timestamp with time zone DEFAULT now(), p_proof_check_score smallint DEFAULT NULL::smallint, p_proof_check_verdict text DEFAULT NULL::text, p_proof_check_reasons text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_sub TEXT := app.current_sub();
  v_existing JSONB;
  v_house RECORD;
  v_clean_proof TEXT := nullif(trim(coalesce(p_proof_url, '')), '');
  v_storage_obj RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_reasons TEXT[] := ARRAY[]::TEXT[];
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
  v_unpaid_count INTEGER := 0;
  v_blocked_count INTEGER := 0;
  v_is_suspicious BOOLEAN := FALSE;
  v_exceeded_month DATE;
  v_client_hint JSONB := NULL;
  v_missing_month DATE;
  v_month_count INTEGER;
  v_open_total BIGINT := 0;
  v_pending_count INTEGER := 0;
  v_etag TEXT;
  v_size BIGINT;
  v_ref_norm TEXT := app.normalize_bank_reference(p_bank_reference);
  v_dhash TEXT := lower(nullif(trim(coalesce(p_proof_dhash, '')), ''));
  v_similar RECORD;
  v_dup_of UUID;
  v_dup_note TEXT;
  v_constraint TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;

  IF p_proof_check_verdict = 'not_receipt' THEN
    RAISE EXCEPTION 'PROOF_NOT_RECEIPT'
      USING HINT = 'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.';
  END IF;

  PERFORM app.lock_operation(COALESCE(p_client_operation_id, gen_random_uuid()));
  SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND operation_type = 'submit_payment'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- AB-06: batas kiriman per akun.
  PERFORM app.check_rate_limit('submit_payment:' || v_user_id::text, 10, interval '1 hour');

  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  SELECT count(DISTINCT m) INTO v_month_count FROM unnest(p_billing_months) AS m;
  IF v_month_count > 24 THEN
    RAISE EXCEPTION 'TOO_MANY_MONTHS' USING HINT = 'Maksimal 24 bulan dalam satu kiriman.';
  END IF;
  -- AB-06: bukti transfer wajib.
  IF v_clean_proof IS NULL THEN
    RAISE EXCEPTION 'PROOF_REQUIRED' USING HINT = 'Lampirkan foto bukti transfer dulu.';
  END IF;
  IF p_total_transfer_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal transfer harus lebih dari Rp0.';
  END IF;

  SELECT id, block, number INTO v_house FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.house_members
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND user_id = v_user_id AND is_active = TRUE
  ) AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening tujuan tidak ditemukan atau tidak aktif.';
  END IF;

  -- Validate storage object path & ownership when a proof path is supplied.
  IF v_clean_proof IS NOT NULL THEN
    IF v_clean_proof ~* '^[a-z][a-z0-9+.-]*://'
       OR v_clean_proof LIKE '/%'
       OR v_clean_proof LIKE '%\\%'
       OR position('..' in v_clean_proof) > 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_URL'
        USING HINT = 'Path bukti transfer tidak valid.';
    END IF;

    IF split_part(v_clean_proof, '/', 1) <> v_complex_id::text
       OR (
         split_part(v_clean_proof, '/', 2) <> v_user_id::text
         AND split_part(v_clean_proof, '/', 2) <> p_house_id::text
       )
       OR length(split_part(v_clean_proof, '/', 3)) = 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_PATH'
        USING HINT = 'Path bukti transfer harus berada di folder komplek dan rumah/akun Anda.';
    END IF;

    IF to_regclass('storage.objects') IS NOT NULL THEN
      SELECT o.id, o.owner_id, o.metadata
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
          USING HINT = 'File bukti transfer bukan milik akun Anda.';
      END IF;

      -- AB-07: tanda isi file dihitung server penyimpanan, bukan aplikasi.
      v_etag := nullif(btrim(coalesce(v_storage_obj.metadata->>'eTag', ''), '"'), '');
      v_size := CASE WHEN coalesce(v_storage_obj.metadata->>'size', '') ~ '^[0-9]+$'
                     THEN (v_storage_obj.metadata->>'size')::BIGINT END;
    END IF;
  END IF;

  PERFORM 1 FROM public.bills
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months)
  FOR UPDATE;

  SELECT count(*) FILTER (WHERE status = 'unpaid'),
         count(*) FILTER (WHERE status IN ('pending_verification', 'paid'))
  INTO v_unpaid_count, v_blocked_count
  FROM public.bills WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months);
  -- AB-06: setiap bulan yang dipilih harus punya tagihan rumah ini.
  SELECT m INTO v_missing_month FROM unnest(p_billing_months) AS m
  WHERE NOT EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m
  ) LIMIT 1;
  IF v_missing_month IS NOT NULL THEN
    RAISE EXCEPTION 'MONTH_NOT_BILLED'
      USING HINT = format('Belum ada tagihan untuk bulan %s.', to_char(v_missing_month, 'YYYY-MM'));
  END IF;

  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED' USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;

  -- AB-06: nominal wajar dibanding tagihan yang dipilih.
  SELECT coalesce(sum(GREATEST(b.amount_idr - coalesce(b.paid_amount_idr, 0), 0)), 0) INTO v_open_total
  FROM public.bills b
  WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id
    AND b.billing_month = ANY(p_billing_months) AND b.status = 'unpaid';
  IF p_total_transfer_idr > GREATEST(v_open_total, 1) * 50 THEN
    RAISE EXCEPTION 'AMOUNT_OUT_OF_RANGE'
      USING HINT = 'Nominal transfer jauh di atas tagihan yang dipilih. Periksa lagi nominalnya.';
  END IF;

  -- AB-06: paling banyak 3 bukti menunggu per rumah.
  SELECT count(*) INTO v_pending_count FROM public.payments
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending';
  IF v_pending_count >= 3 THEN
    RAISE EXCEPTION 'TOO_MANY_PENDING'
      USING HINT = 'Masih ada 3 bukti yang menunggu dicek bendahara. Tunggu salah satunya selesai dulu.';
  END IF;

  -- AB-08: batas perbaikan dihitung per pengirim (3x) dan per rumah (6x);
  -- penolakan yang sudah dibuka pengurus tidak dihitung.
  SELECT m INTO v_exceeded_month FROM unnest(p_billing_months) AS m
  WHERE EXISTS (
    SELECT 1 FROM public.bills b WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m AND b.status = 'unpaid'
  ) AND (
    (SELECT count(*) FROM public.payments p
     WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected'
       AND p.submitted_by = v_user_id AND p.revision_limit_reset_at IS NULL
       AND m = ANY(p.billing_months)) >= 3
    OR
    (SELECT count(*) FROM public.payments p
     WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected'
       AND p.revision_limit_reset_at IS NULL
       AND m = ANY(p.billing_months)) >= 6
  ) LIMIT 1;
  IF v_exceeded_month IS NOT NULL THEN
    RAISE EXCEPTION 'REVISION_LIMIT_REACHED'
      USING HINT = format('Batas perbaikan bukti untuk bulan %s sudah tercapai. Minta bendahara membuka batas.', to_char(v_exceeded_month, 'YYYY-MM'));
  END IF;

  -- AB-07: satu file bukti hanya untuk satu pembayaran di seluruh server.
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.proof_etag = v_etag AND p.status IN ('pending', 'approved', 'underpaid')
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai. Kirim bukti transfer yang baru.';
  END IF;

  -- AB-07: nomor referensi bank hanya sekali per rekening tujuan.
  IF v_ref_norm IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.bank_account_id = p_bank_account_id AND p.bank_reference_norm = v_ref_norm
      AND p.status IN ('pending', 'approved', 'underpaid')
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
      USING HINT = 'Nomor referensi transfer ini sudah dipakai untuk pembayaran lain.';
  END IF;

  -- AB-07: bukti yang mirip bukti lama wajib dicek pemverifikasi.
  IF v_dhash ~ '^[0-9a-f]{16}$' AND v_dhash <> '0000000000000000' THEN
    SELECT p.id, h.block, h.number, p.billing_months INTO v_similar
    FROM (
      SELECT id, house_id, billing_months, proof_dhash
      FROM public.payments
      WHERE complex_id = v_complex_id AND status <> 'rejected'
        AND proof_dhash ~ '^[0-9a-f]{16}$'
      ORDER BY created_at DESC
      LIMIT 500
    ) p
    JOIN public.houses h ON h.id = p.house_id
    WHERE app.hex_hamming(p.proof_dhash, v_dhash) <= 6
    LIMIT 1;
    IF FOUND THEN
      v_dup_of := v_similar.id;
      v_dup_note := format('Mirip bukti lama Rumah %s-%s (%s)', v_similar.block, v_similar.number,
        coalesce(to_char(v_similar.billing_months[1], 'MM/YYYY'), '-'));
      v_reasons := array_append(v_reasons, v_dup_note);
    END IF;
  END IF;

  -- Server-side checks run independently and cannot be bypassed by client verdict.
  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments WHERE complex_id = v_complex_id AND proof_sha256 = p_proof_sha256 AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;
    IF v_is_duplicate_hash THEN
      v_reasons := array_append(v_reasons, 'Foto bukti transfer identik pernah dikirim sebelumnya');
      v_dup_note := coalesce(v_dup_note, 'Foto bukti identik pernah dikirim sebelumnya');
    END IF;
  END IF;

  IF p_ocr_amount_idr IS NOT NULL AND p_ocr_amount_idr <> p_total_transfer_idr THEN
    v_reasons := array_append(
      v_reasons,
      format('Nominal terbaca (Rp%s) berbeda dengan jumlah transfer (Rp%s)', p_ocr_amount_idr, p_total_transfer_idr)
    );
  END IF;

  IF p_proof_check_verdict = 'unknown' THEN
    v_reasons := array_append(
      v_reasons,
      'Perkiraan aplikasi perlu konfirmasi (skor: ' || COALESCE(p_proof_check_score, 0)::text || ')'
    );
  END IF;

  v_is_suspicious := COALESCE(array_length(v_reasons, 1), 0) > 0;
  IF v_is_suspicious THEN
    v_suspicious_reason := array_to_string(v_reasons, '; ');
  END IF;

  IF p_proof_check_verdict IS NOT NULL OR p_proof_check_score IS NOT NULL OR p_proof_check_reasons IS NOT NULL THEN
    v_client_hint := jsonb_build_object(
      'verdict', p_proof_check_verdict,
      'score', p_proof_check_score,
      'reasons', COALESCE(to_jsonb(p_proof_check_reasons), '[]'::jsonb),
      'unverified_client_estimate', TRUE,
      'label', 'Perkiraan aplikasi (belum terverifikasi bank)'
    );
  END IF;

  BEGIN
  INSERT INTO public.payments (
    proof_etag, proof_size, bank_reference_norm, duplicate_of_payment_id, duplicate_review_note,
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    proof_url, proof_sha256, proof_dhash, bank_reference, ocr_amount_idr, ocr_date, ocr_status_keyword,
    is_flagged_suspicious, suspicious_reason, proof_check_score, proof_check_verdict, proof_check_reasons,
    client_hint, status
  ) VALUES (
    v_etag, v_size, v_ref_norm, v_dup_of, v_dup_note,
    v_complex_id, p_house_id, v_user_id, p_bank_account_id, p_billing_months,
    GREATEST(p_base_amount_idr, 0), GREATEST(p_unique_code_idr, 0), p_total_transfer_idr,
    v_clean_proof, nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''), nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr, p_ocr_date, nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_suspicious, v_suspicious_reason, p_proof_check_score, p_proof_check_verdict, p_proof_check_reasons,
    v_client_hint, 'pending'
  )
  RETURNING id INTO v_payment_id;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'payments_bank_reference_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
        USING HINT = 'Nomor referensi transfer ini sudah dipakai untuk pembayaran lain.';
    ELSIF v_constraint = 'payments_proof_etag_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = 'Foto bukti ini sudah pernah dipakai. Kirim bukti transfer yang baru.';
    END IF;
    RAISE;
  END;

  UPDATE public.bills SET status = 'pending_verification'
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months) AND status = 'unpaid';

  -- AB-06: satu pemberitahuan per rumah per 30 menit.
  IF NOT EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.complex_id = v_complex_id
      AND o.payload->>'type' = 'payment_submitted'
      AND o.payload->>'house_id' = p_house_id::text
      AND o.created_at > now() - interval '30 minutes'
  ) THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload, client_op_id)
    VALUES (
      v_complex_id, 'bendahara', 'iuran', 'Bukti pembayaran iuran baru',
      format('Rumah %s-%s mengirim bukti transfer %s untuk diverifikasi.', v_house.block, v_house.number, app.rupiah(p_total_transfer_idr)),
      jsonb_build_object('type', 'payment_submitted', 'payment_id', v_payment_id, 'house_id', p_house_id),
      p_client_operation_id
    )
    ON CONFLICT (client_op_id) DO NOTHING;
  END IF;

  v_result := jsonb_build_object('payment_id', v_payment_id, 'status', 'pending', 'is_flagged_suspicious', v_is_suspicious);

  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result);

  RETURN v_result;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 7. Ubah tarif: rumah kosong dan iuran yang dihentikan
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.ab26_set_fee_rate_impl(p_component_id uuid, p_amount_idr bigint, p_effective_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_component fee_components%ROWTYPE;
  v_old_amount BIGINT;
  v_updated INTEGER := 0;
  v_diffs INTEGER := 0;
BEGIN
  SELECT * INTO v_component FROM fee_components WHERE id = p_component_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Komponen iuran tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_component.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah tarif iuran.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi tarif iuran yang benar.';
  END IF;
  IF v_month IS NULL OR v_month <= v_this_month THEN
    RAISE EXCEPTION 'RATE_BACKDATE'
      USING HINT = 'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.';
  END IF;
  SELECT amount_idr INTO v_old_amount FROM fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_month
  ORDER BY effective_month DESC LIMIT 1;
  INSERT INTO fee_rates (complex_id, component_id, amount_idr, effective_month, approved_by, approved_at)
  VALUES (v_component.complex_id, p_component_id, p_amount_idr, v_month, current_app_user_id(), NOW())
  ON CONFLICT (component_id, effective_month)
  DO UPDATE SET amount_idr = EXCLUDED.amount_idr, approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;
  WITH target AS (
    SELECT b.id,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE AND b.status = 'unpaid' AND b.paid_amount_idr = 0
  ),
  changed AS (
    UPDATE bills b SET amount_idr = t.rate
    FROM target t WHERE b.id = t.id AND t.rate IS NOT NULL AND b.amount_idr <> t.rate
    RETURNING 1
  )
  SELECT count(*) INTO v_updated FROM changed;
  -- Iuran dihentikan (tarif Rp0): tidak boleh tersisa tagihan Rp0 yang
  -- selamanya "belum bayar" karena tidak ada yang bisa dibayar.
  DELETE FROM bills b
  WHERE b.component_id = p_component_id AND b.billing_month >= v_month
    AND b.amount_idr = 0 AND b.status = 'unpaid' AND b.paid_amount_idr = 0;
  -- Tarif diturunkan lagi: tagihan selisih yang belum dibayar tidak berlaku.
  DELETE FROM bills d
  WHERE d.component_id = p_component_id AND d.billing_month >= v_month
    AND d.is_rate_hike_diff = TRUE AND d.status = 'unpaid' AND d.paid_amount_idr = 0
    AND NOT EXISTS (
      SELECT 1 FROM bills b
      WHERE b.house_id = d.house_id AND b.component_id = d.component_id
        AND b.billing_month = d.billing_month AND b.is_rate_hike_diff = FALSE
        AND b.amount_idr < (SELECT fr.amount_idr FROM fee_rates fr
                            WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
                            ORDER BY fr.effective_month DESC LIMIT 1)
    );

  WITH paid AS (
    SELECT b.complex_id, b.house_id, b.billing_month, b.amount_idr,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    JOIN houses h ON h.id = b.house_id
    WHERE b.component_id = p_component_id AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE AND b.status IN ('paid', 'pending_verification')
      -- Rumah kosong bebas iuran atau yang sudah digabung tidak ditagih selisih.
      AND h.merged_into_house_id IS NULL
      AND app.house_pays_component(h.status, h.vacant_fee_mode, v_component.name)
  ),
  diffs AS (
    INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, is_rate_hike_diff, amount_idr, status)
    SELECT p.complex_id, p.house_id, p.billing_month, p_component_id,
           'Selisih kenaikan ' || v_component.name, TRUE, p.rate - p.amount_idr, 'unpaid'
    FROM paid p WHERE p.rate > p.amount_idr
    ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff)
    DO UPDATE SET amount_idr = EXCLUDED.amount_idr
      WHERE bills.status = 'unpaid' AND bills.paid_amount_idr = 0
    RETURNING 1
  )
  SELECT count(*) INTO v_diffs FROM diffs;
  -- Iuran yang sempat dihentikan berlaku lagi: terbitkan bulan yang sudah
  -- masuk masa tagihan.
  IF p_amount_idr > 0 AND COALESCE(v_old_amount, 0) = 0 AND v_component.is_routine THEN
    PERFORM app.sync_house_future_bills(h.id)
    FROM houses h
    WHERE h.complex_id = v_component.complex_id AND h.merged_into_house_id IS NULL;
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_component.complex_id, current_app_user_id(), 'Pengurus', 'billing',
          'Ubah tarif ' || v_component.name || ' mulai ' || to_char(v_month, 'MM/YYYY'),
          'fee_rates', p_component_id,
          jsonb_build_object('amount_idr', v_old_amount),
          jsonb_build_object('amount_idr', p_amount_idr, 'effective_month', v_month,
                             'bills_updated', v_updated, 'diff_bills', v_diffs));
  RETURN jsonb_build_object('component_id', p_component_id, 'amount_idr', p_amount_idr,
                            'effective_month', v_month, 'bills_updated', v_updated, 'diff_bills', v_diffs);
END;
$function$;

-- Bayar di muka yang ditolak atau dibatalkan setelah rumahnya kosong tidak
-- boleh menghidupkan lagi tagihan bulan depan. Ditunda sampai akhir transaksi
-- supaya proses pembayaran yang sedang berjalan tetap melihat tagihannya.
CREATE OR REPLACE FUNCTION app.trg_bills_drop_future_unbillable()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
BEGIN
  DELETE FROM public.bills b
  USING public.houses h, public.fee_components fc
  WHERE b.id = NEW.id
    AND b.billing_month > (NOW() AT TIME ZONE 'Asia/Jakarta')::date
    AND b.status = 'unpaid' AND b.paid_amount_idr = 0
    AND h.id = b.house_id
    AND fc.id = b.component_id AND fc.is_routine
    AND (h.merged_into_house_id IS NOT NULL
         OR NOT app.house_pays_component(h.status, h.vacant_fee_mode, fc.name));
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION app.trg_bills_drop_future_unbillable() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_bills_drop_future_unbillable ON public.bills;
CREATE CONSTRAINT TRIGGER trg_bills_drop_future_unbillable
  AFTER UPDATE OF status, paid_amount_idr ON public.bills
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  WHEN (NEW.status = 'unpaid' AND NEW.paid_amount_idr = 0
        AND (OLD.status IS DISTINCT FROM NEW.status
             OR OLD.paid_amount_idr IS DISTINCT FROM NEW.paid_amount_idr))
  EXECUTE FUNCTION app.trg_bills_drop_future_unbillable();

-- ---------------------------------------------------------------------------
-- 8. Tanggal masa jabatan memakai WIB, bukan UTC
-- ---------------------------------------------------------------------------
-- Antara pukul 00.00 dan 07.00 WIB, CURRENT_DATE masih kemarin.
DO $$
DECLARE
  v_fn regprocedure;
BEGIN
  FOR v_fn IN
    SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'app') AND p.prokind = 'f'
      AND p.proname IN ('_create_complex_impl', 'accept_committee_invite',
                        'accept_committee_invite_v2', 'decide_committee_join_request')
      AND p.prosrc LIKE '%CURRENT_DATE%'
  LOOP
    EXECUTE replace(pg_get_functiondef(v_fn), 'CURRENT_DATE', '(NOW() AT TIME ZONE ''Asia/Jakarta'')::date');
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- Hak akses
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.reject_second_expense(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_second_expense(UUID, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.update_house_details(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_house_details(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION app.house_pays_component(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.sync_house_future_bills(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.ab26_exec_house_status(UUID, UUID, TEXT, BOOLEAN, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.phone_key(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.notify_house_owners(UUID, UUID, TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Rapikan data yang sudah terlanjur: tagihan bulan depan milik rumah kosong
-- atau rumah yang sudah digabung, dan tagihan Rp0 dari iuran yang dihentikan.
-- ---------------------------------------------------------------------------
DELETE FROM public.bills
WHERE amount_idr = 0 AND status = 'unpaid' AND paid_amount_idr = 0 AND component_id IS NOT NULL;

SELECT app.sync_house_future_bills(h.id)
FROM public.houses h
WHERE h.status = 'vacant' OR h.merged_into_house_id IS NOT NULL;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0137', 'Temuan alur UAT: pengeluaran menunggu, iuran rumah kosong, penyewa dari pemilik')
ON CONFLICT (version) DO NOTHING;
