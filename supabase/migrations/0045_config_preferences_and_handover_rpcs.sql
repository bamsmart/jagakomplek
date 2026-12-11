-- Migration 0045: Complex config, feature flags, handover, notification preferences,
-- announcement reads, schedule acknowledgement, and app feedback RPCs (T32).

CREATE TABLE IF NOT EXISTS public.committee_handovers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  from_user_id UUID NOT NULL REFERENCES public.users(id),
  to_user_id UUID REFERENCES public.users(id),
  to_officer_name TEXT NOT NULL,
  position_label TEXT NOT NULL,
  verified_balance_idr BIGINT NOT NULL DEFAULT 0,
  variance_note TEXT,
  incoming_confirmed BOOLEAN NOT NULL DEFAULT FALSE,
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.announcement_reads (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  announcement_id UUID NOT NULL REFERENCES public.announcements(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  read_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (announcement_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.app_feedback (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.users(id),
  rating INTEGER CHECK (rating BETWEEN 1 AND 5),
  category TEXT NOT NULL DEFAULT 'saran',
  message TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.committee_handovers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcement_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_feedback ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_committee_handovers_read ON public.committee_handovers;
CREATE POLICY rls_committee_handovers_read ON public.committee_handovers
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'sekretaris', 'koordinator_keamanan', 'pemeriksa_kas'])
);

DROP POLICY IF EXISTS rls_announcement_reads_read ON public.announcement_reads;
CREATE POLICY rls_announcement_reads_read ON public.announcement_reads
FOR SELECT USING (complex_id = current_user_complex_id());

DROP POLICY IF EXISTS rls_app_feedback_read ON public.app_feedback;
CREATE POLICY rls_app_feedback_read ON public.app_feedback
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    user_id = current_app_user_id()
    OR has_committee_role(complex_id, ARRAY['ketua', 'sekretaris'])
  )
);

CREATE OR REPLACE FUNCTION public.update_complex_config(p_entries JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_key TEXT;
  v_val JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengubah pengaturan komplek.';
  END IF;

  FOR v_key, v_val IN SELECT key, value FROM jsonb_each(COALESCE(p_entries, '{}'::jsonb))
  LOOP
    INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
    VALUES (v_complex_id, v_key, v_val, v_user_id)
    ON CONFLICT (complex_id, config_key)
    DO UPDATE SET config_value = EXCLUDED.config_value, updated_by = v_user_id, updated_at = NOW();
  END LOOP;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'config',
    'Perbarui pengaturan komplek', 'configurations', p_entries
  );
END;
$$;
REVOKE ALL ON FUNCTION public.update_complex_config(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_complex_config(JSONB) TO authenticated;

CREATE OR REPLACE FUNCTION public.lock_initial_setup()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengunci setup awal.';
  END IF;

  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'initial_setup_locked', 'true'::jsonb, v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = 'true'::jsonb, updated_by = v_user_id, updated_at = NOW();
END;
$$;
REVOKE ALL ON FUNCTION public.lock_initial_setup() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lock_initial_setup() TO authenticated;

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
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat memulai serah terima.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.committee_handovers
    WHERE complex_id = v_complex_id AND completed_at IS NULL
  ) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS: Masih ada serah terima yang belum selesai.';
  END IF;

  INSERT INTO public.committee_handovers (
    complex_id, from_user_id, to_user_id, to_officer_name,
    position_label, verified_balance_idr, variance_note
  )
  VALUES (
    v_complex_id, v_user_id, p_to_user_id, left(btrim(p_to_officer_name), 60),
    left(btrim(p_position_label), 60), COALESCE(p_verified_balance_idr, 0),
    NULLIF(btrim(COALESCE(p_variance_note, '')), '')
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.initiate_committee_handover(TEXT, TEXT, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.initiate_committee_handover(TEXT, TEXT, BIGINT, TEXT, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.complete_committee_handover(p_handover_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menyelesaikan serah terima.';
  END IF;

  UPDATE public.committee_handovers
  SET incoming_confirmed = TRUE,
      completed_at = NOW()
  WHERE id = p_handover_id
    AND complex_id = v_complex_id
    AND completed_at IS NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.complete_committee_handover(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_committee_handover(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_notification_preferences(p_whatsapp_reminder BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  UPDATE public.users
  SET whatsapp_reminder_enabled = p_whatsapp_reminder
  WHERE id = v_user_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.update_notification_preferences(BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_notification_preferences(BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_announcement_read(p_announcement_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  INSERT INTO public.announcement_reads (complex_id, announcement_id, user_id)
  VALUES (v_complex_id, p_announcement_id, v_user_id)
  ON CONFLICT (announcement_id, user_id) DO NOTHING;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_announcement_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_announcement_read(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.acknowledge_schedule_change(p_assignment_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  UPDATE public.shift_assignments
  SET acknowledged_at = NOW(),
      updated_at = NOW()
  WHERE id = p_assignment_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.acknowledge_schedule_change(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acknowledge_schedule_change(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_app_feedback(
  p_rating INTEGER,
  p_category TEXT,
  p_message TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  INSERT INTO public.app_feedback (complex_id, user_id, rating, category, message)
  VALUES (
    v_complex_id, v_user_id, p_rating,
    left(btrim(COALESCE(p_category, 'saran')), 40),
    left(btrim(COALESCE(p_message, '')), 1000)
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_app_feedback(INTEGER, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_app_feedback(INTEGER, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0045', 'Add complex config, feature flags, handover, notification prefs, announcement reads, schedule ack, and feedback RPCs (T32)')
ON CONFLICT (version) DO NOTHING;
