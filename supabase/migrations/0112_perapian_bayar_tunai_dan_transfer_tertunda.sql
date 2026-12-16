-- 0112_perapian_bayar_tunai_dan_transfer_tertunda.sql
-- Perapian: catat bayar tunai saat warga punya bukti transfer yang masih
-- menunggu diperiksa.
--
-- Bug lama (0064): bila pengurus mencatat tunai untuk satu bulan, seluruh bukti
-- transfer warga yang mencakup bulan itu langsung ditolak, termasuk transfer
-- yang juga membayar bulan lain. Bulan lain itu tertahan "menunggu verifikasi"
-- tanpa bukti di belakangnya, warga tidak bisa mengirim ulang
-- (ALREADY_SUBMITTED), uang transfernya tidak tercatat di kas, warga tidak
-- diberi tahu, dan penolakan ikut dihitung dalam batas perbaikan bukti.
--
-- Perbaikan:
--   * Bila bukti transfer yang menunggu juga mencakup bulan lain, catat tunai
--     ditolak dengan pesan jelas. Pengurus memeriksa bukti itu dulu.
--   * Bukti transfer satu bulan yang digantikan tunai tidak dihitung dalam batas
--     perbaikan bukti, dan pengirimnya diberi tahu.

CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE,
  p_amount_idr BIGINT DEFAULT NULL,
  p_paid_at_date DATE DEFAULT NULL,
  p_receiver_label TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_month DATE := date_trunc('month', p_month)::date;
  v_result UUID;
  v_pay RECORD;
BEGIN
  IF app.is_executive_committee(v_complex_id) AND app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus dicatat pengurus lain.';
  END IF;

  IF v_complex_id IS NOT NULL AND v_month IS NOT NULL AND app.is_executive_committee(v_complex_id) THEN
    PERFORM 1 FROM public.payments
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending'
    FOR UPDATE;
    IF EXISTS (
      SELECT 1 FROM public.payments
      WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending'
        AND v_month = ANY(billing_months)
        AND EXISTS (SELECT 1 FROM unnest(billing_months) AS m WHERE m <> v_month)
    ) THEN
      RAISE EXCEPTION 'PENDING_TRANSFER_OTHER_MONTHS'
        USING HINT = 'Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti itu dulu, lalu catat tunai bila masih kurang.';
    END IF;
  END IF;

  v_result := app.ab26_record_cash_payment_impl(
    p_house_id, p_month, p_amount_idr, p_paid_at_date, p_receiver_label, p_notes, p_client_operation_id
  );

  -- Bukti transfer yang baru saja digantikan tunai di transaksi ini.
  FOR v_pay IN
    UPDATE public.payments
    SET revision_limit_reset_at = NOW()
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'rejected'
      AND rejection_reason = 'Digantikan pembayaran tunai oleh pengurus'
      AND verified_at = NOW() AND revision_limit_reset_at IS NULL
    RETURNING id, submitted_by
  LOOP
    IF v_pay.submitted_by IS NOT NULL THEN
      INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
      VALUES (
        v_complex_id, v_pay.submitted_by, 'iuran',
        'Iuran dibayar tunai',
        'Pengurus mencatat iuran bulan ' || to_char(v_month, 'MM/YYYY')
          || ' dibayar tunai, jadi bukti transfer Anda untuk bulan itu tidak dipakai. Bila Anda sudah mentransfer, hubungi bendahara.',
        jsonb_build_object('type', 'payment_superseded_by_cash', 'payment_id', v_pay.id, 'month', v_month)
      );
    END IF;
  END LOOP;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0112', 'Perapian: catat tunai tidak lagi menolak transfer warga untuk beberapa bulan')
ON CONFLICT (version) DO NOTHING;
