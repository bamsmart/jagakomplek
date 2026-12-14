-- Migration 0058:
--   1. Pengurus dapat mengatur PIN satpam (manual 6 digit atau acak aman) saat tambah
--      satpam (`add_guard_quick`) maupun saat ubah/reset PIN (`reset_guard_pin`).
--   2. Fitur Titip Rumah (`house_watches` + relasi ke `house_watch_checks`,
--      `submit_house_watch`, `cancel_house_watch`, dan peningkatan `mark_entrusted_checked`)
--      dengan isolasi privasi ketat (hanya penghuni rumah tsb, satpam/pos, & pengurus).
--   3. Semua pengurus eksekutif (`ketua`, `bendahara`, `koordinator_keamanan`, `sekretaris`)
--      memiliki akses penuh ke seluruh fitur & kebijakan pengurus, sementara
--      `pemeriksa_kas` tetap baca-saja + tanda tangan audit (`mark_report_audited`,
--      `mark_reconciliation_audited`).

-- =============================================================================
-- 1. Helper Peran Pengurus & Validasi PIN Satpam
-- =============================================================================

CREATE OR REPLACE FUNCTION app.is_executive_committee(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT public.has_committee_role(
    p_complex_id,
    ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris']
  );
$$;

CREATE OR REPLACE FUNCTION app.is_any_committee(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT public.has_committee_role(
    p_complex_id,
    ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']
  );
$$;

CREATE OR REPLACE FUNCTION app.has_other_executive_committee(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id <> p_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris')
  );
$$;

CREATE OR REPLACE FUNCTION app.validate_guard_pin(p_pin TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app
AS $$
DECLARE
  v_pin TEXT := trim(coalesce(p_pin, ''));
BEGIN
  IF v_pin !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'INVALID_PIN'
      USING HINT = 'PIN satpam harus terdiri dari tepat 6 angka.';
  END IF;
  IF v_pin IN (
    '000000', '111111', '222222', '333333', '444444',
    '555555', '666666', '777777', '888888', '999999',
    '123456', '654321', '012345', '543210', '121212', '112233'
  ) THEN
    RAISE EXCEPTION 'WEAK_PIN'
      USING HINT = 'PIN terlalu mudah ditebak (contoh: 123456 atau angka kembar). Pilih 6 angka lain.';
  END IF;
  RETURN v_pin;
END;
$$;

REVOKE ALL ON FUNCTION app.is_executive_committee(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.is_any_committee(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.has_other_executive_committee(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.validate_guard_pin(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.is_executive_committee(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.is_any_committee(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.validate_guard_pin(TEXT) TO authenticated, service_role;

-- =============================================================================
-- 2. PIN Satpam Dapat Di-set Pengurus (`add_guard_quick` & `reset_guard_pin`)
-- =============================================================================

DROP FUNCTION IF EXISTS public.add_guard_quick(TEXT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.add_guard_quick(
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent',
  p_initial_pin TEXT DEFAULT NULL
)
RETURNS TABLE (guard_id UUID, initial_pin TEXT, invite_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := gen_random_uuid();
  v_guard_id UUID := gen_random_uuid();
  v_custom_pin TEXT := nullif(trim(coalesce(p_initial_pin, '')), '');
  v_pin TEXT;
  v_code TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang dapat menambah satpam.';
  END IF;
  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;

  IF v_custom_pin IS NOT NULL THEN
    v_pin := app.validate_guard_pin(v_custom_pin);
  ELSE
    v_pin := app.generate_safe_pin();
  END IF;

  INSERT INTO users (id, complex_id, full_name, phone, primary_role, is_approved)
  VALUES (v_user_id, v_complex_id, trim(p_full_name), coalesce(p_phone, ''), 'satpam', TRUE);

  INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
  VALUES (v_guard_id, v_complex_id, v_user_id, p_guard_type, p_phone_mode,
          crypt(v_pin, gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF p_phone_mode = 'personal' THEN
    LOOP
      v_code := generate_join_code(8);
      EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
    END LOOP;
    INSERT INTO complex_invites (complex_id, code, kind, guard_id, created_by)
    VALUES (v_complex_id, v_code, 'satpam', v_guard_id, current_app_user_id());
    RETURN QUERY SELECT v_guard_id, NULL::TEXT, v_code;
  ELSE
    RETURN QUERY SELECT v_guard_id, v_pin, NULL::TEXT;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.add_guard_quick(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_guard_quick(TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

DROP FUNCTION IF EXISTS public.reset_guard_pin(UUID);

CREATE OR REPLACE FUNCTION public.reset_guard_pin(
  p_guard_id UUID,
  p_new_pin TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_custom_pin TEXT := nullif(trim(coalesce(p_new_pin, '')), '');
  v_new_pin TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengatur atau mereset PIN satpam.';
  END IF;

  IF v_custom_pin IS NOT NULL THEN
    v_new_pin := app.validate_guard_pin(v_custom_pin);
  ELSE
    v_new_pin := app.generate_safe_pin();
  END IF;

  UPDATE guards
  SET pin_hash = crypt(v_new_pin, gen_salt('bf')),
      failed_pin_attempts = 0,
      pin_locked_at = NULL,
      pin_locked_until = NULL,
      pin_updated_at = NOW()
  WHERE id = p_guard_id AND complex_id = v_complex_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND';
  END IF;

  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (
    v_complex_id,
    current_app_user_id(),
    COALESCE((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Pengurus'),
    'satpam',
    CASE WHEN v_custom_pin IS NOT NULL THEN 'Atur PIN satpam' ELSE 'Reset PIN satpam' END,
    'guards',
    p_guard_id
  );

  RETURN v_new_pin;
END;
$$;

REVOKE ALL ON FUNCTION public.reset_guard_pin(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reset_guard_pin(UUID, TEXT) TO authenticated;

-- =============================================================================
-- 3. Fitur Titip Rumah (`house_watches` & `house_watch_checks`)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.house_watches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES public.houses(id) ON DELETE CASCADE,
  submitted_by UUID NOT NULL REFERENCES public.users(id),
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  emergency_contact TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'cancelled')),
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT house_watches_date_range CHECK (end_date >= start_date)
);

CREATE INDEX IF NOT EXISTS idx_house_watches_complex_status
  ON public.house_watches (complex_id, status, start_date DESC);

CREATE INDEX IF NOT EXISTS idx_house_watches_house_dates
  ON public.house_watches (house_id, status, start_date, end_date);

ALTER TABLE public.house_watch_checks
  ADD COLUMN IF NOT EXISTS house_watch_id UUID REFERENCES public.house_watches(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_house_watch_checks_watch
  ON public.house_watch_checks (house_watch_id, checked_at DESC);

REVOKE ALL ON public.house_watches FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.house_watches TO authenticated;
ALTER TABLE public.house_watches ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_house_watches_read ON public.house_watches;
CREATE POLICY rls_house_watches_read ON public.house_watches
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watches.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_watch_checks_read ON public.house_watch_checks;
CREATE POLICY rls_house_watch_checks_read ON public.house_watch_checks
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watch_checks.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND puballtables) THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'house_watches'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.house_watches;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'house_watch_checks'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.house_watch_checks;
    END IF;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.submit_house_watch(
  p_house_id UUID,
  p_start_date DATE,
  p_end_date DATE,
  p_notes TEXT DEFAULT '',
  p_emergency_contact TEXT DEFAULT '',
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_house RECORD;
  v_watch_id UUID;
  v_clean_notes TEXT := left(btrim(COALESCE(p_notes, '')), 500);
  v_clean_contact TEXT := left(btrim(COALESCE(p_emergency_contact, '')), 60);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT id, block, number INTO v_house
  FROM public.houses
  WHERE id = p_house_id
    AND complex_id = v_complex_id
    AND merged_into_house_id IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND'
      USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Anda hanya dapat menitipkan rumah yang Anda huni atau atas izin pengurus.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'submit_house_watch'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'watch_id') THEN
    RETURN (v_existing->>'watch_id')::UUID;
  END IF;

  IF p_start_date IS NULL OR p_end_date IS NULL OR p_end_date < p_start_date THEN
    RAISE EXCEPTION 'INVALID_DATES'
      USING HINT = 'Tanggal kembali harus sama dengan atau setelah tanggal berangkat.';
  END IF;

  IF p_end_date < v_today THEN
    RAISE EXCEPTION 'INVALID_DATES'
      USING HINT = 'Tanggal kembali tidak boleh sudah lewat.';
  END IF;

  IF (p_end_date - p_start_date) > 180 THEN
    RAISE EXCEPTION 'DURATION_TOO_LONG'
      USING HINT = 'Durasi titip rumah maksimal 180 hari per laporan.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.house_watches hw
    WHERE hw.complex_id = v_complex_id
      AND hw.house_id = p_house_id
      AND hw.status = 'active'
      AND hw.start_date <= p_end_date
      AND hw.end_date >= p_start_date
  ) THEN
    RAISE EXCEPTION 'WATCH_OVERLAP'
      USING HINT = 'Sudah ada titip rumah aktif untuk rumah ini pada rentang tanggal tersebut.';
  END IF;

  INSERT INTO public.house_watches (
    complex_id, house_id, submitted_by, start_date, end_date,
    notes, emergency_contact, status
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, p_start_date, p_end_date,
    v_clean_notes, v_clean_contact, 'active'
  )
  RETURNING id INTO v_watch_id;

  INSERT INTO public.notification_outbox (
    complex_id, recipient_role, channel, title, body, payload, client_op_id
  ) VALUES (
    v_complex_id,
    'pos',
    'patroli',
    'Titip rumah baru',
    format('Rumah %s-%s dititipkan (%s s.d. %s).', v_house.block, v_house.number,
           to_char(p_start_date, 'DD/MM'), to_char(p_end_date, 'DD/MM')),
    jsonb_build_object('type', 'house_watch', 'watch_id', v_watch_id, 'house_id', p_house_id),
    v_op_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Warga'),
    'house_watches',
    format('Titip rumah %s-%s', v_house.block, v_house.number),
    'house_watches',
    v_watch_id,
    jsonb_build_object('start_date', p_start_date, 'end_date', p_end_date)
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    v_op_id, v_complex_id, v_user_id, 'submit_house_watch',
    jsonb_build_object('watch_id', v_watch_id)
  )
  ON CONFLICT DO NOTHING;

  RETURN v_watch_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_house_watch(UUID, DATE, DATE, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_house_watch(UUID, DATE, DATE, TEXT, TEXT, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.cancel_house_watch(
  p_watch_id UUID,
  p_new_status TEXT DEFAULT 'cancelled'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_watch public.house_watches%ROWTYPE;
  v_status TEXT := lower(trim(COALESCE(p_new_status, 'cancelled')));
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF v_status NOT IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'INVALID_STATUS'
      USING HINT = 'Status akhir titip rumah hanya selesai atau dibatalkan.';
  END IF;

  SELECT * INTO v_watch
  FROM public.house_watches
  WHERE id = p_watch_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Data titip rumah tidak ditemukan.';
  END IF;

  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR v_watch.submitted_by = v_user_id
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = v_watch.house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Anda tidak berhak mengubah status titip rumah ini.';
  END IF;

  IF v_watch.status <> 'active' THEN
    RETURN;
  END IF;

  UPDATE public.house_watches
  SET status = v_status,
      completed_at = CASE WHEN v_status = 'completed' THEN NOW() ELSE NULL END,
      updated_at = NOW()
  WHERE id = v_watch.id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Warga'),
    'house_watches',
    CASE WHEN v_status = 'completed' THEN 'Selesaikan titip rumah' ELSE 'Batalkan titip rumah' END,
    'house_watches',
    v_watch.id,
    to_jsonb(v_watch.status),
    to_jsonb(v_status)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_house_watch(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_house_watch(UUID, TEXT) TO authenticated;

-- Update mark_entrusted_checked preserving 3-arg signature & exact T-03 FORBIDDEN message.
CREATE OR REPLACE FUNCTION public.mark_entrusted_checked(
  p_house_id UUID,
  p_note TEXT DEFAULT '',
  p_photo_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_guard_id UUID;
  v_watch_id UUID;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mencatat cek rumah kosong.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;

  v_guard_id := app.current_guard_id(v_complex_id);
  IF v_guard_id IS NULL THEN
    SELECT a.guard_id INTO v_guard_id
    FROM public.attendance a
    WHERE a.complex_id = v_complex_id AND a.logout_at IS NULL
    ORDER BY a.login_at DESC
    LIMIT 1;
  END IF;

  SELECT hw.id INTO v_watch_id
  FROM public.house_watches hw
  WHERE hw.complex_id = v_complex_id
    AND hw.house_id = p_house_id
    AND hw.status = 'active'
  ORDER BY hw.start_date DESC, hw.created_at DESC
  LIMIT 1;

  INSERT INTO public.house_watch_checks (
    complex_id, house_id, house_watch_id, guard_id, note, photo_url
  )
  VALUES (
    v_complex_id, p_house_id, v_watch_id, v_guard_id,
    left(btrim(COALESCE(p_note, '')), 300),
    NULLIF(btrim(COALESCE(p_photo_url, '')), '')
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- =============================================================================
-- 4. RLS & Storage Policies: Semua Pengurus Eksekutif = Setara; Pemeriksa Kas = Baca/Audit
-- =============================================================================

DROP POLICY IF EXISTS rls_configurations_read ON public.configurations;
CREATE POLICY rls_configurations_read ON public.configurations
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    is_internal_only = FALSE
    OR (NOT app.is_guard_session(complex_id) AND app.is_any_committee(complex_id))
  )
);

DROP POLICY IF EXISTS rls_bank_accounts_read ON public.bank_accounts;
CREATE POLICY rls_bank_accounts_read ON public.bank_accounts
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_approved_resident(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_house_fee_rules_read ON public.house_fee_rules;
CREATE POLICY rls_house_fee_rules_read ON public.house_fee_rules
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_approved_resident(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_handovers_read ON public.handovers;
CREATE POLICY rls_handovers_read ON public.handovers
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_guard_rates_read ON public.guard_rates;
CREATE POLICY rls_guard_rates_read ON public.guard_rates
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_shift_offers_read ON public.shift_offers;
CREATE POLICY rls_shift_offers_read ON public.shift_offers
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_shift_swaps_read ON public.shift_swaps;
CREATE POLICY rls_shift_swaps_read ON public.shift_swaps
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_leave_requests_read ON public.leave_requests;
CREATE POLICY rls_leave_requests_read ON public.leave_requests
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_patrol_photos_read ON public.patrol_photos;
CREATE POLICY rls_patrol_photos_read ON public.patrol_photos
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_extra_activities_read ON public.extra_activities;
CREATE POLICY rls_extra_activities_read ON public.extra_activities
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_point_ledger_read ON public.point_ledger;
CREATE POLICY rls_point_ledger_read ON public.point_ledger
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (SELECT 1 FROM public.guards g WHERE g.id = point_ledger.guard_id AND g.user_id = current_app_user_id())
    OR app.is_any_committee(complex_id)
  )
);

DROP POLICY IF EXISTS rls_cash_advances_read ON public.cash_advances;
CREATE POLICY rls_cash_advances_read ON public.cash_advances
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (SELECT 1 FROM public.guards g WHERE g.id = cash_advances.guard_id AND g.user_id = current_app_user_id())
    OR app.is_any_committee(complex_id)
  )
);

DROP POLICY IF EXISTS rls_ratings_read ON public.ratings;
CREATE POLICY rls_ratings_read ON public.ratings
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (rater_user_id = current_app_user_id() OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_payments_read ON public.payments;
CREATE POLICY rls_payments_read ON public.payments
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = payments.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
    OR app.is_any_committee(complex_id)
  )
);

DROP POLICY IF EXISTS rls_payslips_read ON public.payslips;
CREATE POLICY rls_payslips_read ON public.payslips
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_any_committee(complex_id) OR guard_id = app.current_guard_id(complex_id))
);

DROP POLICY IF EXISTS rls_complaints_read ON public.complaints;
CREATE POLICY rls_complaints_read ON public.complaints
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    reporter_user_id = current_app_user_id()
    OR is_anonymous = FALSE
    OR app.is_any_committee(complex_id)
  )
);

DROP POLICY IF EXISTS rls_audit_logs_read ON public.audit_logs;
CREATE POLICY rls_audit_logs_read ON public.audit_logs
FOR SELECT USING (app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_guests_read ON public.guests;
CREATE POLICY rls_guests_read ON public.guests
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (app.is_guard_session(complex_id) OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_guest_visits_read ON public.guest_visits;
CREATE POLICY rls_guest_visits_read ON public.guest_visits
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = guest_visits.target_house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_vehicles_read ON public.vehicles;
CREATE POLICY rls_vehicles_read ON public.vehicles
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = vehicles.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_guard_logbook_read ON public.guard_logbook;
CREATE POLICY rls_guard_logbook_read ON public.guard_logbook
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_any_committee(complex_id)
    OR (app.is_guard_session(complex_id) AND entry_type <> 'confidential')
  )
);

DROP POLICY IF EXISTS rls_packages_read ON public.packages;
CREATE POLICY rls_packages_read ON public.packages
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = packages.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_reminder_logs_read ON public.reminder_logs;
CREATE POLICY rls_reminder_logs_read ON public.reminder_logs
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_data_exports_read ON public.data_exports;
CREATE POLICY rls_data_exports_read ON public.data_exports
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_devices_read ON public.devices;
CREATE POLICY rls_devices_read ON public.devices
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_sync_queue_receipts_read ON public.sync_queue_receipts;
CREATE POLICY rls_sync_queue_receipts_read ON public.sync_queue_receipts
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_notification_outbox_committee ON public.notification_outbox;
CREATE POLICY rls_notification_outbox_committee ON public.notification_outbox
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_pos_devices_read ON public.pos_devices;
CREATE POLICY rls_pos_devices_read ON public.pos_devices
FOR SELECT USING (firebase_anon_sub = app.current_sub() OR app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_device_pairing_codes_read ON public.device_pairing_codes;
CREATE POLICY rls_device_pairing_codes_read ON public.device_pairing_codes
FOR SELECT USING (app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_client_errors_read ON public.client_errors;
CREATE POLICY rls_client_errors_read ON public.client_errors
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_job_runs_read ON public.job_runs;
CREATE POLICY rls_job_runs_read ON public.job_runs
FOR SELECT USING (app.is_any_committee(current_user_complex_id()));

DROP POLICY IF EXISTS rls_registration_requests_read ON public.registration_requests;
CREATE POLICY rls_registration_requests_read ON public.registration_requests
FOR SELECT USING (user_id = current_pending_user_id() OR app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_payment_disputes_read ON public.payment_disputes;
CREATE POLICY rls_payment_disputes_read ON public.payment_disputes
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR app.is_any_committee(complex_id))
);

DROP POLICY IF EXISTS rls_patrol_disputes_read ON public.patrol_disputes;
CREATE POLICY rls_patrol_disputes_read ON public.patrol_disputes
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR app.is_any_committee(complex_id)
    OR EXISTS (SELECT 1 FROM public.guards g WHERE g.id = patrol_disputes.guard_id AND g.user_id = current_app_user_id())
  )
);

DROP POLICY IF EXISTS rls_committee_handovers_read ON public.committee_handovers;
CREATE POLICY rls_committee_handovers_read ON public.committee_handovers
FOR SELECT USING (complex_id = current_user_complex_id() AND app.is_any_committee(complex_id));

DROP POLICY IF EXISTS rls_app_feedback_read ON public.app_feedback;
CREATE POLICY rls_app_feedback_read ON public.app_feedback
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (user_id = current_app_user_id() OR app.is_any_committee(complex_id))
);

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (app.is_guard_session(current_user_complex_id()) OR app.is_executive_committee(current_user_complex_id())))
          OR (bucket_id = ''payment-proofs'' AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          OR (bucket_id = ''expense-receipts'' AND app.is_executive_committee(current_user_complex_id()))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
    ';

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_update ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_update ON storage.objects
      FOR UPDATE TO authenticated
      USING (
        bucket_id IN (''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id = ''expense-receipts'' AND app.is_executive_committee(current_user_complex_id()))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
      WITH CHECK (
        bucket_id IN (''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id = ''expense-receipts'' AND app.is_executive_committee(current_user_complex_id()))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
    ';

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_read ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_read ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (
            app.is_guard_session(current_user_complex_id())
            OR app.is_any_committee(current_user_complex_id())
          ))
          OR (bucket_id = ''payment-proofs'' AND (
            app.is_any_committee(current_user_complex_id())
            OR (current_app_user_id() IS NOT NULL AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          ))
          OR (bucket_id IN (''expense-receipts'', ''complaints'', ''avatars'') AND (
            current_app_user_id() IS NOT NULL
            OR app.is_guard_session(current_user_complex_id())
          ))
        )
      )
    ';
  END IF;
END $$;

-- =============================================================================
-- 5. RPC Akses Setara Semua Pengurus Eksekutif (Pemeriksa Kas = Audit & Baca)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.create_pos_pairing_code()
RETURNS TABLE (code TEXT, expires_at TIMESTAMPTZ)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
  v_expires TIMESTAMPTZ := NOW() + INTERVAL '10 minutes';
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memasangkan HP pos.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM device_pairing_codes WHERE device_pairing_codes.code = v_code);
  END LOOP;
  INSERT INTO device_pairing_codes (complex_id, code, created_by, expires_at)
  VALUES (v_complex_id, v_code, current_app_user_id(), v_expires);
  RETURN QUERY SELECT v_code, v_expires;
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_pos_device(p_pos_device_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor_id UUID := current_app_user_id();
  v_pos RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang dapat mencabut HP Pos.';
  END IF;
  SELECT id, label, is_active INTO v_pos
  FROM pos_devices WHERE id = p_pos_device_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'POS_NOT_FOUND' USING HINT = 'Perangkat HP Pos tidak ditemukan.';
  END IF;
  UPDATE pos_devices SET is_active = FALSE, revoked_at = COALESCE(revoked_at, NOW()) WHERE id = v_pos.id;
  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, old_value, new_value
  ) VALUES (
    v_complex_id, v_actor_id, COALESCE((SELECT full_name FROM users WHERE id = v_actor_id), 'Pengurus'),
    'pos_devices', 'pos_devices', v_pos.id, 'Cabut akses perangkat HP Pos',
    jsonb_build_object('label', v_pos.label, 'is_active', v_pos.is_active),
    jsonb_build_object('label', v_pos.label, 'is_active', FALSE)
  );
  RETURN jsonb_build_object('ok', TRUE, 'pos_device_id', v_pos.id);
END;
$$;

CREATE OR REPLACE FUNCTION public.set_guard_photo(
  p_guard_id UUID,
  p_photo_url TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_guard_name TEXT;
  v_old_photo_url TEXT;
  v_actor_label TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Pengguna tidak memiliki komplek aktif.';
  END IF;
  SELECT g.user_id, u.full_name, g.photo_url INTO v_guard_user_id, v_guard_name, v_old_photo_url
  FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_guard_user_id = v_user_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus atau satpam bersangkutan yang dapat mengubah foto profil.';
  END IF;
  IF p_photo_url IS NOT NULL AND btrim(p_photo_url) <> '' THEN
    IF split_part(p_photo_url, '/', 1) <> v_complex_id::text THEN
      RAISE EXCEPTION 'INVALID_PATH: Path foto harus diawali dengan ID komplek.';
    END IF;
  END IF;
  UPDATE public.guards SET photo_url = NULLIF(btrim(p_photo_url), '')
  WHERE id = p_guard_id AND complex_id = v_complex_id;
  SELECT COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), v_guard_name, 'Sistem')
  INTO v_actor_label;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, v_actor_label, 'guards',
    CASE WHEN NULLIF(btrim(p_photo_url), '') IS NULL
         THEN 'Hapus foto profil satpam ' || v_guard_name
         ELSE 'Ubah foto profil satpam ' || v_guard_name END,
    'guards', p_guard_id,
    jsonb_build_object('photo_url', v_old_photo_url),
    jsonb_build_object('photo_url', NULLIF(btrim(p_photo_url), ''))
  );
  RETURN jsonb_build_object('guard_id', p_guard_id, 'photo_url', NULLIF(btrim(p_photo_url), ''));
END;
$$;

CREATE OR REPLACE FUNCTION public.create_committee_invite(p_role_code TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_code TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengundang pengurus.';
  END IF;
  IF p_role_code IS NULL
     OR p_role_code NOT IN ('bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas') THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Pilih jabatan yang diundang.';
  END IF;
  LOOP
    v_code := generate_join_code(8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
  END LOOP;
  INSERT INTO complex_invites (complex_id, code, kind, committee_role_code, created_by)
  VALUES (v_complex_id, v_code, 'pengurus', p_role_code, current_app_user_id());
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, current_app_user_id(),
          COALESCE((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Pengurus'),
          'committee', 'Buat link undangan pengurus', 'complex_invites', jsonb_build_object('role', p_role_code));
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION public.list_invites()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.created_at DESC)
    FROM (
      SELECT ci.code, ci.kind, ci.committee_role_code AS role_code, ci.guard_id,
             gu.full_name AS guard_name,
             coalesce(inviter.full_name, 'Pengurus') AS inviter_name,
             used.full_name AS used_by_name,
             ci.created_at, ci.expires_at, ci.used_at, ci.revoked_at
      FROM complex_invites ci
      LEFT JOIN users inviter ON inviter.id = ci.created_by
      LEFT JOIN users used ON used.id = ci.used_by
      LEFT JOIN guards g ON g.id = ci.guard_id
      LEFT JOIN users gu ON gu.id = g.user_id
      WHERE ci.complex_id = v_complex_id
      ORDER BY ci.created_at DESC
      LIMIT 50
    ) x
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_invite(p_code TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_invite complex_invites%ROWTYPE;
BEGIN
  SELECT * INTO v_invite FROM complex_invites
  WHERE code = app.normalize_invite_code(p_code) AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_invite.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_USED' USING HINT = 'Link ini sudah dipakai, jadi tidak bisa dibatalkan.';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RETURN;
  END IF;
  UPDATE complex_invites SET revoked_at = NOW() WHERE id = v_invite.id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'committee', 'Batalkan link undangan',
          'complex_invites', v_invite.id, jsonb_build_object('status', 'aktif'), jsonb_build_object('status', 'dibatalkan'));
END;
$$;

CREATE OR REPLACE FUNCTION public.rotate_join_code()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_old TEXT;
  v_code TEXT;
  i INTEGER;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengganti kode komplek.';
  END IF;
  SELECT join_code INTO v_old FROM complexes WHERE id = v_complex_id FOR UPDATE;
  FOR i IN 1..20 LOOP
    v_code := generate_join_code(6);
    EXIT WHEN v_code <> coalesce(v_old, '')
      AND NOT EXISTS (SELECT 1 FROM complexes WHERE join_code = v_code);
    v_code := NULL;
  END LOOP;
  IF v_code IS NULL THEN
    RAISE EXCEPTION 'CODE_GENERATION_FAILED' USING HINT = 'Coba lagi sebentar.';
  END IF;
  UPDATE complexes SET join_code = v_code, resident_link_shared_at = NULL WHERE id = v_complex_id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action,
                          target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'setup', 'Ganti kode komplek',
          'complexes', v_complex_id, to_jsonb(v_old), to_jsonb(v_code));
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION public.upsert_checkpoint(
  p_checkpoint_id UUID,
  p_name TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_accuracy_meters DOUBLE PRECISION,
  p_radius_meters INTEGER DEFAULT 30
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_name TEXT := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa menyimpan titik patroli.';
  END IF;
  IF length(v_name) < 2 OR length(v_name) > 60 THEN
    RAISE EXCEPTION 'INVALID_NAME' USING HINT = 'Isi nama titik, misalnya Gang Mawar.';
  END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180
     OR (p_latitude = 0 AND p_longitude = 0) THEN
    RAISE EXCEPTION 'INVALID_LOCATION' USING HINT = 'Lokasi belum terbaca. Nyalakan GPS lalu coba lagi.';
  END IF;
  IF p_accuracy_meters IS NULL OR p_accuracy_meters > 50 THEN
    RAISE EXCEPTION 'GPS_INACCURATE'
      USING HINT = 'Sinyal GPS kurang tepat (lebih dari 50 m). Pindah ke tempat terbuka, tunggu sebentar, lalu simpan lagi.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM checkpoints
    WHERE complex_id = v_complex_id AND is_active = TRUE
      AND lower(name) = lower(v_name)
      AND (p_checkpoint_id IS NULL OR id <> p_checkpoint_id)
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_CHECKPOINT' USING HINT = 'Nama titik ini sudah dipakai.';
  END IF;
  IF p_checkpoint_id IS NULL THEN
    INSERT INTO checkpoints (complex_id, name, latitude, longitude, radius_meters, qr_secret, sort_order)
    VALUES (v_complex_id, v_name, p_latitude, p_longitude,
            greatest(15, least(coalesce(p_radius_meters, 30), 100)),
            encode(gen_random_bytes(16), 'hex'),
            coalesce((SELECT max(sort_order) + 1 FROM checkpoints WHERE complex_id = v_complex_id), 0))
    RETURNING id INTO v_id;
  ELSE
    UPDATE checkpoints
    SET name = v_name, latitude = p_latitude, longitude = p_longitude,
        radius_meters = greatest(15, least(coalesce(p_radius_meters, 30), 100)),
        is_active = TRUE
    WHERE id = p_checkpoint_id AND complex_id = v_complex_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik patroli tidak ditemukan.';
    END IF;
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'patrol', 'Simpan titik patroli ' || v_name,
          'checkpoints', v_id,
          jsonb_build_object('lat', round(p_latitude::numeric, 5), 'lng', round(p_longitude::numeric, 5),
                             'akurasi_m', round(p_accuracy_meters::numeric, 0)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.deactivate_checkpoint(p_checkpoint_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  UPDATE checkpoints SET is_active = FALSE
  WHERE id = p_checkpoint_id AND complex_id = v_complex_id
  RETURNING name INTO v_name;
  IF v_name IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Titik patroli tidak ditemukan.';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'patrol', 'Nonaktifkan titik patroli ' || v_name,
          'checkpoints', p_checkpoint_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.set_shift_configs(p_shifts JSONB)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_item JSONB;
  v_code TEXT;
  v_start INTEGER;
  v_end INTEGER;
  v_codes TEXT[] := ARRAY[]::TEXT[];
  v_starts INTEGER[] := ARRAY[]::INTEGER[];
  v_ends INTEGER[] := ARRAY[]::INTEGER[];
  v_total INTEGER := 0;
  v_count INTEGER;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur shift.';
  END IF;
  IF p_shifts IS NULL OR jsonb_typeof(p_shifts) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Pilih 2 atau 3 shift.';
  END IF;
  v_count := jsonb_array_length(p_shifts);
  IF v_count NOT IN (2, 3) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Pilih 2 atau 3 shift.';
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_shifts) LOOP
    v_code := v_item ->> 'code';
    IF jsonb_typeof(v_item -> 'start_hour') IS DISTINCT FROM 'number'
       OR jsonb_typeof(v_item -> 'end_hour') IS DISTINCT FROM 'number'
       OR (v_item ->> 'start_hour') !~ '^[0-9]+$' OR (v_item ->> 'end_hour') !~ '^[0-9]+$' THEN
      RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Jam shift harus angka bulat 0 sampai 23.';
    END IF;
    v_start := (v_item ->> 'start_hour')::int;
    v_end := (v_item ->> 'end_hour')::int;
    IF v_code IS NULL OR v_code NOT IN ('pagi', 'siang', 'malam') OR v_code = ANY (v_codes)
       OR v_start IS NULL OR v_end IS NULL
       OR v_start NOT BETWEEN 0 AND 23 OR v_end NOT BETWEEN 0 AND 23 OR v_start = v_end THEN
      RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Periksa jam mulai dan selesai tiap shift.';
    END IF;
    v_codes := v_codes || v_code;
    v_starts := v_starts || v_start;
    v_ends := v_ends || v_end;
    v_total := v_total + CASE WHEN v_end > v_start THEN v_end - v_start ELSE 24 - v_start + v_end END;
  END LOOP;
  IF v_count = 2 AND NOT (v_codes @> ARRAY['pagi', 'malam']) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Dua shift memakai Pagi dan Malam.';
  END IF;
  IF (SELECT count(DISTINCT s) FROM unnest(v_starts) s) <> v_count
     OR NOT (v_starts @> v_ends AND v_ends @> v_starts) THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Jam shift harus bersambung: tiap shift selesai saat shift berikutnya mulai.';
  END IF;
  IF v_total <> 24 THEN
    RAISE EXCEPTION 'INVALID_SHIFTS' USING HINT = 'Semua shift harus menutup 24 jam tanpa celah atau tumpang tindih.';
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_shifts) LOOP
    v_code := v_item ->> 'code';
    INSERT INTO shifts (complex_id, code, label, start_hour, end_hour, is_active)
    VALUES (v_complex_id, v_code, initcap(v_code),
            (v_item ->> 'start_hour')::int, (v_item ->> 'end_hour')::int, TRUE)
    ON CONFLICT (complex_id, code) DO UPDATE
    SET start_hour = EXCLUDED.start_hour, end_hour = EXCLUDED.end_hour,
        label = EXCLUDED.label, is_active = TRUE;
  END LOOP;
  UPDATE shifts SET is_active = FALSE WHERE complex_id = v_complex_id AND NOT (code = ANY (v_codes));
  DELETE FROM shift_assignments sa
  USING shifts s
  WHERE sa.shift_id = s.id AND s.complex_id = v_complex_id AND s.is_active = FALSE
    AND sa.complex_id = v_complex_id AND sa.shift_date >= v_today
    AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = sa.id);
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules', 'Atur shift satpam', 'shifts', p_shifts);
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.publish_shift_schedule(p_month DATE, p_assignments JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month_start DATE := date_trunc('month', p_month)::date;
  v_month_end DATE := (date_trunc('month', p_month) + INTERVAL '1 month - 1 day')::date;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_item JSONB;
  v_date DATE;
  v_shift_id UUID;
  v_guard_id UUID;
  v_existing UUID;
  v_saved INTEGER := 0;
  v_skipped INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa menerbitkan jadwal.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM guards WHERE complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'NO_GUARDS' USING HINT = 'Tambah minimal 1 satpam dulu sebelum membuat jadwal.';
  END IF;
  IF v_month_end < v_today THEN
    RAISE EXCEPTION 'MONTH_PASSED' USING HINT = 'Bulan ini sudah lewat. Pilih bulan berjalan atau bulan depan.';
  END IF;
  IF p_assignments IS NULL OR jsonb_typeof(p_assignments) <> 'array' OR jsonb_array_length(p_assignments) = 0 THEN
    RAISE EXCEPTION 'EMPTY_SCHEDULE' USING HINT = 'Jadwal masih kosong.';
  END IF;
  IF jsonb_array_length(p_assignments) > 31 * 3 THEN
    RAISE EXCEPTION 'EMPTY_SCHEDULE' USING HINT = 'Jadwal melebihi satu bulan.';
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_assignments) LOOP
    v_date := (v_item ->> 'shift_date')::date;
    IF v_date IS NULL OR v_date < v_month_start OR v_date > v_month_end THEN
      RAISE EXCEPTION 'INVALID_SCHEDULE' USING HINT = 'Ada tanggal di luar bulan yang dipilih.';
    END IF;
    SELECT id INTO v_shift_id FROM shifts
    WHERE complex_id = v_complex_id AND code = v_item ->> 'shift_code' AND is_active = TRUE;
    IF v_shift_id IS NULL THEN
      RAISE EXCEPTION 'INVALID_SCHEDULE' USING HINT = 'Jenis shift tidak dikenal.';
    END IF;
    v_guard_id := nullif(v_item ->> 'guard_id', '')::uuid;
    IF v_guard_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM guards WHERE id = v_guard_id AND complex_id = v_complex_id AND is_active = TRUE
    ) THEN
      RAISE EXCEPTION 'INVALID_GUARD' USING HINT = 'Ada satpam yang sudah tidak aktif di jadwal. Muat ulang lalu buat lagi.';
    END IF;
    SELECT sa.id INTO v_existing FROM shift_assignments sa
    WHERE sa.complex_id = v_complex_id AND sa.shift_date = v_date AND sa.shift_id = v_shift_id;
    IF v_date < v_today
       OR (v_existing IS NOT NULL AND EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = v_existing)) THEN
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;
    INSERT INTO shift_assignments (complex_id, shift_date, shift_id, guard_id, is_weekly_off_slot,
                                   is_published, updated_by, updated_at)
    VALUES (v_complex_id, v_date, v_shift_id, v_guard_id,
            coalesce((v_item ->> 'is_weekly_off_slot')::boolean, FALSE), TRUE, v_user_id, NOW())
    ON CONFLICT (complex_id, shift_date, shift_id) DO UPDATE
    SET guard_id = EXCLUDED.guard_id,
        is_weekly_off_slot = EXCLUDED.is_weekly_off_slot,
        is_published = TRUE,
        acknowledged_at = CASE WHEN shift_assignments.guard_id IS DISTINCT FROM EXCLUDED.guard_id
                               THEN NULL ELSE shift_assignments.acknowledged_at END,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW();
    v_saved := v_saved + 1;
  END LOOP;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules',
          'Terbitkan jadwal ' || to_char(v_month_start, 'YYYY-MM'), 'shift_assignments',
          jsonb_build_object('disimpan', v_saved, 'dilewati', v_skipped));
  RETURN jsonb_build_object('saved', v_saved, 'skipped', v_skipped);
END;
$$;

CREATE OR REPLACE FUNCTION public.set_guard_rate(
  p_guard_id UUID,
  p_base_salary_idr BIGINT,
  p_reserve_shift_rate_idr BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengatur gaji satpam.';
  END IF;
  SELECT u.full_name INTO v_name FROM guards g JOIN users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;
  IF p_base_salary_idr IS NULL OR p_base_salary_idr < 0 OR p_base_salary_idr > 50000000
     OR p_reserve_shift_rate_idr IS NULL OR p_reserve_shift_rate_idr < 0
     OR p_reserve_shift_rate_idr > 5000000 THEN
    RAISE EXCEPTION 'INVALID_RATE' USING HINT = 'Isi gaji dan tarif per shift dengan angka yang wajar.';
  END IF;
  INSERT INTO guard_rates (complex_id, guard_id, base_salary_idr, reserve_shift_rate_idr,
                           effective_month, proposed_by, approved_by, approved_at)
  VALUES (v_complex_id, p_guard_id, p_base_salary_idr, p_reserve_shift_rate_idr,
          v_month, v_user_id, v_user_id, NOW())
  ON CONFLICT (guard_id, effective_month) DO UPDATE
  SET base_salary_idr = EXCLUDED.base_salary_idr,
      reserve_shift_rate_idr = EXCLUDED.reserve_shift_rate_idr,
      proposed_by = EXCLUDED.proposed_by,
      approved_by = EXCLUDED.approved_by,
      approved_at = NOW();
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll',
          'Atur gaji ' || v_name, 'guard_rates',
          jsonb_build_object('gaji_pokok', p_base_salary_idr, 'tarif_shift', p_reserve_shift_rate_idr,
                             'mulai', to_char(v_month, 'YYYY-MM')));
  RETURN jsonb_build_object('guard_id', p_guard_id, 'effective_month', v_month);
END;
$$;

CREATE OR REPLACE FUNCTION public.assign_shift_guard(p_assignment_id UUID, p_guard_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
  v_slot RECORD;
  v_end_wib TIMESTAMP;
  v_guard_user UUID;
  v_old_name TEXT;
  v_new_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah jadwal.';
  END IF;
  SELECT sa.id, sa.shift_date, sa.guard_id, s.label, s.start_hour, s.end_hour
  INTO v_slot
  FROM shift_assignments sa JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id
  FOR UPDATE OF sa;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Shift ini tidak ada di jadwal. Muat ulang jadwal.';
  END IF;
  SELECT g.user_id INTO v_guard_user FROM guards g
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id AND g.is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_GUARD' USING HINT = 'Satpam ini sudah tidak aktif.';
  END IF;
  v_end_wib := CASE
    WHEN v_slot.end_hour <= v_slot.start_hour
      THEN (v_slot.shift_date + 1)::timestamp + make_interval(hours => v_slot.end_hour)
    ELSE v_slot.shift_date::timestamp + make_interval(hours => v_slot.end_hour)
  END;
  IF v_end_wib <= v_now_wib THEN
    RAISE EXCEPTION 'SHIFT_PASSED' USING HINT = 'Shift ini sudah selesai, tidak bisa diganti.';
  END IF;
  IF EXISTS (SELECT 1 FROM attendance a WHERE a.assignment_id = v_slot.id) THEN
    RAISE EXCEPTION 'SHIFT_STARTED' USING HINT = 'Satpam sudah masuk di shift ini. Minta dia mengakhiri shift dulu.';
  END IF;
  IF v_slot.guard_id = p_guard_id THEN
    RETURN jsonb_build_object('assignment_id', v_slot.id, 'guard_id', p_guard_id, 'changed', FALSE);
  END IF;
  SELECT full_name INTO v_old_name FROM users u JOIN guards g ON g.user_id = u.id WHERE g.id = v_slot.guard_id;
  SELECT full_name INTO v_new_name FROM users WHERE id = v_guard_user;
  UPDATE shift_assignments
  SET guard_id = p_guard_id, is_weekly_off_slot = FALSE, is_published = TRUE,
      acknowledged_at = NULL, updated_by = v_user_id, updated_at = NOW()
  WHERE id = v_slot.id;
  INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id, v_guard_user, 'jadwal', 'Anda ditunjuk jaga',
    format('Shift %s, %s. Masuk shift di HP pos seperti biasa.', v_slot.label,
           to_char(v_slot.shift_date, 'DD-MM-YYYY')),
    jsonb_build_object('type', 'shift_assigned', 'assignment_id', v_slot.id)
  );
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table,
                          target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedules',
          format('Tunjuk %s untuk shift %s %s', v_new_name, v_slot.label, to_char(v_slot.shift_date, 'YYYY-MM-DD')),
          'shift_assignments', v_slot.id,
          jsonb_build_object('satpam', coalesce(v_old_name, 'kosong')),
          jsonb_build_object('satpam', v_new_name));
  RETURN jsonb_build_object('assignment_id', v_slot.id, 'guard_id', p_guard_id, 'changed', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_end_shift(p_guard_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_closed INTEGER;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR EXISTS (SELECT 1 FROM guards WHERE id = p_guard_id AND complex_id = v_complex_id
               AND user_id = current_app_user_id())
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Shift hanya bisa diakhiri dari HP pos atau akun satpam itu.';
  END IF;
  UPDATE attendance SET logout_at = NOW()
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND logout_at IS NULL;
  GET DIAGNOSTICS v_closed = ROW_COUNT;
  RETURN v_closed;
END;
$$;

CREATE OR REPLACE FUNCTION public.upsert_bank_account(
  p_bank_account_id UUID,
  p_bank_name TEXT,
  p_account_number TEXT,
  p_holder_name TEXT,
  p_holder_role_label TEXT DEFAULT 'Bendahara'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_account TEXT := regexp_replace(coalesce(p_account_number, ''), '[^0-9]', '', 'g');
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa mengubah rekening.';
  END IF;
  IF length(trim(coalesce(p_bank_name, ''))) < 2 OR length(trim(coalesce(p_holder_name, ''))) < 3
     OR length(v_account) NOT BETWEEN 6 AND 20 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT'
      USING HINT = 'Periksa rekening: nama bank, nama pemilik, dan nomor 6 sampai 20 angka.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND account_number_masked = v_account
      AND (p_bank_account_id IS NULL OR id <> p_bank_account_id)
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_ACCOUNT' USING HINT = 'Nomor rekening ini sudah terdaftar.';
  END IF;
  IF p_bank_account_id IS NULL THEN
    INSERT INTO bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
    VALUES (v_complex_id, v_user_id, upper(trim(p_bank_name)), v_account, trim(p_holder_name),
            coalesce(nullif(trim(p_holder_role_label), ''), 'Bendahara'))
    RETURNING id INTO v_id;
  ELSE
    UPDATE bank_accounts
    SET bank_name = upper(trim(p_bank_name)), account_number_masked = v_account,
        holder_name = trim(p_holder_name),
        holder_role_label = coalesce(nullif(trim(p_holder_role_label), ''), holder_role_label)
    WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_cash_register = FALSE
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
    END IF;
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'finance',
          CASE WHEN p_bank_account_id IS NULL THEN 'Tambah rekening' ELSE 'Ubah rekening' END,
          'bank_accounts', v_id,
          jsonb_build_object('bank', upper(trim(p_bank_name)), 'akhiran', right(v_account, 4)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.deactivate_bank_account(p_bank_account_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE
      AND id <> p_bank_account_id
  ) THEN
    RAISE EXCEPTION 'LAST_ACCOUNT'
      USING HINT = 'Ini satu-satunya rekening tujuan transfer. Tambah rekening lain dulu.';
  END IF;
  UPDATE bank_accounts SET is_active = FALSE WHERE id = p_bank_account_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekening tidak ditemukan.';
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (v_complex_id, current_app_user_id(), 'Pengurus', 'finance', 'Nonaktifkan rekening',
          'bank_accounts', p_bank_account_id);
END;
$$;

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
  v_date DATE := coalesce(p_balance_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_id UUID;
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
  INSERT INTO opening_balances (complex_id, bank_account_id, balance_date, amount_idr, is_estimated, confirmed_by, confirmed_at)
  VALUES (v_complex_id, p_bank_account_id, v_date, p_amount_idr, coalesce(p_is_estimated, FALSE), v_user_id, NOW())
  ON CONFLICT (bank_account_id) DO UPDATE
  SET balance_date = EXCLUDED.balance_date, amount_idr = EXCLUDED.amount_idr,
      is_estimated = EXCLUDED.is_estimated, confirmed_by = EXCLUDED.confirmed_by, confirmed_at = NOW()
  RETURNING id INTO v_id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'finance', 'Isi saldo awal', 'opening_balances', v_id,
          jsonb_build_object('rupiah', p_amount_idr, 'perkiraan', coalesce(p_is_estimated, FALSE)));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.has_other_phone_reviewer(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.has_other_executive_committee(p_complex_id, p_user_id);
$$;

-- Keep private helper used in 0025 synced too.
CREATE OR REPLACE FUNCTION app.has_other_phone_reviewer(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.has_other_executive_committee(p_complex_id, p_user_id);
$$;

REVOKE ALL ON FUNCTION public.has_other_phone_reviewer(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.has_other_phone_reviewer(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.review_phone_change(p_user_id UUID, p_approve BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user users%ROWTYPE;
  v_me UUID := current_app_user_id();
BEGIN
  SELECT * INTO v_user FROM users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR v_user.pending_phone IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_user.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_user.id = v_me AND app.has_other_executive_committee(v_user.complex_id, v_me) THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Nomor Anda sendiri harus disetujui pengurus lain.';
  END IF;
  UPDATE users SET
    phone = CASE WHEN p_approve THEN pending_phone ELSE phone END,
    pending_phone = NULL,
    pending_phone_requested_at = NULL
  WHERE id = v_user.id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_user.complex_id, v_me, 'Pengurus', 'residents',
          CASE WHEN p_approve THEN 'Setujui ganti nomor WA' ELSE 'Tolak ganti nomor WA' END,
          'users', v_user.id,
          jsonb_build_object('self', v_user.id = v_me));
END;
$$;

CREATE OR REPLACE FUNCTION public.list_phone_change_requests()
RETURNS TABLE (
  user_id UUID,
  full_name TEXT,
  house_label TEXT,
  current_phone TEXT,
  pending_phone TEXT,
  requested_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_me UUID := current_app_user_id();
  v_can_self BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa melihat permintaan ganti nomor.';
  END IF;
  v_can_self := NOT app.has_other_executive_committee(v_complex_id, v_me);
  RETURN QUERY
  SELECT u.id, u.full_name,
         (SELECT h.block || '-' || h.number
            FROM house_members hm JOIN houses h ON h.id = hm.house_id
           WHERE hm.user_id = u.id AND hm.is_active
           ORDER BY hm.created_at LIMIT 1),
         u.phone, u.pending_phone, u.pending_phone_requested_at
  FROM users u
  WHERE u.complex_id = v_complex_id AND u.pending_phone IS NOT NULL AND u.is_active
    AND (u.id <> v_me OR v_can_self)
  ORDER BY u.pending_phone_requested_at NULLS LAST;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_house_details(
  p_house_id UUID,
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_house houses%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_number, '')), '\s+', '', 'g'));
  v_status TEXT := nullif(trim(coalesce(p_status, '')), '');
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
      AND upper(block) = v_block AND upper(number) = v_number
  ) THEN
    RAISE EXCEPTION 'HOUSE_EXISTS' USING HINT = 'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.';
  END IF;
  UPDATE houses SET
    block = v_block,
    number = v_number,
    gang = CASE WHEN gang = v_house.block THEN v_block ELSE gang END,
    status = coalesce(v_status, status)
  WHERE id = v_house.id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_house.complex_id, current_app_user_id(), 'Pengurus', 'houses',
          'Ubah data rumah ' || v_house.block || '-' || v_house.number, 'houses', v_house.id,
          jsonb_build_object('block', v_house.block, 'number', v_house.number, 'status', v_house.status),
          jsonb_build_object('block', v_block, 'number', v_number, 'status', coalesce(v_status, v_house.status)));
  RETURN jsonb_build_object('house_id', v_house.id, 'block', v_block, 'number', v_number,
                            'status', coalesce(v_status, v_house.status));
END;
$$;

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
  v_norm_block TEXT;
  v_norm_number TEXT;
BEGIN
  SELECT * INTO v_req FROM registration_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND';
  END IF;
  IF NOT app.is_executive_committee(v_req.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_req.user_id = current_app_user_id() THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Pendaftaran rumah Anda sendiri harus disetujui pengurus lain.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_REVIEWED';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_req.complex_id::text));
  IF NOT p_approve THEN
    UPDATE registration_requests
    SET status = 'rejected',
        reviewed_by = current_app_user_id(),
        reviewed_at = NOW(),
        rejection_note = p_note
    WHERE id = v_req.id;
    SELECT auth_uid INTO v_req_auth_uid FROM users WHERE id = v_req.user_id;
    UPDATE users SET is_active = FALSE WHERE id = v_req.user_id AND is_approved = FALSE;
    IF v_req_auth_uid IS NOT NULL THEN
      DELETE FROM user_active_complex WHERE auth_uid = v_req_auth_uid AND complex_id = v_req.complex_id;
    END IF;
    RETURN NULL;
  END IF;
  v_norm_block := app.normalize_house_block(v_req.proposed_block);
  v_norm_number := app.normalize_house_number(v_req.proposed_number);
  v_house_id := v_req.house_id;
  IF v_house_id IS NULL THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_req.complex_id
      AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_norm_number
    LIMIT 1;
  END IF;
  IF v_house_id IS NULL THEN
    SELECT min(s) INTO v_code FROM generate_series(1, 999) s
    WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_req.complex_id AND h.unique_code = s);
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
    END IF;
    INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_req.complex_id, upper(trim(v_req.proposed_block)), v_norm_number, upper(trim(v_req.proposed_block)), v_code,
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

CREATE OR REPLACE FUNCTION public.set_my_house(
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT 'occupied'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := app.normalize_house_number(p_number);
  v_norm_block TEXT := app.normalize_house_block(p_block);
  v_status TEXT := coalesce(nullif(trim(coalesce(p_status, '')), ''), 'occupied');
  v_current_house_id UUID;
  v_house_id UUID;
  v_request_id UUID;
  v_code INTEGER;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Warga mendaftarkan rumah lewat pendaftaran warga.';
  END IF;
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status NOT IN ('occupied', 'rented') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni atau disewa.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_reg:' || v_complex_id::text));

  SELECT hm.house_id INTO v_current_house_id
  FROM house_members hm
  WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ORDER BY hm.created_at
  LIMIT 1;

  IF v_current_house_id IS NOT NULL THEN
    IF NOT app.is_executive_committee(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Minta pengurus aktif lain mengubah data rumah Anda.';
    END IF;
    PERFORM update_house_details(v_current_house_id, v_block, v_number, v_status);
    RETURN jsonb_build_object('result', 'updated', 'house_id', v_current_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  -- Pengurus eksekutif dapat menautkan langsung bila belum ada pengurus eksekutif lain;
  -- jika sudah ada pengurus eksekutif lain, ajukan permintaan agar disetujui pengurus lain.
  IF app.is_executive_committee(v_complex_id)
     AND NOT app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    SELECT id INTO v_house_id FROM houses
    WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
      AND app.normalize_house_block(block) = v_norm_block
      AND app.normalize_house_number(number) = v_number
    LIMIT 1;
    IF v_house_id IS NULL THEN
      SELECT min(s) INTO v_code FROM generate_series(1, 999) s
      WHERE NOT EXISTS (SELECT 1 FROM houses h WHERE h.complex_id = v_complex_id AND h.unique_code = s);
      IF v_code IS NULL THEN
        RAISE EXCEPTION 'HOUSE_LIMIT' USING HINT = 'Komplek sudah mencapai 999 rumah.';
      END IF;
      INSERT INTO houses (complex_id, block, number, gang, unique_code, status)
      VALUES (v_complex_id, v_block, v_number, v_block, v_code, v_status)
      RETURNING id INTO v_house_id;
    ELSE
      UPDATE houses SET status = v_status WHERE id = v_house_id;
    END IF;
    INSERT INTO house_members (complex_id, house_id, user_id, member_type, approved_by, approved_at)
    VALUES (v_complex_id, v_house_id, v_user_id,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_user_id, NOW())
    ON CONFLICT (house_id, user_id) DO UPDATE
      SET is_active = TRUE, member_type = EXCLUDED.member_type,
          approved_by = EXCLUDED.approved_by, approved_at = EXCLUDED.approved_at;
    UPDATE registration_requests
    SET status = 'approved', house_id = v_house_id, reviewed_by = v_user_id, reviewed_at = NOW()
    WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending';
    PERFORM issue_house_bills_for_month(v_house_id, v_month);
    INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
    VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Isi rumah pengurus ' || v_block || '-' || v_number,
            'houses', v_house_id, jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));
    RETURN jsonb_build_object('result', 'linked', 'house_id', v_house_id,
                              'block', v_block, 'number', v_number, 'status', v_status);
  END IF;

  SELECT id INTO v_house_id FROM houses
  WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL
    AND app.normalize_house_block(block) = v_norm_block
    AND app.normalize_house_number(number) = v_number
  LIMIT 1;
  SELECT id INTO v_request_id FROM registration_requests
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND status = 'pending'
  LIMIT 1 FOR UPDATE;
  IF v_request_id IS NULL THEN
    INSERT INTO registration_requests (complex_id, user_id, house_id, proposed_block, proposed_number,
                                       member_type, house_status)
    VALUES (v_complex_id, v_user_id, v_house_id, v_block, v_number,
            CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END, v_status)
    RETURNING id INTO v_request_id;
  ELSE
    UPDATE registration_requests
    SET house_id = v_house_id, proposed_block = v_block, proposed_number = v_number,
        member_type = CASE WHEN v_status = 'rented' THEN 'tenant' ELSE 'owner' END,
        house_status = v_status
    WHERE id = v_request_id;
  END IF;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Ajukan rumah ' || v_block || '-' || v_number,
          'registration_requests', v_request_id,
          jsonb_build_object('block', v_block, 'number', v_number, 'status', v_status));
  RETURN jsonb_build_object('result', 'pending', 'request_id', v_request_id,
                            'block', v_block, 'number', v_number, 'status', v_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.set_dues_period(p_complex_id UUID, p_until_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
        AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0)
    ) THEN
      RAISE EXCEPTION 'DUES_PERIOD_SHORTER'
        USING HINT = 'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.';
    END IF;
    DELETE FROM bills b
    WHERE b.complex_id = p_complex_id
      AND b.billing_month > v_until
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0;
  END IF;
  UPDATE complexes SET dues_issued_until = v_until WHERE id = p_complex_id;
  FOR v_house IN
    SELECT h.id FROM houses h
    WHERE h.complex_id = p_complex_id AND h.status IN ('occupied', 'rented') AND h.merged_into_house_id IS NULL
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
$$;

CREATE OR REPLACE FUNCTION public.set_fee_rate(p_component_id UUID, p_amount_idr BIGINT, p_effective_month DATE)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  WITH paid AS (
    SELECT b.complex_id, b.house_id, b.billing_month, b.amount_idr,
      (SELECT fr.amount_idr FROM fee_rates fr
        WHERE fr.component_id = b.component_id AND fr.effective_month <= b.billing_month
        ORDER BY fr.effective_month DESC LIMIT 1) AS rate
    FROM bills b
    WHERE b.component_id = p_component_id AND b.billing_month >= v_month
      AND b.is_rate_hike_diff = FALSE AND b.status IN ('paid', 'pending_verification')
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
$$;

CREATE OR REPLACE FUNCTION public.create_ad_hoc_fee(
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
  v_user_id UUID := current_app_user_id();
  v_comp_id UUID;
  v_clean_name TEXT := left(btrim(COALESCE(p_name, '')), 80);
  v_start DATE := date_trunc('month', p_start_month)::DATE;
  v_current_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_idx INTEGER;
  v_month DATE;
  v_house RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat membuat iuran tambahan.';
  END IF;
  IF length(v_clean_name) < 2 THEN
    RAISE EXCEPTION 'INVALID_NAME: Nama iuran tambahan wajib diisi.';
  END IF;
  IF p_monthly_amount_idr IS NULL OR p_monthly_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal iuran harus lebih dari 0.';
  END IF;
  IF v_start < v_current_month THEN
    RAISE EXCEPTION 'BACKDATE_NOT_ALLOWED: Bulan mulai iuran tidak boleh di masa lalu.';
  END IF;
  IF p_installment_months < 1 OR p_installment_months > 24 THEN
    RAISE EXCEPTION 'INVALID_DURATION: Durasi cicilan harus 1 sampai 24 bulan.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.fee_components
    WHERE complex_id = v_complex_id AND lower(name) = lower(v_clean_name) AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_COMPONENT_NAME: Nama iuran "%" sudah ada di komplek ini.', v_clean_name;
  END IF;
  INSERT INTO public.fee_components (
    complex_id, name, is_routine, billable_statuses, start_month, installment_months
  ) VALUES (v_complex_id, v_clean_name, FALSE, p_target_statuses, v_start, p_installment_months)
  RETURNING id INTO v_comp_id;
  INSERT INTO public.fee_rates (complex_id, component_id, amount_idr, effective_month, approved_by, approved_at)
  VALUES (v_complex_id, v_comp_id, p_monthly_amount_idr, v_start, v_user_id, NOW());
  FOR v_idx IN 0..(p_installment_months - 1) LOOP
    v_month := (v_start + (v_idx || ' months')::INTERVAL)::DATE;
    FOR v_house IN
      SELECT id FROM public.houses
      WHERE complex_id = v_complex_id AND merged_into_house_id IS NULL AND status = ANY(p_target_statuses)
    LOOP
      INSERT INTO public.bills (complex_id, house_id, component_id, billing_month, item_label, amount_idr)
      VALUES (v_complex_id, v_house.id, v_comp_id, v_month, v_clean_name, p_monthly_amount_idr)
      ON CONFLICT DO NOTHING;
    END LOOP;
  END LOOP;
  RETURN v_comp_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_payment_idempotent(
  p_client_operation_id UUID,
  p_house_id UUID,
  p_bank_account_id UUID,
  p_billing_months DATE[],
  p_base_amount_idr BIGINT,
  p_unique_code_idr INTEGER,
  p_total_transfer_idr BIGINT,
  p_proof_url TEXT DEFAULT NULL,
  p_proof_sha256 TEXT DEFAULT NULL,
  p_proof_dhash TEXT DEFAULT NULL,
  p_bank_reference TEXT DEFAULT NULL,
  p_ocr_amount_idr BIGINT DEFAULT NULL,
  p_ocr_date DATE DEFAULT NULL,
  p_ocr_status_keyword TEXT DEFAULT NULL,
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW(),
  p_proof_check_score SMALLINT DEFAULT NULL,
  p_proof_check_verdict TEXT DEFAULT NULL,
  p_proof_check_reasons TEXT[] DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_house RECORD;
  v_is_duplicate_hash BOOLEAN := FALSE;
  v_suspicious_reason TEXT;
  v_payment_id UUID;
  v_result JSONB;
  v_unpaid_count INTEGER := 0;
  v_blocked_count INTEGER := 0;
  v_is_suspicious BOOLEAN := FALSE;
  v_exceeded_month DATE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Silakan login terlebih dahulu.';
  END IF;
  IF p_proof_check_verdict = 'not_receipt' THEN
    RAISE EXCEPTION 'PROOF_NOT_RECEIPT'
      USING HINT = 'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.';
  END IF;
  SELECT result_payload INTO v_existing FROM sync_queue_receipts
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND operation_type = 'submit_payment'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;
  IF p_billing_months IS NULL OR coalesce(array_length(p_billing_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED' USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  IF p_total_transfer_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal transfer harus lebih dari Rp0.';
  END IF;
  SELECT id, block, number INTO v_house FROM houses WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM house_members
    WHERE complex_id = v_complex_id AND house_id = p_house_id AND user_id = v_user_id AND is_active = TRUE
  ) AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED' USING HINT = 'Anda tidak terdaftar sebagai penghuni aktif rumah ini.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM bank_accounts WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening tujuan tidak ditemukan atau tidak aktif.';
  END IF;
  PERFORM 1 FROM bills
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months)
  FOR UPDATE;
  SELECT count(*) FILTER (WHERE status = 'unpaid'),
         count(*) FILTER (WHERE status IN ('pending_verification', 'paid'))
  INTO v_unpaid_count, v_blocked_count
  FROM bills WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months);
  IF v_unpaid_count = 0 AND v_blocked_count > 0 THEN
    RAISE EXCEPTION 'ALREADY_SUBMITTED' USING HINT = 'Bukti untuk bulan ini sudah dikirim dan sedang/selesai diverifikasi.';
  END IF;
  SELECT m INTO v_exceeded_month FROM unnest(p_billing_months) AS m
  WHERE EXISTS (
    SELECT 1 FROM bills b WHERE b.complex_id = v_complex_id AND b.house_id = p_house_id AND b.billing_month = m AND b.status = 'unpaid'
  ) AND (
    SELECT count(*) FROM payments p
    WHERE p.complex_id = v_complex_id AND p.house_id = p_house_id AND p.status = 'rejected' AND m = ANY(p.billing_months)
  ) >= 3 LIMIT 1;
  IF v_exceeded_month IS NOT NULL THEN
    RAISE EXCEPTION 'REVISION_LIMIT_REACHED'
      USING HINT = format('Batas maksimal 3x perbaikan bukti untuk bulan %s telah tercapai. Hubungi bendahara atau ketua.', to_char(v_exceeded_month, 'YYYY-MM'));
  END IF;
  IF nullif(trim(coalesce(p_proof_sha256, '')), '') IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM payments WHERE complex_id = v_complex_id AND proof_sha256 = p_proof_sha256 AND status <> 'rejected'
    ) INTO v_is_duplicate_hash;
    IF v_is_duplicate_hash THEN
      v_suspicious_reason := 'Foto bukti transfer identik pernah dikirim sebelumnya';
    END IF;
  END IF;
  v_is_suspicious := COALESCE(v_is_duplicate_hash, FALSE) OR (p_proof_check_verdict IS NOT DISTINCT FROM 'unknown');
  IF p_proof_check_verdict = 'unknown' AND v_suspicious_reason IS NULL THEN
    v_suspicious_reason := 'Bukti transfer perlu konfirmasi (skor: ' || COALESCE(p_proof_check_score, 0)::text || ')';
  END IF;
  INSERT INTO payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr,
    proof_url, proof_sha256, proof_dhash, bank_reference, ocr_amount_idr, ocr_date, ocr_status_keyword,
    is_flagged_suspicious, suspicious_reason, proof_check_score, proof_check_verdict, proof_check_reasons, status
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, p_bank_account_id, p_billing_months,
    GREATEST(p_base_amount_idr, 0), GREATEST(p_unique_code_idr, 0), p_total_transfer_idr,
    nullif(trim(coalesce(p_proof_url, '')), ''), nullif(trim(coalesce(p_proof_sha256, '')), ''),
    nullif(trim(coalesce(p_proof_dhash, '')), ''), nullif(trim(coalesce(p_bank_reference, '')), ''),
    p_ocr_amount_idr, p_ocr_date, nullif(trim(coalesce(p_ocr_status_keyword, '')), ''),
    v_is_suspicious, v_suspicious_reason, p_proof_check_score, p_proof_check_verdict, p_proof_check_reasons, 'pending'
  )
  RETURNING id INTO v_payment_id;
  UPDATE bills SET status = 'pending_verification'
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = ANY(p_billing_months) AND status = 'unpaid';
  INSERT INTO notification_outbox (complex_id, recipient_role, channel, title, body, payload, client_op_id)
  VALUES (
    v_complex_id, 'bendahara', 'iuran', 'Bukti pembayaran iuran baru',
    format('Rumah %s-%s mengirim bukti transfer Rp%s untuk diverifikasi.', v_house.block, v_house.number, p_total_transfer_idr),
    jsonb_build_object('type', 'payment_submitted', 'payment_id', v_payment_id, 'house_id', p_house_id),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;
  v_result := jsonb_build_object('payment_id', v_payment_id, 'status', 'pending', 'is_flagged_suspicious', v_is_suspicious);
  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_user_id, 'submit_payment', p_client_recorded_at, v_result);
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_payment_idempotent(
  p_payment_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_verifier_id UUID := current_app_user_id();
  v_existing JSONB;
  v_pay RECORD;
  v_res RECORD;
  v_result JSONB;
BEGIN
  IF v_verifier_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang bisa memverifikasi pembayaran.';
  END IF;
  SELECT result_payload INTO v_existing FROM sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'verify_payment'
    AND user_id = v_verifier_id AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;
  SELECT * INTO v_pay FROM payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  SELECT * INTO v_res FROM verify_payment_atomic(p_payment_id, v_verifier_id, p_approve, p_rejection_reason);
  IF v_res.success THEN
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_complex_id, v_pay.submitted_by, 'iuran',
      CASE WHEN p_approve THEN 'Pembayaran iuran diterima' ELSE 'Pembayaran iuran ditolak' END,
      CASE WHEN p_approve
        THEN 'Terima kasih! Bukti transfer Anda telah diverifikasi dan kuitansi digital tersedia.'
        ELSE format('Bukti transfer ditolak: %s. Anda dapat mengajukan sanggah atau unggah ulang.', coalesce(p_rejection_reason, 'Bukti tidak sesuai mutasi'))
      END,
      jsonb_build_object('type', 'payment_verified', 'payment_id', p_payment_id, 'approved', p_approve)
    );
  END IF;
  v_result := jsonb_build_object('success', v_res.success, 'message', v_res.message);
  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_verifier_id, 'verify_payment', v_result)
  ON CONFLICT DO NOTHING;
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_total BIGINT;
  v_cash_acc UUID;
  v_pay_id UUID;
  v_receipt TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat bayar tunai.';
  END IF;
  PERFORM 1 FROM public.bills WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = v_month FOR UPDATE;
  SELECT COALESCE(SUM(amount_idr - paid_amount_idr), 0) INTO v_total FROM public.bills
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = v_month AND status IN ('unpaid', 'pending_verification');
  IF v_total <= 0 THEN
    RAISE EXCEPTION 'NO_UNPAID_BILLS: Tidak ada tagihan belum lunas untuk bulan ini.';
  END IF;
  UPDATE public.payments
  SET status = 'rejected', rejection_reason = 'Digantikan pembayaran tunai oleh pengurus', verified_by = v_user_id, verified_at = NOW()
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending' AND v_month = ANY(billing_months);
  SELECT id INTO v_cash_acc FROM public.bank_accounts
  WHERE complex_id = v_complex_id AND is_active = TRUE ORDER BY is_cash_register DESC, created_at ASC LIMIT 1;
  IF v_cash_acc IS NULL THEN
    RAISE EXCEPTION 'NO_BANK_ACCOUNT: Rekening/kas tidak ditemukan.';
  END IF;
  v_receipt := 'TUNAI-' || to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYYMMDDHH24MISS') || '-' || upper(substring(gen_random_uuid()::text, 1, 4));
  INSERT INTO public.payments (
    complex_id, house_id, submitted_by, bank_account_id, billing_months,
    base_amount_idr, unique_code_idr, total_transfer_idr, status, verified_by, verified_at, receipt_number
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, v_cash_acc, ARRAY[v_month],
    v_total, 0, v_total, 'approved', v_user_id, NOW(), v_receipt
  )
  RETURNING id INTO v_pay_id;
  UPDATE public.bills SET status = 'paid', paid_amount_idr = amount_idr
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND billing_month = v_month AND status IN ('unpaid', 'pending_verification');
  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES (v_complex_id, v_cash_acc, 'income', 'Iuran Tunai', v_total, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
          'Pembayaran tunai iuran ' || to_char(v_month, 'YYYY-MM'), v_user_id);
  RETURN v_pay_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_expense_idempotent(
  p_client_operation_id UUID,
  p_bank_account_id UUID,
  p_category TEXT,
  p_amount_idr BIGINT,
  p_description TEXT,
  p_tx_date DATE,
  p_proof_url TEXT DEFAULT NULL,
  p_linked_component_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_acc RECORD;
  v_tx_id UUID;
  v_current_balance BIGINT := 0;
  v_new_balance BIGINT := 0;
  v_result JSONB;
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
  SELECT result_payload INTO v_existing FROM sync_queue_receipts
  WHERE complex_id = v_complex_id AND user_id = v_user_id AND operation_type = 'record_expense'
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;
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
    ), 0);
  INSERT INTO transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date,
    description, proof_url, linked_component_id, requires_second_approval, input_by
  ) VALUES (
    v_complex_id, v_acc.id, 'expense', left(trim(COALESCE(p_category, 'Operasional')), 80), p_amount_idr,
    COALESCE(p_tx_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date), left(trim(p_description), 500),
    NULLIF(trim(COALESCE(p_proof_url, '')), ''), p_linked_component_id, p_amount_idr >= 1000000, v_user_id
  )
  RETURNING id INTO v_tx_id;
  v_new_balance := v_current_balance - p_amount_idr;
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
$$;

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
SET search_path = public, app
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
$$;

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
SET search_path = public, app
AS $$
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
  IF EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND operation_type = 'account_transfer'
      AND user_id = v_user_id AND client_operation_id = v_op_id
  ) THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_from_account_id AND complex_id = v_complex_id AND is_active = TRUE)
     OR NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_to_account_id AND complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening asal atau tujuan tidak ditemukan atau nonaktif.';
  END IF;
  SELECT COALESCE(ob.amount_idr, 0) + COALESCE((
    SELECT SUM(CASE WHEN t.tx_type = 'expense' THEN -t.amount_idr ELSE t.amount_idr END)
    FROM public.transactions t
    WHERE t.bank_account_id = ba.id AND t.complex_id = v_complex_id
      AND (NOT t.requires_second_approval OR t.second_approved_by IS NOT NULL)
  ), 0) INTO v_from_balance
  FROM public.bank_accounts ba
  LEFT JOIN public.opening_balances ob ON ob.bank_account_id = ba.id AND ob.complex_id = v_complex_id
  WHERE ba.id = p_from_account_id AND ba.complex_id = v_complex_id;
  IF COALESCE(v_from_balance, 0) < p_amount_idr THEN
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
$$;

CREATE OR REPLACE FUNCTION public.approve_second_expense(p_tx_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  SELECT * INTO v_tx FROM public.transactions WHERE id = p_tx_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Transaksi tidak ditemukan.';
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
$$;

CREATE OR REPLACE FUNCTION public.submit_reconciliation(
  p_account_id UUID,
  p_bank_statement_balance_idr BIGINT,
  p_variance_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_rec_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mengirim rekonsiliasi.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_account_id AND complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening tidak ditemukan atau nonaktif.';
  END IF;
  INSERT INTO public.reconciliations (complex_id, bank_account_id, statement_balance_idr, variance_note, submitted_by)
  VALUES (v_complex_id, p_account_id, p_bank_statement_balance_idr, NULLIF(btrim(COALESCE(p_variance_note, '')), ''), v_user_id)
  RETURNING id INTO v_rec_id;
  RETURN v_rec_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_reconciliation_audited(p_rec_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemeriksa kas atau pengurus yang dapat mengaudit rekonsiliasi.';
  END IF;
  UPDATE public.reconciliations SET audited_by = v_user_id, audited_at = NOW()
  WHERE id = p_rec_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.close_monthly_book(
  p_month DATE,
  p_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menutup buku.';
  END IF;
  INSERT INTO public.published_reports (complex_id, period_month, notes, published_by)
  VALUES (v_complex_id, v_month, NULLIF(btrim(COALESCE(p_notes, '')), ''), v_user_id)
  ON CONFLICT (complex_id, period_month) DO UPDATE SET notes = EXCLUDED.notes, published_by = v_user_id
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_report_audited(p_report_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pemeriksa kas atau pengurus yang dapat mengaudit laporan.';
  END IF;
  UPDATE public.published_reports SET audited_by = v_user_id, audited_at = NOW()
  WHERE id = p_report_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_payroll_paid(
  p_guard_id UUID,
  p_month DATE,
  p_net_pay_idr BIGINT DEFAULT 0,
  p_base_salary_idr BIGINT DEFAULT 0,
  p_scheduled_shifts NUMERIC DEFAULT 0,
  p_attended_shifts NUMERIC DEFAULT 0,
  p_bonus_idr BIGINT DEFAULT 0,
  p_patrol_deduction_idr BIGINT DEFAULT 0,
  p_cash_advance_deduction_idr BIGINT DEFAULT 0,
  p_bank_account_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  SELECT u.full_name INTO v_guard_name FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT id, is_locked, paid_transaction_id INTO v_existing FROM public.payslips
  WHERE guard_id = p_guard_id AND period_month = v_month AND complex_id = v_complex_id;
  IF v_existing.id IS NOT NULL AND v_existing.paid_transaction_id IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;
  IF p_net_pay_idr > 0 THEN
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE;
    ELSE
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND is_active = TRUE ORDER BY is_cash_register ASC, created_at ASC LIMIT 1;
    END IF;
    IF v_account_id IS NULL THEN
      RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening kas aktif untuk pembayaran gaji tidak ditemukan.';
    END IF;
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Gaji Satpam', p_net_pay_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Gaji %s (%s)', COALESCE(v_guard_name, 'Satpam'), to_char(v_month, 'YYYY-MM')), v_user_id)
    RETURNING id INTO v_tx_id;
  END IF;
  IF v_existing.id IS NOT NULL THEN
    UPDATE public.payslips SET is_locked = TRUE, paid_transaction_id = v_tx_id, net_pay_idr = p_net_pay_idr
    WHERE id = v_existing.id RETURNING id INTO v_payslip_id;
  ELSE
    INSERT INTO public.payslips (
      complex_id, guard_id, period_month, base_salary_idr, scheduled_shifts, attended_shifts,
      prorated_base_idr, bonus_idr, patrol_deduction_idr, cash_advance_deduction_idr,
      net_pay_idr, is_locked, paid_transaction_id
    ) VALUES (
      v_complex_id, p_guard_id, v_month, p_base_salary_idr, p_scheduled_shifts, p_attended_shifts,
      p_base_salary_idr, p_bonus_idr, p_patrol_deduction_idr, p_cash_advance_deduction_idr,
      p_net_pay_idr, TRUE, v_tx_id
    )
    RETURNING id INTO v_payslip_id;
  END IF;
  IF v_remaining_deduct > 0 THEN
    FOR v_adv IN
      SELECT id, remaining_idr FROM public.cash_advances
      WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND status = 'approved' AND remaining_idr > 0
      ORDER BY created_at ASC FOR UPDATE
    LOOP
      EXIT WHEN v_remaining_deduct <= 0;
      v_apply := LEAST(v_adv.remaining_idr, v_remaining_deduct);
      UPDATE public.cash_advances
      SET remaining_idr = remaining_idr - v_apply,
          status = CASE WHEN remaining_idr - v_apply <= 0 THEN 'repaid' ELSE 'approved' END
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
$$;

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
  v_user_id UUID := current_app_user_id();
  v_actor_uid UUID;
  v_guard_user_id UUID;
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_new_id UUID;
  v_clean_reason TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal kasbon harus lebih dari 0.';
  END IF;
  SELECT user_id INTO v_guard_user_id FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan kasbon untuk satpam ini.';
  END IF;
  v_actor_uid := COALESCE(v_user_id, v_guard_user_id);
  SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'request_cash_advance'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid) = COALESCE(v_actor_uid, '00000000-0000-0000-0000-000000000000'::uuid)
    AND client_operation_id = v_op_id;
  IF FOUND AND (v_existing ? 'cash_advance_id') THEN
    RETURN (v_existing->>'cash_advance_id')::UUID;
  END IF;
  v_clean_reason := left(btrim(COALESCE(p_reason, '')), 300);
  IF length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan kasbon wajib diisi.';
  END IF;
  INSERT INTO public.cash_advances (complex_id, guard_id, amount_idr, remaining_idr, reason, status)
  VALUES (v_complex_id, p_guard_id, p_amount_idr, p_amount_idr, v_clean_reason, 'pending')
  RETURNING id INTO v_new_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_actor_uid, 'Satpam/Pengurus', 'payroll', 'Ajukan kasbon satpam', 'cash_advances', v_new_id, to_jsonb('Rp' || p_amount_idr));
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (v_op_id, v_complex_id, v_actor_uid, 'request_cash_advance', jsonb_build_object('cash_advance_id', v_new_id))
  ON CONFLICT DO NOTHING;
  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_cash_advance(p_cash_advance_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menyetujui kasbon.';
  END IF;
  SELECT status INTO v_status FROM public.cash_advances WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Data kasbon tidak ditemukan.';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Kasbon ini sudah diproses sebelumnya.';
  END IF;
  UPDATE public.cash_advances SET status = 'active', approved_by = v_user_id
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll', 'Setujui kasbon satpam', 'cash_advances',
          p_cash_advance_id, to_jsonb('pending'::TEXT), to_jsonb('active'::TEXT));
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
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_offer_id UUID;
  v_leave_type TEXT;
  v_clean_reason TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user_id FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan izin/tukar shift.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.shift_assignments sa WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id) THEN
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
  INSERT INTO public.leave_requests (complex_id, guard_id, assignment_id, leave_type, reason, status)
  VALUES (v_complex_id, p_guard_id, p_assignment_id, v_leave_type, v_clean_reason, 'pending');
  INSERT INTO public.shift_offers (complex_id, assignment_id, reason, status)
  VALUES (v_complex_id, p_assignment_id, v_clean_reason, 'open')
  RETURNING id INTO v_offer_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
          'Ajukan izin/tukar shift', 'shift_offers', v_offer_id, to_jsonb(v_clean_reason));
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
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_offer RECORD;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user_id FROM public.guards WHERE id = p_guard_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Satpam tidak ditemukan.';
  END IF;
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengambil tawaran shift.';
  END IF;
  SELECT * INTO v_offer FROM public.shift_offers WHERE id = p_offer_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'open' THEN
    RAISE EXCEPTION 'ALREADY_CLAIMED: Tawaran shift sudah diambil satpam lain.';
  END IF;
  UPDATE public.shift_offers SET status = 'claimed', claimed_by_guard_id = p_guard_id, claimed_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
          'Ambil tawaran shift', 'shift_offers', p_offer_id, to_jsonb('claimed'::TEXT));
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_shift_offer(p_offer_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_offer RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menyetujui pengganti.';
  END IF;
  SELECT * INTO v_offer FROM public.shift_offers WHERE id = p_offer_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'claimed' OR v_offer.claimed_by_guard_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_STATE: Tawaran shift belum diklaim atau sudah disetujui.';
  END IF;
  UPDATE public.shift_offers SET status = 'approved', approved_by = v_user_id, approved_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;
  UPDATE public.shift_assignments SET guard_id = v_offer.claimed_by_guard_id, updated_at = NOW()
  WHERE id = v_offer.assignment_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedule', 'Setujui pengganti shift',
          'shift_offers', p_offer_id, to_jsonb('approved'::TEXT));
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_extra_activity_idempotent(
  p_client_operation_id UUID,
  p_guard_id UUID,
  p_activity_type TEXT,
  p_notes TEXT,
  p_before_photo_url TEXT,
  p_after_photo_url TEXT,
  p_client_captured_at TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_receipt_user_id UUID;
  v_existing_id UUID;
  v_max_per_day INT := 3;
  v_today_wib DATE;
  v_today_count INT;
  v_new_id UUID;
  v_guard_user_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak ditemukan.';
  END IF;
  SELECT g.user_id INTO v_guard_user_id FROM public.guards g
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  IF NOT (
    app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_guard_user_id = v_user_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam bersangkutan atau pengurus yang dapat melaporkan aktivitas.';
  END IF;
  IF NULLIF(btrim(p_before_photo_url), '') IS NULL OR NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto before dan after wajib dilampirkan.';
  END IF;
  v_receipt_user_id := COALESCE(v_user_id, v_guard_user_id);
  SELECT (result_payload ->> 'activity_id')::UUID INTO v_existing_id FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'extra_activity'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::UUID) = COALESCE(v_receipt_user_id, '00000000-0000-0000-0000-000000000000'::UUID)
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN jsonb_build_object('activity_id', v_existing_id, 'idempotent_hit', TRUE);
  END IF;
  SELECT COALESCE((SELECT (config_value #>> '{}')::INT FROM public.configurations WHERE complex_id = v_complex_id AND config_key = 'max_extra_activities_per_day' LIMIT 1), 3)
  INTO v_max_per_day;
  v_today_wib := (COALESCE(p_client_captured_at, NOW()) AT TIME ZONE 'Asia/Jakarta')::DATE;
  SELECT COUNT(*) INTO v_today_count FROM public.extra_activities
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND activity_date = v_today_wib AND status <> 'rejected';
  IF v_today_count >= v_max_per_day THEN
    RAISE EXCEPTION 'DAILY_LIMIT_REACHED: Batas laporan aktivitas tambahan hari ini (% kali) telah tercapai.', v_max_per_day;
  END IF;
  INSERT INTO public.extra_activities (
    complex_id, guard_id, activity_type, notes, before_photo_url, after_photo_url, points_awarded, status, activity_date
  ) VALUES (
    v_complex_id, p_guard_id, btrim(p_activity_type), COALESCE(btrim(p_notes), ''),
    btrim(p_before_photo_url), btrim(p_after_photo_url), 5, 'pending', v_today_wib
  )
  RETURNING id INTO v_new_id;
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_receipt_user_id, 'extra_activity', p_client_captured_at,
          jsonb_build_object('activity_id', v_new_id, 'status', 'pending'));
  RETURN jsonb_build_object('activity_id', v_new_id, 'status', 'pending', 'points_awarded', 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_extra_activity(
  p_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_id UUID;
  v_activity_type TEXT;
  v_activity_date DATE;
  v_points INT;
  v_old_status TEXT;
  v_new_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak valid.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat memutuskan aktivitas.';
  END IF;
  SELECT guard_id, activity_type, activity_date, points_awarded, status
  INTO v_guard_id, v_activity_type, v_activity_date, v_points, v_old_status
  FROM public.extra_activities WHERE id = p_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Aktivitas tambahan tidak ditemukan.';
  END IF;
  v_new_status := CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END;
  UPDATE public.extra_activities SET status = v_new_status, approved_by = v_user_id, approved_at = NOW()
  WHERE id = p_id AND complex_id = v_complex_id;
  IF p_approve AND v_old_status <> 'approved' THEN
    INSERT INTO public.point_ledger (complex_id, guard_id, period_month, entry_type, points_delta, deduction_idr, reference_id, notes)
    VALUES (v_complex_id, v_guard_id, date_trunc('month', v_activity_date)::DATE, 'extra_activity', COALESCE(v_points, 5), 0, p_id,
            'Aktivitas tambahan disetujui: ' || v_activity_type || COALESCE(NULLIF(' — ' || btrim(p_note), ' — '), ''));
  ELSIF NOT p_approve AND v_old_status = 'approved' THEN
    INSERT INTO public.point_ledger (complex_id, guard_id, period_month, entry_type, points_delta, deduction_idr, reference_id, notes)
    VALUES (v_complex_id, v_guard_id, date_trunc('month', v_activity_date)::DATE, 'adjustment', -COALESCE(v_points, 5), 0, p_id,
            'Pembatalan aktivitas tambahan: ' || v_activity_type || COALESCE(NULLIF(' — ' || btrim(p_note), ' — '), ''));
  END IF;
  RETURN jsonb_build_object('activity_id', p_id, 'status', v_new_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.update_coordinator_rating(
  p_guard_id UUID,
  p_month DATE,
  p_stars NUMERIC
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat memberi nilai koordinator.';
  END IF;
  IF p_stars < 1 OR p_stars > 5 THEN
    RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian bulan ini sudah dikunci.';
  END IF;
  DELETE FROM public.ratings
  WHERE complex_id = v_complex_id AND period_month = v_month AND guard_id = p_guard_id AND is_coordinator_rating = TRUE;
  INSERT INTO public.ratings (complex_id, period_month, guard_id, rater_user_id, is_coordinator_rating, stars)
  VALUES (v_complex_id, v_month, p_guard_id, v_user_id, TRUE, p_stars);
END;
$$;

CREATE OR REPLACE FUNCTION public.lock_monthly_guard_ratings(p_month DATE)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month_key TEXT := to_char(date_trunc('month', p_month)::DATE, 'YYYY-MM');
  v_existing JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mengunci penilaian.';
  END IF;
  SELECT config_value INTO v_existing FROM public.configurations
  WHERE complex_id = v_complex_id AND config_key = 'locked_rating_months';
  v_existing := COALESCE(v_existing, '{}'::jsonb) || jsonb_build_object(v_month_key, TRUE);
  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'locked_rating_months', v_existing, v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = v_existing, updated_by = v_user_id, updated_at = NOW();
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'ratings', 'Kunci penilaian satpam ' || v_month_key,
          'configurations', to_jsonb('locked'::TEXT));
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_schedule_analytics(p_month DATE)
RETURNS TABLE (
  guard_id UUID, guard_name TEXT, guard_type TEXT, shift_date DATE,
  shift_code TEXT, shift_label TEXT, planned BOOLEAN, attended_fraction NUMERIC,
  is_substitute BOOLEAN, login_at TIMESTAMPTZ, logout_at TIMESTAMPTZ, late_minutes INT,
  status TEXT, rounds_expected INT, rounds_valid INT, rounds_missed INT,
  checkpoint_photos_expected INT, checkpoint_photos_done INT, tasks_assigned INT, tasks_done INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_is_committee BOOLEAN := FALSE;
  v_caller_guard_id UUID := NULL;
  v_month_start DATE;
  v_month_end DATE;
  v_late_tolerance INT := 15;
  v_active_checkpoints INT := 3;
  v_min_photos_per_cp INT := 1;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak ditemukan.';
  END IF;
  v_is_committee := app.is_any_committee(v_complex_id);
  IF NOT v_is_committee THEN
    IF v_user_id IS NOT NULL THEN
      SELECT g.id INTO v_caller_guard_id FROM public.guards g
      WHERE g.complex_id = v_complex_id AND g.user_id = v_user_id;
    END IF;
    IF v_caller_guard_id IS NULL AND NOT app.is_guard_session(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus atau satpam yang dapat mengakses analitik jadwal.';
    END IF;
  END IF;
  v_month_start := date_trunc('month', p_month)::DATE;
  v_month_end := (v_month_start + INTERVAL '1 month - 1 day')::DATE;
  SELECT COALESCE((SELECT (config_value #>> '{}')::INT FROM public.configurations WHERE complex_id = v_complex_id AND config_key = 'late_tolerance_minutes' LIMIT 1), 15)
  INTO v_late_tolerance;
  SELECT GREATEST(COUNT(*)::INT, 1) INTO v_active_checkpoints
  FROM public.checkpoints cp WHERE cp.complex_id = v_complex_id AND cp.is_active = TRUE;
  RETURN QUERY
  WITH planned_rows AS (
    SELECT sa.guard_id AS g_id, sa.id AS assignment_id, sa.shift_date AS s_date, s.code AS s_code, s.label AS s_label,
           s.start_hour, s.end_hour, TRUE AS is_planned, FALSE AS row_is_sub,
           att.id AS att_id, att.login_at AS att_login, att.logout_at AS att_logout,
           COALESCE(att.shift_fraction, 0)::NUMERIC AS att_fraction,
           EXISTS (SELECT 1 FROM public.leave_requests lr WHERE lr.complex_id = v_complex_id AND lr.assignment_id = sa.id AND lr.guard_id = sa.guard_id AND lr.status = 'approved') AS has_approved_leave
    FROM public.shift_assignments sa
    JOIN public.shifts s ON s.id = sa.shift_id
    LEFT JOIN public.attendance att
      ON att.complex_id = v_complex_id AND att.assignment_id = sa.id AND att.guard_id = sa.guard_id AND att.hijack_reported_at IS NULL
    WHERE sa.complex_id = v_complex_id AND sa.is_published = TRUE AND sa.is_weekly_off_slot = FALSE
      AND sa.guard_id IS NOT NULL AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  substitute_rows AS (
    SELECT att.guard_id AS g_id, att.assignment_id AS assignment_id, sa.shift_date AS s_date, s.code AS s_code, s.label AS s_label,
           s.start_hour, s.end_hour, FALSE AS is_planned, TRUE AS row_is_sub,
           att.id AS att_id, att.login_at AS att_login, att.logout_at AS att_logout,
           COALESCE(att.shift_fraction, 1.0)::NUMERIC AS att_fraction, FALSE AS has_approved_leave
    FROM public.attendance att
    JOIN public.shift_assignments sa ON sa.id = att.assignment_id
    JOIN public.shifts s ON s.id = sa.shift_id
    WHERE att.complex_id = v_complex_id AND att.hijack_reported_at IS NULL
      AND (att.is_substitute = TRUE OR sa.guard_id IS DISTINCT FROM att.guard_id)
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  combined AS (
    SELECT * FROM planned_rows UNION ALL SELECT * FROM substitute_rows
  ),
  enriched AS (
    SELECT c.*, u.full_name AS g_name, g.guard_type AS g_type, g.user_id AS g_user_id,
      ((c.s_date + make_interval(hours => c.start_hour)) AT TIME ZONE 'Asia/Jakarta') AS shift_start_ts,
      (((CASE WHEN c.end_hour <= c.start_hour THEN c.s_date + 1 ELSE c.s_date END) + make_interval(hours => c.end_hour)) AT TIME ZONE 'Asia/Jakarta') AS shift_end_ts,
      COALESCE((SELECT COUNT(*)::INT FROM public.patrol_rounds pr WHERE pr.complex_id = v_complex_id AND pr.assignment_id = c.assignment_id AND pr.guard_id = c.g_id AND pr.status IN ('valid', 'excused_emergency', 'excused_rain')), 0) AS r_valid,
      COALESCE((SELECT COUNT(*)::INT FROM public.patrol_rounds pr WHERE pr.complex_id = v_complex_id AND pr.assignment_id = c.assignment_id AND pr.guard_id = c.g_id AND pr.status = 'missed'), 0) AS r_missed,
      COALESCE((SELECT COUNT(*)::INT FROM public.patrol_photos pp JOIN public.patrol_rounds pr ON pr.id = pp.round_id WHERE pr.complex_id = v_complex_id AND pr.assignment_id = c.assignment_id AND pr.guard_id = c.g_id), 0) AS p_done,
      COALESCE((SELECT COUNT(*)::INT FROM public.complaints cmp WHERE cmp.complex_id = v_complex_id AND cmp.assigned_to = g.user_id AND (cmp.created_at AT TIME ZONE 'Asia/Jakarta')::DATE = c.s_date), 0)
        + COALESCE((SELECT COUNT(*)::INT FROM public.extra_activities ea WHERE ea.complex_id = v_complex_id AND ea.guard_id = c.g_id AND ea.activity_date = c.s_date), 0) AS t_assigned,
      COALESCE((SELECT COUNT(*)::INT FROM public.complaints cmp WHERE cmp.complex_id = v_complex_id AND cmp.assigned_to = g.user_id AND cmp.status = 'resolved' AND (cmp.created_at AT TIME ZONE 'Asia/Jakarta')::DATE = c.s_date), 0)
        + COALESCE((SELECT COUNT(*)::INT FROM public.extra_activities ea WHERE ea.complex_id = v_complex_id AND ea.guard_id = c.g_id AND ea.status = 'approved' AND ea.activity_date = c.s_date), 0) AS t_done
    FROM combined c
    JOIN public.guards g ON g.id = c.g_id AND g.complex_id = v_complex_id
    JOIN public.users u ON u.id = g.user_id
    WHERE (v_is_committee OR v_caller_guard_id IS NULL OR g.id = v_caller_guard_id)
  )
  SELECT e.g_id, e.g_name, e.g_type, e.s_date, e.s_code, e.s_label, e.is_planned, e.att_fraction, e.row_is_sub,
    e.att_login, e.att_logout,
    CASE WHEN e.att_login IS NOT NULL THEN GREATEST(0, EXTRACT(EPOCH FROM (e.att_login - e.shift_start_ts))::INT / 60) ELSE 0 END,
    CASE
      WHEN e.row_is_sub THEN 'pengganti'
      WHEN e.att_id IS NOT NULL THEN CASE WHEN EXTRACT(EPOCH FROM (e.att_login - e.shift_start_ts)) / 60.0 > v_late_tolerance THEN 'telat' ELSE 'hadir' END
      WHEN e.has_approved_leave THEN 'izin'
      WHEN (e.shift_end_ts + INTERVAL '30 minutes') < NOW() THEN 'bolos'
      ELSE 'akan_datang'
    END,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(4, e.r_valid + e.r_missed) ELSE 0 END,
    e.r_valid, e.r_missed,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(4, e.r_valid + e.r_missed) * v_active_checkpoints * v_min_photos_per_cp ELSE 0 END,
    e.p_done, e.t_assigned, e.t_done
  FROM enriched e ORDER BY e.s_date ASC, e.g_name ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_patrol_dispute(
  p_dispute_id UUID,
  p_accept BOOLEAN,
  p_decision_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_disp RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat memutus sanggahan.';
  END IF;
  SELECT * INTO v_disp FROM public.patrol_disputes WHERE id = p_dispute_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Sanggahan tidak ditemukan.';
  END IF;
  IF v_disp.is_approved IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Sanggahan ini sudah diputuskan.';
  END IF;
  UPDATE public.patrol_disputes
  SET is_approved = p_accept, decided_by = v_user_id, decision_note = NULLIF(btrim(COALESCE(p_decision_note, '')), '')
  WHERE id = p_dispute_id AND complex_id = v_complex_id;
  UPDATE public.patrol_rounds
  SET status = CASE WHEN p_accept THEN 'excused_incident' ELSE 'missed' END
  WHERE id = v_disp.round_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_patrol_dispute(
  p_round_id UUID,
  p_guard_id UUID,
  p_reason_category TEXT,
  p_explanation TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_clean TEXT := left(btrim(COALESCE(p_explanation, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengajukan sanggahan atas nama satpam ini.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.patrol_rounds pr WHERE pr.id = p_round_id AND pr.complex_id = v_complex_id AND pr.guard_id = p_guard_id
  ) THEN
    RAISE EXCEPTION 'ROUND_NOT_FOUND: Ronde patroli satpam tidak ditemukan.';
  END IF;
  IF length(v_clean) < 5 THEN
    RAISE EXCEPTION 'EMPTY_REASON: Penjelasan sanggahan minimal 5 karakter.';
  END IF;
  INSERT INTO public.patrol_disputes (complex_id, round_id, guard_id, reason_category, explanation)
  VALUES (v_complex_id, p_round_id, p_guard_id, left(btrim(COALESCE(p_reason_category, 'Lainnya')), 60), v_clean)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_paper_logbook_fallback(p_round_id UUID, p_note TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_clean TEXT := left(btrim(COALESCE(p_note, '')), 300);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat buku kertas.';
  END IF;
  IF length(v_clean) < 5 THEN
    RAISE EXCEPTION 'EMPTY_NOTE: Catatan buku patroli kertas minimal 5 karakter.';
  END IF;
  UPDATE public.patrol_rounds SET status = 'valid' WHERE id = p_round_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'patrol', 'Input susulan buku patroli kertas', 'patrol_rounds', p_round_id, to_jsonb(v_clean));
END;
$$;

CREATE OR REPLACE FUNCTION public.acknowledge_schedule_change(p_assignment_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_guard_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT guard_id INTO v_guard_id FROM public.shift_assignments WHERE id = p_assignment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;
  IF NOT (
    v_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_pos_device(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengonfirmasi jadwal satpam lain.';
  END IF;
  UPDATE public.shift_assignments SET acknowledged_at = NOW(), updated_at = NOW()
  WHERE id = p_assignment_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.assign_complaint(
  p_complaint_id UUID,
  p_guard_id UUID,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_guard_name TEXT;
  v_old_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak valid.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menugaskan keluhan.';
  END IF;
  SELECT g.user_id, u.full_name INTO v_guard_user_id, v_guard_name
  FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  SELECT status INTO v_old_status FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  UPDATE public.complaints SET status = 'in_progress', assigned_to = v_guard_user_id
  WHERE id = p_complaint_id AND complex_id = v_complex_id;
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_old_status, 'in_progress',
          COALESCE(NULLIF(btrim(p_note), ''), 'Ditugaskan ke satpam ' || v_guard_name), v_user_id);
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'assigned_guard_id', p_guard_id,
                            'assigned_to', v_guard_user_id, 'status', 'in_progress');
END;
$$;

CREATE OR REPLACE FUNCTION public.resolve_complaint(
  p_complaint_id UUID,
  p_after_photo_url TEXT,
  p_note TEXT DEFAULT ''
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
  v_assigned_to UUID;
  v_reporter_id UUID;
  v_changed_by UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak aktif.';
  END IF;
  IF NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto bukti penyelesaian (after) wajib dilampirkan.';
  END IF;
  IF split_part(p_after_photo_url, '/', 1) <> v_complex_id::text THEN
    RAISE EXCEPTION 'INVALID_PATH: Path foto harus diawali dengan ID komplek.';
  END IF;
  SELECT status, assigned_to, reporter_user_id INTO v_old_status, v_assigned_to, v_reporter_id
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR app.is_guard_session(v_complex_id)
    OR (v_user_id IS NOT NULL AND v_assigned_to = v_user_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak memiliki hak untuk menyelesaikan keluhan ini.';
  END IF;
  UPDATE public.complaints SET status = 'resolved', after_photo_url = btrim(p_after_photo_url)
  WHERE id = p_complaint_id AND complex_id = v_complex_id;
  v_changed_by := COALESCE(
    v_user_id, v_assigned_to,
    (SELECT ct.user_id FROM public.committee_terms ct WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE LIMIT 1),
    v_reporter_id
  );
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_old_status, 'resolved',
          COALESCE(NULLIF(btrim(p_note), ''), 'Selesai ditangani dengan bukti foto.'), v_changed_by);
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'resolved', 'after_photo_url', btrim(p_after_photo_url));
END;
$$;

CREATE OR REPLACE FUNCTION public.reopen_complaint(p_complaint_id UUID, p_reason TEXT DEFAULT '')
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_reporter_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak valid.';
  END IF;
  SELECT status, reporter_user_id INTO v_old_status, v_reporter_id
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;
  IF NOT (v_reporter_id = v_user_id OR app.is_executive_committee(v_complex_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pelapor atau pengurus yang dapat membuka ulang keluhan.';
  END IF;
  UPDATE public.complaints SET status = 'in_progress' WHERE id = p_complaint_id AND complex_id = v_complex_id;
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_old_status, 'in_progress',
          COALESCE(NULLIF(btrim(p_reason), ''), 'Keluhan dibuka ulang oleh pelapor/pengurus.'), v_user_id);
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'in_progress');
END;
$$;

CREATE OR REPLACE FUNCTION public.resolve_emergency_alert(
  p_alert_id UUID,
  p_status TEXT,
  p_resolution_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_triggered_by UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT triggered_by INTO v_triggered_by FROM emergency_alerts WHERE id = p_alert_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ALERT_NOT_FOUND';
  END IF;
  IF NOT (
    app.is_guard_session(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
    OR (v_triggered_by IS NOT NULL AND v_triggered_by = current_app_user_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Alarm hanya bisa ditutup oleh satpam, pengurus komplek, atau pelapornya.';
  END IF;
  RETURN app._resolve_emergency_alert_impl(p_alert_id, p_status, p_resolution_note);
END;
$$;

CREATE OR REPLACE FUNCTION public.allow_guest_visit(p_visit_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT target_house_id INTO v_house_id FROM public.guest_visits WHERE id = p_visit_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Kunjungan tamu tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = v_house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak mengizinkan tamu untuk rumah ini.';
  END IF;
  UPDATE public.guest_visits SET status = 'allowed' WHERE id = p_visit_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_package_picked_up(p_package_id UUID, p_picker_name TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pkg RECORD;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT id, house_id, status INTO v_pkg FROM public.packages WHERE id = p_package_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Paket tidak ditemukan.';
  END IF;
  IF v_pkg.status = 'picked_up' THEN
    RAISE EXCEPTION 'ALREADY_PICKED_UP: Paket sudah diambil sebelumnya.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = v_pkg.house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Tidak berhak menandai pengambilan paket untuk rumah ini.';
  END IF;
  UPDATE public.packages
  SET status = 'picked_up', picked_up_by_name = left(btrim(COALESCE(p_picker_name, '')), 60), picked_up_at = NOW()
  WHERE id = p_package_id AND complex_id = v_complex_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_logbook_entry(
  p_guard_id UUID DEFAULT NULL,
  p_notes TEXT DEFAULT '',
  p_inventory_summary TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_pos_device(v_complex_id)
    OR app.current_guard_id(v_complex_id) IS NOT NULL
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya satpam atau pengurus keamanan yang dapat mengisi logbook pos.';
  END IF;
  IF p_guard_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.guards g WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  INSERT INTO public.guard_logbook (complex_id, guard_id, entry_type, notes, inventory_snapshot)
  VALUES (v_complex_id, p_guard_id, 'handover', left(btrim(COALESCE(p_notes, '')), 500),
          jsonb_build_object('inventory', left(btrim(COALESCE(p_inventory_summary, '')), 300)))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_vehicle(
  p_house_id UUID DEFAULT NULL,
  p_plate_number TEXT DEFAULT NULL,
  p_vehicle_type TEXT DEFAULT 'Kendaraan',
  p_label TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
  v_plate TEXT;
  v_type TEXT;
  v_label TEXT;
  v_new_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  v_plate := upper(regexp_replace(COALESCE(p_plate_number, ''), '\s+', '', 'g'));
  IF length(v_plate) < 3 OR length(v_plate) > 15 THEN
    RAISE EXCEPTION 'INVALID_PLATE: Nomor polisi tidak valid.';
  END IF;
  v_type := COALESCE(NULLIF(btrim(p_vehicle_type), ''), 'Kendaraan');
  v_label := left(btrim(COALESCE(p_label, '')), 60);
  IF length(v_label) < 2 THEN
    RAISE EXCEPTION 'INVALID_VEHICLE: Jenis & warna kendaraan minimal 2 karakter.';
  END IF;
  IF p_house_id IS NOT NULL THEN
    SELECT id INTO v_house_id FROM public.houses WHERE id = p_house_id AND complex_id = v_complex_id LIMIT 1;
  ELSE
    SELECT hm.house_id INTO v_house_id FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
    ORDER BY hm.created_at ASC LIMIT 1;
  END IF;
  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = v_house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak terdaftar sebagai penghuni rumah ini.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.vehicles WHERE complex_id = v_complex_id AND plate_normalized = v_plate) THEN
    RAISE EXCEPTION 'DUPLICATE_PLATE: Nomor polisi ini sudah terdaftar.';
  END IF;
  INSERT INTO public.vehicles (complex_id, house_id, plate_normalized, vehicle_type, color)
  VALUES (v_complex_id, v_house_id, v_plate, v_type, v_label)
  RETURNING id INTO v_new_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Warga/Pengurus', 'vehicles', 'Tambah kendaraan ' || v_plate, 'vehicles', v_new_id, to_jsonb(v_label));
  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.remove_vehicle(p_vehicle_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
  v_plate TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  SELECT house_id, plate_normalized INTO v_house_id, v_plate FROM public.vehicles
  WHERE id = p_vehicle_id AND complex_id = v_complex_id;
  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Kendaraan tidak ditemukan.';
  END IF;
  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.complex_id = v_complex_id AND hm.house_id = v_house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Anda tidak berhak menghapus kendaraan ini.';
  END IF;
  DELETE FROM public.vehicles WHERE id = p_vehicle_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value)
  VALUES (v_complex_id, v_user_id, 'Warga/Pengurus', 'vehicles', 'Hapus kendaraan ' || v_plate, 'vehicles', p_vehicle_id, to_jsonb(v_plate));
END;
$$;

CREATE OR REPLACE FUNCTION public.register_tenant(
  p_house_id UUID,
  p_tenant_name TEXT,
  p_tenant_phone TEXT,
  p_lease_end_date DATE,
  p_tenant_email TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
$$;

CREATE OR REPLACE FUNCTION public.update_house_status(
  p_house_id UUID,
  p_status TEXT,
  p_vacant_fee_mode TEXT DEFAULT NULL,
  p_heir_process BOOLEAN DEFAULT NULL,
  p_agreement_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_label TEXT;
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
  UPDATE public.houses
  SET status = p_status,
      heir_process = COALESCE(p_heir_process, heir_process),
      agreement_note = COALESCE(NULLIF(btrim(p_agreement_note), ''), agreement_note)
  WHERE id = p_house_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Ubah status rumah ' || v_label,
          'houses', p_house_id, to_jsonb(v_old_status), to_jsonb(p_status));
END;
$$;

CREATE OR REPLACE FUNCTION public.merge_houses(p_child_house_id UUID, p_target_house_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_child_label TEXT;
  v_target_label TEXT;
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
  SELECT block || '-' || number INTO v_child_label FROM public.houses WHERE id = p_child_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah asal tidak ditemukan.';
  END IF;
  SELECT block || '-' || number INTO v_target_label FROM public.houses WHERE id = p_target_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Rumah tujuan tidak ditemukan.';
  END IF;
  UPDATE public.houses
  SET merged_into_house_id = p_target_house_id, agreement_note = 'Digabung dengan ' || v_target_label || ' (bayar 1 iuran)'
  WHERE id = p_child_house_id AND complex_id = v_complex_id;
  UPDATE public.bills SET status = 'exempt'
  WHERE complex_id = v_complex_id AND house_id = p_child_house_id AND status = 'unpaid';
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Gabungkan rumah ' || v_child_label || ' ke ' || v_target_label,
          'houses', p_child_house_id, to_jsonb(v_child_label), to_jsonb(v_target_label));
END;
$$;

CREATE OR REPLACE FUNCTION public.import_houses(p_rows JSONB)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_row JSONB;
  v_block TEXT;
  v_number TEXT;
  v_gang TEXT;
  v_status TEXT;
  v_next_code INTEGER;
  v_inserted INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengimpor data rumah.';
  END IF;
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) = 0 THEN
    RAISE EXCEPTION 'EMPTY_IMPORT: Data rumah masih kosong.';
  END IF;
  IF jsonb_array_length(p_rows) > 1000 THEN
    RAISE EXCEPTION 'IMPORT_TOO_LARGE: Maksimal 1.000 rumah per impor.';
  END IF;
  SELECT COALESCE(MAX(unique_code), 0) + 1 INTO v_next_code FROM public.houses WHERE complex_id = v_complex_id;
  FOR v_row IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_block := upper(regexp_replace(btrim(COALESCE(v_row->>'block', '')), '\s+', ' ', 'g'));
    v_number := upper(regexp_replace(btrim(COALESCE(v_row->>'number', '')), '\s+', '', 'g'));
    v_number := regexp_replace(v_number, '^0+(?=[0-9])', '');
    v_gang := btrim(COALESCE(v_row->>'gang', v_block));
    v_status := COALESCE(NULLIF(btrim(v_row->>'status'), ''), 'occupied');
    IF v_status NOT IN ('occupied', 'rented', 'vacant') THEN
      v_status := 'occupied';
    END IF;
    IF v_block = '' OR v_number = '' THEN
      RAISE EXCEPTION 'INVALID_ROW: Blok dan nomor rumah wajib diisi.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.houses h
      WHERE h.complex_id = v_complex_id AND upper(h.block) = v_block
        AND upper(regexp_replace(h.number, '^0+(?=[0-9])', '')) = v_number
    ) THEN
      CONTINUE;
    END IF;
    WHILE EXISTS (SELECT 1 FROM public.houses h WHERE h.complex_id = v_complex_id AND h.unique_code = v_next_code) LOOP
      v_next_code := v_next_code + 1;
    END LOOP;
    IF v_next_code > 999 THEN
      RAISE EXCEPTION 'CODE_EXHAUSTED: Kode unik rumah (1-999) penuh.';
    END IF;
    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_complex_id, v_block, v_number, v_gang, v_next_code, v_status);
    v_next_code := v_next_code + 1;
    v_inserted := v_inserted + 1;
  END LOOP;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'houses', 'Impor data rumah (' || v_inserted || ' rumah baru)',
          'houses', to_jsonb(v_inserted));
  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION public.lock_initial_setup()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengunci setup awal.';
  END IF;
  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'initial_setup_locked', 'true'::jsonb, v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = 'true'::jsonb, updated_by = v_user_id, updated_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION public.initiate_committee_handover(
  p_to_officer_name TEXT,
  p_position_label TEXT,
  p_verified_balance_idr BIGINT,
  p_variance_note TEXT DEFAULT NULL,
  p_to_user_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat memulai serah terima.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.committee_handovers WHERE complex_id = v_complex_id AND completed_at IS NULL) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS: Masih ada serah terima yang belum selesai.';
  END IF;
  INSERT INTO public.committee_handovers (
    complex_id, from_user_id, to_user_id, to_officer_name, position_label, verified_balance_idr, variance_note
  ) VALUES (
    v_complex_id, v_user_id, p_to_user_id, left(btrim(p_to_officer_name), 60),
    left(btrim(p_position_label), 60), COALESCE(p_verified_balance_idr, 0), NULLIF(btrim(COALESCE(p_variance_note, '')), '')
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_committee_handover(p_handover_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menyelesaikan serah terima.';
  END IF;
  UPDATE public.committee_handovers SET incoming_confirmed = TRUE, completed_at = NOW()
  WHERE id = p_handover_id AND complex_id = v_complex_id AND completed_at IS NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.check_cron_jobs_health()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_expected TEXT[] := ARRAY[
    'jk-generate-monthly-bills',
    'jk-check-patrol-late',
    'jk-daily-maintenance',
    'jk-monthly-rating-reminder'
  ];
  v_installed BOOLEAN;
  v_registered TEXT[] := ARRAY[]::TEXT[];
  v_missing TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') INTO v_installed;
  IF NOT v_installed THEN
    RETURN jsonb_build_object('pg_cron_installed', FALSE, 'registered', to_jsonb(v_registered), 'missing', to_jsonb(v_expected));
  END IF;
  SELECT COALESCE(array_agg(jobname), ARRAY[]::TEXT[]) INTO v_registered FROM cron.job WHERE jobname = ANY(v_expected);
  SELECT COALESCE(array_agg(j), ARRAY[]::TEXT[]) INTO v_missing FROM unnest(v_expected) AS j WHERE NOT (j = ANY(v_registered));
  RETURN jsonb_build_object('pg_cron_installed', TRUE, 'registered', to_jsonb(v_registered), 'missing', to_jsonb(v_missing));
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0058', 'PIN satpam dapat di-set pengurus, fitur Titip Rumah dengan privasi RLS, dan akses penuh semua pengurus eksekutif (Pemeriksa Kas tetap baca-saja & audit)')
ON CONFLICT (version) DO NOTHING;
