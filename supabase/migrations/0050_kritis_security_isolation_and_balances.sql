-- Migration 0050:
-- K-01: Isolate unapproved/pending and rejected registrants from reading complex data.
-- K-07: Add get_account_balances() RPC so account balances are never truncated by 500-row fetch limits.
-- K-08: Separate current_guard_id() and is_pos_device() from is_guard_session() in payslips RLS
--       and guard-scoped RPCs (request_cash_advance, request_leave_or_swap, claim_shift_offer_v2).

-- ---------------------------------------------------------------------------
-- 1. K-01: Context & pending-user isolation
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.current_user_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (
      SELECT uac.complex_id
      FROM user_active_complex uac
      JOIN users u ON u.complex_id = uac.complex_id
                  AND u.auth_uid = uac.auth_uid
                  AND u.is_active = TRUE
                  AND u.is_approved = TRUE
      WHERE uac.auth_uid = app.current_sub()
    ),
    (
      SELECT complex_id FROM users
      WHERE auth_uid = app.current_sub()
        AND is_active = TRUE
        AND is_approved = TRUE
      ORDER BY created_at
      LIMIT 1
    ),
    (
      SELECT complex_id FROM pos_devices
      WHERE firebase_anon_sub = app.current_sub() AND is_active = TRUE
      LIMIT 1
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.current_app_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT id FROM users
  WHERE auth_uid = app.current_sub()
    AND complex_id = current_user_complex_id()
    AND is_active = TRUE
    AND is_approved = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.current_pending_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT id FROM users
  WHERE auth_uid = app.current_sub()
    AND is_active = TRUE
  ORDER BY created_at DESC
  LIMIT 1;
$$;

DROP POLICY IF EXISTS rls_registration_requests_read ON public.registration_requests;
CREATE POLICY rls_registration_requests_read ON public.registration_requests
FOR SELECT USING (
  user_id = current_pending_user_id()
  OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris'])
);

CREATE OR REPLACE FUNCTION public.approve_registration(
  p_request_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req registration_requests%ROWTYPE;
  v_house_id UUID;
  v_code INTEGER;
  v_req_auth_uid TEXT;
BEGIN
  SELECT * INTO v_req FROM registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT has_committee_role(v_req.complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;

  IF NOT p_approve THEN
    UPDATE registration_requests
    SET status = 'rejected',
        reviewed_by = current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = p_note
    WHERE id = v_req.id;

    SELECT auth_uid INTO v_req_auth_uid
    FROM users
    WHERE id = v_req.user_id;

    UPDATE users
    SET is_active = FALSE
    WHERE id = v_req.user_id
      AND is_approved = FALSE;

    IF v_req_auth_uid IS NOT NULL THEN
      DELETE FROM user_active_complex
      WHERE auth_uid = v_req_auth_uid
        AND complex_id = v_req.complex_id;
    END IF;

    RETURN NULL;
  END IF;

  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND upper(block) = upper(v_req.proposed_block)
      AND ltrim(upper(number), '0') = ltrim(upper(v_req.proposed_number), '0');
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, v_req.proposed_block, v_req.proposed_number, v_req.proposed_block, v_code,
            CASE WHEN v_req.member_type = 'tenant' THEN 'rented' ELSE 'occupied' END)
    RETURNING id INTO v_house_id;
  END IF;

  INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
  VALUES (v_req.complex_id, v_house_id, v_req.user_id, v_req.member_type, current_app_user_id(), NOW())
  ON CONFLICT (house_id, user_id) DO UPDATE SET is_active = TRUE, member_type = EXCLUDED.member_type;

  UPDATE users SET is_approved = TRUE, is_active = TRUE WHERE id = v_req.user_id;

  UPDATE registration_requests
  SET status = 'approved', house_id = v_house_id, reviewed_by = current_app_user_id(), reviewed_at = NOW()
  WHERE id = v_req.id;

  RETURN v_house_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. K-07: Server-side account balances RPC (no 500-row truncation)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.get_account_balances()
RETURNS TABLE(bank_account_id UUID, balance_idr BIGINT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT
    ba.id AS bank_account_id,
    COALESCE(ob.amount_idr, 0)
      + COALESCE((
          SELECT SUM(
            CASE
              WHEN t.tx_type = 'expense' THEN -t.amount_idr
              ELSE t.amount_idr
            END
          )
          FROM transactions t
          WHERE t.complex_id = ba.complex_id
            AND t.bank_account_id = ba.id
            AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL)
        ), 0) AS balance_idr
  FROM bank_accounts ba
  LEFT JOIN opening_balances ob ON ob.bank_account_id = ba.id
  WHERE ba.complex_id = current_user_complex_id()
    AND current_user_complex_id() IS NOT NULL;
$$;

REVOKE ALL ON FUNCTION public.get_account_balances() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_account_balances() TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. K-08: Guard isolation (current_guard_id vs is_pos_device)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.current_guard_id(p_complex_id UUID)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT g.id
  FROM public.guards g
  JOIN public.users u ON u.id = g.user_id
  WHERE g.complex_id = p_complex_id
    AND g.is_active = TRUE
    AND u.complex_id = p_complex_id
    AND u.auth_uid = app.current_sub()
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION app.current_guard_id(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.current_guard_id(UUID) TO authenticated, service_role;

DROP POLICY IF EXISTS rls_payslips_read ON public.payslips;
CREATE POLICY rls_payslips_read ON public.payslips
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
    OR guard_id = app.current_guard_id(complex_id)
  )
);

CREATE OR REPLACE FUNCTION public.request_cash_advance(
  p_guard_id UUID,
  p_amount_idr BIGINT,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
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
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'payroll',
    'Ajukan kasbon satpam', 'cash_advances', v_new_id, to_jsonb('Rp' || p_amount_idr)
  );

  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.request_leave_or_swap(
  p_guard_id UUID,
  p_assignment_id UUID,
  p_request_type TEXT,
  p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_offer_id UUID;
  v_leave_type TEXT;
  v_clean_reason TEXT;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan izin/tukar shift.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.shift_assignments sa
    WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'ASSIGNMENT_NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;

  v_leave_type := CASE
    WHEN lower(COALESCE(p_request_type, '')) IN ('sakit') THEN 'sakit'
    WHEN lower(COALESCE(p_request_type, '')) IN ('darurat_hp') THEN 'darurat_hp'
    ELSE 'izin'
  END;
  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF v_clean_reason = '' THEN
    v_clean_reason := p_request_type;
  END IF;

  INSERT INTO public.leave_requests (
    complex_id, guard_id, assignment_id, leave_type, reason, status
  )
  VALUES (
    v_complex_id, p_guard_id, p_assignment_id, v_leave_type, v_clean_reason, 'pending'
  );

  INSERT INTO public.shift_offers (
    complex_id, assignment_id, reason, status
  )
  VALUES (
    v_complex_id, p_assignment_id, v_clean_reason, 'open'
  )
  RETURNING id INTO v_offer_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
    'Ajukan izin/tukar shift', 'shift_offers', v_offer_id, to_jsonb(v_clean_reason)
  );

  RETURN v_offer_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.claim_shift_offer_v2(
  p_offer_id UUID,
  p_guard_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID;
  v_user_id UUID;
  v_guard_user_id UUID;
  v_offer RECORD;
BEGIN
  v_complex_id := current_user_complex_id();
  v_user_id := current_app_user_id();
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  SELECT user_id INTO v_guard_user_id
  FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Satpam tidak ditemukan.';
  END IF;

  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengambil tawaran shift.';
  END IF;

  SELECT * INTO v_offer
  FROM public.shift_offers
  WHERE id = p_offer_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'open' THEN
    RAISE EXCEPTION 'ALREADY_CLAIMED: Tawaran shift sudah diambil satpam lain.';
  END IF;

  UPDATE public.shift_offers
  SET status = 'claimed',
      claimed_by_guard_id = p_guard_id,
      claimed_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
    'Ambil tawaran shift', 'shift_offers', p_offer_id, to_jsonb('claimed'::TEXT)
  );
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0050', 'Isolate pending/rejected users (K-01), add get_account_balances RPC (K-07), and isolate guard payslips/RPCs (K-08)')
ON CONFLICT (version) DO NOTHING;
