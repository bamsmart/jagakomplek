-- 0083_ab05_batas_tombol_darurat.sql
-- AB-05: tombol darurat tidak bisa membanjiri HP Pos dan pengurus.
--
--   1. Satu alarm aktif per rumah: tekanan ulang untuk rumah yang sama dalam
--      10 menit mengembalikan alarm yang sudah ada (tidak membuat alarm baru,
--      tidak mengirim ulang).
--   2. Batas per akun: lebih dari 3 alarm dalam 1 jam atau 5 dalam 24 jam tetap
--      dicatat, tetapi ditandai perlu konfirmasi, tidak membunyikan alarm, dan
--      pengurus inti mendapat satu ringkasan per jam.
--   3. Pemanggilan push darurat cukup sekali per transaksi (bukan per baris
--      outbox); Edge Function send-push sudah mengambil semua baris tertunda.

ALTER TABLE public.emergency_alerts
  ADD COLUMN IF NOT EXISTS needs_confirmation BOOLEAN NOT NULL DEFAULT FALSE;

CREATE INDEX IF NOT EXISTS idx_emergency_alerts_triggered_by_created
  ON public.emergency_alerts (triggered_by, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_emergency_alerts_house_created
  ON public.emergency_alerts (house_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- 1-2. trigger_emergency_alert dengan penggabungan dan batas
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trigger_emergency_alert(
  p_house_id UUID,
  p_incident_type TEXT DEFAULT 'medis',
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
$$;

-- ---------------------------------------------------------------------------
-- Outbox: alarm yang perlu konfirmasi tidak membunyikan alarm darurat.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_outbox_on_emergency_alert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_incident TEXT := NULLIF(trim(COALESCE(NEW.incident_type, '')), '');
  v_body TEXT;
  v_payload JSONB;
  v_house_label TEXT;
BEGIN
  IF COALESCE(NEW.needs_confirmation, FALSE) THEN
    -- Satu ringkasan per jam per akun untuk pengurus, lewat kanal biasa.
    IF NOT EXISTS (
      SELECT 1 FROM emergency_alerts ea
      WHERE ea.triggered_by = NEW.triggered_by
        AND ea.id <> NEW.id
        AND ea.needs_confirmation = TRUE
        AND ea.created_at > NOW() - INTERVAL '1 hour'
    ) THEN
      SELECT trim(COALESCE(h.block, '') || ' ' || COALESCE(h.number, ''))
      INTO v_house_label
      FROM houses h WHERE h.id = NEW.house_id;

      PERFORM app.notify_committee(
        NEW.complex_id,
        ARRAY[NEW.triggered_by],
        'Tombol darurat ditekan berulang',
        'Akun dari rumah ' || COALESCE(NULLIF(v_house_label, ''), '-')
          || ' menekan tombol darurat berkali-kali. Alarm berikutnya dicatat tanpa membunyikan HP Pos. Mohon cek ke warga tersebut.',
        jsonb_build_object('type', 'emergency_needs_confirmation', 'alert_id', NEW.id)
      );
    END IF;
    RETURN NEW;
  END IF;

  v_body := CASE
    WHEN v_incident IS NOT NULL THEN 'Darurat (' || v_incident || '). Segera cek lokasi!'
    ELSE 'Warga menekan tombol darurat. Segera cek lokasi!'
  END;
  v_payload := jsonb_build_object(
    'type', 'emergency',
    'channel', 'darurat',
    'alert_id', NEW.id
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_role, channel, title, body, payload
  ) VALUES (
    NEW.complex_id,
    'pos',
    'darurat',
    'ALARM DARURAT KOMPLEK',
    v_body,
    v_payload
  );

  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT DISTINCT u.complex_id, u.id, 'darurat',
    'ALARM DARURAT KOMPLEK',
    v_body,
    v_payload
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND EXISTS (
      SELECT 1 FROM committee_terms ct
      WHERE ct.user_id = u.id
        AND ct.complex_id = NEW.complex_id
        AND ct.is_active = TRUE
        AND ct.end_date IS NULL
    )
    AND NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.user_id = u.id
        AND g.complex_id = NEW.complex_id
        AND g.is_active = TRUE
    );

  RETURN NEW;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Satu panggilan push darurat per transaksi
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.trg_dispatch_urgent_outbox()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
BEGIN
  -- send-push mengambil semua baris tertunda sekaligus, jadi satu panggilan
  -- per transaksi sudah cukup untuk satu alarm.
  IF current_setting('app.urgent_push_dispatched', TRUE) = 'yes' THEN
    RETURN NEW;
  END IF;
  PERFORM set_config('app.urgent_push_dispatched', 'yes', TRUE);

  BEGIN
    PERFORM app.invoke_edge_function(
      'send-push',
      jsonb_build_object('urgent', true, 'outbox_id', NEW.id)
    );
  EXCEPTION WHEN OTHERS THEN
    -- Never block inserting an emergency alert if pg_net/Vault is unavailable.
    RAISE NOTICE 'Urgent push dispatch deferred to cron: %', SQLERRM;
  END;
  RETURN NEW;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0083', 'AB-05: satu alarm aktif per rumah, batas alarm per akun, satu dispatch push per alarm')
ON CONFLICT (version) DO NOTHING;
