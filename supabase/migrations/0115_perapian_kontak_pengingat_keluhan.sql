-- 0115_perapian_kontak_pengingat_keluhan.sql
-- Perapian kecil:
--   * app.can_see_contact: tanggal dihitung di WIB, bukan UTC. Sebelumnya
--     pada hari pertama titip rumah satpam belum bisa melihat kontak pemilik
--     sampai pukul 07.00 WIB, dan setelah titipan selesai masih bisa melihat
--     sampai pukul 07.00 WIB. Sama untuk tanggal akhir jabatan pengurus.
--   * job_daily_unpaid_noon_reminder: nominal tunggakan di pengingat siang
--     dikurangi bagian yang sudah dibayar (dulu memakai nominal penuh).
--   * resolve_complaint: keluhan yang sudah ditolak tidak bisa diubah jadi
--     selesai, dan kiriman ulang dari antrean offline untuk keluhan yang sudah
--     selesai dianggap berhasil (dulu gagal 8x lalu masuk daftar gagal).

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
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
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
                AND (NOW() AT TIME ZONE 'Asia/Jakarta')::date BETWEEN hw.start_date AND hw.end_date
            )
          )
      )
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.job_daily_unpaid_noon_reminder(
  p_target_date DATE DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
$$;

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
  v_notify_id UUID;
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
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  -- Kiriman ulang dari antrean offline untuk keluhan yang sudah selesai:
  -- anggap berhasil tanpa mengubah apa pun.
  IF v_old_status = 'resolved' THEN
    RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'resolved',
                              'already_resolved', TRUE);
  END IF;
  IF v_old_status NOT IN ('received', 'in_progress') THEN
    RAISE EXCEPTION 'ALREADY_CLOSED'
      USING HINT = 'Keluhan ini sudah ditutup. Buka lagi keluhannya bila masih perlu ditangani.';
  END IF;
  -- AB-15: pelapor keluhan anonim disimpan terpisah; hanya dipakai untuk notifikasi.
  v_notify_id := app.complaint_reporter_id(p_complaint_id);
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
  IF v_notify_id IS NOT NULL AND v_notify_id IS DISTINCT FROM v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_notify_id,
      'Keluhan ditandai selesai',
      format('Keluhan Anda ditandai selesai oleh %s. Bila belum beres, buka lagi dari halaman keluhan.',
             app.session_actor_label(v_complex_id)),
      jsonb_build_object('type', 'complaint_resolved', 'complaint_id', p_complaint_id)
    );
  END IF;
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'resolved', 'after_photo_url', btrim(p_after_photo_url));
END;
$function$;

REVOKE ALL ON FUNCTION app.can_see_contact(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0115', 'Perapian: tanggal kontak satpam di WIB, nominal pengingat siang, tutup keluhan yang sudah ditolak')
ON CONFLICT (version) DO NOTHING;
