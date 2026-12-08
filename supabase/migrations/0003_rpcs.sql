-- 0003_rpcs.sql
-- Idempotent & atomic server RPCs for critical operations.

-- 1. Idempotent 1st-of-month billing generator (safe to re-run without duplicates).
CREATE OR REPLACE FUNCTION generate_monthly_bills(p_complex_id UUID, p_billing_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_month DATE := date_trunc('month', p_billing_month)::DATE;
  v_inserted INTEGER := 0;
  v_row_count INTEGER := 0;
  v_house RECORD;
  v_comp RECORD;
  v_rate BIGINT;
BEGIN
  FOR v_house IN
    SELECT h.id, h.status, COALESCE(r.vacant_mode, 'security_only') AS vacant_mode
    FROM houses h
    LEFT JOIN house_fee_rules r ON r.house_id = h.id
    WHERE h.complex_id = p_complex_id
      AND h.merged_into_house_id IS NULL
  LOOP
    FOR v_comp IN
      SELECT fc.id, fc.name, fc.is_routine, fc.billable_statuses, fc.start_month, fc.installment_months
      FROM fee_components fc
      WHERE fc.complex_id = p_complex_id
        AND fc.is_active = TRUE
    LOOP
      -- Skip ad-hoc fees outside installment window
      IF NOT v_comp.is_routine AND v_comp.start_month IS NOT NULL AND v_comp.installment_months IS NOT NULL THEN
        IF v_month < date_trunc('month', v_comp.start_month)::DATE
           OR v_month >= (date_trunc('month', v_comp.start_month)::DATE + (v_comp.installment_months || ' months')::INTERVAL) THEN
          CONTINUE;
        END IF;
      END IF;

      -- Apply house status & empty-house rules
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
      FROM fee_rates fr
      WHERE fr.component_id = v_comp.id
        AND fr.effective_month <= v_month
      ORDER BY fr.effective_month DESC
      LIMIT 1;

      IF v_rate IS NULL THEN
        CONTINUE;
      END IF;

      INSERT INTO bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      VALUES (p_complex_id, v_house.id, v_month, v_comp.id, v_comp.name, v_rate, 'unpaid')
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING;

      GET DIAGNOSTICS v_row_count = ROW_COUNT;
      v_inserted := v_inserted + v_row_count;
    END LOOP;
  END LOOP;

  RETURN v_inserted;
END;
$$;

-- 2. Atomic shift offer claim with row locking (prevents double-claim race condition).
CREATE OR REPLACE FUNCTION claim_shift_offer(p_offer_id UUID, p_guard_id UUID)
RETURNS TABLE(claimed BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_offer RECORD;
BEGIN
  SELECT * INTO v_offer
  FROM shift_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Tawaran shift tidak ditemukan';
    RETURN;
  END IF;

  IF v_offer.status <> 'open' THEN
    RETURN QUERY SELECT FALSE, 'Shift sudah diambil';
    RETURN;
  END IF;

  UPDATE shift_offers
  SET status = 'claimed',
      claimed_by_guard_id = p_guard_id,
      claimed_at = NOW()
  WHERE id = p_offer_id;

  RETURN QUERY SELECT TRUE, 'Shift berhasil diambil, menunggu persetujuan koordinator';
END;
$$;

-- 3. Atomic cross-swap between two shift assignments.
CREATE OR REPLACE FUNCTION execute_atomic_shift_swap(p_swap_id UUID, p_approver_id UUID)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_swap RECORD;
  v_req_guard UUID;
  v_tgt_guard UUID;
BEGIN
  SELECT * INTO v_swap FROM shift_swaps WHERE id = p_swap_id FOR UPDATE;
  IF NOT FOUND OR v_swap.status <> 'pending_coordinator' THEN
    RETURN QUERY SELECT FALSE, 'Pengajuan tukar shift tidak dalam status menunggu';
    RETURN;
  END IF;

  SELECT guard_id INTO v_req_guard FROM shift_assignments WHERE id = v_swap.requester_assignment_id FOR UPDATE;
  IF v_req_guard <> v_swap.requester_guard_id THEN
    RETURN QUERY SELECT FALSE, 'Jadwal pengaju sudah berubah';
    RETURN;
  END IF;

  IF v_swap.is_cross_swap AND v_swap.target_assignment_id IS NOT NULL THEN
    SELECT guard_id INTO v_tgt_guard FROM shift_assignments WHERE id = v_swap.target_assignment_id FOR UPDATE;
    IF v_tgt_guard <> v_swap.target_guard_id THEN
      RETURN QUERY SELECT FALSE, 'Jadwal pengganti sudah berubah';
      RETURN;
    END IF;

    UPDATE shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;

    UPDATE shift_assignments SET guard_id = v_swap.requester_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.target_assignment_id;
  ELSE
    UPDATE shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;
  END IF;

  UPDATE shift_swaps SET status = 'approved', approved_by = p_approver_id, approved_at = NOW()
  WHERE id = p_swap_id;

  RETURN QUERY SELECT TRUE, 'Tukar shift disetujui';
END;
$$;

-- 4. Atomic payment verification enforcing non-self approval.
CREATE OR REPLACE FUNCTION verify_payment_atomic(
  p_payment_id UUID,
  p_verifier_user_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_pay RECORD;
  v_is_own_house BOOLEAN;
  v_receipt TEXT;
BEGIN
  SELECT * INTO v_pay FROM payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran tidak ditemukan';
    RETURN;
  END IF;

  IF v_pay.status <> 'pending' THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran sudah diproses sebelumnya';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = p_verifier_user_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;

  IF v_is_own_house THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri';
    RETURN;
  END IF;

  IF p_approve THEN
    v_receipt := 'KWT-' || to_char(NOW(), 'YYYYMM') || '-' || upper(substring(p_payment_id::text, 1, 6));

    UPDATE payments
    SET status = 'approved',
        verified_by = p_verifier_user_id,
        verified_at = NOW(),
        receipt_number = v_receipt
    WHERE id = p_payment_id;

    UPDATE bills
    SET status = 'paid',
        paid_amount_idr = amount_idr
    WHERE house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months);

    INSERT INTO transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (
      v_pay.complex_id,
      v_pay.bank_account_id,
      'income',
      'Iuran warga',
      v_pay.total_transfer_idr,
      CURRENT_DATE,
      'Pembayaran iuran rumah · kuitansi ' || v_receipt,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, 'Pembayaran diterima';
  ELSE
    UPDATE payments
    SET status = 'rejected',
        rejection_reason = COALESCE(p_rejection_reason, 'Bukti tidak sesuai mutasi'),
        verified_by = p_verifier_user_id,
        verified_at = NOW()
    WHERE id = p_payment_id;

    RETURN QUERY SELECT TRUE, 'Pembayaran ditolak';
  END IF;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0003', 'Idempotent billing, atomic shift claims/swaps, and verified payment RPCs')
ON CONFLICT (version) DO NOTHING;
