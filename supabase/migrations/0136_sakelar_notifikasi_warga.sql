-- 0136: sakelar notifikasi warga benar-benar dipakai server.
--
-- Sebelumnya sakelar "Pengingat iuran" hanya disimpan dan tidak pernah dibaca
-- saat mengirim, dan sakelar "Pengumuman" hanya hidup di layar.

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS announcement_push_enabled BOOLEAN NOT NULL DEFAULT TRUE;

COMMENT ON COLUMN public.users.announcement_push_enabled IS
  'FALSE: pengumuman tetap tampil di aplikasi, tetapi tidak dikirim ke HP.';
COMMENT ON COLUMN public.users.whatsapp_reminder_enabled IS
  'FALSE: pengingat iuran harian tidak dikirim ke HP.';

-- 1. Pengumuman hanya dikirim ke warga yang tidak mematikannya.
CREATE OR REPLACE FUNCTION app.enqueue_announcement_push(p_announcement_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_a public.announcements%ROWTYPE;
BEGIN
  SELECT * INTO v_a FROM public.announcements WHERE id = p_announcement_id;
  IF NOT FOUND OR v_a.is_held THEN
    RETURN;
  END IF;
  -- AB-18: paling banyak 5 pengumuman per hari per komplek yang dikirim
  -- sebagai notifikasi. Selebihnya tetap terbit dan bisa dibaca di aplikasi.
  IF (
    SELECT count(*) FROM public.announcements a
    WHERE a.complex_id = v_a.complex_id
      AND a.id <> v_a.id
      AND NOT a.is_held
      AND a.published_at >= app.wib_day_start(v_a.published_at)
      AND a.published_at < app.wib_day_start(v_a.published_at) + INTERVAL '1 day'
  ) >= 5 THEN
    RETURN;
  END IF;

  INSERT INTO public.notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    v_a.title,
    left(v_a.body, 140),
    jsonb_build_object('type', 'announcement', 'announcement_id', v_a.id)
  FROM public.users u
  WHERE u.complex_id = v_a.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.announcement_push_enabled = TRUE
    AND u.id <> coalesce(v_a.published_by, '00000000-0000-0000-0000-000000000000'::uuid);
END;
$function$;

-- 2. Pengingat iuran harian menghormati pilihan warga.
CREATE OR REPLACE FUNCTION public.job_daily_unpaid_noon_reminder(p_target_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_today_wib DATE := COALESCE(p_target_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_billing_month DATE := date_trunc('month', v_today_wib)::date;
  v_notified INTEGER := 0;
BEGIN
  WITH unpaid_houses AS (
    SELECT
      b.complex_id,
      b.house_id,
      h.block,
      h.number,
      SUM(GREATEST(b.amount_idr - COALESCE(b.paid_amount_idr, 0), 0)) AS total_unpaid_idr,
      COUNT(DISTINCT b.billing_month) AS unpaid_month_count
    FROM bills b
    JOIN houses h ON h.id = b.house_id
    WHERE b.status = 'unpaid'
      AND b.billing_month <= v_billing_month
      AND h.status IN ('occupied', 'rented')
    GROUP BY b.complex_id, b.house_id, h.block, h.number
    HAVING SUM(GREATEST(b.amount_idr - COALESCE(b.paid_amount_idr, 0), 0)) > 0
  ),
  recipients AS (
    SELECT DISTINCT
      uh.complex_id,
      uh.house_id,
      hm.user_id,
      uh.block || '-' || uh.number AS house_label,
      uh.total_unpaid_idr,
      uh.unpaid_month_count
    FROM unpaid_houses uh
    JOIN house_members hm
      ON hm.house_id = uh.house_id
     AND hm.complex_id = uh.complex_id
     AND hm.is_active = TRUE
    JOIN users u
      ON u.id = hm.user_id
     AND u.whatsapp_reminder_enabled = TRUE
    WHERE NOT EXISTS (
      SELECT 1
      FROM notification_outbox nox
      WHERE nox.recipient_user_id = hm.user_id
        AND nox.complex_id = uh.complex_id
        AND nox.payload->>'type' = 'bill_daily_noon_reminder'
        AND nox.payload->>'reminder_date' = v_today_wib::text
    )
  ),
  inserted AS (
    INSERT INTO notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload
    )
    SELECT
      r.complex_id,
      r.user_id,
      'iuran',
      format('Pengingat Iuran · Rumah %s', r.house_label),
      format(
        'Halo warga Rumah %s, tagihan iuran sebesar Rp%s (%s bulan) belum tercatat lunas. Ketuk untuk bayar atau kirim bukti transfer.',
        r.house_label,
        trim(to_char(r.total_unpaid_idr, 'FM999,999,999,990')),
        r.unpaid_month_count
      ),
      jsonb_build_object(
        'type', 'bill_daily_noon_reminder',
        'reminder_date', v_today_wib::text,
        'billing_month', v_billing_month::text,
        'house_id', r.house_id,
        'total_unpaid_idr', r.total_unpaid_idr
      )
    FROM recipients r
    RETURNING 1
  )
  SELECT count(*) INTO v_notified FROM inserted;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'daily_unpaid_noon_reminder',
    'success',
    jsonb_build_object(
      'reminder_date_wib', v_today_wib::text,
      'billing_month', v_billing_month::text,
      'notified_recipients', v_notified
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'reminder_date_wib', v_today_wib::text,
    'billing_month', v_billing_month::text,
    'notified_recipients', v_notified
  );
END;
$function$;

-- 3. Profil sesi membawa pilihan pengumuman.
CREATE OR REPLACE FUNCTION public.get_my_session_profile()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_sub TEXT := app.current_sub();
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_reg_complex_id UUID;
  v_reg_user_id UUID;
  v_complex RECORD;
  v_user RECORD;
  v_pos RECORD;
  v_reg RECORD;
  v_house_ids JSONB := '[]'::jsonb;
  v_committee_roles JSONB := '[]'::jsonb;
  v_guard_id UUID;
  v_is_pos BOOLEAN := FALSE;
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN' USING HINT = 'Sesi login tidak ditemukan.';
  END IF;

  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  SELECT NULL::uuid AS id, NULL::text AS full_name, NULL::text AS phone,
         NULL::text AS email, NULL::text AS primary_role,
         NULL::boolean AS is_approved, NULL::boolean AS whatsapp_reminder_enabled,
         NULL::boolean AS announcement_push_enabled
  INTO v_user;

  SELECT NULL::uuid AS id, NULL::uuid AS complex_id, NULL::text AS status,
         NULL::text AS proposed_block, NULL::text AS proposed_number,
         NULL::text AS member_type, NULL::text AS house_status,
         NULL::text AS rejection_note, NULL::boolean AS owner_conflict,
         NULL::text AS complex_name, NULL::text AS join_code
  INTO v_reg;

  IF v_complex_id IS NULL THEN
    v_reg_complex_id := app.current_registration_complex_id();
    v_reg_user_id := app.current_identity_user_id(v_reg_complex_id);
    IF v_reg_user_id IS NOT NULL THEN
      SELECT id, full_name, phone, email, primary_role, is_approved,
           whatsapp_reminder_enabled, announcement_push_enabled
      INTO v_user
      FROM public.users
      WHERE id = v_reg_user_id;

      SELECT rr.id, rr.complex_id, rr.status, rr.proposed_block, rr.proposed_number,
             rr.member_type, rr.house_status, rr.rejection_note, rr.owner_conflict,
             c.name AS complex_name, c.join_code
      INTO v_reg
      FROM public.registration_requests rr
      JOIN public.complexes c ON c.id = rr.complex_id
      WHERE rr.user_id = v_reg_user_id
        AND rr.status IN ('pending', 'rejected')
      ORDER BY CASE rr.status WHEN 'pending' THEN 0 ELSE 1 END, rr.created_at DESC
      LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
      'has_active_complex', FALSE,
      'is_pos_device', FALSE,
      'registration_status', COALESCE(v_reg.status, 'none'),
      'registration_request_id', v_reg.id,
      'registration_complex_id', v_reg.complex_id,
      'registration_complex_name', v_reg.complex_name,
      'registration_join_code', COALESCE(v_reg.join_code, ''),
      'registration_block', v_reg.proposed_block,
      'registration_number', v_reg.proposed_number,
      'registration_member_type', v_reg.member_type,
      'registration_house_status', v_reg.house_status,
      'registration_rejection_note', v_reg.rejection_note,
      'registration_owner_conflict', COALESCE(v_reg.owner_conflict, FALSE),
      'full_name', COALESCE(v_user.full_name, 'Warga'),
      'phone', COALESCE(v_user.phone, ''),
      'email', v_user.email
    );
  END IF;

  SELECT id, name, join_code, is_setup_locked
  INTO v_complex
  FROM public.complexes
  WHERE id = v_complex_id;

  SELECT id, label
  INTO v_pos
  FROM public.pos_devices
  WHERE firebase_anon_sub = v_sub
    AND complex_id = v_complex_id
    AND is_active = TRUE
  LIMIT 1;

  IF FOUND THEN
    v_is_pos := TRUE;
  END IF;

  IF v_user_id IS NOT NULL THEN
    SELECT id, full_name, phone, email, primary_role, is_approved,
           whatsapp_reminder_enabled, announcement_push_enabled
    INTO v_user
    FROM public.users
    WHERE id = v_user_id
      AND complex_id = v_complex_id
      AND is_active = TRUE;

    SELECT COALESCE(jsonb_agg(hm.house_id ORDER BY hm.created_at), '[]'::jsonb)
    INTO v_house_ids
    FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.user_id = v_user_id
      AND hm.is_active = TRUE
      AND hm.house_id IS NOT NULL;

    SELECT COALESCE(jsonb_agg(DISTINCT cr.code), '[]'::jsonb)
    INTO v_committee_roles
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_complex_id
      AND ct.user_id = v_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

    SELECT g.id
    INTO v_guard_id
    FROM public.guards g
    WHERE g.complex_id = v_complex_id
      AND g.user_id = v_user_id
      AND g.is_active = TRUE
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'has_active_complex', TRUE,
    'complex_id', v_complex.id,
    'complex_name', v_complex.name,
    'join_code', COALESCE(v_complex.join_code, ''),
    'is_setup_locked', COALESCE(v_complex.is_setup_locked, FALSE),
    'is_pos_device', v_is_pos,
    'pos_label', v_pos.label,
    'user_id', v_user.id,
    'full_name', COALESCE(v_user.full_name, v_pos.label, 'Warga'),
    'phone', COALESCE(v_user.phone, ''),
    'email', v_user.email,
    'primary_role', COALESCE(v_user.primary_role, CASE WHEN v_is_pos THEN 'satpam' ELSE 'warga' END),
    'is_approved', COALESCE(v_user.is_approved, v_is_pos),
    'registration_status', CASE
      WHEN v_is_pos OR COALESCE(v_user.is_approved, FALSE) THEN 'approved'
      ELSE 'pending'
    END,
    'whatsapp_reminder_enabled', COALESCE(v_user.whatsapp_reminder_enabled, TRUE),
    'announcement_push_enabled', COALESCE(v_user.announcement_push_enabled, TRUE),
    'house_ids', v_house_ids,
    'committee_roles', v_committee_roles,
    'guard_id', v_guard_id
  );
END;
$function$;

-- 4. Simpan pilihan pengumuman milik sendiri.
CREATE OR REPLACE FUNCTION public.set_announcement_push(p_enabled BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  UPDATE public.users
  SET announcement_push_enabled = COALESCE(p_enabled, TRUE)
  WHERE id = v_user_id AND complex_id = v_complex_id;
END;
$function$;

REVOKE ALL ON FUNCTION app.enqueue_announcement_push(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.job_daily_unpaid_noon_reminder(DATE) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_my_session_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_session_profile() TO authenticated;
REVOKE ALL ON FUNCTION public.set_announcement_push(BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_announcement_push(BOOLEAN) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0136', 'Sakelar notifikasi pengumuman dan pengingat iuran dipakai server')
ON CONFLICT (version) DO NOTHING;
