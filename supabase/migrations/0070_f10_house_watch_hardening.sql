-- 0070_f10_house_watch_hardening.sql
-- F-10 — Titip rumah: melengkapi fondasi dari 0058.
--
--   1. Satpam hanya melihat rumah titipan saat sedang bertugas (POS aktif atau
--      absen masuk yang belum ditutup), hanya untuk titipan yang berlaku hari
--      ini, dan TANPA nomor kontak darurat (`list_active_house_watches`).
--      Cabang satpam di RLS `house_watches` dihapus karena RLS tidak bisa
--      menyembunyikan satu kolom.
--   2. Kontak darurat terbuka untuk satpam hanya setelah satpam itu menandai
--      "ada kejanggalan" (`get_house_watch_contact`), dan setiap pembukaan
--      dicatat di audit log.
--   3. `mark_entrusted_checked`: hasil `aman`/`kejanggalan`, catatan wajib untuk
--      kejanggalan, harus ada titipan aktif, idempoten lewat
--      `p_client_operation_id`, cek "aman" berulang dalam 30 menit tidak membuat
--      baris baru, kejanggalan langsung dikabarkan ke penghuni dan pengurus.
--   4. `submit_house_watch`: maksimal 60 hari, mulai paling awal kemarin (WIB),
--      kunci per rumah supaya dua anggota rumah yang mengirim bersamaan tidak
--      lolos cek tumpang tindih.
--   5. Job harian 06.00 WIB: titipan yang lewat tanggal pulang diselesaikan dan
--      penghuni disapa "selamat datang kembali", ringkasan cek semalam dikirim
--      ke penghuni, dan pengurus diberi tahu rumah yang semalam belum dicek.

-- =============================================================================
-- 1. Kolom baru di house_watch_checks
-- =============================================================================

ALTER TABLE public.house_watch_checks
  ADD COLUMN IF NOT EXISTS result TEXT NOT NULL DEFAULT 'aman',
  ADD COLUMN IF NOT EXISTS client_operation_id UUID;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'house_watch_checks_result_check'
  ) THEN
    ALTER TABLE public.house_watch_checks
      ADD CONSTRAINT house_watch_checks_result_check
      CHECK (result IN ('aman', 'kejanggalan'));
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_house_watch_checks_client_op
  ON public.house_watch_checks (complex_id, client_operation_id)
  WHERE client_operation_id IS NOT NULL;

-- =============================================================================
-- 2. Helper: satpam sedang bertugas
-- =============================================================================

CREATE OR REPLACE FUNCTION app.is_guard_on_duty(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.is_pos_device(p_complex_id)
    OR EXISTS (
      SELECT 1
      FROM public.attendance a
      WHERE a.complex_id = p_complex_id
        AND a.guard_id = app.current_guard_id(p_complex_id)
        AND a.logout_at IS NULL
        AND a.login_at > NOW() - INTERVAL '16 hours'
    );
$$;

REVOKE ALL ON FUNCTION app.is_guard_on_duty(UUID) FROM PUBLIC, anon;
-- Dipakai policy RLS, jadi peran login boleh memanggil.
GRANT EXECUTE ON FUNCTION app.is_guard_on_duty(UUID) TO authenticated, service_role;

-- =============================================================================
-- 3. RLS: satpam tidak lagi membaca tabel house_watches langsung
-- =============================================================================

DROP POLICY IF EXISTS rls_house_watches_read ON public.house_watches;
CREATE POLICY rls_house_watches_read ON public.house_watches
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watches.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_watch_checks_read ON public.house_watch_checks;
CREATE POLICY rls_house_watch_checks_read ON public.house_watch_checks
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_on_duty((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watch_checks.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

-- =============================================================================
-- 4. Daftar titipan untuk satpam yang bertugas (tanpa kontak darurat)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.list_active_house_watches()
RETURNS SETOF JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_committee BOOLEAN;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  v_committee := app.is_any_committee(v_complex_id);
  IF NOT (v_committee OR app.is_guard_on_duty(v_complex_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Daftar rumah titipan hanya untuk satpam yang sedang bertugas dan pengurus.';
  END IF;

  RETURN QUERY
  SELECT jsonb_build_object(
    'id', hw.id,
    'complex_id', hw.complex_id,
    'house_id', hw.house_id,
    'submitted_by', hw.submitted_by,
    'start_date', hw.start_date,
    'end_date', hw.end_date,
    'notes', hw.notes,
    'emergency_contact', CASE WHEN v_committee THEN hw.emergency_contact ELSE '' END,
    'status', hw.status,
    'completed_at', hw.completed_at,
    'created_at', hw.created_at,
    'updated_at', hw.updated_at
  )
  FROM public.house_watches hw
  JOIN public.houses h ON h.id = hw.house_id
  WHERE hw.complex_id = v_complex_id
    AND hw.status = 'active'
    AND hw.start_date <= v_today
    AND hw.end_date >= v_today
  ORDER BY h.block, h.number;
END;
$$;

REVOKE ALL ON FUNCTION public.list_active_house_watches() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_active_house_watches() TO authenticated, service_role;

-- =============================================================================
-- 5. Kontak darurat: terbuka untuk satpam hanya setelah "ada kejanggalan"
-- =============================================================================

CREATE OR REPLACE FUNCTION public.get_house_watch_contact(p_watch_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_watch public.house_watches%ROWTYPE;
  v_guard_id UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  SELECT * INTO v_watch
  FROM public.house_watches
  WHERE id = p_watch_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Data titip rumah tidak ditemukan.';
  END IF;

  IF app.is_any_committee(v_complex_id)
     OR EXISTS (
       SELECT 1 FROM public.house_members hm
       WHERE hm.house_id = v_watch.house_id
         AND hm.user_id = v_user_id
         AND hm.is_active = TRUE
     ) THEN
    RETURN v_watch.emergency_contact;
  END IF;

  IF NOT app.is_guard_on_duty(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Kontak darurat hanya untuk penghuni, pengurus, atau satpam yang sedang bertugas.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.house_watch_checks c
    WHERE c.house_watch_id = v_watch.id
      AND c.result = 'kejanggalan'
      AND c.checked_at > NOW() - INTERVAL '12 hours'
  ) THEN
    RAISE EXCEPTION 'CONTACT_LOCKED'
      USING HINT = 'Kontak darurat terbuka setelah satpam menandai ada kejanggalan.';
  END IF;

  v_guard_id := app.current_guard_id(v_complex_id);
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    COALESCE((SELECT u.full_name FROM public.guards g JOIN public.users u ON u.id = g.user_id WHERE g.id = v_guard_id), 'Pos satpam'),
    'house_watches',
    'Lihat kontak darurat titip rumah',
    'house_watches',
    v_watch.id,
    jsonb_build_object('guard_id', v_guard_id)
  );

  RETURN v_watch.emergency_contact;
END;
$$;

REVOKE ALL ON FUNCTION public.get_house_watch_contact(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_house_watch_contact(UUID) TO authenticated, service_role;

-- =============================================================================
-- 6. Catat cek rumah titipan
-- =============================================================================

DROP FUNCTION IF EXISTS public.mark_entrusted_checked(UUID, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.mark_entrusted_checked(
  p_house_id UUID,
  p_note TEXT DEFAULT '',
  p_photo_url TEXT DEFAULT NULL,
  p_result TEXT DEFAULT 'aman',
  p_client_operation_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_result TEXT := lower(btrim(COALESCE(p_result, 'aman')));
  v_note TEXT := left(btrim(COALESCE(p_note, '')), 300);
  v_guard_id UUID;
  v_watch_id UUID;
  v_house RECORD;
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
  IF NOT app.is_executive_committee(v_complex_id)
     AND NOT app.is_guard_on_duty(v_complex_id) THEN
    RAISE EXCEPTION 'NOT_ON_DUTY'
      USING HINT = 'Cek rumah titipan hanya bisa dicatat saat sedang bertugas.';
  END IF;

  SELECT id, block, number INTO v_house
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah tidak ditemukan di komplek ini.';
  END IF;

  IF v_result NOT IN ('aman', 'kejanggalan') THEN
    RAISE EXCEPTION 'INVALID_RESULT'
      USING HINT = 'Hasil cek hanya aman atau ada kejanggalan.';
  END IF;
  IF v_result = 'kejanggalan' AND length(v_note) < 5 THEN
    RAISE EXCEPTION 'NOTE_REQUIRED'
      USING HINT = 'Tulis apa yang janggal, minimal 5 huruf.';
  END IF;

  -- Antrean offline yang terkirim ulang memakai id operasi yang sama.
  IF p_client_operation_id IS NOT NULL THEN
    SELECT id INTO v_id
    FROM public.house_watch_checks
    WHERE complex_id = v_complex_id AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_id;
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('house_watch_check:' || p_house_id::text));

  SELECT hw.id INTO v_watch_id
  FROM public.house_watches hw
  WHERE hw.complex_id = v_complex_id
    AND hw.house_id = p_house_id
    AND hw.status = 'active'
    AND hw.start_date <= v_today
    AND hw.end_date >= v_today
  ORDER BY hw.start_date DESC, hw.created_at DESC
  LIMIT 1;
  IF v_watch_id IS NULL THEN
    RAISE EXCEPTION 'NO_ACTIVE_WATCH'
      USING HINT = 'Rumah ini tidak sedang dititipkan hari ini.';
  END IF;

  -- Cek "aman" berulang dalam 30 menit tidak menambah hitungan.
  IF v_result = 'aman' THEN
    SELECT c.id INTO v_id
    FROM public.house_watch_checks c
    WHERE c.house_watch_id = v_watch_id
      AND c.checked_at > NOW() - INTERVAL '30 minutes'
    ORDER BY c.checked_at DESC
    LIMIT 1;
    IF FOUND THEN
      RETURN v_id;
    END IF;
  END IF;

  v_guard_id := app.current_guard_id(v_complex_id);
  IF v_guard_id IS NULL THEN
    SELECT a.guard_id INTO v_guard_id
    FROM public.attendance a
    WHERE a.complex_id = v_complex_id AND a.logout_at IS NULL
    ORDER BY a.login_at DESC
    LIMIT 1;
  END IF;

  INSERT INTO public.house_watch_checks (
    complex_id, house_id, house_watch_id, guard_id, note, photo_url, result, client_operation_id
  )
  VALUES (
    v_complex_id, p_house_id, v_watch_id, v_guard_id, v_note,
    NULLIF(btrim(COALESCE(p_photo_url, '')), ''),
    v_result, p_client_operation_id
  )
  RETURNING id INTO v_id;

  IF v_result = 'kejanggalan' THEN
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT DISTINCT v_complex_id, hm.user_id, 'darurat',
      'Ada kejanggalan di rumah Anda',
      format('Satpam mencatat kejanggalan di rumah %s-%s: %s', v_house.block, v_house.number, v_note),
      jsonb_build_object('type', 'house_watch_issue', 'watch_id', v_watch_id, 'check_id', v_id)
    FROM public.house_members hm
    JOIN public.users u ON u.id = hm.user_id AND u.is_active = TRUE
    WHERE hm.house_id = p_house_id AND hm.is_active = TRUE;

    PERFORM app.notify_committee(
      v_complex_id,
      ARRAY[]::UUID[],
      'Kejanggalan di rumah titipan',
      format('Rumah %s-%s: %s', v_house.block, v_house.number, v_note),
      jsonb_build_object('type', 'house_watch_issue', 'watch_id', v_watch_id, 'check_id', v_id)
    );
  END IF;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_entrusted_checked(UUID, TEXT, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_entrusted_checked(UUID, TEXT, TEXT, TEXT, UUID) TO authenticated, service_role;

-- =============================================================================
-- 7. Kirim titip rumah: 60 hari, mulai paling awal kemarin, kunci per rumah
-- =============================================================================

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
  IF p_start_date < v_today - 1 THEN
    RAISE EXCEPTION 'INVALID_DATES'
      USING HINT = 'Tanggal berangkat paling awal kemarin.';
  END IF;
  IF (p_end_date - p_start_date) > 60 THEN
    RAISE EXCEPTION 'DURATION_TOO_LONG'
      USING HINT = 'Durasi titip rumah maksimal 60 hari per laporan.';
  END IF;

  -- Dua anggota rumah yang mengirim bersamaan: yang kedua menunggu lalu kena WATCH_OVERLAP.
  PERFORM pg_advisory_xact_lock(hashtext('house_watch:' || p_house_id::text));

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

-- =============================================================================
-- 8. Job harian 06.00 WIB
-- =============================================================================

CREATE OR REPLACE FUNCTION app.job_house_watch_daily(p_today DATE DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_today DATE := COALESCE(p_today, (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
  v_night_start TIMESTAMPTZ := ((v_today - 1)::timestamp + TIME '18:00') AT TIME ZONE 'Asia/Jakarta';
  v_night_end TIMESTAMPTZ := (v_today::timestamp + TIME '06:00') AT TIME ZONE 'Asia/Jakarta';
  v_completed INT := 0;
  v_summaries INT := 0;
  v_unchecked INT := 0;
  r RECORD;
BEGIN
  -- a. Ringkasan cek semalam, untuk titipan yang berlaku tadi malam.
  FOR r IN
    SELECT hw.id, hw.complex_id, hw.house_id, hw.submitted_by, h.block, h.number,
      (SELECT count(*) FROM public.house_watch_checks c
        WHERE c.house_watch_id = hw.id
          AND c.checked_at >= v_night_start AND c.checked_at < v_night_end) AS checks,
      (SELECT count(*) FROM public.house_watch_checks c
        WHERE c.house_watch_id = hw.id AND c.result = 'kejanggalan'
          AND c.checked_at >= v_night_start AND c.checked_at < v_night_end) AS issues
    FROM public.house_watches hw
    JOIN public.houses h ON h.id = hw.house_id
    WHERE hw.status = 'active'
      AND hw.start_date <= v_today - 1
      AND hw.end_date >= v_today - 1
  LOOP
    INSERT INTO public.notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload, client_op_id
    ) VALUES (
      r.complex_id, r.submitted_by, 'patroli',
      'Ringkasan titip rumah',
      CASE
        WHEN r.checks = 0 THEN format('Semalam rumah %s-%s belum tercatat dicek. Pengurus sudah diberi tahu.', r.block, r.number)
        WHEN r.issues > 0 THEN format('Semalam rumah %s-%s dicek %s kali, ada %s catatan kejanggalan.', r.block, r.number, r.checks, r.issues)
        ELSE format('Semalam rumah %s-%s dicek %s kali, semua aman.', r.block, r.number, r.checks)
      END,
      jsonb_build_object('type', 'house_watch_summary', 'watch_id', r.id, 'checks', r.checks, 'issues', r.issues),
      md5('hw-summary:' || r.id::text || ':' || v_today::text)::uuid
    )
    ON CONFLICT (client_op_id) DO NOTHING;
    v_summaries := v_summaries + 1;

    IF r.checks = 0 THEN
      INSERT INTO public.notification_outbox (
        complex_id, recipient_role, channel, title, body, payload, client_op_id
      ) VALUES (
        r.complex_id, 'koordinator_keamanan', 'patroli',
        'Rumah titipan belum dicek',
        format('Rumah %s-%s tidak tercatat dicek tadi malam.', r.block, r.number),
        jsonb_build_object('type', 'house_watch_unchecked', 'watch_id', r.id),
        md5('hw-unchecked:' || r.id::text || ':' || v_today::text)::uuid
      )
      ON CONFLICT (client_op_id) DO NOTHING;
      v_unchecked := v_unchecked + 1;
    END IF;
  END LOOP;

  -- b. Titipan yang sudah lewat tanggal pulang diselesaikan.
  FOR r IN
    UPDATE public.house_watches hw
    SET status = 'completed', completed_at = NOW(), updated_at = NOW()
    WHERE hw.status = 'active' AND hw.end_date < v_today
    RETURNING hw.id, hw.complex_id, hw.submitted_by
  LOOP
    INSERT INTO public.notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload, client_op_id
    ) VALUES (
      r.complex_id, r.submitted_by, 'umum',
      'Selamat datang kembali',
      'Masa titip rumah Anda sudah selesai. Semoga perjalanannya menyenangkan.',
      jsonb_build_object('type', 'house_watch_ended', 'watch_id', r.id),
      md5('hw-ended:' || r.id::text)::uuid
    )
    ON CONFLICT (client_op_id) DO NOTHING;
    v_completed := v_completed + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'completed', v_completed,
    'summaries', v_summaries,
    'unchecked', v_unchecked
  );
END;
$$;

REVOKE ALL ON FUNCTION app.job_house_watch_daily(DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.job_house_watch_daily(DATE) TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 23.00 UTC = 06.00 WIB
    PERFORM cron.schedule(
      'jk-house-watch-daily',
      '0 23 * * *',
      $cron$SELECT app.job_house_watch_daily();$cron$
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron house watch registration skipped: %', SQLERRM;
END;
$$;
