-- Migration 0053 (T-11): Add scoped p_client_operation_id idempotency via
-- sync_queue_receipts to financial and incident write RPCs:
--   - record_other_income
--   - create_account_transfer
--   - request_cash_advance
--   - submit_complaint
--   - trigger_emergency_alert

-- ---------------------------------------------------------------------------
-- 1. record_other_income
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_other_income(UUID, TEXT, BIGINT, TEXT);

CREATE OR REPLACE FUNCTION public.record_other_income(
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat mencatat pemasukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal harus lebih dari 0.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'record_other_income'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'transaction_id') THEN
    RETURN (v_existing->>'transaction_id')::UUID;
  END IF;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES (
    v_complex_id, p_bank_account_id, 'income',
    left(btrim(COALESCE(p_category, 'Pemasukan Lain')), 60),
    p_amount_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
    left(btrim(COALESCE(p_description, '')), 300), v_user_id
  )
  RETURNING id INTO v_tx_id;

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'record_other_income',
    jsonb_build_object('transaction_id', v_tx_id)
  )
  ON CONFLICT DO NOTHING;

  RETURN v_tx_id;
END;
$$;
REVOKE ALL ON FUNCTION public.record_other_income(UUID, TEXT, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_other_income(UUID, TEXT, BIGINT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. create_account_transfer
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.create_account_transfer(UUID, UUID, BIGINT, TEXT);

CREATE OR REPLACE FUNCTION public.create_account_transfer(
  p_from_account_id UUID,
  p_to_account_id UUID,
  p_amount_idr BIGINT,
  p_note TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_clean_note TEXT := left(btrim(COALESCE(p_note, 'Transfer antar rekening')), 300);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya ketua atau bendahara yang dapat melakukan transfer.';
  END IF;
  IF p_from_account_id = p_to_account_id THEN
    RAISE EXCEPTION 'SAME_ACCOUNT: Pilih rekening asal dan tujuan yang berbeda.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal transfer harus lebih dari 0.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND operation_type = 'account_transfer'
      AND user_id = v_user_id
      AND client_operation_id = v_op_id
  ) THEN
    RETURN;
  END IF;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  )
  VALUES
    (v_complex_id, p_from_account_id, 'expense', 'Transfer Keluar', p_amount_idr, v_today, v_clean_note, v_user_id),
    (v_complex_id, p_to_account_id, 'income', 'Transfer Masuk', p_amount_idr, v_today, v_clean_note, v_user_id);

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'account_transfer',
    jsonb_build_object('ok', TRUE)
  )
  ON CONFLICT DO NOTHING;
END;
$$;
REVOKE ALL ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. request_cash_advance
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.request_cash_advance(UUID, BIGINT, TEXT);

CREATE OR REPLACE FUNCTION public.request_cash_advance(
  p_guard_id UUID,
  p_amount_idr BIGINT,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_actor_uid UUID;
  v_guard_user_id UUID;
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_new_id UUID;
  v_clean_reason TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal kasbon harus lebih dari 0.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards
  WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan kasbon untuk satpam ini.';
  END IF;

  v_actor_uid := COALESCE(v_user_id, v_guard_user_id);

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'request_cash_advance'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid) =
        COALESCE(v_actor_uid, '00000000-0000-0000-0000-000000000000'::uuid)
    AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'cash_advance_id') THEN
    RETURN (v_existing->>'cash_advance_id')::UUID;
  END IF;

  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan kasbon wajib diisi.';
  END IF;

  INSERT INTO public.cash_advances (
    complex_id, guard_id, amount_idr, remaining_idr, reason, status
  )
  VALUES (
    v_complex_id, p_guard_id, p_amount_idr, p_amount_idr, v_clean_reason, 'pending'
  )
  RETURNING id INTO v_new_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, v_actor_uid, 'Satpam/Pengurus', 'payroll',
    'Ajukan kasbon satpam', 'cash_advances', v_new_id, to_jsonb('Rp' || p_amount_idr)
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_actor_uid, 'request_cash_advance',
    jsonb_build_object('cash_advance_id', v_new_id)
  )
  ON CONFLICT DO NOTHING;

  RETURN v_new_id;
END;
$$;
REVOKE ALL ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. submit_complaint
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.submit_complaint(
  p_house_id UUID,
  p_category TEXT,
  p_description TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE,
  p_location_label TEXT DEFAULT NULL,
  p_before_photo_url TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := trim(COALESCE(p_category, 'umum'));
  v_anon_count INTEGER;
  v_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris'])
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'submit_complaint'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF COALESCE(p_is_anonymous, FALSE) THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM complaints
    WHERE complex_id = v_complex_id
      AND reporter_user_id = v_user_id
      AND is_anonymous = TRUE
      AND date_trunc('month', created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  INSERT INTO complaints (
    complex_id, house_id, reporter_user_id, is_anonymous, category,
    description, location_label, before_photo_url, status
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, COALESCE(p_is_anonymous, FALSE),
    left(v_cat, 60), left(v_desc, 2000),
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    NULLIF(trim(COALESCE(p_before_photo_url, '')), ''),
    'received'
  )
  RETURNING id INTO v_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, v_id, NULL, 'received', 'Laporan diterima',
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE v_user_id END
  );

  v_result := jsonb_build_object('complaint_id', v_id, 'status', 'received');

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'submit_complaint', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT, UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. trigger_emergency_alert
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.trigger_emergency_alert(UUID, TEXT);

CREATE OR REPLACE FUNCTION public.trigger_emergency_alert(
  p_house_id UUID,
  p_incident_type TEXT DEFAULT 'medis',
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_type TEXT := lower(COALESCE(NULLIF(trim(p_incident_type), ''), 'medis'));
  v_active_guard_id UUID;
  v_alert_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_type NOT IN ('maling', 'kebakaran', 'medis', 'lainnya') THEN
    v_type := 'lainnya';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'bendahara', 'sekretaris'])
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'emergency_alert'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT a.guard_id INTO v_active_guard_id
  FROM attendance a
  WHERE a.complex_id = v_complex_id
    AND a.logout_at IS NULL
  ORDER BY a.login_at DESC
  LIMIT 1;

  INSERT INTO emergency_alerts (
    complex_id, house_id, triggered_by, incident_type, status,
    responding_guard_id, responded_at
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, v_type,
    CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END,
    v_active_guard_id,
    CASE WHEN v_active_guard_id IS NOT NULL THEN NOW() ELSE NULL END
  )
  RETURNING id INTO v_alert_id;

  v_result := jsonb_build_object(
    'alert_id', v_alert_id,
    'status', CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'emergency_alert', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.trigger_emergency_alert(UUID, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trigger_emergency_alert(UUID, TEXT, UUID) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0053', 'T-11: Add scoped p_client_operation_id idempotency to financial and incident RPCs')
ON CONFLICT (version) DO NOTHING;
