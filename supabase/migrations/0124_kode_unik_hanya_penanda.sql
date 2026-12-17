-- 0124_kode_unik_hanya_penanda.sql
-- Kode unik pembayaran hanya penanda untuk mencocokkan mutasi, bukan syarat.
-- Syarat pembayaran: nominal transfer tidak kurang dari tagihan.
--
-- Sebelumnya aplikasi selalu mengirim unique_code_idr = kode unik rumah walau
-- warga mentransfer tepat sebesar tagihan (tanpa kode unik). Saat diverifikasi,
-- server mengurangi kode unik dari nominal sehingga pembayaran yang sebenarnya
-- cukup tercatat "kurang bayar" dan tagihan tetap belum lunas.
--
-- Perubahan: app.verify_payment_atomic_impl hanya memisahkan kode unik bila
-- sisa transfer tetap menutup tagihan. Pembayaran lama yang masih menunggu
-- verifikasi ikut tertangani tanpa perlu dikirim ulang.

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
    v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(p_payment_id::text, 1, 6));

    -- Lock matching pending_verification bills so concurrent actions cannot double-settle.
    PERFORM 1
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at
    FOR UPDATE;

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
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
          AND b.status = 'pending_verification'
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
      AND status = 'pending_verification'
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

INSERT INTO public.schema_migrations (version, description)
VALUES ('0124', 'Kode unik hanya penanda: transfer sebesar tagihan tanpa kode unik tidak dianggap kurang bayar')
ON CONFLICT (version) DO NOTHING;
