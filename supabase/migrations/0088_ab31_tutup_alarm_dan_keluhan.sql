-- AB-31: alarm darurat dan keluhan hanya bisa ditutup oleh yang berhak.
-- Alarm:
--   * Pelapor dan pengurus boleh menutup dengan status apa pun.
--   * Satpam (HP Pos atau akun pribadi) hanya boleh menandai "selesai ditangani", dan hanya
--     saat sedang masuk shift di sesi itu. "Salah tekan" hanya oleh pelapor atau pengurus.
--   * Setiap penutupan oleh orang selain pelapor memberi tahu pelapor dan pengurus, supaya
--     pelapor bisa menekan tombol darurat lagi bila belum aman.
-- Keluhan:
--   * Pengurus boleh menutup semua keluhan.
--   * Satpam hanya keluhan yang ditugaskan kepadanya (dari HP Pos: satpam itu sedang masuk
--     shift di HP Pos tersebut). Keluhan kategori keamanan hanya ditutup pengurus.
--   * Pelapor selalu diberi tahu dan bisa membuka ulang.

-- Nama yang ditampilkan untuk sesi saat ini (akun pribadi atau satpam di HP Pos).
CREATE OR REPLACE FUNCTION app.session_actor_label(p_complex_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (SELECT u.full_name FROM users u
     WHERE u.auth_uid = app.current_sub() AND u.complex_id = p_complex_id AND u.is_active = TRUE
     LIMIT 1),
    (SELECT string_agg(DISTINCT gu.full_name, ', ') || ' (HP Pos ' || max(pd.label) || ')'
     FROM attendance a
     JOIN guards g ON g.id = a.guard_id
     JOIN users gu ON gu.id = g.user_id
     LEFT JOIN pos_devices pd ON pd.firebase_anon_sub = a.session_sub AND pd.complex_id = a.complex_id
     WHERE a.complex_id = p_complex_id
       AND a.session_sub = app.current_sub()
       AND a.logout_at IS NULL
       AND a.login_at > NOW() - INTERVAL '16 hours'),
    (SELECT 'HP Pos ' || pd.label FROM pos_devices pd
     WHERE pd.complex_id = p_complex_id AND pd.firebase_anon_sub = app.current_sub()
     LIMIT 1),
    'Petugas'
  );
$$;

REVOKE ALL ON FUNCTION app.session_actor_label(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.resolve_emergency_alert(p_alert_id uuid, p_status text, p_resolution_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_alert RECORD;
  v_status TEXT := lower(trim(COALESCE(p_status, '')));
  v_is_reporter BOOLEAN;
  v_is_committee BOOLEAN;
  v_result JSONB;
  v_actor TEXT;
  v_house TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT * INTO v_alert FROM emergency_alerts WHERE id = p_alert_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ALERT_NOT_FOUND';
  END IF;

  v_is_reporter := COALESCE(v_alert.triggered_by = v_user_id, FALSE);
  v_is_committee := COALESCE(app.is_executive_committee(v_complex_id), FALSE);

  IF NOT (v_is_reporter OR v_is_committee) THEN
    IF NOT app.is_guard_session(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Alarm hanya bisa ditutup oleh satpam yang bertugas, pengurus komplek, atau pelapornya.';
    END IF;
    IF v_status <> 'resolved' THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Satpam hanya bisa menandai alarm selesai ditangani. Salah tekan dibatalkan oleh pelapor atau pengurus.';
    END IF;
    IF NOT app.is_guard_on_duty(v_complex_id) THEN
      RAISE EXCEPTION 'NO_ACTIVE_SHIFT'
        USING HINT = 'Masuk shift dulu sebelum menutup alarm.';
    END IF;
  END IF;

  v_result := app._resolve_emergency_alert_impl(p_alert_id, p_status, p_resolution_note);

  IF NOT v_is_reporter THEN
    v_actor := app.session_actor_label(v_complex_id);
    SELECT 'Rumah ' || h.block || '-' || h.number INTO v_house FROM houses h WHERE h.id = v_alert.house_id;
    PERFORM app.notify_user(
      v_complex_id, v_alert.triggered_by,
      'Alarm darurat ditutup',
      format('Alarm darurat Anda ditutup oleh %s. Bila belum aman, tekan tombol darurat lagi.', v_actor),
      jsonb_build_object('type', 'emergency_closed', 'alert_id', v_alert.id, 'status', v_status)
    );
    PERFORM app.notify_committee(
      v_complex_id,
      ARRAY_REMOVE(ARRAY[v_user_id, v_alert.triggered_by], NULL),
      'Alarm darurat ditutup',
      format('Alarm darurat %s ditutup oleh %s.', COALESCE(v_house, ''), v_actor),
      jsonb_build_object('type', 'emergency_closed', 'alert_id', v_alert.id, 'status', v_status)
    );
  END IF;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_complaint(p_complaint_id uuid, p_after_photo_url text, p_note text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_assigned_to UUID;
  v_reporter_id UUID;
  v_changed_by UUID;
  v_category TEXT;
  v_is_committee BOOLEAN;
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
  SELECT status, assigned_to, reporter_user_id, category
  INTO v_old_status, v_assigned_to, v_reporter_id, v_category
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  v_is_committee := COALESCE(app.is_executive_committee(v_complex_id), FALSE);
  IF NOT v_is_committee THEN
    -- AB-31: keluhan keamanan (termasuk tentang satpam) hanya ditutup pengurus.
    IF v_category = 'keamanan' THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Keluhan keamanan hanya bisa ditutup pengurus.';
    END IF;
    -- AB-31: satpam hanya menutup keluhan yang ditugaskan kepadanya.
    IF NOT (
      (v_user_id IS NOT NULL AND v_assigned_to = v_user_id)
      OR (
        v_assigned_to IS NOT NULL
        AND app.is_pos_device(v_complex_id)
        AND EXISTS (
          SELECT 1 FROM public.attendance a
          JOIN public.guards g ON g.id = a.guard_id
          WHERE a.complex_id = v_complex_id
            AND g.user_id = v_assigned_to
            AND a.session_sub = app.current_sub()
            AND a.logout_at IS NULL
            AND a.login_at > NOW() - INTERVAL '16 hours'
        )
      )
    ) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Keluhan ini hanya bisa ditutup oleh satpam yang ditugaskan atau pengurus.';
    END IF;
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
  -- AB-31: pelapor selalu diberi tahu dan bisa membuka ulang.
  IF v_reporter_id IS NOT NULL AND v_reporter_id IS DISTINCT FROM v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_reporter_id,
      'Keluhan ditandai selesai',
      format('Keluhan Anda ditandai selesai oleh %s. Bila belum beres, buka lagi dari halaman keluhan.',
             app.session_actor_label(v_complex_id)),
      jsonb_build_object('type', 'complaint_resolved', 'complaint_id', p_complaint_id)
    );
  END IF;
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'resolved', 'after_photo_url', btrim(p_after_photo_url));
END;
$function$;
