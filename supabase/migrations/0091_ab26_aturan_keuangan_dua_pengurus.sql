-- 0091 / AB-26: aturan keuangan yang lebih ketat.
--
-- * Pengurus tidak boleh mencatat bayar tunai, membatalkan bayar tunai,
--   menggabungkan, atau mengubah status rumahnya sendiri (SELF_HOUSE).
-- * Gabung rumah, ubah status rumah ke kosong, kenaikan tarif lebih dari 2x,
--   dan iuran tambahan lebih dari 2x iuran rutin perlu disetujui pengurus
--   lain (komplek dengan satu pengurus inti tetap bisa langsung).
-- * Gabung rumah tidak lagi menghapus tagihan lama otomatis; pengurus yang
--   menyetujui yang memutuskan.
-- * Iuran tambahan dan kenaikan tarif diumumkan otomatis ke warga.
-- * Kasbon: maksimal setengah gaji pokok, satu kasbon berjalan per satpam,
--   dan yang menyetujui bukan yang mengajukan.
-- * Perubahan saldo awal diberitahukan ke pengurus lain.
-- * Ringkasan mingguan otomatis ke semua pengurus.

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.is_own_house(p_house_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = p_house_id
      AND hm.user_id = current_app_user_id()
      AND hm.is_active = TRUE
  );
$$;

CREATE OR REPLACE FUNCTION app.executive_committee_count(p_complex_id UUID)
RETURNS INTEGER
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT count(DISTINCT ct.user_id)::INTEGER
  FROM public.committee_terms ct
  JOIN public.committee_roles cr ON cr.id = ct.role_id
  JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
  WHERE ct.complex_id = p_complex_id
    AND ct.is_active = TRUE
    AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    AND cr.code = ANY(app.executive_role_codes(p_complex_id));
$$;

CREATE OR REPLACE FUNCTION app.rupiah(p_amount BIGINT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT 'Rp' || replace(to_char(COALESCE(p_amount, 0), 'FM999G999G999G999'), ',', '.');
$$;

REVOKE ALL ON FUNCTION app.is_own_house(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.executive_committee_count(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.rupiah(BIGINT) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Second-approval requests
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS app.finance_approvals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee')),
  target_key TEXT NOT NULL,
  payload JSONB NOT NULL,
  summary TEXT NOT NULL,
  requested_by UUID NOT NULL REFERENCES public.users(id),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  decided_by UUID REFERENCES public.users(id),
  decided_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS finance_approvals_one_pending
  ON app.finance_approvals (complex_id, kind, target_key)
  WHERE status = 'pending';

REVOKE ALL ON app.finance_approvals FROM PUBLIC, anon, authenticated;

-- Requests left unanswered for 7 days no longer count.
CREATE OR REPLACE FUNCTION app.finance_approval_is_live(p_requested_at TIMESTAMPTZ)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
  SELECT p_requested_at > NOW() - INTERVAL '7 days';
$$;
REVOKE ALL ON FUNCTION app.finance_approval_is_live(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.queue_finance_approval(
  p_complex_id UUID,
  p_kind TEXT,
  p_target_key TEXT,
  p_payload JSONB,
  p_summary TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user_id UUID := current_app_user_id();
  v_id UUID;
BEGIN
  PERFORM app.check_rate_limit('finance_approval:' || v_user_id::text, 30, INTERVAL '1 day');

  -- Stale pending requests for the same target make room for a new one.
  UPDATE app.finance_approvals
  SET status = 'rejected', decided_at = NOW()
  WHERE complex_id = p_complex_id AND kind = p_kind AND target_key = p_target_key
    AND status = 'pending' AND NOT app.finance_approval_is_live(requested_at);

  SELECT id INTO v_id FROM app.finance_approvals
  WHERE complex_id = p_complex_id AND kind = p_kind AND target_key = p_target_key
    AND status = 'pending';
  IF FOUND THEN
    RAISE EXCEPTION 'APPROVAL_ALREADY_PENDING'
      USING HINT = 'Permintaan yang sama masih menunggu persetujuan pengurus lain.';
  END IF;

  INSERT INTO app.finance_approvals (complex_id, kind, target_key, payload, summary, requested_by)
  VALUES (p_complex_id, p_kind, p_target_key, p_payload, p_summary, v_user_id)
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (p_complex_id, v_user_id, app.session_actor_label(p_complex_id), 'approvals',
          'Ajukan persetujuan: ' || p_summary, 'finance_approvals', v_id, p_payload);

  PERFORM app.notify_committee(
    p_complex_id, ARRAY[v_user_id],
    'Perlu persetujuan Anda',
    p_summary || ' Buka beranda pengurus untuk menyetujui atau menolak.',
    jsonb_build_object('type', 'finance_approval', 'approval_id', v_id)
  );
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION app.queue_finance_approval(UUID, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.announce_to_residents(p_complex_id UUID, p_title TEXT, p_body TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  INSERT INTO public.announcements (complex_id, title, body, is_important, published_by)
  VALUES (p_complex_id, p_title, p_body, TRUE, current_app_user_id());
$$;
REVOKE ALL ON FUNCTION app.announce_to_residents(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Cash payments: never for your own house
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID)
  RENAME TO ab26_record_cash_payment_impl;
ALTER FUNCTION public.ab26_record_cash_payment_impl(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_record_cash_payment_impl(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID)
  FROM PUBLIC, anon, authenticated;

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
BEGIN
  IF app.is_executive_committee(current_user_complex_id()) AND app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus dicatat pengurus lain.';
  END IF;
  RETURN app.ab26_record_cash_payment_impl(
    p_house_id, p_month, p_amount_idr, p_paid_at_date, p_receiver_label, p_notes, p_client_operation_id
  );
END;
$$;

ALTER FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID)
  RENAME TO ab26_reverse_cash_payment_impl;
ALTER FUNCTION public.ab26_reverse_cash_payment_impl(UUID, TEXT, UUID) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_reverse_cash_payment_impl(UUID, TEXT, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reverse_cash_payment(
  p_payment_id UUID,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_house_id UUID;
BEGIN
  SELECT house_id INTO v_house_id FROM public.payments
  WHERE id = p_payment_id AND complex_id = current_user_complex_id();
  IF v_house_id IS NOT NULL AND app.is_executive_committee(current_user_complex_id())
     AND app.is_own_house(v_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus diurus pengurus lain.';
  END IF;
  RETURN app.ab26_reverse_cash_payment_impl(p_payment_id, p_reason, p_client_operation_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- House status and merging
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.ab26_exec_house_status(
  p_complex_id UUID,
  p_house_id UUID,
  p_status TEXT,
  p_heir_process BOOLEAN,
  p_agreement_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
      heir_process = COALESCE(p_heir_process, heir_process),
      agreement_note = COALESCE(NULLIF(btrim(p_agreement_note), ''), agreement_note)
  WHERE id = p_house_id AND complex_id = p_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'houses',
          'Ubah status rumah ' || v_label, 'houses', p_house_id, to_jsonb(v_old_status), to_jsonb(p_status));
END;
$$;
REVOKE ALL ON FUNCTION app.ab26_exec_house_status(UUID, UUID, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.update_house_status(UUID, TEXT, TEXT, BOOLEAN, TEXT);

CREATE FUNCTION public.update_house_status(
  p_house_id UUID,
  p_status TEXT,
  p_vacant_fee_mode TEXT DEFAULT NULL,
  p_heir_process BOOLEAN DEFAULT NULL,
  p_agreement_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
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
  SELECT status, block || '-' || number INTO v_old_status, v_label
  FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tidak ditemukan.';
  END IF;
  IF app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Status rumah Anda sendiri harus diubah pengurus lain.';
  END IF;

  IF p_status = 'vacant' AND v_old_status <> 'vacant'
     AND app.executive_committee_count(v_complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_complex_id, 'house_vacant', p_house_id::text,
      jsonb_build_object('house_id', p_house_id, 'status', p_status,
                         'heir_process', p_heir_process, 'agreement_note', p_agreement_note),
      'Rumah ' || v_label || ' akan dijadikan kosong.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  PERFORM app.ab26_exec_house_status(v_complex_id, p_house_id, p_status, p_heir_process, p_agreement_note);
  RETURN jsonb_build_object('pending_approval', FALSE);
END;
$$;

CREATE OR REPLACE FUNCTION app.ab26_exec_merge_houses(
  p_complex_id UUID,
  p_child_house_id UUID,
  p_target_house_id UUID,
  p_writeoff_unpaid BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (p_complex_id, current_app_user_id(), app.session_actor_label(p_complex_id), 'houses',
          'Gabungkan rumah ' || v_child_label || ' ke ' || v_target_label,
          'houses', p_child_house_id, to_jsonb(v_child_label),
          jsonb_build_object('target', v_target_label, 'tagihan_dihapus', v_written_off));
END;
$$;
REVOKE ALL ON FUNCTION app.ab26_exec_merge_houses(UUID, UUID, UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.merge_houses(UUID, UUID);

CREATE FUNCTION public.merge_houses(p_child_house_id UUID, p_target_house_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_child_label TEXT;
  v_target_label TEXT;
  v_approval_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menggabungkan rumah.';
  END IF;
  IF p_child_house_id = p_target_house_id THEN
    RAISE EXCEPTION 'SAME_HOUSE: Pilih dua rumah yang berbeda untuk digabung.';
  END IF;
  SELECT block || '-' || number INTO v_child_label FROM public.houses
  WHERE id = p_child_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;
  SELECT block || '-' || number INTO v_target_label FROM public.houses
  WHERE id = p_target_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;
  IF app.is_own_house(p_child_house_id) OR app.is_own_house(p_target_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Penggabungan rumah Anda sendiri harus diurus pengurus lain.';
  END IF;

  IF app.executive_committee_count(v_complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_complex_id, 'merge_houses', p_child_house_id::text,
      jsonb_build_object('child_house_id', p_child_house_id, 'target_house_id', p_target_house_id),
      'Rumah ' || v_child_label || ' akan digabung ke ' || v_target_label || '.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  -- Only one committee member: no one else to ask. Old bills stay unpaid.
  PERFORM app.ab26_exec_merge_houses(v_complex_id, p_child_house_id, p_target_house_id, FALSE);
  RETURN jsonb_build_object('pending_approval', FALSE);
END;
$$;

-- ---------------------------------------------------------------------------
-- Fee rates and extra fees
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.set_fee_rate(UUID, BIGINT, DATE) RENAME TO ab26_set_fee_rate_impl;
ALTER FUNCTION public.ab26_set_fee_rate_impl(UUID, BIGINT, DATE) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_set_fee_rate_impl(UUID, BIGINT, DATE) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ab26_exec_fee_rate(p_component_id UUID, p_amount_idr BIGINT, p_effective_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_component public.fee_components%ROWTYPE;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_old BIGINT;
  v_result JSONB;
BEGIN
  SELECT * INTO v_component FROM public.fee_components WHERE id = p_component_id;
  SELECT amount_idr INTO v_old FROM public.fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_month
  ORDER BY effective_month DESC LIMIT 1;
  v_result := app.ab26_set_fee_rate_impl(p_component_id, p_amount_idr, p_effective_month);
  IF v_old IS NOT NULL AND p_amount_idr > v_old THEN
    PERFORM app.announce_to_residents(
      v_component.complex_id,
      'Tarif ' || v_component.name || ' naik',
      'Mulai ' || to_char(v_month, 'MM/YYYY') || ', ' || v_component.name || ' menjadi '
        || app.rupiah(p_amount_idr) || ' per bulan (sebelumnya ' || app.rupiah(v_old) || ').'
    );
  END IF;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION app.ab26_exec_fee_rate(UUID, BIGINT, DATE) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.set_fee_rate(p_component_id UUID, p_amount_idr BIGINT, p_effective_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_component public.fee_components%ROWTYPE;
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', p_effective_month)::date;
  v_old BIGINT;
  v_approval_id UUID;
BEGIN
  SELECT * INTO v_component FROM public.fee_components WHERE id = p_component_id;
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
  SELECT amount_idr INTO v_old FROM public.fee_rates
  WHERE component_id = p_component_id AND effective_month <= v_month
  ORDER BY effective_month DESC LIMIT 1;

  IF v_old IS NOT NULL AND v_old > 0 AND p_amount_idr > v_old * 2
     AND app.executive_committee_count(v_component.complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_component.complex_id, 'fee_rate', p_component_id::text || ':' || v_month::text,
      jsonb_build_object('component_id', p_component_id, 'amount_idr', p_amount_idr, 'effective_month', v_month),
      'Tarif ' || v_component.name || ' akan naik dari ' || app.rupiah(v_old) || ' menjadi '
        || app.rupiah(p_amount_idr) || ' mulai ' || to_char(v_month, 'MM/YYYY') || '.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id,
                              'component_id', p_component_id);
  END IF;
  RETURN app.ab26_exec_fee_rate(p_component_id, p_amount_idr, p_effective_month)
    || jsonb_build_object('pending_approval', FALSE);
END;
$$;

ALTER FUNCTION public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) RENAME TO ab26_create_ad_hoc_fee_impl;
ALTER FUNCTION public.ab26_create_ad_hoc_fee_impl(TEXT, BIGINT, DATE, INTEGER, TEXT[]) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_create_ad_hoc_fee_impl(TEXT, BIGINT, DATE, INTEGER, TEXT[]) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ab26_exec_ad_hoc_fee(
  p_name TEXT,
  p_monthly_amount_idr BIGINT,
  p_start_month DATE,
  p_installment_months INTEGER,
  p_target_statuses TEXT[]
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
  v_name TEXT := left(btrim(COALESCE(p_name, '')), 80);
BEGIN
  v_id := app.ab26_create_ad_hoc_fee_impl(p_name, p_monthly_amount_idr, p_start_month,
                                         p_installment_months, p_target_statuses);
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, current_app_user_id(), app.session_actor_label(v_complex_id), 'billing',
          'Buat iuran tambahan ' || v_name, 'fee_components', v_id,
          jsonb_build_object('amount_idr', p_monthly_amount_idr, 'months', p_installment_months,
                             'start_month', date_trunc('month', p_start_month)::date));
  PERFORM app.announce_to_residents(
    v_complex_id,
    'Iuran tambahan: ' || v_name,
    app.rupiah(p_monthly_amount_idr) || ' per bulan selama ' || p_installment_months
      || ' bulan, mulai ' || to_char(date_trunc('month', p_start_month), 'MM/YYYY') || '.'
  );
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION app.ab26_exec_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.routine_monthly_total(p_complex_id UUID)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(sum(r.amount_idr), 0)::BIGINT
  FROM public.fee_components fc
  CROSS JOIN LATERAL (
    SELECT fr.amount_idr FROM public.fee_rates fr
    WHERE fr.component_id = fc.id
      AND fr.effective_month <= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
    ORDER BY fr.effective_month DESC LIMIT 1
  ) r
  WHERE fc.complex_id = p_complex_id AND fc.is_routine = TRUE AND fc.is_active = TRUE;
$$;
REVOKE ALL ON FUNCTION app.routine_monthly_total(UUID) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]);

CREATE FUNCTION public.create_ad_hoc_fee(
  p_name TEXT,
  p_monthly_amount_idr BIGINT,
  p_start_month DATE,
  p_installment_months INTEGER,
  p_target_statuses TEXT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_name TEXT := left(btrim(COALESCE(p_name, '')), 80);
  v_routine BIGINT;
  v_approval_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat membuat iuran tambahan.';
  END IF;
  IF length(v_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_NAME: Nama iuran tambahan wajib diisi.';
  END IF;
  IF p_monthly_amount_idr IS NULL OR p_monthly_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal iuran harus lebih dari 0.';
  END IF;
  IF date_trunc('month', p_start_month)::date < date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'BACKDATE_NOT_ALLOWED: Bulan mulai iuran tidak boleh di masa lalu.';
  END IF;
  IF p_installment_months IS NULL OR p_installment_months < 1 OR p_installment_months > 24 THEN
    RAISE EXCEPTION 'INVALID_DURATION: Durasi cicilan harus 1 sampai 24 bulan.';
  END IF;

  v_routine := app.routine_monthly_total(v_complex_id);
  IF v_routine > 0 AND p_monthly_amount_idr > v_routine * 2
     AND app.executive_committee_count(v_complex_id) > 1 THEN
    v_approval_id := app.queue_finance_approval(
      v_complex_id, 'ad_hoc_fee', lower(v_name),
      jsonb_build_object('name', v_name, 'amount_idr', p_monthly_amount_idr,
                         'start_month', date_trunc('month', p_start_month)::date,
                         'installment_months', p_installment_months,
                         'target_statuses', to_jsonb(p_target_statuses)),
      'Iuran tambahan "' || v_name || '" ' || app.rupiah(p_monthly_amount_idr) || ' per bulan selama '
        || p_installment_months || ' bulan.'
    );
    RETURN jsonb_build_object('pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  RETURN jsonb_build_object(
    'pending_approval', FALSE,
    'component_id', app.ab26_exec_ad_hoc_fee(p_name, p_monthly_amount_idr, p_start_month,
                                            p_installment_months, p_target_statuses)
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- Listing and deciding approvals
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.list_finance_approvals()
RETURNS TABLE (
  approval_id UUID,
  kind TEXT,
  summary TEXT,
  requested_by_name TEXT,
  requested_at TIMESTAMPTZ,
  can_decide BOOLEAN,
  unpaid_idr BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT fa.id, fa.kind, fa.summary,
         COALESCE(app.user_display_name(fa.requested_by), 'Pengurus'),
         fa.requested_at,
         fa.requested_by <> v_user_id,
         CASE WHEN fa.kind = 'merge_houses' THEN (
           SELECT COALESCE(sum(b.amount_idr - b.paid_amount_idr), 0)::BIGINT
           FROM public.bills b
           WHERE b.complex_id = v_complex_id
             AND b.house_id = (fa.payload->>'child_house_id')::uuid
             AND b.status = 'unpaid'
         ) ELSE 0::BIGINT END
  FROM app.finance_approvals fa
  WHERE fa.complex_id = v_complex_id
    AND fa.status = 'pending'
    AND app.finance_approval_is_live(fa.requested_at)
  ORDER BY fa.requested_at;
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_finance_approval(
  p_approval_id UUID,
  p_approve BOOLEAN,
  p_writeoff_unpaid BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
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
                                         (v_p->>'heir_process')::boolean, v_p->>'agreement_note');
    ELSIF v_req.kind = 'fee_rate' THEN
      PERFORM app.ab26_exec_fee_rate((v_p->>'component_id')::uuid, (v_p->>'amount_idr')::bigint,
                                     (v_p->>'effective_month')::date);
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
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
$$;

-- ---------------------------------------------------------------------------
-- Cash advances
-- ---------------------------------------------------------------------------

ALTER TABLE public.cash_advances ADD COLUMN IF NOT EXISTS requested_by UUID REFERENCES public.users(id);

ALTER FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) RENAME TO ab26_request_cash_advance_impl;
ALTER FUNCTION public.ab26_request_cash_advance_impl(UUID, BIGINT, TEXT, UUID) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_request_cash_advance_impl(UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon, authenticated;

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
  v_complex_id UUID := current_user_complex_id();
  v_guard_user UUID;
  v_salary BIGINT;
  v_cap BIGINT;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;

  -- Callers without access get the original error from the existing function.
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RETURN app.ab26_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  END IF;

  -- A retry of a request that already went through returns the same row.
  IF p_client_operation_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND operation_type = 'request_cash_advance'
      AND client_operation_id = p_client_operation_id
      AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(current_app_user_id(), v_guard_user, '00000000-0000-0000-0000-000000000000'::uuid)
  ) THEN
    RETURN app.ab26_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.cash_advances
    WHERE complex_id = v_complex_id AND guard_id = p_guard_id
      AND (status = 'pending' OR (status IN ('approved', 'active') AND remaining_idr > 0))
  ) THEN
    RAISE EXCEPTION 'ADVANCE_ALREADY_ACTIVE'
      USING HINT = 'Masih ada kasbon yang berjalan atau menunggu persetujuan. Selesaikan dulu sebelum mengajukan lagi.';
  END IF;

  SELECT base_salary_idr INTO v_salary FROM public.guard_rates
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id
    AND effective_month <= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
  ORDER BY effective_month DESC LIMIT 1;
  IF NOT FOUND THEN
    SELECT base_salary_idr INTO v_salary FROM public.guard_rates
    WHERE complex_id = v_complex_id AND guard_id = p_guard_id
    ORDER BY effective_month LIMIT 1;
  END IF;
  -- Half the base salary; Rp1.000.000 while no salary has been recorded yet.
  v_cap := CASE WHEN COALESCE(v_salary, 0) > 0 THEN v_salary / 2 ELSE 1000000 END;
  IF p_amount_idr IS NOT NULL AND p_amount_idr > v_cap THEN
    RAISE EXCEPTION 'AMOUNT_TOO_HIGH'
      USING HINT = 'Kasbon paling banyak ' || app.rupiah(v_cap)
        || CASE WHEN COALESCE(v_salary, 0) > 0 THEN ' (setengah gaji pokok).' ELSE '.' END;
  END IF;

  v_id := app.ab26_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  UPDATE public.cash_advances SET requested_by = current_app_user_id()
  WHERE id = v_id AND requested_by IS NULL;
  RETURN v_id;
END;
$$;

ALTER FUNCTION public.approve_cash_advance(UUID) RENAME TO ab26_approve_cash_advance_impl;
ALTER FUNCTION public.ab26_approve_cash_advance_impl(UUID) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_approve_cash_advance_impl(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.approve_cash_advance(p_cash_advance_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_requested_by UUID;
  v_guard_user UUID;
BEGIN
  SELECT ca.requested_by, g.user_id INTO v_requested_by, v_guard_user
  FROM public.cash_advances ca
  JOIN public.guards g ON g.id = ca.guard_id
  WHERE ca.id = p_cash_advance_id AND ca.complex_id = v_complex_id;
  IF FOUND AND v_user_id IS NOT NULL
     AND (v_requested_by = v_user_id OR v_guard_user = v_user_id) THEN
    RAISE EXCEPTION 'SELF_APPROVAL'
      USING HINT = 'Kasbon harus disetujui pengurus lain, bukan yang mengajukan.';
  END IF;
  PERFORM app.ab26_approve_cash_advance_impl(p_cash_advance_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- Opening balance: tell the other committee members
-- ---------------------------------------------------------------------------

ALTER FUNCTION public.set_opening_balance(UUID, BIGINT, DATE, BOOLEAN) RENAME TO ab26_set_opening_balance_impl;
ALTER FUNCTION public.ab26_set_opening_balance_impl(UUID, BIGINT, DATE, BOOLEAN) SET SCHEMA app;
REVOKE ALL ON FUNCTION app.ab26_set_opening_balance_impl(UUID, BIGINT, DATE, BOOLEAN) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.set_opening_balance(
  p_bank_account_id UUID,
  p_amount_idr BIGINT,
  p_balance_date DATE DEFAULT NULL,
  p_is_estimated BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old BIGINT;
  v_account TEXT;
  v_id UUID;
BEGIN
  SELECT amount_idr INTO v_old FROM public.opening_balances WHERE bank_account_id = p_bank_account_id;
  v_id := app.ab26_set_opening_balance_impl(p_bank_account_id, p_amount_idr, p_balance_date, p_is_estimated);
  SELECT COALESCE(NULLIF(btrim(bank_name), ''), 'Rekening') INTO v_account
  FROM public.bank_accounts WHERE id = p_bank_account_id;
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Saldo awal diubah',
    COALESCE(app.user_display_name(v_user_id), 'Pengurus') || ' mengisi saldo awal '
      || COALESCE(v_account, 'rekening') || ' menjadi ' || app.rupiah(p_amount_idr)
      || CASE WHEN v_old IS NOT NULL THEN ' (sebelumnya ' || app.rupiah(v_old) || ').' ELSE '.' END,
    jsonb_build_object('type', 'opening_balance_changed', 'bank_account_id', p_bank_account_id)
  );
  RETURN v_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- Weekly summary to every committee member
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION app.send_weekly_finance_summary()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_row RECORD;
  v_parts TEXT[];
  v_sent INTEGER := 0;
BEGIN
  FOR v_row IN
    SELECT al.complex_id,
      count(*) FILTER (WHERE al.action = 'Catat bayar tunai') AS cash,
      count(*) FILTER (WHERE al.target_table = 'payments'
                         AND al.action = 'Batalkan pencatatan bayar tunai') AS cash_reversed,
      count(*) FILTER (WHERE al.action LIKE 'Gabungkan rumah%') AS merges,
      count(*) FILTER (WHERE al.action LIKE 'Ubah status rumah%') AS statuses,
      count(*) FILTER (WHERE al.target_table = 'cash_advances') AS advances,
      count(*) FILTER (WHERE al.target_table = 'opening_balances') AS balances,
      count(*) FILTER (WHERE al.target_table IN ('fee_rates', 'fee_components')) AS fees
    FROM public.audit_logs al
    WHERE al.created_at >= NOW() - INTERVAL '7 days'
    GROUP BY al.complex_id
  LOOP
    v_parts := ARRAY[]::TEXT[];
    IF v_row.cash > 0 THEN v_parts := v_parts || (v_row.cash || ' bayar tunai'); END IF;
    IF v_row.cash_reversed > 0 THEN v_parts := v_parts || (v_row.cash_reversed || ' bayar tunai dibatalkan'); END IF;
    IF v_row.merges > 0 THEN v_parts := v_parts || (v_row.merges || ' gabung rumah'); END IF;
    IF v_row.statuses > 0 THEN v_parts := v_parts || (v_row.statuses || ' ubah status rumah'); END IF;
    IF v_row.advances > 0 THEN v_parts := v_parts || (v_row.advances || ' catatan kasbon'); END IF;
    IF v_row.balances > 0 THEN v_parts := v_parts || (v_row.balances || ' ubah saldo awal'); END IF;
    IF v_row.fees > 0 THEN v_parts := v_parts || (v_row.fees || ' ubah tarif atau iuran tambahan'); END IF;
    CONTINUE WHEN cardinality(v_parts) = 0;
    PERFORM app.notify_committee(
      v_row.complex_id, NULL,
      'Ringkasan keuangan minggu ini',
      'Seminggu terakhir ada ' || array_to_string(v_parts, ', ')
        || '. Rinciannya ada di Riwayat Perubahan.',
      jsonb_build_object('type', 'weekly_finance_summary')
    );
    v_sent := v_sent + 1;
  END LOOP;
  RETURN v_sent;
END;
$$;
REVOKE ALL ON FUNCTION app.send_weekly_finance_summary() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- Monday 08:00 WIB.
    PERFORM cron.schedule('ab26_weekly_finance_summary', '0 1 * * 1',
      $cron$SELECT app.send_weekly_finance_summary();$cron$);
  ELSE
    RAISE WARNING 'pg_cron tidak aktif: ringkasan keuangan mingguan belum terjadwal.';
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_house_status(UUID, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merge_houses(UUID, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_fee_rate(UUID, BIGINT, DATE) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_finance_approvals() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_cash_advance(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_opening_balance(UUID, BIGINT, DATE, BOOLEAN) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_house_status(UUID, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merge_houses(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_fee_rate(UUID, BIGINT, DATE) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_ad_hoc_fee(TEXT, BIGINT, DATE, INTEGER, TEXT[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_finance_approvals() TO authenticated;
GRANT EXECUTE ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.request_cash_advance(UUID, BIGINT, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.approve_cash_advance(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_opening_balance(UUID, BIGINT, DATE, BOOLEAN) TO authenticated;
