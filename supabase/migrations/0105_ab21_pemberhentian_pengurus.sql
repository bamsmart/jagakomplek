-- 0105_ab21_pemberhentian_pengurus.sql
-- AB-21: satu pengurus tidak bisa memberhentikan pengurus lain lewat akun kedua.
--
--   1. Penyetuju pemberhentian harus sudah menjabat sebagai pengurus pengelola
--      minimal 30 hari (APPROVER_TOO_NEW) dan tidak diundang oleh pengusul dalam 30 hari
--      terakhir (INVITED_BY_PROPOSER).
--   2. Memberhentikan ketua butuh 2 penyetuju (atau 1 bila selain ketua dan
--      pengusul hanya ada 1 pengurus pengelola lain). Setelah cukup, semua
--      warga diberi tahu dan ada masa tunggu 48 jam. Selama itu ketua boleh
--      membatalkan dengan alasan; alasannya juga dikirim ke warga.
--   3. Pengurus yang diusulkan diberi tahu saat usulan dibuat.

ALTER TABLE public.committee_removal_requests
  ADD COLUMN IF NOT EXISTS approvals_required INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS target_is_ketua BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS effective_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancel_reason TEXT;

CREATE TABLE IF NOT EXISTS public.committee_removal_approvals (
  request_id UUID NOT NULL REFERENCES public.committee_removal_requests(id) ON DELETE CASCADE,
  approver_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  approved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (request_id, approver_user_id)
);
ALTER TABLE public.committee_removal_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.committee_removal_approvals FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.committee_removal_approvals TO service_role;

-- Persetujuan lama (sebelum migrasi ini) dicatat juga supaya data konsisten.
INSERT INTO public.committee_removal_approvals (request_id, approver_user_id, approved_at)
SELECT r.id, r.decided_by, COALESCE(r.decided_at, r.updated_at)
FROM public.committee_removal_requests r
WHERE r.status = 'approved' AND r.decided_by IS NOT NULL
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------------------
-- Pembantu
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.is_ketua_member(p_complex_id UUID, p_user_id UUID)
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
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id = p_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code = 'ketua'
  );
$$;
REVOKE ALL ON FUNCTION app.is_ketua_member(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.is_ketua_member(UUID, UUID) TO service_role;

-- Kode masalah bila p_approver belum boleh menyetujui usulan dari p_proposer,
-- atau NULL bila boleh.
CREATE OR REPLACE FUNCTION app.removal_approver_problem(
  p_complex_id UUID,
  p_approver UUID,
  p_proposer UUID
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1
      FROM public.committee_terms ct
      JOIN public.committee_roles cr ON cr.id = ct.role_id
      WHERE ct.complex_id = p_complex_id
        AND ct.user_id = p_approver
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
        AND cr.code = ANY(app.executive_role_codes(p_complex_id))
        AND ct.start_date <= (NOW() AT TIME ZONE 'Asia/Jakarta')::date - 30
    ) THEN 'TOO_NEW'
    WHEN EXISTS (
      SELECT 1 FROM public.complex_invites ci
      WHERE ci.complex_id = p_complex_id
        AND ci.kind = 'pengurus'
        AND ci.used_by = p_approver
        AND ci.created_by = p_proposer
        AND COALESCE(ci.used_at, ci.created_at) > NOW() - INTERVAL '30 days'
    ) THEN 'INVITED_BY_PROPOSER'
    ELSE NULL
  END;
$$;
REVOKE ALL ON FUNCTION app.removal_approver_problem(UUID, UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.removal_approver_problem(UUID, UUID, UUID) TO service_role;

-- Usulan yang sudah disetujui cukup tidak kedaluwarsa (masa tunggu ketua).
CREATE OR REPLACE FUNCTION app.expire_committee_removals(p_complex_id UUID)
RETURNS VOID
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
  UPDATE public.committee_removal_requests
  SET status = 'expired', updated_at = NOW()
  WHERE complex_id = p_complex_id
    AND status = 'pending'
    AND effective_at IS NULL
    AND expires_at < NOW();
$$;
REVOKE ALL ON FUNCTION app.expire_committee_removals(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.expire_committee_removals(UUID) TO service_role;

-- Jalankan pemberhentian: akhiri jabatan dan kabari.
CREATE OR REPLACE FUNCTION app.finish_committee_removal(p_request_id UUID, p_decided_by UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req public.committee_removal_requests%ROWTYPE;
  v_target_name TEXT;
BEGIN
  SELECT * INTO v_req FROM public.committee_removal_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN;
  END IF;
  SELECT full_name INTO v_target_name FROM public.users WHERE id = v_req.target_user_id;

  PERFORM app.end_committee_terms(v_req.complex_id, v_req.target_user_id);

  UPDATE public.committee_removal_requests
  SET status = 'approved', decided_by = p_decided_by, decided_at = NOW(), updated_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, v_req.target_user_id, 'umum',
    'Anda tidak lagi menjadi pengurus',
    'Pengurus komplek menyetujui pemberhentian Anda. Akun Anda tetap bisa dipakai sebagai warga.',
    jsonb_build_object('type', 'committee_removed', 'request_id', v_req.id)
  );
  PERFORM app.notify_committee(
    v_req.complex_id, ARRAY[v_req.target_user_id],
    'Pengurus diberhentikan',
    COALESCE(v_target_name, 'Seorang pengurus') || ' tidak lagi menjadi pengurus.',
    jsonb_build_object('type', 'committee_removal_approved', 'request_id', v_req.id)
  );
  IF v_req.target_is_ketua THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_req.complex_id, 'all_warga', 'umum',
      'Ketua komplek diberhentikan',
      COALESCE(v_target_name, 'Ketua') || ' tidak lagi menjadi ketua komplek.',
      jsonb_build_object('type', 'committee_removal_approved', 'request_id', v_req.id)
    );
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.finish_committee_removal(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.finish_committee_removal(UUID, UUID) TO service_role;

-- Pemberhentian ketua yang masa tunggunya sudah habis.
CREATE OR REPLACE FUNCTION app.apply_due_committee_removals(p_complex_id UUID DEFAULT NULL)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_req RECORD;
  v_count INTEGER := 0;
BEGIN
  FOR v_req IN
    SELECT r.id,
           (SELECT a.approver_user_id FROM public.committee_removal_approvals a
            WHERE a.request_id = r.id ORDER BY a.approved_at DESC LIMIT 1) AS last_approver
    FROM public.committee_removal_requests r
    WHERE r.status = 'pending'
      AND r.effective_at IS NOT NULL
      AND r.effective_at <= NOW()
      AND (p_complex_id IS NULL OR r.complex_id = p_complex_id)
  LOOP
    PERFORM app.finish_committee_removal(v_req.id, v_req.last_approver);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION app.apply_due_committee_removals(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.apply_due_committee_removals(UUID) TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-committee-removals',
      '*/15 * * * *',
      $cron$SELECT app.apply_due_committee_removals();$cron$
    );
  ELSE
    RAISE WARNING 'AB-21: pg_cron tidak ada; jadwalkan app.apply_due_committee_removals() tiap 15 menit.';
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- RPC
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_committee_removal(p_target_user_id UUID, p_reason TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_reason TEXT := btrim(COALESCE(p_reason, ''));
  v_target_name TEXT;
  v_is_ketua BOOLEAN;
  v_others INTEGER;
  v_required INTEGER := 1;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa mengusulkan pemberhentian pengurus.';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_user_id THEN
    RAISE EXCEPTION 'USE_RESIGN' USING HINT = 'Untuk berhenti sendiri, pilih "Mundur dari pengurus".';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 300 THEN
    RAISE EXCEPTION 'INVALID_REASON' USING HINT = 'Tulis alasan 5 sampai 300 huruf.';
  END IF;

  SELECT u.full_name INTO v_target_name
  FROM public.users u
  WHERE u.id = p_target_user_id
    AND EXISTS (
      SELECT 1 FROM public.committee_terms ct
      WHERE ct.complex_id = v_complex_id
        AND ct.user_id = u.id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    );
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_COMMITTEE' USING HINT = 'Orang ini bukan pengurus aktif di komplek ini.';
  END IF;

  PERFORM app.expire_committee_removals(v_complex_id);

  IF EXISTS (
    SELECT 1 FROM public.committee_removal_requests
    WHERE complex_id = v_complex_id AND target_user_id = p_target_user_id AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'REMOVAL_PENDING' USING HINT = 'Sudah ada usulan pemberhentian untuk pengurus ini.';
  END IF;

  -- AB-21: ketua butuh 2 penyetuju, atau semua pengurus lain bila hanya ada satu.
  v_is_ketua := app.is_ketua_member(v_complex_id, p_target_user_id);
  IF v_is_ketua THEN
    SELECT count(DISTINCT ct.user_id) INTO v_others
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
    WHERE ct.complex_id = v_complex_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code = ANY(app.executive_role_codes(v_complex_id))
      AND ct.user_id NOT IN (v_user_id, p_target_user_id);
    v_required := GREATEST(1, LEAST(2, v_others));
  END IF;

  INSERT INTO public.committee_removal_requests (
    complex_id, target_user_id, requested_by, reason, approvals_required, target_is_ketua
  )
  VALUES (v_complex_id, p_target_user_id, v_user_id, v_reason, v_required, v_is_ketua)
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus', 'Usul berhentikan ' || v_target_name, 'committee_removal_requests', v_id, v_reason
  );

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id, p_target_user_id],
    'Usulan memberhentikan pengurus',
    'Ada usulan memberhentikan ' || v_target_name || '. Butuh persetujuan '
      || v_required || ' pengurus lain dalam 7 hari.',
    jsonb_build_object('type', 'committee_removal_requested', 'request_id', v_id)
  );
  -- AB-21: yang diusulkan juga diberi tahu sejak awal.
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id, p_target_user_id, 'umum',
    'Ada usulan memberhentikan Anda',
    'Pengurus lain mengusulkan Anda berhenti dari pengurus. Lihat alasannya di menu Akses pengurus.',
    jsonb_build_object('type', 'committee_removal_requested', 'request_id', v_id)
  );
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_committee_removal(p_request_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req public.committee_removal_requests%ROWTYPE;
  v_target_name TEXT;
  v_problem TEXT;
  v_count INTEGER;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa menyetujui pemberhentian.';
  END IF;

  SELECT * INTO v_req
  FROM public.committee_removal_requests
  WHERE id = p_request_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Usulan tidak ditemukan.';
  END IF;
  IF v_req.status = 'pending' AND v_req.effective_at IS NULL AND v_req.expires_at < NOW() THEN
    UPDATE public.committee_removal_requests
    SET status = 'expired', updated_at = NOW()
    WHERE id = v_req.id;
    RAISE EXCEPTION 'REQUEST_EXPIRED' USING HINT = 'Usulan sudah lewat 7 hari. Buat usulan baru kalau masih perlu.';
  END IF;
  IF v_req.status <> 'pending' OR v_req.effective_at IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Usulan ini sudah diputuskan.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SAME_OFFICER' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengusulkan.';
  END IF;
  IF v_req.target_user_id = v_user_id THEN
    RAISE EXCEPTION 'TARGET_CANNOT_DECIDE' USING HINT = 'Pengurus yang diusulkan tidak bisa menyetujui usulannya sendiri.';
  END IF;

  v_problem := app.removal_approver_problem(v_complex_id, v_user_id, v_req.requested_by);
  IF v_problem = 'TOO_NEW' THEN
    RAISE EXCEPTION 'APPROVER_TOO_NEW'
      USING HINT = 'Persetujuan pemberhentian hanya dari pengurus yang sudah menjabat minimal 30 hari.';
  ELSIF v_problem = 'INVITED_BY_PROPOSER' THEN
    RAISE EXCEPTION 'INVITED_BY_PROPOSER'
      USING HINT = 'Anda diundang oleh pengusul dalam 30 hari terakhir, jadi persetujuan harus dari pengurus lain.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.committee_removal_approvals
    WHERE request_id = v_req.id AND approver_user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'ALREADY_APPROVED' USING HINT = 'Anda sudah menyetujui usulan ini.';
  END IF;

  INSERT INTO public.committee_removal_approvals (request_id, approver_user_id)
  VALUES (v_req.id, v_user_id);
  SELECT count(*) INTO v_count FROM public.committee_removal_approvals WHERE request_id = v_req.id;

  SELECT full_name INTO v_target_name FROM public.users WHERE id = v_req.target_user_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus', 'Setujui berhentikan ' || COALESCE(v_target_name, 'pengurus'),
    'committee_removal_requests', v_req.id, v_req.reason
  );

  IF v_count < v_req.approvals_required THEN
    UPDATE public.committee_removal_requests SET updated_at = NOW() WHERE id = v_req.id;
    RETURN;
  END IF;

  IF v_req.target_is_ketua THEN
    -- Masa tunggu 48 jam; semua warga dan ketua diberi tahu.
    UPDATE public.committee_removal_requests
    SET effective_at = NOW() + INTERVAL '48 hours', updated_at = NOW()
    WHERE id = v_req.id;
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_complex_id, 'all_warga', 'umum',
      'Usulan pergantian ketua',
      'Pengurus menyetujui usulan memberhentikan ' || COALESCE(v_target_name, 'ketua')
        || ' sebagai ketua. Berlaku 48 jam lagi kecuali dibatalkan.',
      jsonb_build_object('type', 'committee_removal_scheduled', 'request_id', v_req.id)
    );
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_complex_id, v_req.target_user_id, 'umum',
      'Pemberhentian Anda berlaku 48 jam lagi',
      'Pengurus menyetujui usulan memberhentikan Anda. Anda bisa membatalkannya dengan alasan di menu Akses pengurus.',
      jsonb_build_object('type', 'committee_removal_scheduled', 'request_id', v_req.id)
    );
    RETURN;
  END IF;

  PERFORM app.finish_committee_removal(v_req.id, v_user_id);
END;
$$;

DROP FUNCTION IF EXISTS public.cancel_committee_removal(UUID);
CREATE OR REPLACE FUNCTION public.cancel_committee_removal(p_request_id UUID, p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req public.committee_removal_requests%ROWTYPE;
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_req
  FROM public.committee_removal_requests
  WHERE id = p_request_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Usulan tidak ditemukan.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Usulan ini sudah diputuskan.';
  END IF;

  IF v_req.target_user_id = v_user_id THEN
    -- AB-21: ketua boleh membatalkan pemberhentiannya selama masa tunggu, dengan alasan.
    IF NOT (v_req.target_is_ketua AND v_req.effective_at IS NOT NULL AND v_req.effective_at > NOW()) THEN
      RAISE EXCEPTION 'TARGET_CANNOT_DECIDE' USING HINT = 'Usulan ini harus diputuskan pengurus lain.';
    END IF;
    IF v_reason IS NULL OR char_length(v_reason) < 5 OR char_length(v_reason) > 300 THEN
      RAISE EXCEPTION 'INVALID_REASON' USING HINT = 'Tulis alasan 5 sampai 300 huruf.';
    END IF;
  ELSIF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa membatalkan usulan.';
  END IF;

  UPDATE public.committee_removal_requests
  SET status = 'cancelled', decided_by = v_user_id, decided_at = NOW(), updated_at = NOW(),
      cancel_reason = left(v_reason, 300)
  WHERE id = v_req.id;

  SELECT full_name INTO v_name FROM public.users WHERE id = v_user_id;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, COALESCE(v_name, 'Pengurus'),
    'pengurus', 'Batalkan usulan pemberhentian', 'committee_removal_requests', v_req.id, v_reason
  );

  IF v_req.target_user_id = v_user_id THEN
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id],
      'Ketua membatalkan pemberhentiannya',
      COALESCE(v_name, 'Ketua') || ' membatalkan usulan pemberhentiannya. Alasan: ' || left(v_reason, 300),
      jsonb_build_object('type', 'committee_removal_cancelled', 'request_id', v_req.id)
    );
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_complex_id, 'all_warga', 'umum',
      'Pergantian ketua dibatalkan',
      COALESCE(v_name, 'Ketua') || ' membatalkan usulan pemberhentiannya. Alasan: ' || left(v_reason, 300),
      jsonb_build_object('type', 'committee_removal_cancelled', 'request_id', v_req.id)
    );
  ELSIF v_req.effective_at IS NOT NULL THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
    VALUES (
      v_complex_id, 'all_warga', 'umum',
      'Pergantian ketua dibatalkan',
      'Usulan memberhentikan ketua dibatalkan oleh pengurus.',
      jsonb_build_object('type', 'committee_removal_cancelled', 'request_id', v_req.id)
    );
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.list_committee_removal_requests()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  PERFORM app.expire_committee_removals(v_complex_id);
  PERFORM app.apply_due_committee_removals(v_complex_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', r.id,
      'target_user_id', r.target_user_id,
      'target_name', tu.full_name,
      'requested_by', r.requested_by,
      'requested_by_name', ru.full_name,
      'reason', r.reason,
      'created_at', r.created_at,
      'expires_at', r.expires_at,
      'target_is_ketua', r.target_is_ketua,
      'approvals_required', r.approvals_required,
      'approvals_count', (SELECT count(*) FROM public.committee_removal_approvals a WHERE a.request_id = r.id),
      'approved_by_me', EXISTS (
        SELECT 1 FROM public.committee_removal_approvals a
        WHERE a.request_id = r.id AND a.approver_user_id = v_user_id
      ),
      'effective_at', r.effective_at
    ) ORDER BY r.created_at)
    FROM public.committee_removal_requests r
    JOIN public.users tu ON tu.id = r.target_user_id
    JOIN public.users ru ON ru.id = r.requested_by
    WHERE r.complex_id = v_complex_id AND r.status = 'pending'
  ), '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.request_committee_removal(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_committee_removal(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_committee_removal(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_committee_removal_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_committee_removal(UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.approve_committee_removal(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cancel_committee_removal(UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_committee_removal_requests() TO authenticated, service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0105', 'AB-21: penyetuju pemberhentian minimal 30 hari menjabat, ketua butuh 2 penyetuju dan masa tunggu 48 jam')
ON CONFLICT (version) DO NOTHING;
