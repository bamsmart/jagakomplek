-- 0096_ab12_lindungi_kontak_warga.sql
-- AB-12: nomor HP dan email warga tidak lagi bisa dibaca langsung dari tabel.
-- Kontak dibaca lewat fungsi yang memeriksa peran:
--   * pengurus: semua warga di komplek
--   * warga: dirinya sendiri, pengurus, dan satpam aktif
--   * satpam / HP Pos: pengurus, satpam aktif, dan penghuni rumah yang sedang
--     membunyikan alarm atau sedang dititipkan
-- Riwayat alarm rumah lain hanya terlihat oleh pengurus dan satpam.

REVOKE SELECT (phone, email) ON public.users FROM authenticated, anon;

CREATE OR REPLACE FUNCTION app.can_see_contact(p_complex_id UUID, p_target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT p_complex_id IS NOT NULL AND p_target_user_id IS NOT NULL AND (
    p_target_user_id = public.current_app_user_id()
    OR app.is_any_committee(p_complex_id)
    -- Pengurus aktif bisa dihubungi semua warga.
    OR EXISTS (
      SELECT 1 FROM public.committee_terms ct
      WHERE ct.complex_id = p_complex_id AND ct.user_id = p_target_user_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
    )
    -- Satpam aktif bisa dihubungi semua warga.
    OR EXISTS (
      SELECT 1 FROM public.guards g
      WHERE g.complex_id = p_complex_id AND g.user_id = p_target_user_id AND g.is_active = TRUE
    )
    -- Satpam: penghuni rumah yang alarmnya aktif atau sedang dititipkan.
    OR (
      app.is_guard_session(p_complex_id)
      AND EXISTS (
        SELECT 1 FROM public.house_members hm
        WHERE hm.complex_id = p_complex_id AND hm.user_id = p_target_user_id AND hm.is_active = TRUE
          AND (
            EXISTS (
              SELECT 1 FROM public.emergency_alerts ea
              WHERE ea.house_id = hm.house_id AND ea.status IN ('sent', 'guard_responding')
            )
            OR EXISTS (
              SELECT 1 FROM public.house_watches hw
              WHERE hw.house_id = hm.house_id AND hw.status = 'active'
                AND CURRENT_DATE BETWEEN hw.start_date AND hw.end_date
            )
          )
      )
    )
  );
$$;
REVOKE ALL ON FUNCTION app.can_see_contact(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- Satu kontak, dengan batas 30 kali per jam dan tercatat di audit.
CREATE OR REPLACE FUNCTION public.get_contact(p_user_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_me UUID := public.current_app_user_id();
  v_target public.users%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Masuk ke komplek dulu.';
  END IF;
  SELECT * INTO v_target FROM public.users WHERE id = p_user_id AND complex_id = v_complex_id;
  IF NOT FOUND OR NOT app.can_see_contact(v_complex_id, p_user_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Kontak ini tidak bisa dilihat dari akun Anda.';
  END IF;
  IF p_user_id IS DISTINCT FROM v_me THEN
    PERFORM app.check_rate_limit('get_contact:' || coalesce(v_me::text, app.current_sub()), 30, INTERVAL '1 hour');
    INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
    VALUES (v_complex_id, v_me, app.session_actor_label(v_complex_id), 'privacy',
            'Lihat kontak ' || coalesce(nullif(trim(v_target.full_name), ''), 'warga'),
            'users', p_user_id);
  END IF;
  RETURN jsonb_build_object(
    'user_id', v_target.id,
    'full_name', v_target.full_name,
    'phone', v_target.phone,
    'email', CASE WHEN p_user_id = v_me OR app.is_any_committee(v_complex_id) THEN v_target.email END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_contact(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_contact(UUID) TO authenticated;

-- Kontak yang boleh dilihat akun ini, untuk mengisi daftar di aplikasi.
-- Hasilnya selalu sama untuk akun yang sama, jadi memanggil berulang tidak
-- membuka data baru. Pengurus dicatat di audit paling banyak sekali per jam.
CREATE OR REPLACE FUNCTION public.list_contacts()
RETURNS TABLE (user_id UUID, phone TEXT, email TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_me UUID := public.current_app_user_id();
  v_committee BOOLEAN;
BEGIN
  IF v_complex_id IS NULL THEN
    RETURN;
  END IF;
  v_committee := app.is_any_committee(v_complex_id);
  IF v_committee AND NOT EXISTS (
    SELECT 1 FROM public.audit_logs a
    WHERE a.complex_id = v_complex_id AND a.actor_user_id = v_me
      AND a.module = 'privacy' AND a.action = 'Muat daftar kontak warga'
      AND a.created_at > NOW() - INTERVAL '1 hour'
  ) THEN
    INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table)
    VALUES (v_complex_id, v_me, app.session_actor_label(v_complex_id), 'privacy',
            'Muat daftar kontak warga', 'users');
  END IF;
  RETURN QUERY
  SELECT u.id, u.phone,
         CASE WHEN v_committee OR u.id = v_me THEN u.email END
  FROM public.users u
  WHERE u.complex_id = v_complex_id
    AND app.can_see_contact(v_complex_id, u.id);
END;
$$;
REVOKE ALL ON FUNCTION public.list_contacts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_contacts() TO authenticated;

-- Riwayat alarm: warga hanya melihat alarm yang sedang aktif dan alarm rumahnya sendiri.
DROP POLICY IF EXISTS rls_emergency_alerts_read ON public.emergency_alerts;
CREATE POLICY rls_emergency_alerts_read ON public.emergency_alerts
FOR SELECT
USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    status IN ('sent', 'guard_responding')
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR triggered_by = (SELECT public.current_app_user_id())
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = emergency_alerts.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);
