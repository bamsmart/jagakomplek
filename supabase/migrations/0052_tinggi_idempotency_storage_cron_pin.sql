-- Migration 0052:
--   T-12: Scope sync_queue_receipts lookups in verify_payment_idempotent and
--         app._guard_check_in_impl; verify PIN before returning cached receipt.
--   T-21: Progressive PIN lockout (5m / 15m / 1h) instead of 24h; preserve
--         dual-guard shifts on check-in.
--   T-13: Write-once storage for payment-proofs, patrol-photos, and selfies;
--         restrict selfie/patrol-photo reads to guards and committee.
--   T-04: Explicit pg_cron health check RPC + clear WARNING when pg_cron missing.

-- ---------------------------------------------------------------------------
-- 1. T-12 + T-21: app._guard_check_in_impl
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app._guard_check_in_impl(
  p_guard_id UUID,
  p_pin TEXT,
  p_selfie_url TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_client_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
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

  IF v_guard.pin_locked_until IS NOT NULL AND v_guard.pin_locked_until > NOW() THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'PIN_LOCKED',
      'attempts', v_guard.failed_pin_attempts,
      'locked_until', v_guard.pin_locked_until,
      'message', 'PIN terkunci sementara karena salah berulang. Tunggu sebentar atau minta koordinator keamanan reset PIN.'
    );
  END IF;

  -- T-12: Verify PIN BEFORE checking sync_queue_receipts so replay cannot bypass PIN.
  IF crypt(p_pin, v_guard.pin_hash) <> v_guard.pin_hash THEN
    v_new_attempts := v_guard.failed_pin_attempts + 1;
    v_lock_interval := CASE
      WHEN v_new_attempts = 5 THEN INTERVAL '5 minutes'
      WHEN v_new_attempts = 6 THEN INTERVAL '15 minutes'
      WHEN v_new_attempts >= 7 THEN INTERVAL '1 hour'
      ELSE NULL
    END;
    UPDATE guards
    SET failed_pin_attempts = v_new_attempts,
        pin_locked_at = CASE WHEN v_lock_interval IS NOT NULL THEN NOW() ELSE pin_locked_at END,
        pin_locked_until = CASE WHEN v_lock_interval IS NOT NULL THEN NOW() + v_lock_interval ELSE pin_locked_until END
    WHERE id = v_guard.id;
    IF v_lock_interval IS NOT NULL THEN
      RETURN jsonb_build_object(
        'ok', FALSE,
        'code', 'PIN_LOCKED',
        'attempts', v_new_attempts,
        'locked_until', NOW() + v_lock_interval,
        'message', 'PIN salah berulang dan terkunci sementara. Hubungi koordinator keamanan atau tunggu hingga kunci berakhir.'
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

  UPDATE guards
  SET failed_pin_attempts = 0, pin_locked_at = NULL, pin_locked_until = NULL
  WHERE id = v_guard.id;

  SELECT sa.id, sa.shift_id, sa.shift_date, s.code, s.label, s.start_hour, s.end_hour
  INTO v_assignment
  FROM shift_assignments sa
  JOIN shifts s ON s.id = sa.shift_id
  WHERE sa.complex_id = v_complex_id
    AND sa.guard_id = v_guard.id
    AND sa.is_published = TRUE
    AND sa.is_weekly_off_slot = FALSE
    AND sa.shift_date BETWEEN (v_today - 1) AND (v_today + 1)
    AND v_now_wib >= ((sa.shift_date::timestamp + make_interval(hours => s.start_hour)) - INTERVAL '30 minutes')
    AND v_now_wib <= (
      CASE
        WHEN s.end_hour <= s.start_hour
          THEN ((sa.shift_date + 1)::timestamp + make_interval(hours => s.end_hour))
        ELSE (sa.shift_date::timestamp + make_interval(hours => s.end_hour))
      END
    )
  ORDER BY sa.shift_date DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ELIGIBLE_SHIFT' USING HINT = 'Belum waktunya masuk shift atau tidak ada jadwal aktif (paling cepat 30 menit sebelum shift).';
  END IF;

  -- T-21: Close only older open sessions from DIFFERENT shifts for this complex
  -- so two guards working the same dual-guard shift stay checked in together.
  UPDATE attendance a
  SET logout_at = NOW()
  FROM shift_assignments sa
  WHERE a.assignment_id = sa.id
    AND a.complex_id = v_complex_id
    AND a.logout_at IS NULL
    AND a.guard_id <> v_guard.id
    AND (sa.shift_id <> v_assignment.shift_id OR sa.shift_date <> v_assignment.shift_date);

  IF EXISTS (
    SELECT 1 FROM attendance
    WHERE assignment_id = v_assignment.id AND guard_id = v_guard.id AND logout_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ALREADY_CHECKED_IN' USING HINT = 'Anda sudah masuk shift ini.';
  END IF;

  INSERT INTO attendance (complex_id, assignment_id, guard_id, login_at, selfie_url)
  VALUES (v_complex_id, v_assignment.id, v_guard.id, NOW(), p_selfie_url)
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
$$;

-- ---------------------------------------------------------------------------
-- 2. T-12: Scoped sync_queue_receipts lookup in verify_payment_idempotent
-- ---------------------------------------------------------------------------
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
  IF v_verifier_id IS NULL OR NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua atau bendahara yang bisa memverifikasi pembayaran.';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'verify_payment'
    AND user_id = v_verifier_id
    AND client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT * INTO v_pay FROM payments WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;

  SELECT * INTO v_res FROM verify_payment_atomic(p_payment_id, v_verifier_id, p_approve, p_rejection_reason);

  IF v_res.success THEN
    INSERT INTO notification_outbox (
      complex_id, recipient_user_id, channel, title, body, payload
    ) VALUES (
      v_complex_id,
      v_pay.submitted_by,
      'iuran',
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

-- ---------------------------------------------------------------------------
-- 3. T-13: Write-once storage for evidence & restricted read for selfies/patrol
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_update ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_update ON storage.objects
      FOR UPDATE TO authenticated
      USING (
        bucket_id IN (''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
      WITH CHECK (
        bucket_id IN (''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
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
            OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''koordinator_keamanan'', ''bendahara'', ''pemeriksa_kas''])
          ))
          OR (bucket_id = ''payment-proofs'' AND (
            has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'', ''pemeriksa_kas''])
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

-- ---------------------------------------------------------------------------
-- 4. T-04: pg_cron health check RPC + explicit WARNING if pg_cron absent
-- ---------------------------------------------------------------------------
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
  IF v_complex_id IS NULL OR NOT has_committee_role(v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan']) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') INTO v_installed;
  IF NOT v_installed THEN
    RAISE WARNING 'pg_cron extension is not installed; scheduled jobs are inactive.';
    RETURN jsonb_build_object(
      'pg_cron_installed', FALSE,
      'registered', to_jsonb(v_registered),
      'missing', to_jsonb(v_expected)
    );
  END IF;

  SELECT COALESCE(array_agg(jobname), ARRAY[]::TEXT[])
  INTO v_registered
  FROM cron.job
  WHERE jobname = ANY(v_expected);

  SELECT COALESCE(array_agg(j), ARRAY[]::TEXT[])
  INTO v_missing
  FROM unnest(v_expected) AS j
  WHERE NOT (j = ANY(v_registered));

  RETURN jsonb_build_object(
    'pg_cron_installed', TRUE,
    'registered', to_jsonb(v_registered),
    'missing', to_jsonb(v_missing)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.check_cron_jobs_health() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_cron_jobs_health() TO authenticated;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    RAISE WARNING 'T-04: pg_cron extension is not installed in this database; cron jobs were not scheduled.';
  END IF;
END $$;

INSERT INTO schema_migrations (version, description)
VALUES ('0052', 'T-04/T-12/T-13/T-21: Scoped idempotency, progressive PIN lockout, write-once evidence storage, cron health check')
ON CONFLICT (version) DO NOTHING;
