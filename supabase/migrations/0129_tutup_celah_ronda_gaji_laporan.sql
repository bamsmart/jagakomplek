-- 0129_tutup_celah_ronda_gaji_laporan.sql
-- Menutup celah yang ditemukan pada audit sebelum rilis:
--   1. Ronde patroli yang fotonya lengkap tidak pernah berubah menjadi sah,
--      sehingga hadir, gaji, dan bonus satpam terhitung nol.
--   2. Sanggahan, laporan bulanan, dan rekonsiliasi tersimpan tetapi tidak
--      bisa dibaca lagi oleh aplikasi (angka dan jawabannya tidak disimpan).
--   3. Izin/tukar shift, absen, gaji, kasbon, pengeluaran, dan analitik yang
--      punya aturan berbeda antara server dan aplikasi.

-- ---------------------------------------------------------------------------
-- A. Pembantu
-- ---------------------------------------------------------------------------

-- Angka dari pengaturan komplek yang disimpan aplikasi (`complex_config`).
CREATE OR REPLACE FUNCTION app.complex_config_int(p_complex_id UUID, p_key TEXT, p_default BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((
    SELECT CASE
      WHEN jsonb_typeof(c.config_value -> p_key) = 'number'
        THEN (c.config_value ->> p_key)::NUMERIC::BIGINT
    END
    FROM public.configurations c
    WHERE c.complex_id = p_complex_id AND c.config_key = 'complex_config'
    LIMIT 1
  ), p_default);
$$;
REVOKE ALL ON FUNCTION app.complex_config_int(UUID, TEXT, BIGINT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.shift_start_at(p_date DATE, p_start INTEGER)
RETURNS TIMESTAMPTZ
LANGUAGE sql
STABLE
SET search_path = public, app
AS $$
  SELECT (p_date::TIMESTAMP + make_interval(hours => p_start)) AT TIME ZONE 'Asia/Jakarta';
$$;
REVOKE ALL ON FUNCTION app.shift_start_at(DATE, INTEGER) FROM PUBLIC, anon, authenticated;

-- Shift malam (22.00-06.00) selesai keesokan harinya.
CREATE OR REPLACE FUNCTION app.shift_end_at(p_date DATE, p_start INTEGER, p_end INTEGER)
RETURNS TIMESTAMPTZ
LANGUAGE sql
STABLE
SET search_path = public, app
AS $$
  SELECT ((CASE WHEN p_end <= p_start THEN p_date + 1 ELSE p_date END)::TIMESTAMP
          + make_interval(hours => p_end)) AT TIME ZONE 'Asia/Jakarta';
$$;
REVOKE ALL ON FUNCTION app.shift_end_at(DATE, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;

-- Jendela ronde satu shift, sama dengan generatePatrolWindows di aplikasi.
CREATE OR REPLACE FUNCTION app.patrol_windows(p_assignment_id UUID)
RETURNS TABLE (round_number INTEGER, window_start TIMESTAMPTZ, window_end TIMESTAMPTZ, tolerance_end TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  WITH base AS (
    SELECT app.shift_start_at(sa.shift_date, s.start_hour) AS s_at,
           app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) AS e_at,
           LEAST(GREATEST(app.complex_config_int(sa.complex_id, 'patrolIntervalHours', 3), 1), 24)::INTEGER AS step_h,
           app.complex_config_int(sa.complex_id, 'patrolToleranceMinutes', 15)::INTEGER AS tol_m
    FROM public.shift_assignments sa
    JOIN public.shifts s ON s.id = sa.shift_id
    WHERE sa.id = p_assignment_id
  )
  SELECT (row_number() OVER (ORDER BY g.w_start))::INTEGER,
         g.w_start,
         LEAST(g.w_start + make_interval(hours => b.step_h), b.e_at),
         LEAST(g.w_start + make_interval(hours => b.step_h), b.e_at) + make_interval(mins => b.tol_m)
  FROM base b
  CROSS JOIN LATERAL generate_series(b.s_at, b.e_at - INTERVAL '1 second', make_interval(hours => b.step_h)) AS g(w_start);
$$;
REVOKE ALL ON FUNCTION app.patrol_windows(UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- B. Ronde patroli dinilai di server
-- ---------------------------------------------------------------------------

-- 'valid' / 'flagged' bila fotonya sudah lengkap, NULL bila belum.
CREATE OR REPLACE FUNCTION app.patrol_round_result(p_round_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_round RECORD;
  v_min INTEGER;
  v_points INTEGER;
  v_done BOOLEAN;
BEGIN
  SELECT * INTO v_round FROM public.patrol_rounds WHERE id = p_round_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  v_min := GREATEST(app.complex_config_int(v_round.complex_id, 'patrolMinPhotosPerCheckpoint', 3), 1)::INTEGER;

  SELECT count(*) INTO v_points FROM public.checkpoints c
  WHERE c.complex_id = v_round.complex_id AND c.is_active;

  -- "Keliling komplek": foto sebelum titik patroli dibuat.
  v_done := (
    SELECT count(*) FROM public.patrol_photos p
    WHERE p.round_id = p_round_id AND p.checkpoint_id IS NULL
  ) >= v_min;

  IF NOT v_done AND v_points > 0 THEN
    v_done := NOT EXISTS (
      SELECT 1 FROM public.checkpoints c
      WHERE c.complex_id = v_round.complex_id AND c.is_active
        AND (
          SELECT count(*) FROM public.patrol_photos p
          WHERE p.round_id = p_round_id AND p.checkpoint_id = c.id
        ) < v_min
    );
  END IF;

  IF NOT v_done THEN
    RETURN NULL;
  END IF;
  RETURN CASE WHEN EXISTS (
    SELECT 1 FROM public.patrol_photos p WHERE p.round_id = p_round_id AND p.is_flagged
  ) THEN 'flagged' ELSE 'valid' END;
END;
$$;
REVOKE ALL ON FUNCTION app.patrol_round_result(UUID) FROM PUBLIC, anon, authenticated;

-- Foto baru (juga yang baru terkirim dari antrean offline) langsung menilai
-- rondenya. Ronde yang sudah diputus pengurus tidak diubah.
CREATE OR REPLACE FUNCTION app.trg_patrol_photo_finalize_round()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_result TEXT;
BEGIN
  PERFORM 1 FROM public.patrol_rounds WHERE id = NEW.round_id FOR UPDATE;
  v_result := app.patrol_round_result(NEW.round_id);
  IF v_result IS NOT NULL THEN
    UPDATE public.patrol_rounds r
    SET status = v_result
    WHERE r.id = NEW.round_id
      AND r.status IN ('open', 'missed', 'valid')
      AND r.status <> v_result
      AND NOT r.is_manual_coordinator_entry
      AND NOT EXISTS (
        SELECT 1 FROM public.patrol_disputes d
        WHERE d.round_id = r.id AND d.is_approved IS NOT NULL
      );
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_patrol_photo_finalize_round() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_patrol_photo_finalize_round ON public.patrol_photos;
CREATE TRIGGER trg_patrol_photo_finalize_round
AFTER INSERT OR UPDATE OF is_flagged ON public.patrol_photos
FOR EACH ROW EXECUTE FUNCTION app.trg_patrol_photo_finalize_round();

-- Ronde dicari per shift dan nomor ronde (kunci uniknya), bukan per satpam:
-- pengganti yang meneruskan ronde satpam lain dulu selalu gagal terkirim.

CREATE OR REPLACE FUNCTION app._submit_patrol_photo_impl(p_client_operation_id uuid, p_round_id uuid, p_checkpoint_id uuid, p_guard_id uuid, p_photo_url text, p_photo_sha256 text, p_photo_dhash text, p_latitude double precision, p_longitude double precision, p_gps_accuracy_meters double precision, p_is_mock_location boolean, p_device_uptime_ms bigint, p_client_captured_at timestamp with time zone, p_is_offline_queued boolean DEFAULT false, p_assignment_id uuid DEFAULT NULL::uuid, p_round_number integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_existing JSONB;
  v_resolved_round_id UUID := p_round_id;
  v_assignment_id UUID := p_assignment_id;
  v_round_num INTEGER := COALESCE(NULLIF(p_round_number, 0), 1);
  v_photo_id UUID;
  v_window RECORD;
  v_flagged BOOLEAN := p_is_mock_location;
  v_flag_reason TEXT := CASE WHEN p_is_mock_location THEN 'Lokasi GPS terdeteksi palsu (mock)' ELSE NULL END;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- Ensure the target patrol round exists in Postgres even if the guard opened
  -- the round offline before this flush.
  IF v_resolved_round_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM patrol_rounds
    WHERE id = v_resolved_round_id AND complex_id = v_complex_id
  ) THEN
    IF v_assignment_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM shift_assignments sa
      WHERE sa.id = v_assignment_id AND sa.complex_id = v_complex_id
    ) THEN
      v_assignment_id := NULL;
    END IF;

    -- Shift yang sedang dijaga saat foto diambil, bukan shift terakhir di jadwal.
    IF v_assignment_id IS NULL THEN
      SELECT a.assignment_id INTO v_assignment_id
      FROM attendance a
      WHERE a.complex_id = v_complex_id
        AND a.guard_id = p_guard_id
        AND a.login_at <= p_client_captured_at + INTERVAL '10 minutes'
        AND (a.logout_at IS NULL OR a.logout_at >= p_client_captured_at - INTERVAL '5 minutes')
      ORDER BY a.login_at DESC
      LIMIT 1;
    END IF;

    IF v_assignment_id IS NULL THEN
      RAISE EXCEPTION 'ROUND_NOT_FOUND'
        USING HINT = 'Ronde patroli dan jadwal shift satpam tidak ditemukan di server.';
    END IF;

    SELECT w.window_start, w.window_end, w.tolerance_end INTO v_window
    FROM app.patrol_windows(v_assignment_id) w
    WHERE w.round_number = v_round_num;

    SELECT pr.id INTO v_resolved_round_id
    FROM patrol_rounds pr
    WHERE pr.complex_id = v_complex_id
      AND pr.assignment_id = v_assignment_id
      AND pr.round_number = v_round_num
    LIMIT 1;

    IF v_resolved_round_id IS NULL THEN
      INSERT INTO patrol_rounds (
        id,
        complex_id,
        assignment_id,
        guard_id,
        round_number,
        window_start,
        window_end,
        tolerance_end,
        status
      ) VALUES (
        COALESCE(p_round_id, gen_random_uuid()),
        v_complex_id,
        v_assignment_id,
        p_guard_id,
        v_round_num,
        COALESCE(v_window.window_start, p_client_captured_at - INTERVAL '15 minutes'),
        COALESCE(v_window.window_end, p_client_captured_at + INTERVAL '3 hours'),
        COALESCE(v_window.tolerance_end, p_client_captured_at + INTERVAL '3 hours 15 minutes'),
        'open'
      )
      ON CONFLICT DO NOTHING
      RETURNING id INTO v_resolved_round_id;

      IF v_resolved_round_id IS NULL THEN
        SELECT pr.id INTO v_resolved_round_id
        FROM patrol_rounds pr
        WHERE pr.complex_id = v_complex_id
          AND pr.assignment_id = v_assignment_id
          AND pr.round_number = v_round_num
        LIMIT 1;
        IF v_resolved_round_id IS NULL THEN
          RAISE EXCEPTION 'ROUND_NOT_FOUND'
            USING HINT = 'Ronde patroli tidak ditemukan di server.';
        END IF;
      END IF;
    END IF;
  END IF;

  -- Ronde yang belum selesai menjadi milik satpam yang meneruskannya.
  UPDATE patrol_rounds pr
  SET guard_id = p_guard_id
  WHERE pr.id = v_resolved_round_id
    AND pr.guard_id <> p_guard_id
    AND pr.status IN ('open', 'missed');

  IF EXISTS (
    SELECT 1 FROM patrol_photos
    WHERE complex_id = v_complex_id
      AND round_id = v_resolved_round_id
      AND photo_sha256 = p_photo_sha256
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PATROL_PHOTO'
      USING HINT = 'Foto yang sama tidak dapat diunggah dua kali pada ronde ini.';
  END IF;

  INSERT INTO patrol_photos (
    complex_id, round_id, checkpoint_id, guard_id, client_operation_id,
    photo_url, photo_sha256, photo_dhash, latitude, longitude,
    gps_accuracy_meters, is_mock_location, device_uptime_ms,
    client_captured_at, server_received_at, is_offline_queued,
    is_flagged, flag_reason
  ) VALUES (
    v_complex_id, v_resolved_round_id, p_checkpoint_id, p_guard_id, p_client_operation_id,
    p_photo_url, p_photo_sha256, p_photo_dhash, p_latitude, p_longitude,
    p_gps_accuracy_meters, p_is_mock_location, p_device_uptime_ms,
    p_client_captured_at, NOW(), p_is_offline_queued,
    v_flagged, v_flag_reason
  )
  RETURNING id INTO v_photo_id;

  v_result := jsonb_build_object(
    'photo_id', v_photo_id,
    'round_id', v_resolved_round_id,
    'server_received_at', NOW(),
    'is_flagged', v_flagged
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, 'submit_patrol_photo', p_client_captured_at, v_result
  );

  RETURN v_result;
END;
$function$;


-- Ronde yang tidak dijalankan sama sekali juga dicatat, supaya satpam bisa
-- menyanggah dan rekapnya sama dengan potongan gaji.
CREATE OR REPLACE FUNCTION public.job_check_patrol_and_late_guards()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_missed INTEGER := 0;
  v_late INTEGER := 0;
BEGIN
  -- 1) Ronde yang fotonya lengkap tetapi belum dinilai.
  UPDATE patrol_rounds pr
  SET status = app.patrol_round_result(pr.id)
  WHERE pr.status = 'open'
    AND pr.tolerance_end < NOW()
    AND app.patrol_round_result(pr.id) IS NOT NULL;

  -- 2) Ronde lewat batas waktu, atau tidak pernah dimulai, tercatat terlewat.
  WITH expired_rounds AS (
    UPDATE patrol_rounds pr
    SET status = 'missed'
    WHERE pr.status = 'open'
      AND pr.tolerance_end < NOW()
    RETURNING pr.id, pr.complex_id, pr.guard_id, pr.round_number
  ),
  never_started AS (
    INSERT INTO patrol_rounds (
      complex_id, assignment_id, guard_id, round_number,
      window_start, window_end, tolerance_end, status
    )
    SELECT DISTINCT ON (a.assignment_id, w.round_number)
      a.complex_id, a.assignment_id, a.guard_id, w.round_number,
      w.window_start, w.window_end, w.tolerance_end, 'missed'
    FROM attendance a
    CROSS JOIN LATERAL app.patrol_windows(a.assignment_id) w
    WHERE a.login_at > NOW() - INTERVAL '2 days'
      AND a.hijack_reported_at IS NULL
      AND w.tolerance_end < NOW()
      AND a.login_at < w.window_end
      AND (a.logout_at IS NULL OR a.logout_at > w.window_start)
      AND NOT EXISTS (
        SELECT 1 FROM patrol_rounds pr
        WHERE pr.assignment_id = a.assignment_id AND pr.round_number = w.round_number
      )
    ORDER BY a.assignment_id, w.round_number, a.login_at DESC
    ON CONFLICT (assignment_id, round_number) DO NOTHING
    RETURNING id, complex_id, guard_id, round_number
  ),
  missed AS (
    SELECT * FROM expired_rounds
    UNION ALL
    SELECT * FROM never_started
  ),
  notified_missed AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT m.complex_id, ct.user_id, 'patroli',
      format('Ronde %s melewati batas waktu', m.round_number),
      'Satpam belum menyelesaikan ronde patroli sampai batas waktunya.',
      jsonb_build_object('type', 'patrol_late', 'round_id', m.id)
    FROM missed m
    JOIN committee_terms ct ON ct.complex_id = m.complex_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    JOIN committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    RETURNING 1
  )
  SELECT count(*) INTO v_missed FROM missed;

  -- 3) Shift yang sudah mulai lebih dari 15 menit tanpa absen masuk.
  WITH late_shifts AS (
    SELECT sa.id, sa.complex_id, sa.guard_id
    FROM shift_assignments sa
    JOIN shifts s ON s.id = sa.shift_id
    WHERE sa.shift_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
      AND sa.is_published = TRUE
      AND sa.is_weekly_off_slot = FALSE
      AND sa.guard_id IS NOT NULL
      AND app.shift_start_at(sa.shift_date, s.start_hour) + INTERVAL '15 minutes' < NOW()
      AND app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) > NOW()
      AND NOT EXISTS (
        SELECT 1 FROM attendance a WHERE a.assignment_id = sa.id
      )
      AND NOT EXISTS (
        SELECT 1 FROM notification_outbox nox
        WHERE nox.complex_id = sa.complex_id
          AND nox.payload->>'late_assignment_id' = sa.id::text
      )
  ),
  notified_late AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT ls.complex_id, ct.user_id, 'jadwal',
      'Satpam belum masuk shift (>15 menit)',
      'Belum ada absen masuk shift di pos. Pertimbangkan menawarkan shift ke satpam cadangan.',
      jsonb_build_object('type', 'shift_offer', 'late_assignment_id', ls.id)
    FROM late_shifts ls
    JOIN committee_terms ct ON ct.complex_id = ls.complex_id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    JOIN committee_roles cr ON cr.id = ct.role_id AND cr.code IN ('koordinator_keamanan', 'ketua')
    RETURNING 1
  )
  SELECT count(*) INTO v_late FROM late_shifts;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'check_patrol_and_late_guards',
    'success',
    jsonb_build_object('missed_rounds', v_missed, 'late_shifts', v_late),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object('missed_rounds', v_missed, 'late_shifts', v_late);
END;
$$;

-- Perbaiki ronde lama yang fotonya lengkap tetapi tercatat terbuka/terlewat.
UPDATE public.patrol_rounds pr
SET status = app.patrol_round_result(pr.id)
WHERE pr.status IN ('open', 'missed')
  AND NOT pr.is_manual_coordinator_entry
  AND NOT EXISTS (
    SELECT 1 FROM public.patrol_disputes d
    WHERE d.round_id = pr.id AND d.is_approved IS NOT NULL
  )
  AND app.patrol_round_result(pr.id) IS NOT NULL;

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
  v_status TEXT;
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
  SELECT status INTO v_status FROM public.patrol_rounds
  WHERE id = p_round_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Ronde patroli tidak ditemukan.';
  END IF;
  UPDATE public.patrol_rounds
  SET status = 'valid', is_manual_coordinator_entry = TRUE,
      manual_reason = 'Input susulan buku patroli kertas: ' || v_clean,
      reviewed_by = v_user_id, reviewed_at = NOW()
  WHERE id = p_round_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'patrol', 'Input susulan buku patroli kertas', 'patrol_rounds', p_round_id,
          to_jsonb(v_status), to_jsonb(v_clean));
END;
$$;

-- ---------------------------------------------------------------------------
-- C. Sanggahan ronde
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.submit_patrol_dispute(p_round_id uuid, p_guard_id uuid, p_reason_category text, p_explanation text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_clean TEXT := left(btrim(COALESCE(p_explanation, '')), 300);
  v_id UUID;
  v_round RECORD;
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
  SELECT pr.status, pr.round_number INTO v_round FROM public.patrol_rounds pr
  WHERE pr.id = p_round_id AND pr.complex_id = v_complex_id AND pr.guard_id = p_guard_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ROUND_NOT_FOUND: Ronde patroli satpam tidak ditemukan.';
  END IF;
  IF length(v_clean) < 5 THEN
    RAISE EXCEPTION 'EMPTY_REASON: Penjelasan sanggahan minimal 5 karakter.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.patrol_disputes d WHERE d.complex_id = v_complex_id AND d.round_id = p_round_id) THEN
    RAISE EXCEPTION 'DUPLICATE_DISPUTE'
      USING HINT = 'Sanggahan untuk ronde ini sudah pernah dikirim.';
  END IF;
  IF v_round.status NOT IN ('missed', 'flagged') THEN
    RAISE EXCEPTION 'INVALID_STATE'
      USING HINT = 'Hanya ronde yang terlewat atau ditandai yang bisa disanggah.';
  END IF;
  INSERT INTO public.patrol_disputes (complex_id, round_id, guard_id, reason_category, explanation)
  VALUES (v_complex_id, p_round_id, p_guard_id, left(btrim(COALESCE(p_reason_category, 'Lainnya')), 60), v_clean)
  RETURNING id INTO v_id;
  UPDATE public.patrol_rounds SET status = 'disputed' WHERE id = p_round_id;
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[]::UUID[], 'Sanggahan ronde patroli',
    format('Ada sanggahan untuk ronde %s. Buka Satpam & Patroli untuk memutuskan.', v_round.round_number),
    jsonb_build_object('type', 'patrol_dispute', 'round_id', p_round_id)
  );
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.decide_patrol_dispute(p_dispute_id uuid, p_accept boolean, p_decision_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_disp RECORD;
  v_accept BOOLEAN := COALESCE(p_accept, FALSE);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat memutus sanggahan.';
  END IF;
  SELECT * INTO v_disp FROM public.patrol_disputes WHERE id = p_dispute_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Sanggahan tidak ditemukan.';
  END IF;
  IF v_disp.is_approved IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Sanggahan ini sudah diputuskan.';
  END IF;
  UPDATE public.patrol_disputes
  SET is_approved = v_accept, decided_by = v_user_id, decision_note = NULLIF(btrim(COALESCE(p_decision_note, '')), '')
  WHERE id = p_dispute_id AND complex_id = v_complex_id;
  UPDATE public.patrol_rounds
  SET status = CASE
        WHEN v_accept AND v_disp.reason_category ~* '(hujan|cuaca|banjir)' THEN 'excused_weather'
        WHEN v_accept THEN 'excused_incident'
        -- Ditolak: kembali ke hasil fotonya (ditandai) atau terlewat.
        ELSE COALESCE(app.patrol_round_result(v_disp.round_id), 'missed')
      END,
      reviewed_by = v_user_id, reviewed_at = NOW()
  WHERE id = v_disp.round_id AND complex_id = v_complex_id;
  PERFORM app.notify_user(
    v_complex_id, (SELECT g.user_id FROM public.guards g WHERE g.id = v_disp.guard_id),
    CASE WHEN v_accept THEN 'Sanggahan ronde diterima' ELSE 'Sanggahan ronde ditolak' END,
    CASE WHEN v_accept THEN 'Ronde ini tidak memotong gaji Anda.'
         ELSE 'Pengurus tetap mencatat ronde ini seperti semula.' END,
    jsonb_build_object('type', 'patrol_dispute_decided', 'round_id', v_disp.round_id)
  );
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'patrol',
          CASE WHEN v_accept THEN 'Terima sanggahan ronde' ELSE 'Tolak sanggahan ronde' END,
          'patrol_disputes', p_dispute_id, to_jsonb(v_accept));
END;
$function$;


-- ---------------------------------------------------------------------------
-- D. Tanda baca pengumuman (kolom user_id tidak pernah ada)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mark_announcement_read(p_announcement_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_version INTEGER;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT a.version INTO v_version FROM public.announcements a
  WHERE a.id = p_announcement_id AND a.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Pengumuman ini sudah tidak ada.';
  END IF;
  -- Dihitung per rumah. Pengurus atau satpam tanpa rumah tidak dihitung.
  INSERT INTO public.announcement_reads (complex_id, announcement_id, announcement_version, house_id, read_by)
  SELECT v_complex_id, p_announcement_id, COALESCE(v_version, 1), hm.house_id, v_user_id
  FROM public.house_members hm
  WHERE hm.complex_id = v_complex_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ON CONFLICT (announcement_id, announcement_version, house_id) DO NOTHING;
END;
$$;

-- ---------------------------------------------------------------------------
-- E. Izin, tukar shift, dan absen
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.request_leave_or_swap(p_guard_id uuid, p_assignment_id uuid, p_request_type text, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_guard_user_id UUID;
  v_assignment_guard UUID;
  v_offer_id UUID;
  v_leave_type TEXT;
  v_clean_reason TEXT;
  v_shift_end TIMESTAMPTZ;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  SELECT user_id INTO v_guard_user_id FROM public.guards
  WHERE id = p_guard_id AND complex_id = v_complex_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT sa.guard_id, app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour)
  INTO v_assignment_guard, v_shift_end
  FROM public.shift_assignments sa JOIN public.shifts s ON s.id = sa.shift_id
  WHERE sa.id = p_assignment_id AND sa.complex_id = v_complex_id
  FOR UPDATE OF sa;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ASSIGNMENT_NOT_FOUND: Jadwal shift tidak ditemukan.';
  END IF;
  -- AB-27: izin hanya untuk shift milik satpam itu sendiri, kecuali pengurus.
  IF v_assignment_guard IS DISTINCT FROM p_guard_id
     AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Izin atau tukar shift hanya bisa untuk shift milik satpam itu sendiri.';
  END IF;
  IF v_shift_end <= NOW() THEN
    RAISE EXCEPTION 'SHIFT_PASSED' USING HINT = 'Shift ini sudah selesai.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.attendance a WHERE a.assignment_id = p_assignment_id AND a.guard_id = p_guard_id) THEN
    RAISE EXCEPTION 'SHIFT_STARTED' USING HINT = 'Shift ini sudah dimulai. Hubungi koordinator untuk serah terima.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.shift_offers o
    WHERE o.assignment_id = p_assignment_id AND o.status IN ('open', 'claimed')
  ) THEN
    RAISE EXCEPTION 'LEAVE_EXISTS' USING HINT = 'Izin untuk shift ini sudah diajukan dan masih diproses.';
  END IF;
  PERFORM app.require_guard_actor(v_complex_id, p_guard_id, TRUE);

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
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[COALESCE(v_user_id, v_guard_user_id)], 'Satpam minta izin atau tukar shift',
    (SELECT format('%s: %s', u.full_name, left(v_clean_reason, 100)) FROM public.users u WHERE u.id = v_guard_user_id),
    jsonb_build_object('type', 'shift_leave', 'assignment_id', p_assignment_id)
  );
  RETURN v_offer_id;
END;
$function$;


-- Alasan satpam tidak bisa mengisi shift ini, NULL bila bisa.
CREATE OR REPLACE FUNCTION app.shift_substitute_problem(p_assignment_id UUID, p_guard_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_a RECORD;
BEGIN
  SELECT sa.id, sa.complex_id, sa.guard_id,
         app.shift_start_at(sa.shift_date, s.start_hour) AS s_at,
         app.shift_end_at(sa.shift_date, s.start_hour, s.end_hour) AS e_at
  INTO v_a
  FROM public.shift_assignments sa JOIN public.shifts s ON s.id = sa.shift_id
  WHERE sa.id = p_assignment_id;
  IF NOT FOUND THEN
    RETURN 'NOT_FOUND';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.guards g
    WHERE g.id = p_guard_id AND g.complex_id = v_a.complex_id AND g.is_active = TRUE
  ) THEN
    RETURN 'INVALID_GUARD';
  END IF;
  IF v_a.guard_id = p_guard_id THEN
    RETURN 'SELF_CLAIM_FORBIDDEN';
  END IF;
  IF v_a.e_at <= NOW() THEN
    RETURN 'SHIFT_PASSED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.attendance a WHERE a.assignment_id = p_assignment_id) THEN
    RETURN 'SHIFT_STARTED';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.shift_assignments o JOIN public.shifts os ON os.id = o.shift_id
    WHERE o.complex_id = v_a.complex_id AND o.id <> p_assignment_id
      AND o.guard_id = p_guard_id AND o.is_published AND NOT o.is_weekly_off_slot
      AND app.shift_start_at(o.shift_date, os.start_hour) < v_a.e_at
      AND app.shift_end_at(o.shift_date, os.start_hour, os.end_hour) > v_a.s_at
  ) THEN
    RETURN 'SHIFT_CONFLICT';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.shift_substitute_problem(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.raise_shift_substitute_problem(p_problem TEXT)
RETURNS VOID
LANGUAGE plpgsql
SET search_path = public, app
AS $$
BEGIN
  IF p_problem IS NULL THEN
    RETURN;
  END IF;
  RAISE EXCEPTION '%', p_problem USING HINT = CASE p_problem
    WHEN 'INVALID_GUARD' THEN 'Satpam ini sudah tidak aktif.'
    WHEN 'SELF_CLAIM_FORBIDDEN' THEN 'Tidak bisa mengambil tawaran shift milik sendiri.'
    WHEN 'SHIFT_PASSED' THEN 'Shift ini sudah selesai.'
    WHEN 'SHIFT_STARTED' THEN 'Shift ini sudah dimulai satpam lain.'
    WHEN 'SHIFT_CONFLICT' THEN 'Satpam ini sudah punya shift lain di jam yang sama.'
    ELSE 'Shift ini tidak ada di jadwal. Muat ulang jadwal.'
  END;
END;
$$;
REVOKE ALL ON FUNCTION app.raise_shift_substitute_problem(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.claim_shift_offer_v2(p_offer_id uuid, p_guard_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  -- AB-27: dari HP Pos hanya untuk satpam yang sedang masuk shift di HP itu.
  PERFORM app.require_guard_actor(v_complex_id, p_guard_id, FALSE);
  SELECT * INTO v_offer FROM public.shift_offers WHERE id = p_offer_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Tawaran shift tidak ditemukan.';
  END IF;
  IF v_offer.status <> 'open' THEN
    RAISE EXCEPTION 'ALREADY_CLAIMED: Tawaran shift sudah diambil satpam lain.';
  END IF;
  PERFORM app.raise_shift_substitute_problem(app.shift_substitute_problem(v_offer.assignment_id, p_guard_id));
  UPDATE public.shift_offers SET status = 'claimed', claimed_by_guard_id = p_guard_id, claimed_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
          'Ambil tawaran shift', 'shift_offers', p_offer_id, to_jsonb('claimed'::TEXT));
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[COALESCE(v_user_id, v_guard_user_id)], 'Ada satpam pengganti',
    (SELECT format('%s bersedia menggantikan shift. Setujui di halaman pengurus.', u.full_name)
     FROM public.users u WHERE u.id = v_guard_user_id),
    jsonb_build_object('type', 'shift_offer_claimed', 'offer_id', p_offer_id)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_shift_offer(p_offer_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  PERFORM app.raise_shift_substitute_problem(
    app.shift_substitute_problem(v_offer.assignment_id, v_offer.claimed_by_guard_id));
  UPDATE public.shift_offers SET status = 'approved', approved_by = v_user_id, approved_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;
  UPDATE public.shift_assignments
  SET guard_id = v_offer.claimed_by_guard_id, is_weekly_off_slot = FALSE, is_published = TRUE,
      acknowledged_at = NULL, updated_by = v_user_id, updated_at = NOW()
  WHERE id = v_offer.assignment_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'schedule', 'Setujui pengganti shift',
          'shift_offers', p_offer_id, to_jsonb('approved'::TEXT));
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  SELECT v_complex_id, g.user_id, 'jadwal', 'Anda jaga menggantikan',
         format('Shift %s, %s. Masuk shift di HP pos seperti biasa.', s.label, to_char(sa.shift_date, 'DD-MM-YYYY')),
         jsonb_build_object('type', 'shift_assigned', 'assignment_id', sa.id)
  FROM public.shift_assignments sa
  JOIN public.shifts s ON s.id = sa.shift_id
  JOIN public.guards g ON g.id = sa.guard_id
  WHERE sa.id = v_offer.assignment_id AND g.user_id IS NOT NULL;
END;
$function$;


-- Begitu shift dipegang satpam lain, izin satpam lama dianggap disetujui dan
-- tawaran yang masih terbuka untuk shift itu ditutup.
CREATE OR REPLACE FUNCTION app.trg_shift_reassigned()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  IF NEW.guard_id IS NOT DISTINCT FROM OLD.guard_id THEN
    RETURN NULL;
  END IF;
  IF OLD.guard_id IS NOT NULL
     AND COALESCE(current_setting('app.publishing_schedule', TRUE), '') <> 'on' THEN
    UPDATE public.leave_requests
    SET status = 'approved', approved_by = NEW.updated_by
    WHERE assignment_id = NEW.id AND guard_id = OLD.guard_id AND status = 'pending';
  END IF;
  UPDATE public.shift_offers
  SET status = 'cancelled'
  WHERE assignment_id = NEW.id AND status IN ('open', 'claimed');
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_shift_reassigned() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_shift_reassigned ON public.shift_assignments;
CREATE TRIGGER trg_shift_reassigned
AFTER UPDATE OF guard_id ON public.shift_assignments
FOR EACH ROW EXECUTE FUNCTION app.trg_shift_reassigned();

CREATE OR REPLACE FUNCTION app._guard_check_in_impl(p_guard_id uuid, p_pin text, p_selfie_url text, p_lat double precision, p_lng double precision, p_client_operation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_existing JSONB;
  v_guard guards%ROWTYPE;
  v_guard_name TEXT;
  v_assignment RECORD;
  v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_attendance_id UUID;
  v_result JSONB;
  v_new_attempts INTEGER;
  v_lock_interval INTERVAL;
  v_session_key TEXT := COALESCE(app.current_sub(), 'tanpa-sesi');
  v_fail app.guard_pin_failures%ROWTYPE;
  v_throttle app.pin_session_throttle%ROWTYPE;
  v_pos_device_id UUID;
  v_selfie_problem TEXT;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;

  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT * INTO v_guard FROM guards
  WHERE id = p_guard_id AND complex_id = v_complex_id AND is_active = TRUE
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND' USING HINT = 'Data satpam tidak ditemukan.';
  END IF;

  -- AB-23 dan pengurus masih bisa mengunci PIN untuk semua perangkat lewat guards.pin_locked_until.
  IF v_guard.pin_locked_until IS NOT NULL AND v_guard.pin_locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'locked_until', v_guard.pin_locked_until,
      'message', 'PIN terkunci sementara. Minta koordinator keamanan membuka kunci atau reset PIN.'
    );
  END IF;

  -- AB-10: batas PIN salah per HP (untuk satpam mana pun).
  SELECT * INTO v_throttle FROM app.pin_session_throttle WHERE session_key = v_session_key;
  IF FOUND AND v_throttle.throttled_until IS NOT NULL AND v_throttle.throttled_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'POS_THROTTLED',
      'locked_until', v_throttle.throttled_until,
      'message', 'Terlalu banyak PIN salah dari HP ini. Coba lagi nanti atau minta pengurus memeriksa HP ini.'
    );
  END IF;

  -- AB-10: kunci per pasangan satpam + HP. Salah di HP lain tidak ikut mengunci.
  SELECT * INTO v_fail FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key
  FOR UPDATE;
  IF FOUND AND v_fail.locked_until IS NOT NULL AND v_fail.locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'attempts', v_fail.failed_attempts,
      'locked_until', v_fail.locked_until,
      'message', 'PIN terkunci sementara di HP ini karena salah berulang. Tunggu sebentar, pakai HP satpam sendiri, atau minta koordinator keamanan membuka kunci.'
    );
  END IF;

  -- T-12: Verify PIN BEFORE checking sync_queue_receipts so replay cannot bypass PIN.
  IF crypt(p_pin, v_guard.pin_hash) <> v_guard.pin_hash THEN
    -- Hitungan salah turun lagi setelah 24 jam tanpa salah.
    v_new_attempts := CASE
      WHEN v_fail.guard_id IS NULL OR v_fail.last_failed_at < NOW() - INTERVAL '1 day' THEN 1
      ELSE v_fail.failed_attempts + 1
    END;
    v_lock_interval := CASE
      WHEN v_new_attempts = 5 THEN INTERVAL '5 minutes'
      WHEN v_new_attempts = 6 THEN INTERVAL '15 minutes'
      WHEN v_new_attempts >= 7 THEN INTERVAL '1 hour'
      ELSE NULL
    END;
    INSERT INTO app.guard_pin_failures (guard_id, session_key, complex_id, failed_attempts, last_failed_at, locked_until)
    VALUES (v_guard.id, v_session_key, v_complex_id, v_new_attempts, NOW(),
            CASE WHEN v_lock_interval IS NOT NULL THEN NOW() + v_lock_interval END)
    ON CONFLICT (guard_id, session_key) DO UPDATE
      SET failed_attempts = EXCLUDED.failed_attempts,
          last_failed_at = EXCLUDED.last_failed_at,
          locked_until = EXCLUDED.locked_until;

    PERFORM app.record_session_pin_failure(v_complex_id, v_session_key);

    IF v_lock_interval IS NOT NULL THEN
      RETURN jsonb_build_object(
        'ok', FALSE,
        'code', 'PIN_LOCKED',
        'attempts', v_new_attempts,
        'locked_until', NOW() + v_lock_interval,
        'message', 'PIN salah berulang dan terkunci sementara di HP ini. Tunggu sebentar, pakai HP satpam sendiri, atau minta koordinator keamanan membuka kunci.'
      );
    END IF;
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'INVALID_PIN',
      'attempts', v_new_attempts,
      'message', format('PIN salah (%s/5).', v_new_attempts)
    );
  END IF;

  -- T-12: Scoped idempotency lookup after PIN verification.
  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'guard_check_in'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::uuid) =
        COALESCE(v_guard.user_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF nullif(trim(coalesce(p_selfie_url, '')), '') IS NULL THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'SELFIE_REQUIRED',
      'message', 'Selfie awal shift wajib diambil.'
    );
  END IF;

  -- AB-17: selfie harus foto yang baru diunggah dari HP ini.
  v_selfie_problem := app.selfie_problem(v_complex_id, p_selfie_url);
  IF v_selfie_problem IS NOT NULL THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'SELFIE_REQUIRED',
      'message', v_selfie_problem
    );
  END IF;

  DELETE FROM app.guard_pin_failures
  WHERE guard_id = v_guard.id AND session_key = v_session_key;

  SELECT sa.id, sa.shift_id, sa.shift_date, s.code, s.label, s.start_hour, s.end_hour
  INTO v_assignment
  FROM shift_assignments sa
  JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.complex_id = v_complex_id
    AND sa.guard_id = v_guard.id
    AND sa.is_published = TRUE
    AND sa.is_weekly_off_slot = FALSE
    AND sa.shift_date BETWEEN (v_today - 1) AND (v_today + 1)
    AND v_now_wib >= ((sa.shift_date::timestamp + make_interval(hours => s.start_hour)) 
         - make_interval(mins => app.complex_config_int(v_complex_id, 'shiftCheckInEarlyMinutes', 30)::INTEGER))
    AND v_now_wib < (
      CASE
        WHEN s.end_hour <= s.start_hour
          THEN ((sa.shift_date + 1)::timestamp + make_interval(hours => s.end_hour))
        ELSE (sa.shift_date::timestamp + make_interval(hours => s.end_hour))
      END
    )
  ORDER BY sa.shift_date DESC, s.start_hour DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ELIGIBLE_SHIFT' USING HINT = 'Belum waktunya masuk shift atau tidak ada jadwal aktif (lihat jam mulai shift di jadwal).';
  END IF;

  -- T-21: Close only older open sessions from DIFFERENT shifts for this complex
  -- so two guards working the same dual-guard shift stay checked in together.
  -- Sesi lama satpam ini sendiri di shift lain juga ditutup.
  UPDATE attendance a
  SET logout_at = GREATEST(a.login_at, LEAST(NOW(), app.shift_end_at(sa.shift_date, os.start_hour, os.end_hour)))
  FROM shift_assignments sa JOIN shifts os ON os.id = sa.shift_id
  WHERE a.assignment_id = sa.id
    AND a.complex_id = v_complex_id
    AND a.logout_at IS NULL
    AND (sa.shift_id <> v_assignment.shift_id OR sa.shift_date <> v_assignment.shift_date);

  IF EXISTS (
    SELECT 1 FROM attendance
    WHERE assignment_id = v_assignment.id AND guard_id = v_guard.id AND logout_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ALREADY_CHECKED_IN' USING HINT = 'Anda sudah masuk shift ini.';
  END IF;

  SELECT pd.id INTO v_pos_device_id
  FROM pos_devices pd
  WHERE pd.complex_id = v_complex_id
    AND pd.firebase_anon_sub = app.current_sub()
    AND pd.is_active = TRUE
  LIMIT 1;

  -- AB-10/AB-11: catat dari sesi mana satpam masuk shift.
  INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, selfie_url, session_sub, pos_device_id)
  VALUES (v_complex_id, v_assignment.id, v_guard.id, NOW(), p_selfie_url, app.current_sub(), v_pos_device_id)
  RETURNING id INTO v_attendance_id;

  SELECT full_name INTO v_guard_name FROM users WHERE id = v_guard.user_id;

  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload, client_op_id
  ) VALUES (
    v_complex_id,
    v_guard.user_id,
    'jadwal',
    'Shift Anda dimulai',
    format('%s masuk Shift %s. Jika bukan Anda, segera tekan Bukan saya.', v_guard_name, v_assignment.label),
    jsonb_build_object(
      'type', 'shift_started',
      'attendance_id', v_attendance_id,
      'guard_id', v_guard.id,
      'action_not_me', TRUE,
      'lat', p_lat,
      'lng', p_lng
    ),
    p_client_operation_id
  )
  ON CONFLICT (client_op_id) DO NOTHING;

  v_result := jsonb_build_object(
    'ok', TRUE,
    'attendance_id', v_attendance_id,
    'assignment_id', v_assignment.id,
    'shift_label', v_assignment.label,
    'server_time', NOW()
  );

  INSERT INTO sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_guard.user_id, 'guard_check_in', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

-- ---------------------------------------------------------------------------
-- F. Gaji dan kasbon
-- ---------------------------------------------------------------------------

-- Nilai koordinator bisa setengah bintang; kolom lama membulatkannya.
ALTER TABLE public.ratings ALTER COLUMN stars TYPE NUMERIC(2, 1);

-- Rekening kas untuk mencatat gaji dan kasbon bila pengurus tidak memilih.
CREATE OR REPLACE FUNCTION app.default_payout_account(p_complex_id UUID)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT id FROM public.bank_accounts
  WHERE complex_id = p_complex_id AND is_active = TRUE
  ORDER BY is_cash_register ASC, created_at ASC
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION app.default_payout_account(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.record_payroll_paid(p_guard_id uuid, p_month date, p_net_pay_idr bigint DEFAULT 0, p_base_salary_idr bigint DEFAULT 0, p_scheduled_shifts numeric DEFAULT 0, p_attended_shifts numeric DEFAULT 0, p_bonus_idr bigint DEFAULT 0, p_patrol_deduction_idr bigint DEFAULT 0, p_cash_advance_deduction_idr bigint DEFAULT 0, p_bank_account_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  v_prorated BIGINT;
  v_extra BIGINT;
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
  IF v_month IS NULL OR v_month > date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'INVALID_MONTH' USING HINT = 'Gaji bulan depan belum bisa dicatat dibayar.';
  END IF;
  -- Dua pengurus yang menekan "Catat bayar" bersamaan tidak boleh membayar dua kali.
  PERFORM pg_advisory_xact_lock(hashtextextended('payroll:' || p_guard_id::text || ':' || v_month::text, 0));
  SELECT u.full_name INTO v_guard_name FROM public.guards g JOIN public.users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND: Data satpam tidak ditemukan.';
  END IF;
  SELECT id, is_locked, paid_transaction_id INTO v_existing FROM public.payslips
  WHERE guard_id = p_guard_id AND period_month = v_month AND complex_id = v_complex_id;
  IF v_existing.id IS NOT NULL AND (v_existing.is_locked OR v_existing.paid_transaction_id IS NOT NULL) THEN
    RAISE EXCEPTION 'ALREADY_PAID: Gaji satpam bulan ini sudah dicatat dibayar.';
  END IF;
  IF p_net_pay_idr > 0 THEN
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id INTO v_account_id FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id AND is_active = TRUE;
    ELSE
      v_account_id := app.default_payout_account(v_complex_id);
    END IF;
    IF v_account_id IS NULL THEN
      RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening kas aktif untuk pembayaran gaji tidak ditemukan.';
    END IF;
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Gaji Satpam', p_net_pay_idr, (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Gaji %s (%s)', COALESCE(v_guard_name, 'Satpam'), to_char(v_month, 'YYYY-MM')), v_user_id)
    RETURNING id INTO v_tx_id;
  END IF;
  v_prorated := CASE
    WHEN COALESCE(p_scheduled_shifts, 0) > 0
      THEN round(p_base_salary_idr * LEAST(COALESCE(p_attended_shifts, 0) / p_scheduled_shifts, 1))::BIGINT
    ELSE 0
  END;
  v_extra := GREATEST(
    p_net_pay_idr + p_patrol_deduction_idr + p_cash_advance_deduction_idr - p_bonus_idr - v_prorated, 0);
  IF v_existing.id IS NOT NULL THEN
    UPDATE public.payslips
    SET is_locked = TRUE, paid_transaction_id = v_tx_id, net_pay_idr = p_net_pay_idr,
        base_salary_idr = p_base_salary_idr, scheduled_shifts = p_scheduled_shifts,
        attended_shifts = p_attended_shifts, prorated_base_idr = v_prorated, extra_shifts_idr = v_extra,
        bonus_idr = p_bonus_idr, patrol_deduction_idr = p_patrol_deduction_idr,
        cash_advance_deduction_idr = p_cash_advance_deduction_idr
    WHERE id = v_existing.id RETURNING id INTO v_payslip_id;
  ELSE
    INSERT INTO public.payslips (
      complex_id, guard_id, period_month, base_salary_idr, scheduled_shifts, attended_shifts,
      prorated_base_idr, extra_shifts_idr, bonus_idr, patrol_deduction_idr, cash_advance_deduction_idr,
      net_pay_idr, is_locked, paid_transaction_id
    ) VALUES (
      v_complex_id, p_guard_id, v_month, p_base_salary_idr, p_scheduled_shifts, p_attended_shifts,
      v_prorated, v_extra, p_bonus_idr, p_patrol_deduction_idr, p_cash_advance_deduction_idr,
      p_net_pay_idr, TRUE, v_tx_id
    )
    RETURNING id INTO v_payslip_id;
  END IF;
  IF v_remaining_deduct > 0 THEN
    FOR v_adv IN
      SELECT id, remaining_idr FROM public.cash_advances
      WHERE complex_id = v_complex_id AND guard_id = p_guard_id
        AND status IN ('approved', 'active') AND remaining_idr > 0
      ORDER BY created_at ASC FOR UPDATE
    LOOP
      EXIT WHEN v_remaining_deduct <= 0;
      v_apply := LEAST(v_adv.remaining_idr, v_remaining_deduct);
      UPDATE public.cash_advances
      SET remaining_idr = remaining_idr - v_apply,
          status = CASE WHEN remaining_idr - v_apply <= 0 THEN 'settled' ELSE status END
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
$function$;

-- Uang kasbon keluar dari kas saat disetujui. Tanpa catatan ini saldo kas di
-- aplikasi lebih besar dari saldo bank, karena gaji hanya dicatat bersihnya.

CREATE OR REPLACE FUNCTION app.ab26_approve_cash_advance_impl(p_cash_advance_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_status TEXT;
  v_amount BIGINT;
  v_guard_name TEXT;
  v_guard_user UUID;
  v_account_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menyetujui kasbon.';
  END IF;
  SELECT ca.status, ca.amount_idr, u.full_name, g.user_id
  INTO v_status, v_amount, v_guard_name, v_guard_user
  FROM public.cash_advances ca
  JOIN public.guards g ON g.id = ca.guard_id
  LEFT JOIN public.users u ON u.id = g.user_id
  WHERE ca.id = p_cash_advance_id AND ca.complex_id = v_complex_id
  FOR UPDATE OF ca;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Data kasbon tidak ditemukan.';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Kasbon ini sudah diproses sebelumnya.';
  END IF;
  UPDATE public.cash_advances SET status = 'active', approved_by = v_user_id
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
  v_account_id := app.default_payout_account(v_complex_id);
  IF v_account_id IS NOT NULL THEN
    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (v_complex_id, v_account_id, 'expense', 'Kasbon Satpam', v_amount,
            (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
            format('Kasbon %s, dipotong dari gaji', COALESCE(v_guard_name, 'satpam')), v_user_id);
  END IF;
  PERFORM app.notify_user(v_complex_id, v_guard_user, 'Kasbon disetujui',
    'Kasbon Anda disetujui pengurus dan akan dipotong dari gaji.',
    jsonb_build_object('type', 'cash_advance_approved', 'cash_advance_id', p_cash_advance_id));
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll', 'Setujui kasbon satpam', 'cash_advances',
          p_cash_advance_id, to_jsonb('pending'::TEXT), to_jsonb('active'::TEXT));
END;
$function$;


-- Pengajuan kasbon baru memberi tahu pengurus.
CREATE OR REPLACE FUNCTION public.request_cash_advance(p_guard_id UUID, p_amount_idr BIGINT, p_reason TEXT, p_client_operation_id UUID DEFAULT gen_random_uuid())
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
  v_guard_name TEXT;
BEGIN
  -- Pengajuan kedua untuk satpam yang sama menunggu yang pertama selesai,
  -- lalu ditolak oleh cek ADVANCE_ALREADY_ACTIVE.
  PERFORM pg_advisory_xact_lock(hashtextextended('cash_advance:' || COALESCE(p_guard_id::text, ''), 0));
  v_id := app.perapian_request_cash_advance_impl(p_guard_id, p_amount_idr, p_reason, p_client_operation_id);
  IF NOT EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.complex_id = v_complex_id AND o.payload ->> 'type' = 'cash_advance_requested'
      AND o.payload ->> 'cash_advance_id' = v_id::text
  ) THEN
    SELECT u.full_name INTO v_guard_name
    FROM public.guards g JOIN public.users u ON u.id = g.user_id WHERE g.id = p_guard_id;
    PERFORM app.notify_committee(v_complex_id, ARRAY[]::UUID[], 'Pengajuan kasbon satpam',
      format('%s mengajukan kasbon %s.', COALESCE(v_guard_name, 'Satpam'), app.rupiah(p_amount_idr)),
      jsonb_build_object('type', 'cash_advance_requested', 'cash_advance_id', v_id));
  END IF;
  RETURN v_id;
END;
$$;

-- Kasbon yang tidak disetujui harus bisa ditolak. Tanpa ini pengajuan
-- menggantung dan satpam tidak bisa mengajukan lagi.
CREATE OR REPLACE FUNCTION public.reject_cash_advance(p_cash_advance_id UUID, p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_reason TEXT := NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_status TEXT;
  v_guard_user UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menolak kasbon.';
  END IF;
  SELECT ca.status, g.user_id INTO v_status, v_guard_user
  FROM public.cash_advances ca
  JOIN public.guards g ON g.id = ca.guard_id
  WHERE ca.id = p_cash_advance_id AND ca.complex_id = v_complex_id
  FOR UPDATE OF ca;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Data kasbon tidak ditemukan.';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED: Kasbon ini sudah diproses sebelumnya.';
  END IF;
  UPDATE public.cash_advances SET status = 'rejected'
  WHERE id = p_cash_advance_id AND complex_id = v_complex_id;
  PERFORM app.notify_user(v_complex_id, v_guard_user, 'Kasbon tidak disetujui',
    COALESCE(v_reason, 'Pengajuan kasbon Anda tidak disetujui pengurus.'),
    jsonb_build_object('type', 'cash_advance_rejected', 'cash_advance_id', p_cash_advance_id));
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payroll', 'Tolak kasbon satpam', 'cash_advances',
          p_cash_advance_id, to_jsonb('pending'::TEXT), to_jsonb(COALESCE('rejected: ' || v_reason, 'rejected')));
END;
$$;
REVOKE ALL ON FUNCTION public.reject_cash_advance(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_cash_advance(UUID, TEXT) TO authenticated;

-- Satpam boleh melihat gajinya sendiri. Sebelumnya slip di HP satpam selalu Rp0.
DROP POLICY IF EXISTS rls_guard_rates_read ON public.guard_rates;
CREATE POLICY rls_guard_rates_read ON public.guard_rates
  FOR SELECT TO authenticated
  USING (
    complex_id = (SELECT public.current_user_complex_id())
    AND (
      (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
      OR guard_id = (SELECT app.current_guard_id((SELECT public.current_user_complex_id())))
    )
  );

-- Nilai satpam sendiri tanpa identitas penilai. Suara warga baru dibuka bila
-- jumlahnya cukup, supaya satpam tidak bisa menebak siapa yang memberi nilai.
CREATE OR REPLACE FUNCTION public.list_my_guard_ratings()
RETURNS TABLE(guard_id UUID, period_month DATE, is_coordinator_rating BOOLEAN, stars NUMERIC, is_counted BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  WITH me AS (
    SELECT public.current_user_complex_id() AS complex_id,
           app.current_guard_id(public.current_user_complex_id()) AS guard_id
  ), mine AS (
    SELECT r.guard_id, r.period_month, r.is_coordinator_rating, r.stars, r.is_counted,
           count(*) FILTER (WHERE NOT r.is_coordinator_rating AND r.is_counted IS NOT FALSE)
             OVER (PARTITION BY r.period_month) AS votes
    FROM public.ratings r
    JOIN me ON r.complex_id = me.complex_id AND r.guard_id = me.guard_id
  )
  SELECT m.guard_id, m.period_month, m.is_coordinator_rating, m.stars, m.is_counted
  FROM mine m, me
  WHERE m.is_coordinator_rating
     OR (m.is_counted IS NOT FALSE
         AND m.votes >= app.complex_config_int(me.complex_id, 'minCitizenVotesForWeightedRating', 5))
  ORDER BY m.period_month DESC, m.is_coordinator_rating DESC, m.stars DESC;
$$;
REVOKE ALL ON FUNCTION public.list_my_guard_ratings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_guard_ratings() TO authenticated;


-- ---------------------------------------------------------------------------
-- H. Pengeluaran, tutup buku, laporan, dan rekonsiliasi
-- ---------------------------------------------------------------------------

-- Bulan yang sudah diterbitkan laporannya tidak boleh berubah angkanya. Bulan
-- berjalan dilewati supaya transaksi hari ini tidak pernah terhalang.
CREATE OR REPLACE FUNCTION app.trg_transactions_book_closed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  IF date_trunc('month', NEW.tx_date)::DATE < date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE
     AND EXISTS (
       SELECT 1 FROM public.published_reports pr
       WHERE pr.complex_id = NEW.complex_id
         AND pr.period_month = date_trunc('month', NEW.tx_date)::DATE
     ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka.';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_transactions_book_closed() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_transactions_book_closed ON public.transactions;
CREATE TRIGGER trg_transactions_book_closed
BEFORE INSERT ON public.transactions
FOR EACH ROW EXECUTE FUNCTION app.trg_transactions_book_closed();

CREATE OR REPLACE FUNCTION public.record_expense_idempotent(p_client_operation_id uuid, p_bank_account_id uuid, p_category text, p_amount_idr bigint, p_description text, p_tx_date date, p_proof_url text DEFAULT NULL::text, p_linked_component_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_existing JSONB;
  v_acc RECORD;
  v_tx_id UUID;
  v_current_balance BIGINT := 0;
  v_new_balance BIGINT := 0;
  v_result JSONB;
  v_needs_second BOOLEAN := FALSE;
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
  IF p_tx_date > (NOW() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_DATE' USING HINT = 'Tanggal pengeluaran tidak boleh di masa depan.';
  END IF;
  v_needs_second := p_amount_idr > app.complex_config_int(v_complex_id, 'expenseDualApprovalThresholdIdr', 1000000);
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
        AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL)
    ), 0);
  INSERT INTO transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date,
    description, proof_url, linked_component_id, requires_second_approval, input_by
  ) VALUES (
    v_complex_id, v_acc.id, 'expense', left(trim(COALESCE(p_category, 'Operasional')), 80), p_amount_idr,
    COALESCE(p_tx_date, (NOW() AT TIME ZONE 'Asia/Jakarta')::date), left(trim(p_description), 500),
    app.assert_own_upload(v_complex_id, 'expense-receipts', p_proof_url), p_linked_component_id, v_needs_second, v_user_id
  )
  RETURNING id INTO v_tx_id;
  -- Saldo baru berkurang setelah disetujui pengurus kedua.
  v_new_balance := v_current_balance - CASE WHEN v_needs_second THEN 0 ELSE p_amount_idr END;
  IF v_needs_second THEN
    PERFORM app.notify_committee(
      v_complex_id, ARRAY[v_user_id], 'Pengeluaran menunggu persetujuan kedua',
      format('%s %s. Buka Kas untuk menyetujui.', app.rupiah(p_amount_idr), left(trim(p_description), 80)),
      jsonb_build_object('type', 'expense_second_approval', 'transaction_id', v_tx_id)
    );
  END IF;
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
$function$;

CREATE OR REPLACE FUNCTION public.approve_second_expense(p_tx_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  SELECT * INTO v_tx FROM public.transactions WHERE id = p_tx_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Transaksi tidak ditemukan.';
  END IF;
  IF NOT v_tx.requires_second_approval THEN
    RAISE EXCEPTION 'INVALID_STATE' USING HINT = 'Pengeluaran ini tidak perlu persetujuan kedua.';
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
$function$;


ALTER TABLE public.published_reports
  ADD COLUMN IF NOT EXISTS total_income_idr BIGINT,
  ADD COLUMN IF NOT EXISTS total_expense_idr BIGINT,
  ADD COLUMN IF NOT EXISTS ending_balance_idr BIGINT;
ALTER TABLE public.reconciliations
  ADD COLUMN IF NOT EXISTS app_balance_idr BIGINT,
  ADD COLUMN IF NOT EXISTS photo_url TEXT;

-- Angka laporan bulanan dihitung server dari seluruh transaksi, dengan aturan
-- yang sama seperti ringkasan kas di aplikasi.
CREATE OR REPLACE FUNCTION app.month_cash_totals(
  p_complex_id UUID, p_month DATE,
  OUT income_idr BIGINT, OUT expense_idr BIGINT, OUT ending_balance_idr BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  WITH approved AS (
    SELECT t.* FROM public.transactions t
    WHERE t.complex_id = p_complex_id
      AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL)
      AND t.tx_date < (date_trunc('month', p_month) + INTERVAL '1 month')::DATE
  ),
  in_month AS (
    SELECT a.* FROM approved a
    WHERE a.tx_date >= date_trunc('month', p_month)::DATE
      AND a.reverses_transaction_id IS NULL
      AND a.category NOT IN ('Transfer Keluar', 'Transfer Masuk', 'Transfer antar rekening')
      AND NOT EXISTS (
        SELECT 1 FROM public.transactions r WHERE r.reverses_transaction_id = a.id
      )
  )
  SELECT
    COALESCE((SELECT SUM(amount_idr) FROM in_month WHERE tx_type = 'income'), 0)::BIGINT,
    COALESCE((SELECT SUM(amount_idr) FROM in_month WHERE tx_type = 'expense'), 0)::BIGINT,
    (COALESCE((SELECT SUM(ob.amount_idr) FROM public.opening_balances ob
               JOIN public.bank_accounts ba ON ba.id = ob.bank_account_id
               WHERE ba.complex_id = p_complex_id), 0)
     + COALESCE((SELECT SUM(CASE WHEN tx_type = 'expense' THEN -amount_idr ELSE amount_idr END) FROM approved), 0))::BIGINT;
$$;
REVOKE ALL ON FUNCTION app.month_cash_totals(UUID, DATE) FROM PUBLIC, anon, authenticated;

UPDATE public.published_reports pr
SET (total_income_idr, total_expense_idr, ending_balance_idr) =
    (SELECT t.income_idr, t.expense_idr, t.ending_balance_idr
     FROM app.month_cash_totals(pr.complex_id, pr.period_month) t)
WHERE pr.total_income_idr IS NULL;

CREATE OR REPLACE FUNCTION public.close_monthly_book(p_month DATE, p_notes TEXT DEFAULT NULL)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_totals RECORD;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat menutup buku.';
  END IF;
  -- Menutup bulan berjalan menghalangi pencatatan iuran sampai akhir bulan.
  IF v_month IS NULL OR v_month >= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE THEN
    RAISE EXCEPTION 'MONTH_NOT_ENDED'
      USING HINT = 'Buku bulan ini baru bisa ditutup setelah bulannya selesai.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.transactions t
    WHERE t.complex_id = v_complex_id
      AND t.requires_second_approval AND t.second_approved_by IS NULL
      AND date_trunc('month', t.tx_date)::DATE = v_month
  ) THEN
    RAISE EXCEPTION 'PENDING_APPROVALS'
      USING HINT = 'Masih ada pengeluaran bulan itu yang menunggu persetujuan kedua.';
  END IF;

  SELECT * INTO v_totals FROM app.month_cash_totals(v_complex_id, v_month);
  INSERT INTO public.published_reports AS pr (
    complex_id, period_month, notes, published_by,
    total_income_idr, total_expense_idr, ending_balance_idr
  ) VALUES (
    v_complex_id, v_month, NULLIF(left(btrim(COALESCE(p_notes, '')), 500), ''), v_user_id,
    v_totals.income_idr, v_totals.expense_idr, v_totals.ending_balance_idr
  )
  ON CONFLICT (complex_id, period_month) DO UPDATE
  SET notes = EXCLUDED.notes,
      published_by = EXCLUDED.published_by,
      total_income_idr = EXCLUDED.total_income_idr,
      total_expense_idr = EXCLUDED.total_expense_idr,
      ending_balance_idr = EXCLUDED.ending_balance_idr,
      -- Angka berubah berarti pemeriksaan kas lama tidak berlaku lagi.
      audited_by = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_by END,
      audited_at = CASE WHEN (pr.total_income_idr, pr.total_expense_idr, pr.ending_balance_idr)
        IS NOT DISTINCT FROM (EXCLUDED.total_income_idr, EXCLUDED.total_expense_idr, EXCLUDED.ending_balance_idr)
        THEN pr.audited_at END
  RETURNING pr.id INTO v_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'reports', 'Tutup buku ' || to_char(v_month, 'YYYY-MM'),
          'published_reports', v_id,
          jsonb_build_object('masuk', v_totals.income_idr, 'keluar', v_totals.expense_idr, 'saldo', v_totals.ending_balance_idr));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_report_audited(p_report_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Laporan tidak ditemukan. Muat ulang halaman.';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_reconciliation_audited(p_rec_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rekonsiliasi tidak ditemukan. Muat ulang halaman.';
  END IF;
END;
$function$;

-- Foto kas atau layar saldo ikut tersimpan. Aplikasi lama yang tidak mengirim
-- p_photo_path tetap diterima.
DROP FUNCTION IF EXISTS public.submit_reconciliation(uuid, bigint, text);
CREATE OR REPLACE FUNCTION public.submit_reconciliation(p_account_id uuid, p_bank_statement_balance_idr bigint, p_variance_note text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  IF p_bank_statement_balance_idr IS NULL OR p_bank_statement_balance_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Saldo mutasi/hitung fisik tidak valid.';
  END IF;
  INSERT INTO public.reconciliations (complex_id, bank_account_id, statement_balance_idr, app_balance_idr, variance_note, submitted_by, photo_url)
  VALUES (v_complex_id, p_account_id, p_bank_statement_balance_idr, COALESCE(app.bank_account_balance(p_account_id), 0), left(NULLIF(btrim(COALESCE(p_variance_note, '')), ''), 500), v_user_id,
          app.assert_own_upload(v_complex_id, 'expense-receipts', p_photo_path))
  RETURNING id INTO v_rec_id;
  RETURN v_rec_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.submit_reconciliation(uuid, bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_reconciliation(uuid, bigint, text, text) TO authenticated;


-- ---------------------------------------------------------------------------
-- I. Sanggahan pembayaran yang ditolak
-- ---------------------------------------------------------------------------
ALTER TABLE public.payment_disputes
  ADD COLUMN IF NOT EXISTS decision_note TEXT,
  ADD COLUMN IF NOT EXISTS decided_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS decided_at TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.submit_payment_dispute(p_payment_id uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pay RECORD;
  v_clean TEXT := left(btrim(COALESCE(p_reason, '')), 300);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF length(v_clean) < 10 THEN
    RAISE EXCEPTION 'INVALID_REASON: Alasan sanggahan minimal 10 karakter.';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Pembayaran tidak ditemukan.';
  END IF;
  IF v_pay.status <> 'rejected' THEN
    RAISE EXCEPTION 'NOT_REJECTED: Hanya pembayaran yang ditolak yang dapat disanggah.';
  END IF;

  -- AB-19: satu sanggahan per pembayaran.
  IF EXISTS (
    SELECT 1 FROM public.payment_disputes d
    WHERE d.complex_id = v_complex_id AND d.payment_id = p_payment_id
  ) THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  INSERT INTO public.payment_disputes (complex_id, payment_id, user_id, reason)
  VALUES (v_complex_id, p_payment_id, v_user_id, v_clean)
  ON CONFLICT (complex_id, payment_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'DISPUTE_EXISTS'
      USING HINT = 'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.';
  END IF;

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id], 'Sanggahan pembayaran iuran',
    'Warga menyanggah bukti bayar yang ditolak. Buka verifikasi pembayaran untuk menjawab.',
    jsonb_build_object('type', 'payment_dispute', 'payment_id', p_payment_id)
  );
  RETURN v_id;
END;
$function$;


-- Diterima: bukti kembali ke antrean verifikasi (uang belum dihitung masuk).
-- Ditolak: warga mendapat alasan pengurus.
CREATE OR REPLACE FUNCTION public.decide_payment_dispute(p_dispute_id UUID, p_accept BOOLEAN, p_note TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_note TEXT := NULLIF(left(btrim(COALESCE(p_note, '')), 300), '');
  v_accept BOOLEAN := COALESCE(p_accept, FALSE);
  v_disp RECORD;
  v_pay RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus komplek yang dapat menjawab sanggahan pembayaran.';
  END IF;
  SELECT * INTO v_disp FROM public.payment_disputes
  WHERE id = p_dispute_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Sanggahan tidak ditemukan.';
  END IF;
  IF v_disp.status <> 'open' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Sanggahan ini sudah dijawab.';
  END IF;
  SELECT * INTO v_pay FROM public.payments WHERE id = v_disp.payment_id FOR UPDATE;
  IF v_pay.submitted_by = v_user_id OR v_disp.user_id = v_user_id OR EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Sanggahan rumah sendiri harus dijawab pengurus lain.';
  END IF;
  IF NOT v_accept AND v_note IS NULL THEN
    RAISE EXCEPTION 'EMPTY_REASON' USING HINT = 'Tulis alasan supaya warga tahu apa yang harus diperbaiki.';
  END IF;

  IF v_accept THEN
    IF v_pay.status <> 'rejected' THEN
      RAISE EXCEPTION 'INVALID_STATE' USING HINT = 'Pembayaran ini sudah tidak berstatus ditolak.';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.bills b
      WHERE b.complex_id = v_complex_id AND b.house_id = v_pay.house_id
        AND b.billing_month = ANY(v_pay.billing_months)
        AND b.status = 'unpaid' AND b.created_at <= v_pay.created_at
    ) THEN
      RAISE EXCEPTION 'NOTHING_TO_PAY'
        USING HINT = 'Tagihan bulan itu sudah lunas atau sedang diverifikasi lewat bukti lain. Tolak sanggahan ini dengan penjelasan.';
    END IF;
    BEGIN
      UPDATE public.payments
      SET status = 'pending', rejection_reason = NULL, verified_by = NULL, verified_at = NULL
      WHERE id = v_pay.id;
    EXCEPTION WHEN unique_violation THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = 'Bukti atau nomor referensi yang sama sudah dipakai pembayaran lain.';
    END;
    UPDATE public.bills
    SET status = 'pending_verification'
    WHERE complex_id = v_complex_id AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'unpaid' AND created_at <= v_pay.created_at;
  END IF;

  UPDATE public.payment_disputes
  SET status = CASE WHEN v_accept THEN 'resolved' ELSE 'rejected' END,
      decision_note = v_note, decided_by = v_user_id, decided_at = NOW()
  WHERE id = v_disp.id;
  PERFORM app.notify_user(
    v_complex_id, v_disp.user_id,
    CASE WHEN v_accept THEN 'Sanggahan pembayaran diterima' ELSE 'Sanggahan pembayaran ditolak' END,
    CASE WHEN v_accept THEN 'Bukti bayar Anda diperiksa lagi oleh pengurus.' ELSE v_note END,
    jsonb_build_object('type', 'payment_dispute_decided', 'payment_id', v_pay.id)
  );
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, 'Pengurus', 'payments',
          CASE WHEN v_accept THEN 'Terima sanggahan pembayaran' ELSE 'Tolak sanggahan pembayaran' END,
          'payment_disputes', v_disp.id, jsonb_build_object('catatan', v_note));
END;
$$;
REVOKE ALL ON FUNCTION public.decide_payment_dispute(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_payment_dispute(UUID, BOOLEAN, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- J. Analitik jadwal satpam
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.guard_schedule_analytics(p_month date)
 RETURNS TABLE(guard_id uuid, guard_name text, guard_type text, shift_date date, shift_code text, shift_label text, planned boolean, attended_fraction numeric, is_substitute boolean, login_at timestamp with time zone, logout_at timestamp with time zone, late_minutes integer, status text, rounds_expected integer, rounds_valid integer, rounds_missed integer, checkpoint_photos_expected integer, checkpoint_photos_done integer, tasks_assigned integer, tasks_done integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_is_committee BOOLEAN := FALSE;
  v_caller_guard_id UUID := NULL;
  v_month_start DATE;
  v_month_end DATE;
  v_late_tolerance INT := 15;
  v_active_checkpoints INT := 3;
  v_min_photos_per_cp INT := 3;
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
  v_min_photos_per_cp := GREATEST(app.complex_config_int(v_complex_id, 'patrolMinPhotosPerCheckpoint', 3), 1);
  RETURN QUERY
  WITH planned_rows AS (
    SELECT sa.guard_id AS g_id, sa.id AS assignment_id, sa.shift_date AS s_date, s.code AS s_code, s.label AS s_label,
           s.start_hour, s.end_hour,
           -- Shift yang dipindahkan: jadwal milik satpam semula, yang jaga pengganti.
           (sa.planned_guard_id IS NULL) AS is_planned,
           (sa.planned_guard_id IS NOT NULL) AS row_is_sub,
           att.id AS att_id, att.login_at AS att_login, att.logout_at AS att_logout,
           COALESCE(att.shift_fraction, 0)::NUMERIC AS att_fraction,
           EXISTS (SELECT 1 FROM public.leave_requests lr WHERE lr.complex_id = v_complex_id AND lr.assignment_id = sa.id AND lr.guard_id = sa.guard_id AND lr.status = 'approved') AS has_approved_leave
    FROM public.shift_assignments sa
    JOIN public.shifts s ON s.id = sa.shift_id
    -- Masuk lagi setelah tidak sengaja keluar tetap satu kehadiran.
    LEFT JOIN LATERAL (
      SELECT (array_agg(x.id ORDER BY x.login_at))[1] AS id,
             min(x.login_at) AS login_at,
             CASE WHEN bool_or(x.logout_at IS NULL) THEN NULL ELSE max(x.logout_at) END AS logout_at,
             max(x.shift_fraction) AS shift_fraction
      FROM public.attendance x
      WHERE x.complex_id = v_complex_id AND x.assignment_id = sa.id AND x.guard_id = sa.guard_id
        AND x.hijack_reported_at IS NULL
      HAVING count(*) > 0
    ) att ON TRUE
    WHERE sa.complex_id = v_complex_id AND sa.is_published = TRUE AND sa.is_weekly_off_slot = FALSE
      AND sa.guard_id IS NOT NULL AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  replaced_rows AS (
    SELECT sa.planned_guard_id AS g_id, sa.id AS assignment_id, sa.shift_date AS s_date, s.code AS s_code, s.label AS s_label,
           s.start_hour, s.end_hour, TRUE AS is_planned, FALSE AS row_is_sub,
           NULL::UUID AS att_id, NULL::TIMESTAMPTZ AS att_login, NULL::TIMESTAMPTZ AS att_logout,
           0::NUMERIC AS att_fraction, TRUE AS has_approved_leave
    FROM public.shift_assignments sa
    JOIN public.shifts s ON s.id = sa.shift_id
    WHERE sa.complex_id = v_complex_id AND sa.is_published = TRUE AND sa.is_weekly_off_slot = FALSE
      AND sa.planned_guard_id IS NOT NULL AND sa.planned_guard_id IS DISTINCT FROM sa.guard_id
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
      AND NOT EXISTS (
        SELECT 1 FROM public.attendance x
        WHERE x.assignment_id = sa.id AND x.guard_id = sa.planned_guard_id AND x.hijack_reported_at IS NULL
      )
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
      AND sa.guard_id IS DISTINCT FROM att.guard_id
      AND sa.shift_date BETWEEN v_month_start AND v_month_end
  ),
  combined AS (
    SELECT * FROM planned_rows UNION ALL SELECT * FROM replaced_rows UNION ALL SELECT * FROM substitute_rows
  ),
  enriched AS (
    SELECT c.*, u.full_name AS g_name, g.guard_type AS g_type, g.user_id AS g_user_id,
      ((c.s_date + make_interval(hours => c.start_hour)) AT TIME ZONE 'Asia/Jakarta') AS shift_start_ts,
      (((CASE WHEN c.end_hour <= c.start_hour THEN c.s_date + 1 ELSE c.s_date END) + make_interval(hours => c.end_hour)) AT TIME ZONE 'Asia/Jakarta') AS shift_end_ts,
      COALESCE((SELECT COUNT(*)::INT FROM public.patrol_rounds pr WHERE pr.complex_id = v_complex_id AND pr.assignment_id = c.assignment_id AND pr.guard_id = c.g_id AND pr.status IN ('valid', 'flagged', 'excused_incident', 'excused_weather')), 0) AS r_valid,
      COALESCE((SELECT COUNT(*)::INT FROM public.patrol_rounds pr WHERE pr.complex_id = v_complex_id AND pr.assignment_id = c.assignment_id AND pr.guard_id = c.g_id AND pr.status = 'missed'), 0) AS r_missed,
      COALESCE((SELECT COUNT(*)::INT FROM app.patrol_windows(c.assignment_id)), 0) AS r_windows,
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
      WHEN e.row_is_sub AND e.att_id IS NOT NULL THEN 'pengganti'
      WHEN e.att_id IS NOT NULL THEN CASE WHEN EXTRACT(EPOCH FROM (e.att_login - e.shift_start_ts)) / 60.0 > v_late_tolerance THEN 'telat' ELSE 'hadir' END
      WHEN e.has_approved_leave THEN 'izin'
      WHEN (e.shift_end_ts + INTERVAL '30 minutes') < NOW() THEN 'bolos'
      ELSE 'akan_datang'
    END,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(e.r_windows, e.r_valid + e.r_missed) ELSE 0 END,
    e.r_valid, e.r_missed,
    CASE WHEN e.att_id IS NOT NULL THEN GREATEST(e.r_windows, e.r_valid + e.r_missed) * v_active_checkpoints * v_min_photos_per_cp ELSE 0 END,
    e.p_done, e.t_assigned, e.t_done
  FROM enriched e ORDER BY e.s_date ASC, e.g_name ASC;
END;
$function$;


-- ---------------------------------------------------------------------------
-- K. Sinkron perubahan
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['patrol_disputes', 'payment_disputes', 'published_reports', 'reconciliations',
                           'extra_activities', 'cash_advances', 'payslips', 'ratings', 'guard_rates']
  LOOP
    EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()', t);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', 'trg_' || t || '_updated_at', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at()',
                   'trg_' || t || '_updated_at', t);
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_changes_since(p_since timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_is_committee BOOLEAN;
  v_is_guard BOOLEAN;
  v_since TIMESTAMPTZ := COALESCE(p_since, to_timestamp(0)) - INTERVAL '2 minutes';
  v_tables TEXT[] := ARRAY[]::TEXT[];
  v_slices TEXT[] := ARRAY[]::TEXT[];
  v_has_row BOOLEAN;
  v_check RECORD;
  v_col TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_is_committee := app.is_any_committee(v_complex_id);
  v_is_guard := app.is_guard_session(v_complex_id);

  -- Pembayaran warga: hanya rumah sendiri, kecuali pengurus.
  IF NOT v_is_guard OR v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.complex_id = v_complex_id
        AND p.updated_at > v_since
        AND (
          v_is_committee
          OR EXISTS (
            SELECT 1 FROM public.house_members hm
            WHERE hm.house_id = p.house_id
              AND hm.user_id = v_user_id
              AND hm.is_active = TRUE
          )
        )
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'payments');
      v_slices := array_append(v_slices, 'paymentsAndBills');
    END IF;
  END IF;

  -- Tabel lain: (tabel, slice aplikasi, siapa yang perlu tahu).
  --   all       : semua sesi di komplek
  --   no_guard  : warga dan pengurus (bukan HP Pos / satpam murni)
  --   guard     : satpam, HP Pos, dan pengurus
  --   committee : pengurus saja
  FOR v_check IN
    SELECT * FROM (VALUES
      ('attendance', 'attendance', 'all'),
      ('emergency_alerts', 'emergency', 'all'),
      ('bills', 'paymentsAndBills', 'no_guard'),
      ('legacy_bill_disputes', 'paymentsAndBills', 'no_guard'),
      ('payment_disputes', 'paymentsAndBills', 'no_guard'),
      ('transactions', 'finance', 'no_guard'),
      ('published_reports', 'finance', 'no_guard'),
      ('reconciliations', 'finance', 'no_guard'),
      ('bank_accounts', 'finance', 'no_guard'),
      ('opening_balances', 'finance', 'no_guard'),
      ('fee_components', 'finance', 'no_guard'),
      ('fee_rates', 'finance', 'no_guard'),
      ('houses', 'residents', 'all'),
      ('house_members', 'residents', 'all'),
      ('users', 'residents', 'all'),
      ('registration_requests', 'residents', 'committee'),
      ('shifts', 'schedule', 'all'),
      ('shift_assignments', 'schedule', 'all'),
      ('shift_offers', 'schedule', 'all'),
      ('patrol_rounds', 'patrol', 'guard'),
      ('patrol_photos', 'patrol', 'guard'),
      ('extra_activities', 'patrol', 'guard'),
      ('point_ledger', 'patrol', 'guard'),
      ('patrol_disputes', 'patrol', 'guard'),
      ('cash_advances', 'patrol', 'guard'),
      ('payslips', 'patrol', 'guard'),
      ('ratings', 'patrol', 'guard'),
      ('house_watches', 'houseWatch', 'guard'),
      ('house_watch_checks', 'houseWatch', 'guard'),
      ('announcements', 'community', 'all'),
      ('complaints', 'community', 'all'),
      ('links', 'community', 'all'),
      ('guards', 'governance', 'all'),
      ('guard_rates', 'governance', 'guard'),
      ('checkpoints', 'governance', 'all'),
      ('configurations', 'governance', 'all'),
      ('committee_terms', 'governance', 'all'),
      ('complex_invites', 'governance', 'committee')
    ) AS t(tbl, slice, audience)
  LOOP
    CONTINUE WHEN v_check.slice = ANY(v_slices);
    CONTINUE WHEN v_check.audience = 'no_guard' AND v_is_guard AND NOT v_is_committee;
    CONTINUE WHEN v_check.audience = 'guard' AND NOT (v_is_guard OR v_is_committee);
    CONTINUE WHEN v_check.audience = 'committee' AND NOT v_is_committee;

    SELECT c.column_name INTO v_col
    FROM information_schema.columns c
    WHERE c.table_schema = 'public' AND c.table_name = v_check.tbl
      AND c.column_name IN ('updated_at', 'created_at')
    ORDER BY (c.column_name = 'updated_at') DESC
    LIMIT 1;
    CONTINUE WHEN v_col IS NULL;

    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.%I WHERE complex_id = $1 AND %I > $2)',
      v_check.tbl, v_col
    ) INTO v_has_row USING v_complex_id, v_since;
    IF v_has_row THEN
      v_tables := array_append(v_tables, v_check.tbl);
      v_slices := array_append(v_slices, v_check.slice);
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'server_time', NOW(),
    'changed_tables', to_jsonb(v_tables),
    'changed_slices', (
      SELECT COALESCE(jsonb_agg(DISTINCT s ORDER BY s), '[]'::jsonb)
      FROM unnest(v_slices) AS s
    )
  );
END;
$function$;


-- ---------------------------------------------------------------------------
-- L. Foto bukti yang selama ini tidak sampai ke pengurus atau warga
-- ---------------------------------------------------------------------------
-- Satu kiriman bisa berisi beberapa struk. Dulu hanya foto pertama yang sampai
-- ke server; sisanya ditempel di sini setelah kiriman tercatat.
ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS extra_proof_urls TEXT[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS extra_proof_sha256 TEXT[] NOT NULL DEFAULT '{}';

CREATE OR REPLACE FUNCTION public.attach_payment_proofs(p_payment_id UUID, p_items JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_payment RECORD;
  v_item JSONB;
  v_urls TEXT[] := '{}';
  v_hashes TEXT[] := '{}';
  v_reused INT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 9 THEN
    RAISE EXCEPTION 'INVALID_ITEMS' USING HINT = 'Maksimal 10 foto struk dalam satu kiriman.';
  END IF;
  SELECT p.id, p.extra_proof_urls INTO v_payment
  FROM public.payments p
  WHERE p.id = p_payment_id AND p.complex_id = v_complex_id AND p.submitted_by = v_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND' USING HINT = 'Kiriman bukti ini tidak ditemukan.';
  END IF;
  -- Kiriman ulang dari antrean offline: foto sudah tercatat.
  IF cardinality(v_payment.extra_proof_urls) > 0 THEN
    RETURN;
  END IF;
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    IF NULLIF(btrim(COALESCE(v_item ->> 'path', '')), '') IS NULL THEN
      RAISE EXCEPTION 'INVALID_PHOTO_PATH' USING HINT = 'Foto struk tidak valid. Kirim ulang fotonya.';
    END IF;
    v_urls := v_urls || app.assert_own_upload(v_complex_id, 'payment-proofs', v_item ->> 'path');
    IF NULLIF(btrim(COALESCE(v_item ->> 'sha256', '')), '') IS NOT NULL THEN
      v_hashes := v_hashes || left(btrim(v_item ->> 'sha256'), 128);
    END IF;
  END LOOP;
  SELECT count(*) INTO v_reused
  FROM unnest(v_hashes) h
  WHERE EXISTS (
    SELECT 1 FROM public.payments o
    WHERE o.complex_id = v_complex_id AND o.id <> p_payment_id AND o.status <> 'rejected'
      AND (o.proof_sha256 = h OR h = ANY (o.extra_proof_sha256))
  );
  UPDATE public.payments p
  SET extra_proof_urls = v_urls,
      extra_proof_sha256 = v_hashes,
      is_flagged_suspicious = p.is_flagged_suspicious OR v_reused > 0,
      suspicious_reason = CASE WHEN v_reused > 0
        THEN concat_ws('; ', p.suspicious_reason, format('%s foto struk sudah pernah dikirim sebelumnya', v_reused))
        ELSE p.suspicious_reason END
  WHERE p.id = p_payment_id;
END;
$$;
REVOKE ALL ON FUNCTION public.attach_payment_proofs(UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.attach_payment_proofs(UUID, JSONB) TO authenticated;

-- Warga yang menitipkan rumah boleh melihat foto cek rumahnya sendiri. RLS
-- house_watch_checks tetap membatasi barisnya ke penghuni rumah itu.
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_house_watch_read ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_house_watch_read ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id = 'patrol-photos'
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND EXISTS (
          SELECT 1 FROM public.house_watch_checks c
          JOIN public.house_members hm ON hm.house_id = c.house_id
          WHERE c.complex_id = (SELECT public.current_user_complex_id())
            AND c.photo_url = objects.name
            AND hm.user_id = (SELECT public.current_app_user_id())
            AND hm.is_active = TRUE
        )
      )
    $pol$;
  END IF;
END $$;
CREATE INDEX IF NOT EXISTS house_watch_checks_photo_idx
  ON public.house_watch_checks (complex_id, photo_url) WHERE photo_url IS NOT NULL;

-- ---------------------------------------------------------------------------
-- M. Keluhan, aktivitas tambahan, darurat, dan nilai koordinator.
--    * Keluhan keamanan tersimpan sebagai "Keamanan", sedangkan pagarnya
--      membandingkan "keamanan": satpam bisa menutup keluhan tentang dirinya.
--    * Keluhan baru, penugasan, dan pembukaan ulang tidak memberi tahu siapa pun.
--    * Kiriman ulang aktivitas yang sudah diterima ditolak setelah 24 jam.
--    * Alarm darurat ditandai "satpam menuju lokasi" dari absen yang lupa
--      ditutup berhari-hari lalu.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.submit_complaint(p_house_id uuid, p_category text, p_description text, p_is_anonymous boolean DEFAULT false, p_location_label text DEFAULT NULL::text, p_before_photo_url text DEFAULT NULL::text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := left(trim(COALESCE(p_category, 'umum')), 60);
  v_anon BOOLEAN := COALESCE(p_is_anonymous, FALSE);
  v_norm TEXT;
  v_anon_count INTEGER;
  v_today_count INTEGER;
  v_photo TEXT;
  v_dup RECORD;
  v_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'submit_complaint'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- Kunci per akun supaya dua kiriman bersamaan tidak sama-sama lolos batas.
  PERFORM pg_advisory_xact_lock(hashtext('submit_complaint:' || v_user_id::text));

  -- AB-15: keluhan serupa dari akun yang sama dalam 24 jam digabung ke yang lama.
  v_norm := app.normalize_complaint_text(v_desc);
  SELECT c.id, c.status INTO v_dup
  FROM public.complaints c
  LEFT JOIN app.complaint_reporters cr ON cr.complaint_id = c.id
  WHERE c.complex_id = v_complex_id
    AND COALESCE(c.reporter_user_id, cr.user_id) = v_user_id
    AND c.created_at > NOW() - INTERVAL '24 hours'
    AND c.status IN ('received', 'in_progress')
    AND c.category = v_cat
    AND c.house_id IS NOT DISTINCT FROM p_house_id
    AND c.is_anonymous = v_anon
    AND (
      app.normalize_complaint_text(c.description) = v_norm
      OR left(app.normalize_complaint_text(c.description), 30) = left(v_norm, 30)
    )
  ORDER BY c.created_at DESC
  LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'complaint_id', v_dup.id,
      'status', v_dup.status,
      'duplicate', TRUE
    );
  END IF;

  -- AB-15: maks 5 keluhan per akun per hari (WIB). Pengurus inti tidak dibatasi.
  IF NOT app.is_executive_committee(v_complex_id) THEN
    SELECT COUNT(*) INTO v_today_count
    FROM public.complaints c
    LEFT JOIN app.complaint_reporters cr ON cr.complaint_id = c.id
    WHERE c.complex_id = v_complex_id
      AND COALESCE(c.reporter_user_id, cr.user_id) = v_user_id
      AND (c.created_at AT TIME ZONE 'Asia/Jakarta')::date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
    IF v_today_count >= 5 THEN
      RAISE EXCEPTION 'RATE_LIMITED'
        USING HINT = 'Batas 5 keluhan per hari sudah tercapai. Tambahkan keterangan ke keluhan yang sudah ada, atau kirim lagi besok.';
    END IF;
  END IF;

  IF v_anon THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM app.complaint_reporters cr
    WHERE cr.complex_id = v_complex_id
      AND cr.user_id = v_user_id
      AND date_trunc('month', cr.created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  -- AB-15: foto harus file keluhan milik akun ini.
  v_photo := app.assert_complaint_photo(v_complex_id, p_before_photo_url, v_anon);

  INSERT INTO complaints (
    complex_id, house_id, reporter_user_id, is_anonymous, category,
    description, location_label, before_photo_url, status
  ) VALUES (
    v_complex_id, p_house_id,
    CASE WHEN v_anon THEN NULL ELSE v_user_id END,
    v_anon,
    v_cat, left(v_desc, 2000),
    CASE WHEN v_anon THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    v_photo,
    'received'
  )
  RETURNING id INTO v_id;

  IF v_anon THEN
    INSERT INTO app.complaint_reporters (complaint_id, complex_id, user_id)
    VALUES (v_id, v_complex_id, v_user_id);
  END IF;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, v_id, NULL, 'received', 'Laporan diterima',
    CASE WHEN v_anon THEN NULL ELSE v_user_id END
  );

  PERFORM app.notify_committee(
    v_complex_id,
    CASE WHEN v_anon THEN ARRAY[]::UUID[] ELSE ARRAY[v_user_id] END,
    'Keluhan baru',
    format('Ada keluhan baru: %s. Buka untuk membaca dan menugaskan satpam.', v_cat),
    jsonb_build_object('type', 'complaint_submitted', 'complaint_id', v_id)
  );

  v_result := jsonb_build_object('complaint_id', v_id, 'status', 'received');

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'submit_complaint', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.assign_complaint(p_complaint_id uuid, p_guard_id uuid, p_note text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id AND g.is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Satpam tidak ditemukan di komplek ini.';
  END IF;
  SELECT status INTO v_old_status FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  IF v_old_status NOT IN ('received', 'in_progress') THEN
    RAISE EXCEPTION 'ALREADY_CLOSED'
      USING HINT = 'Keluhan ini sudah ditutup. Buka lagi keluhannya bila masih perlu ditangani.';
  END IF;
  UPDATE public.complaints SET status = 'in_progress', assigned_to = v_guard_user_id
  WHERE id = p_complaint_id AND complex_id = v_complex_id;
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_old_status, 'in_progress',
          COALESCE(NULLIF(btrim(p_note), ''), 'Ditugaskan ke satpam ' || v_guard_name), v_user_id);
  -- Peran 'pos' menjangkau HP Pos dan HP pribadi satpam.
  INSERT INTO public.notification_outbox (complex_id, recipient_role, channel, title, body, payload)
  VALUES (v_complex_id, 'pos', 'umum', 'Tugas keluhan baru',
          format('Ada keluhan yang ditugaskan ke %s. Buka Tugas Keluhan untuk melihatnya.', v_guard_name),
          jsonb_build_object('type', 'complaint_assigned', 'complaint_id', p_complaint_id));
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'assigned_guard_id', p_guard_id,
                            'assigned_to', v_guard_user_id, 'status', 'in_progress');
END;
$function$;

CREATE OR REPLACE FUNCTION public.reopen_complaint(p_complaint_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_row public.complaints%ROWTYPE;
  v_reporter_id UUID;
  v_is_exec BOOLEAN;
  v_reopen_count INTEGER;
  v_resolved_at TIMESTAMPTZ;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak valid.';
  END IF;
  SELECT * INTO v_row
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;
  v_reporter_id := app.complaint_reporter_id(p_complaint_id);
  v_is_exec := COALESCE(app.is_executive_committee(v_complex_id), FALSE);
  IF NOT (v_reporter_id = v_user_id OR v_is_exec) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pelapor atau pengurus yang dapat membuka ulang keluhan.';
  END IF;

  -- AB-15: yang dibuka ulang hanya keluhan yang sudah selesai.
  IF v_row.status NOT IN ('resolved', 'rejected') THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_CLOSED'
      USING HINT = 'Keluhan ini masih diproses, jadi belum perlu dibuka ulang.';
  END IF;

  IF NOT v_is_exec THEN
    SELECT COUNT(*) INTO v_reopen_count
    FROM public.complaint_history h
    WHERE h.complaint_id = p_complaint_id
      AND h.old_status IN ('resolved', 'rejected')
      AND h.new_status = 'in_progress';
    IF v_reopen_count >= 3 THEN
      RAISE EXCEPTION 'REOPEN_LIMIT'
        USING HINT = 'Keluhan ini sudah dibuka ulang 3 kali. Buat keluhan baru atau hubungi pengurus langsung.';
    END IF;

    SELECT MAX(h.changed_at) INTO v_resolved_at
    FROM public.complaint_history h
    WHERE h.complaint_id = p_complaint_id
      AND h.new_status IN ('resolved', 'rejected');
    IF COALESCE(v_resolved_at, v_row.created_at) < NOW() - INTERVAL '14 days' THEN
      RAISE EXCEPTION 'REOPEN_TOO_LATE'
        USING HINT = 'Keluhan yang selesai lebih dari 14 hari tidak bisa dibuka ulang. Buat keluhan baru.';
    END IF;
  END IF;

  UPDATE public.complaints SET status = 'in_progress' WHERE id = p_complaint_id AND complex_id = v_complex_id;
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_row.status, 'in_progress',
          COALESCE(NULLIF(btrim(p_reason), ''), 'Keluhan dibuka ulang oleh pelapor/pengurus.'),
          -- Pelapor keluhan tanpa nama tidak ditulis ke riwayat.
          CASE WHEN v_row.is_anonymous AND NOT v_is_exec THEN NULL ELSE v_user_id END);
  PERFORM app.notify_committee(
    v_complex_id,
    CASE WHEN v_is_exec THEN ARRAY[v_user_id] ELSE ARRAY[]::UUID[] END,
    'Keluhan dibuka lagi',
    format('Keluhan %s belum tuntas menurut pelapor dan dibuka lagi.', v_row.category),
    jsonb_build_object('type', 'complaint_reopened', 'complaint_id', p_complaint_id)
  );
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'in_progress');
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
    IF lower(btrim(COALESCE(v_category, ''))) = 'keamanan' THEN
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
  PERFORM app.assert_own_upload(v_complex_id, 'complaints', p_after_photo_url);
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

CREATE OR REPLACE FUNCTION public.submit_extra_activity_idempotent(p_client_operation_id uuid, p_guard_id uuid, p_activity_type text, p_notes text, p_before_photo_url text, p_after_photo_url text, p_client_captured_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_receipt_user_id UUID;
  v_existing_id UUID;
  v_max_per_day INT := 2;
  v_points INT := 5;
  v_captured_at TIMESTAMPTZ;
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

  -- Kiriman ulang yang sudah diterima dijawab lebih dulu, juga setelah 24 jam.
  v_receipt_user_id := COALESCE(v_user_id, v_guard_user_id);
  SELECT (result_payload ->> 'activity_id')::UUID INTO v_existing_id FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id AND operation_type = 'extra_activity'
    AND COALESCE(user_id, '00000000-0000-0000-0000-000000000000'::UUID) = COALESCE(v_receipt_user_id, '00000000-0000-0000-0000-000000000000'::UUID)
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN jsonb_build_object('activity_id', v_existing_id, 'idempotent_hit', TRUE);
  END IF;

  -- AB-27: jam dari HP hanya boleh mundur paling lama 24 jam (antrean
  -- offline) dan tidak boleh di masa depan.
  v_captured_at := COALESCE(p_client_captured_at, NOW());
  IF v_captured_at < NOW() - INTERVAL '24 hours' OR v_captured_at > NOW() + INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'INVALID_DATE'
      USING HINT = 'Laporan aktivitas hanya bisa dikirim paling lama 24 jam setelah kegiatan. Minta pengurus mencatat yang lebih lama.';
  END IF;
  v_captured_at := LEAST(v_captured_at, NOW());

  -- AB-27: akun satpam itu sendiri, pengurus inti, atau HP Pos tempat satpam
  -- itu masuk shift saat aktivitas difoto (antrean offline boleh terkirim
  -- setelah shift selesai, asal masih dalam 24 jam).
  IF NOT (
    p_guard_id = app.current_guard_id(v_complex_id)
    OR app.is_executive_committee(v_complex_id)
    OR app.acting_for_guard(v_complex_id, p_guard_id)
    OR (app.is_pos_device(v_complex_id) AND EXISTS (
      SELECT 1 FROM public.attendance a
      WHERE a.complex_id = v_complex_id
        AND a.guard_id = p_guard_id
        AND a.session_sub IS NOT NULL
        AND a.session_sub = app.current_sub()
        AND a.login_at <= v_captured_at + INTERVAL '10 minutes'
        AND a.logout_at IS NOT NULL
        AND a.logout_at >= v_captured_at - INTERVAL '10 minutes'
    ))
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Aktivitas hanya bisa dilaporkan oleh satpam itu sendiri, HP Pos tempat dia masuk shift, atau pengurus.';
  END IF;

  IF NULLIF(btrim(p_before_photo_url), '') IS NULL OR NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto before dan after wajib dilampirkan.';
  END IF;
  -- Batas dan poin sama dengan yang tampil di aplikasi (complex_config).
  v_max_per_day := app.complex_config_int(v_complex_id, 'maxExtraActivitiesPerDay', COALESCE((
    SELECT (config_value #>> '{}')::INT FROM public.configurations
    WHERE complex_id = v_complex_id AND config_key = 'max_extra_activities_per_day' LIMIT 1), 2));
  v_points := app.complex_config_int(v_complex_id, 'pointsPerExtraActivity', 5);
  PERFORM pg_advisory_xact_lock(hashtextextended('extra_activity:' || p_guard_id::text, 0));
  v_today_wib := (v_captured_at AT TIME ZONE 'Asia/Jakarta')::DATE;
  SELECT COUNT(*) INTO v_today_count FROM public.extra_activities
  WHERE complex_id = v_complex_id AND guard_id = p_guard_id AND activity_date = v_today_wib AND status <> 'rejected';
  IF v_today_count >= v_max_per_day THEN
    RAISE EXCEPTION 'DAILY_LIMIT_REACHED: Batas laporan aktivitas tambahan hari ini (% kali) telah tercapai.', v_max_per_day;
  END IF;
  PERFORM app.assert_own_upload(v_complex_id, 'patrol-photos', p_before_photo_url);
  PERFORM app.assert_own_upload(v_complex_id, 'patrol-photos', p_after_photo_url);
  INSERT INTO public.extra_activities (
    complex_id, guard_id, activity_type, notes, before_photo_url, after_photo_url, points_awarded, status, activity_date
  ) VALUES (
    v_complex_id, p_guard_id, btrim(p_activity_type), COALESCE(btrim(p_notes), ''),
    btrim(p_before_photo_url), btrim(p_after_photo_url), v_points, 'pending', v_today_wib
  )
  RETURNING id INTO v_new_id;
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload)
  VALUES (p_client_operation_id, v_complex_id, v_receipt_user_id, 'extra_activity', v_captured_at,
          jsonb_build_object('activity_id', v_new_id, 'status', 'pending'));
  RETURN jsonb_build_object('activity_id', v_new_id, 'status', 'pending', 'points_awarded', 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.decide_extra_activity(p_id uuid, p_approve boolean, p_note text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  FROM public.extra_activities WHERE id = p_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Aktivitas tambahan tidak ditemukan.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.guards g WHERE g.id = v_guard_id AND g.user_id = v_user_id) THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Aktivitas Anda sendiri harus diputuskan pengurus lain.';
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
  IF v_new_status IS DISTINCT FROM v_old_status THEN
    PERFORM app.notify_user(
      v_complex_id, (SELECT g.user_id FROM public.guards g WHERE g.id = v_guard_id),
      CASE WHEN p_approve THEN 'Kegiatan disetujui' ELSE 'Kegiatan ditolak' END,
      format('Laporan kegiatan %s %s.', v_activity_type,
             CASE WHEN p_approve THEN 'disetujui dan poinnya sudah masuk' ELSE 'ditolak pengurus' END),
      jsonb_build_object('type', 'extra_activity_decided', 'activity_id', p_id)
    );
  END IF;
  RETURN jsonb_build_object('activity_id', p_id, 'status', v_new_status);
END;
$function$;

CREATE OR REPLACE FUNCTION public.trigger_emergency_alert(p_house_id uuid, p_incident_type text DEFAULT 'medis'::text, p_client_operation_id uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_type TEXT := lower(COALESCE(NULLIF(trim(p_incident_type), ''), 'medis'));
  v_active_guard_id UUID;
  v_alert_id UUID;
  v_status TEXT;
  v_result JSONB;
  v_hour_count INT;
  v_day_count INT;
  v_needs_confirmation BOOLEAN := FALSE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_type NOT IN ('maling', 'kebakaran', 'medis', 'lainnya') THEN
    v_type := 'lainnya';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'emergency_alert'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- Kunci per rumah supaya dua tekanan bersamaan tidak membuat dua alarm.
  PERFORM pg_advisory_xact_lock(hashtextextended('emergency_alert:' || p_house_id::text, 0));

  -- 1. Alarm aktif rumah yang sama dalam 10 menit terakhir dipakai ulang.
  SELECT ea.id, ea.status INTO v_alert_id, v_status
  FROM emergency_alerts ea
  WHERE ea.complex_id = v_complex_id
    AND ea.house_id = p_house_id
    AND ea.status IN ('sent', 'guard_responding')
    AND ea.created_at > NOW() - INTERVAL '10 minutes'
  ORDER BY ea.created_at DESC
  LIMIT 1;

  IF v_alert_id IS NOT NULL THEN
    v_result := jsonb_build_object(
      'alert_id', v_alert_id,
      'status', v_status,
      'already_active', TRUE
    );
    INSERT INTO public.sync_queue_receipts (
      client_operation_id, complex_id, user_id, operation_type, result_payload
    )
    VALUES (v_op_id, v_complex_id, v_user_id, 'emergency_alert', v_result)
    ON CONFLICT DO NOTHING;
    RETURN v_result;
  END IF;

  -- 2. Batas per akun.
  SELECT
    count(*) FILTER (WHERE ea.created_at > NOW() - INTERVAL '1 hour'),
    count(*)
  INTO v_hour_count, v_day_count
  FROM emergency_alerts ea
  WHERE ea.triggered_by = v_user_id
    AND ea.created_at > NOW() - INTERVAL '24 hours';

  v_needs_confirmation := v_hour_count >= 3 OR v_day_count >= 5;

  IF NOT v_needs_confirmation THEN
    SELECT a.guard_id INTO v_active_guard_id
    FROM attendance a
    WHERE a.complex_id = v_complex_id
      AND a.logout_at IS NULL
      AND a.login_at > NOW() - INTERVAL '16 hours'
    ORDER BY a.login_at DESC
    LIMIT 1;
  END IF;

  v_status := CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END;

  INSERT INTO emergency_alerts (
    complex_id, house_id, triggered_by, incident_type, status,
    responding_guard_id, responded_at, needs_confirmation
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, v_type, v_status,
    v_active_guard_id,
    CASE WHEN v_active_guard_id IS NOT NULL THEN NOW() ELSE NULL END,
    v_needs_confirmation
  )
  RETURNING id INTO v_alert_id;

  v_result := jsonb_build_object(
    'alert_id', v_alert_id,
    'status', v_status,
    'needs_confirmation', v_needs_confirmation
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (v_op_id, v_complex_id, v_user_id, 'emergency_alert', v_result)
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_coordinator_rating(p_guard_id uuid, p_month date, p_stars numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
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
  IF NOT EXISTS (
    SELECT 1 FROM public.guards g WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Satpam tidak ditemukan di komplek ini.';
  END IF;
  IF p_stars IS NULL OR p_stars < 1 OR p_stars > 5 THEN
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
$function$;

-- Catatan warga untuk satpam dulu tidak pernah disimpan; hanya bintangnya.
CREATE OR REPLACE FUNCTION app.ab22_submit_guard_ratings(p_month date, p_ratings jsonb, p_now timestamp with time zone)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
  v_today DATE := (p_now AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_this_month DATE := date_trunc('month', (p_now AT TIME ZONE 'Asia/Jakarta'))::DATE;
  v_month DATE;
  v_house_since TIMESTAMPTZ;
  v_counted BOOLEAN;
  v_item JSONB;
  v_guard_id UUID;
  v_stars NUMERIC;
  v_seen UUID[] := ARRAY[]::UUID[];
  v_count INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  v_month := date_trunc('month', p_month)::DATE;
  IF v_month IS NULL OR v_month <> v_this_month THEN
    RAISE EXCEPTION 'INVALID_MONTH'
      USING HINT = 'Penilaian satpam hanya untuk bulan berjalan.';
  END IF;
  IF extract(day FROM v_today) < 20 THEN
    RAISE EXCEPTION 'RATING_NOT_OPEN'
      USING HINT = format('Penilaian satpam bulan ini dibuka tanggal 20 sampai %s.',
                          to_char((v_this_month + INTERVAL '1 month' - INTERVAL '1 day')::DATE, 'DD'));
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id
      AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian satpam bulan ini sudah dikunci.';
  END IF;

  IF jsonb_typeof(COALESCE(p_ratings, '[]'::jsonb)) <> 'array'
     OR jsonb_array_length(COALESCE(p_ratings, '[]'::jsonb)) = 0
     OR jsonb_array_length(p_ratings) > 50 THEN
    RAISE EXCEPTION 'INVALID_RATING'
      USING HINT = 'Beri 1 sampai 5 bintang untuk tiap satpam.';
  END IF;

  SELECT hm.house_id INTO v_house_id
  FROM public.house_members hm
  WHERE hm.complex_id = v_complex_id
    AND hm.user_id = v_user_id
    AND hm.is_active = TRUE
  ORDER BY hm.created_at ASC
  LIMIT 1;

  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah Anda belum terdaftar.';
  END IF;

  -- Satu rumah satu kiriman per bulan, juga bila dua anggota rumah menekan
  -- kirim bersamaan.
  PERFORM pg_advisory_xact_lock(hashtext('rating:' || v_house_id::text || ':' || v_month::text));

  IF EXISTS (
    SELECT 1 FROM public.ratings r
    WHERE r.complex_id = v_complex_id
      AND r.period_month = v_month
      AND r.house_id = v_house_id
      AND r.is_coordinator_rating = FALSE
  ) THEN
    RAISE EXCEPTION 'ALREADY_RATED: Rumah Anda sudah mengirim penilaian untuk bulan ini.';
  END IF;

  -- Rumah dihitung sejak anggota pertamanya disetujui.
  SELECT min(COALESCE(hm.approved_at, hm.created_at)) INTO v_house_since
  FROM public.house_members hm
  WHERE hm.house_id = v_house_id;
  v_counted := v_house_since IS NULL OR v_house_since <= p_now - INTERVAL '14 days';

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    BEGIN
      v_guard_id := (v_item->>'guard_id')::UUID;
      v_stars := (v_item->>'stars')::NUMERIC;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Beri 1 sampai 5 bintang untuk tiap satpam.';
    END;
    IF v_stars IS NULL OR v_stars < 1 OR v_stars > 5 THEN
      RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
    END IF;
    IF v_guard_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.guards g
      WHERE g.id = v_guard_id AND g.complex_id = v_complex_id
    ) THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Satpam yang dinilai tidak ditemukan di komplek ini.';
    END IF;
    IF v_guard_id = ANY(v_seen) THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Setiap satpam cukup dinilai satu kali.';
    END IF;
    v_seen := v_seen || v_guard_id;

    INSERT INTO public.ratings (
      complex_id, period_month, guard_id, house_id, rater_user_id,
      is_coordinator_rating, stars, is_counted, comment
    )
    VALUES (
      v_complex_id, v_month, v_guard_id, v_house_id, v_user_id,
      FALSE, v_stars, v_counted,
      NULLIF(left(btrim(COALESCE(v_item->>'comment', '')), 500), '')
    );
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$function$;

-- Tagihan bulanan otomatis: bila SATU komplek gagal, catatannya memakai status
-- 'partial_error' yang ditolak tabel job_runs, sehingga seluruh tugas batal dan
-- SEMUA komplek tidak mendapat tagihan bulan itu.
CREATE OR REPLACE FUNCTION public.job_generate_monthly_bills(p_target_month date DEFAULT (date_trunc('month'::text, (now() AT TIME ZONE 'Asia/Jakarta'::text)))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $function$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
  v_complex RECORD;
  v_complex_inserted INTEGER := 0;
  v_bill_rec RECORD;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  FOR v_complex IN SELECT id FROM public.complexes WHERE dormant_at IS NULL LOOP
    BEGIN
      v_complex_inserted := 0;
      FOR v_bill_rec IN
        WITH active_rates AS (
          SELECT DISTINCT ON (fr.component_id)
            fr.component_id,
            fr.amount_idr,
            fc.name AS component_name
          FROM public.fee_rates fr
          JOIN public.fee_components fc ON fc.id = fr.component_id
          WHERE fr.complex_id = v_complex.id
            AND fc.complex_id = v_complex.id
            AND fr.effective_month <= p_target_month
            AND fc.is_routine = TRUE
            AND fc.is_active = TRUE
          ORDER BY fr.component_id, fr.effective_month DESC
        ),
        inserted_rows AS (
          INSERT INTO public.bills (
            complex_id, house_id, billing_month, component_id, item_label, amount_idr, status
          )
          SELECT
            h.complex_id,
            h.id,
            p_target_month,
            ar.component_id,
            ar.component_name,
            ar.amount_idr,
            'unpaid'
          FROM public.houses h
          JOIN active_rates ar ON TRUE
          WHERE h.complex_id = v_complex.id
            AND h.merged_into_house_id IS NULL
            AND h.status IN ('occupied', 'rented')
            AND ar.amount_idr > 0
            AND NOT EXISTS (
              SELECT 1 FROM public.bills b
              WHERE b.house_id = h.id
                AND b.component_id = ar.component_id
                AND b.billing_month = p_target_month
            )
          ON CONFLICT DO NOTHING
          RETURNING id, house_id
        )
        SELECT id FROM inserted_rows ORDER BY house_id, id
      LOOP
        v_complex_inserted := v_complex_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
      END LOOP;

      v_inserted := v_inserted + COALESCE(v_complex_inserted, 0);
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors || jsonb_build_object(
        'complex_id', v_complex.id,
        'error', SQLERRM
      );
    END;
  END LOOP;

  INSERT INTO public.job_runs (job_name, status, summary, started_at, finished_at, error_message)
  VALUES (
    'generate_monthly_bills',
    CASE WHEN jsonb_array_length(v_errors) > 0 THEN 'failed' ELSE 'success' END,
    jsonb_build_object(
      'billing_month', p_target_month,
      'bills_created', v_inserted,
      'errors', v_errors
    ),
    v_started,
    NOW(),
    CASE WHEN jsonb_array_length(v_errors) > 0
      THEN jsonb_array_length(v_errors) || ' komplek gagal dibuatkan tagihan' END
  );

  RETURN jsonb_build_object(
    'billing_month', p_target_month,
    'bills_created', v_inserted,
    'errors', v_errors
  );
END;
$function$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0129', 'Tutup celah ronda, izin, gaji, sanggahan, tutup buku, dan laporan')
ON CONFLICT (version) DO NOTHING;
