-- Migration 0046: Gate operations (guest visits, packages, guard logbook),
-- paper patrol fallback, and house watch checks (T33 + T05).

CREATE TABLE IF NOT EXISTS public.house_watch_checks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES public.houses(id) ON DELETE CASCADE,
  guard_id UUID REFERENCES public.guards(id),
  note TEXT NOT NULL DEFAULT '',
  photo_url TEXT,
  checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.guard_logbook
  ALTER COLUMN assignment_id DROP NOT NULL,
  ALTER COLUMN guard_id DROP NOT NULL;

ALTER TABLE public.house_watch_checks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_house_watch_checks_read ON public.house_watch_checks;
CREATE POLICY rls_house_watch_checks_read ON public.house_watch_checks
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    app.is_guard_session(complex_id)
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watch_checks.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
  )
);

CREATE OR REPLACE FUNCTION public.allow_guest_visit(p_visit_id UUID)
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
  UPDATE public.guest_visits
  SET status = 'allowed'
  WHERE id = p_visit_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.allow_guest_visit(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.allow_guest_visit(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_package_picked_up(
  p_package_id UUID,
  p_picker_name TEXT
)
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
  UPDATE public.packages
  SET status = 'picked_up',
      picked_up_by_name = left(btrim(COALESCE(p_picker_name, '')), 60),
      picked_up_at = NOW()
  WHERE id = p_package_id AND complex_id = v_complex_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_package_picked_up(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_package_picked_up(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_logbook_entry(
  p_guard_id UUID DEFAULT NULL,
  p_notes TEXT DEFAULT '',
  p_inventory_summary TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  INSERT INTO public.guard_logbook (
    complex_id, guard_id, entry_type, notes, inventory_snapshot
  )
  VALUES (
    v_complex_id, p_guard_id, 'handover',
    left(btrim(COALESCE(p_notes, '')), 500),
    jsonb_build_object('inventory', left(btrim(COALESCE(p_inventory_summary, '')), 300))
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.create_logbook_entry(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_logbook_entry(UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.record_paper_logbook_fallback(
  p_round_id UUID,
  p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_clean TEXT := left(btrim(COALESCE(p_note, '')), 300);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya koordinator keamanan atau ketua yang dapat mencatat buku kertas.';
  END IF;
  IF length(v_clean) < 5 THEN
    RAISE EXCEPTION 'EMPTY_NOTE: Catatan buku patroli kertas minimal 5 karakter.';
  END IF;

  UPDATE public.patrol_rounds
  SET status = 'valid'
  WHERE id = p_round_id AND complex_id = v_complex_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'patrol',
    'Input susulan buku patroli kertas', 'patrol_rounds', p_round_id, to_jsonb(v_clean)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.record_paper_logbook_fallback(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_paper_logbook_fallback(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_entrusted_checked(
  p_house_id UUID,
  p_note TEXT DEFAULT '',
  p_photo_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  INSERT INTO public.house_watch_checks (
    complex_id, house_id, note, photo_url
  )
  VALUES (
    v_complex_id, p_house_id,
    left(btrim(COALESCE(p_note, '')), 300),
    NULLIF(btrim(COALESCE(p_photo_url, '')), '')
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mark_entrusted_checked(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_entrusted_checked(UUID, TEXT, TEXT) TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0046', 'Add gate ops (guest visits, packages, logbook), paper patrol fallback, and house watch checks RPCs (T33 + T05)')
ON CONFLICT (version) DO NOTHING;
