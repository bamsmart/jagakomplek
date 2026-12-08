-- 0015_multi_tenant_hardening.sql
-- Siap dipakai banyak komplek dalam satu database Supabase.
--
-- Temuan audit (Desember 2026) yang ditutup di migrasi ini:
--   1. Fungsi SECURITY DEFINER lama (0003) bisa dipanggil siapa saja, termasuk
--      tanpa login (anon), dan menerima ID pelaku dari parameter:
--        - verify_payment_atomic(p_verifier_user_id)  -> menyetujui pembayaran
--          komplek mana pun.
--        - generate_monthly_bills(p_complex_id)       -> membuat tagihan di
--          komplek lain.
--        - claim_shift_offer / execute_atomic_shift_swap -> mengubah jadwal
--          komplek lain.
--      Fungsi job_* (cron) dan fungsi trigger juga terbuka untuk anon.
--   2. Fungsi dengan `SET search_path = public, app` tidak menemukan pgcrypto
--      (Supabase memasangnya di schema `extensions`), sehingga create_complex,
--      add_guard_quick, guard_check_in, reset_guard_pin, accept_guard_invite
--      gagal dengan "function crypt/gen_random_bytes does not exist".
--   3. Kolom rahasia terbaca semua anggota komplek lewat REST:
--      guards.pin_hash (PIN 6 digit bisa dibrute-force offline),
--      checkpoints.qr_secret, users.auth_uid.
--   4. complex_directory terbaca anon: daftar semua komplek + kode gabung.
--   5. Tabel masih memberi hak INSERT/UPDATE/DELETE/TRUNCATE ke anon dan
--      authenticated (default Supabase). Aplikasi menulis HANYA lewat RPC,
--      jadi hak tulis langsung dicabut supaya RLS bukan satu-satunya pagar.
--   6. Warga biasa bisa memanggil RPC khusus satpam: kirim foto patroli atas
--      nama satpam mana pun, mengunci PIN satpam (5x salah lewat
--      guard_check_in), dan menutup alarm darurat milik orang lain.
--   7. submit_offline_gate_event_idempotent menulis ke kolom/tabel yang tidak
--      ada (guest_visits.destination_house_label, logbook_entries), dan poin
--      aktivitas tambahan bisa diisi bebas dari klien.
--   8. get_system_capacity_metrics membocorkan jumlah komplek & pengguna
--      seluruh server ke setiap pengguna login.
--   9. schema_migrations tanpa RLS.

-- ---------------------------------------------------------------------------
-- 1. Fungsi internal: tutup untuk klien, hanya service_role / pemilik
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  v_sig TEXT;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.verify_payment_atomic(uuid, uuid, boolean, text)',
    'public.generate_monthly_bills(uuid, date)',
    'public.claim_shift_offer(uuid, uuid)',
    'public.execute_atomic_shift_swap(uuid, uuid)',
    'public.job_generate_monthly_bills(date)',
    'public.job_check_patrol_and_late_guards()',
    'public.job_daily_maintenance()',
    'public.job_monthly_rating_reminder()',
    'public.job_daily_unpaid_noon_reminder(date)',
    'public.get_storage_usage_bytes()',
    'public.log_audit_event()',
    'public.prevent_audit_log_mutation()',
    'public.prevent_transaction_delete()',
    'public.trg_outbox_on_payment_submitted()',
    'public.trg_outbox_on_emergency_alert()',
    'public.trg_outbox_on_announcement()',
    'public.trg_outbox_on_guard_shift_started()',
    'app.trg_dispatch_urgent_outbox()',
    'app.invoke_edge_function(text, jsonb)',
    'app.dispatch_pending_notifications()',
    'app.generate_safe_pin()'
  ]
  LOOP
    IF to_regprocedure(v_sig) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', v_sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', v_sig);
    END IF;
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Hanya pengguna login yang boleh memanggil RPC. Anon (belum login
--    Firebase / klaim belum terpasang) hanya boleh `lookup_complex_server`
--    dan fungsi pembantu RLS (yang mengembalikan NULL/FALSE tanpa JWT).
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'app')
      AND p.prokind = 'f'
      AND has_function_privilege('anon', p.oid, 'EXECUTE')
      AND p.proname NOT IN (
        'lookup_complex_server',
        'current_user_complex_id',
        'current_app_user_id',
        'has_committee_role',
        'is_pos_device',
        'is_guard_session',
        'is_approved_resident',
        'is_revoked_pos_device',
        'current_sub',
        'current_email',
        'jwt_kind'
      )
      -- pgTAP (dipasang Supabase di schema extensions) tidak tersentuh.
      AND NOT EXISTS (
        SELECT 1 FROM pg_depend d
        WHERE d.objid = p.oid AND d.deptype = 'e'
      )
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', r.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', r.sig);
  END LOOP;
END;
$$;

-- Fungsi baru di masa depan tidak otomatis terbuka untuk anon.
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Tabel: semua tulis lewat RPC SECURITY DEFINER. Anon tidak membaca apa pun.
-- ---------------------------------------------------------------------------

ALTER TABLE schema_migrations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON ALL TABLES IN SCHEMA public FROM authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated;

-- Kebijakan tulis langsung yang kini mati (hak tabel sudah dicabut) dibuang
-- supaya tidak menyesatkan saat audit berikutnya.
DROP POLICY IF EXISTS rls_payments_verify_guardrail ON payments;
DROP POLICY IF EXISTS rls_transactions_write ON transactions;
DROP POLICY IF EXISTS rls_houses_manage ON houses;
DROP POLICY IF EXISTS rls_configurations_write ON configurations;
DROP POLICY IF EXISTS rls_complexes_update ON complexes;
DROP POLICY IF EXISTS rls_client_errors_insert ON client_errors;

-- Direktori server: hanya lewat RPC lookup_complex_server(kode).
DROP POLICY IF EXISTS rls_complex_directory_read ON complex_directory;

-- ---------------------------------------------------------------------------
-- 4. Kolom rahasia tidak ikut terbaca lewat REST.
--    Klien wajib memilih kolom eksplisit untuk tabel-tabel ini.
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  v_spec RECORD;
  v_cols TEXT;
BEGIN
  FOR v_spec IN
    SELECT * FROM (VALUES
      ('guards', ARRAY['pin_hash']),
      ('checkpoints', ARRAY['qr_secret']),
      ('users', ARRAY['auth_uid'])
    ) AS t(tbl, hidden)
  LOOP
    SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position)
    INTO v_cols
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = v_spec.tbl
      AND NOT (column_name = ANY (v_spec.hidden));

    EXECUTE format('REVOKE SELECT ON public.%I FROM authenticated', v_spec.tbl);
    EXECUTE format('GRANT SELECT (%s) ON public.%I TO authenticated', v_cols, v_spec.tbl);
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. RPC khusus satpam: hanya sesi satpam (HP pos atau akun satpam).
--    Isi fungsi lama dipertahankan sebagai app._*_impl; pembungkus publik
--    menambah pemeriksaan peran.
-- ---------------------------------------------------------------------------

-- 5a. guard_check_in: warga tidak bisa lagi mengunci PIN satpam.
ALTER FUNCTION public.guard_check_in(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID)
  RENAME TO _guard_check_in_impl;
ALTER FUNCTION public._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID)
  SET SCHEMA app;
REVOKE ALL ON FUNCTION app._guard_check_in_impl(UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, UUID)
  FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.guard_check_in(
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
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED'
      USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Masuk shift hanya dari HP pos atau akun satpam.';
  END IF;
  -- Akun satpam pribadi hanya boleh masuk shift untuk dirinya sendiri.
  IF NOT app.is_pos_device(v_complex_id) AND NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = p_guard_id
      AND complex_id = v_complex_id
      AND user_id = current_app_user_id()
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Akun satpam pribadi hanya bisa masuk shift atas nama sendiri.';
  END IF;
  -- PIN wajib 6 digit; tolak input aneh sebelum menyentuh hitungan salah PIN.
  IF p_pin IS NULL OR p_pin !~ '^[0-9]{6}$' THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'code', 'INVALID_PIN',
      'message', 'PIN harus 6 angka.'
    );
  END IF;

  RETURN app._guard_check_in_impl(
    p_guard_id, p_pin, p_selfie_url, p_lat, p_lng, p_client_operation_id
  );
END;
$$;

-- 5b. submit_patrol_photo_idempotent: foto patroli hanya dari sesi satpam,
--     dan akun satpam pribadi hanya atas nama dirinya.
ALTER FUNCTION public.submit_patrol_photo_idempotent(
  UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN, UUID, INTEGER
) RENAME TO _submit_patrol_photo_impl;
ALTER FUNCTION public._submit_patrol_photo_impl(
  UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN, UUID, INTEGER
) SET SCHEMA app;
REVOKE ALL ON FUNCTION app._submit_patrol_photo_impl(
  UUID, UUID, UUID, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION,
  DOUBLE PRECISION, BOOLEAN, BIGINT, TIMESTAMPTZ, BOOLEAN, UUID, INTEGER
) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.submit_patrol_photo_idempotent(
  p_client_operation_id UUID,
  p_round_id UUID,
  p_checkpoint_id UUID,
  p_guard_id UUID,
  p_photo_url TEXT,
  p_photo_sha256 TEXT,
  p_photo_dhash TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_gps_accuracy_meters DOUBLE PRECISION,
  p_is_mock_location BOOLEAN,
  p_device_uptime_ms BIGINT,
  p_client_captured_at TIMESTAMPTZ,
  p_is_offline_queued BOOLEAN DEFAULT FALSE,
  p_assignment_id UUID DEFAULT NULL,
  p_round_number INTEGER DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Foto patroli hanya dari HP pos atau akun satpam.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = p_guard_id
      AND complex_id = v_complex_id
      AND (app.is_pos_device(v_complex_id) OR user_id = current_app_user_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Satpam tidak dikenal di komplek ini.';
  END IF;
  IF p_checkpoint_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM checkpoints WHERE id = p_checkpoint_id AND complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'CHECKPOINT_NOT_FOUND' USING HINT = 'Titik patroli tidak ada di komplek ini.';
  END IF;
  -- Jam HP yang ngawur (lebih dari 10 menit di depan server) ditolak supaya
  -- foto tidak bisa "dipesan" untuk ronde berikutnya.
  IF p_client_captured_at IS NULL OR p_client_captured_at > NOW() + INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'INVALID_CAPTURE_TIME' USING HINT = 'Jam HP tidak sesuai. Atur jam otomatis lalu ulangi.';
  END IF;

  RETURN app._submit_patrol_photo_impl(
    p_client_operation_id, p_round_id, p_checkpoint_id, p_guard_id, p_photo_url,
    p_photo_sha256, p_photo_dhash, p_latitude, p_longitude, p_gps_accuracy_meters,
    p_is_mock_location, p_device_uptime_ms, p_client_captured_at, p_is_offline_queued,
    p_assignment_id, p_round_number
  );
END;
$$;

-- 5c. resolve_emergency_alert: hanya satpam, pengurus keamanan, atau pelapor.
ALTER FUNCTION public.resolve_emergency_alert(UUID, TEXT, TEXT) RENAME TO _resolve_emergency_alert_impl;
ALTER FUNCTION public._resolve_emergency_alert_impl(UUID, TEXT, TEXT) SET SCHEMA app;
REVOKE ALL ON FUNCTION app._resolve_emergency_alert_impl(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.resolve_emergency_alert(
  p_alert_id UUID,
  p_status TEXT,
  p_resolution_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_triggered_by UUID;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT triggered_by INTO v_triggered_by
  FROM emergency_alerts
  WHERE id = p_alert_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ALERT_NOT_FOUND';
  END IF;
  IF NOT (
    app.is_guard_session(v_complex_id)
    OR has_committee_role(v_complex_id, ARRAY['ketua', 'koordinator_keamanan', 'sekretaris'])
    OR (v_triggered_by IS NOT NULL AND v_triggered_by = current_app_user_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Alarm hanya bisa ditutup oleh satpam, pengurus keamanan, atau pelapornya.';
  END IF;
  RETURN app._resolve_emergency_alert_impl(p_alert_id, p_status, p_resolution_note);
END;
$$;

-- 5d. submit_offline_gate_event_idempotent: ditulis ulang.
--     Versi lama menulis ke kolom/tabel yang tidak ada dan bisa dipanggil warga.
CREATE OR REPLACE FUNCTION public.submit_offline_gate_event_idempotent(
  p_client_operation_id UUID,
  p_event_type TEXT,
  p_payload JSONB,
  p_client_recorded_at TIMESTAMPTZ DEFAULT NOW()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_payload JSONB := COALESCE(p_payload, '{}'::jsonb);
  v_recorded_at TIMESTAMPTZ := LEAST(COALESCE(p_client_recorded_at, NOW()), NOW() + INTERVAL '10 minutes');
  v_existing JSONB;
  v_guard_id UUID;
  v_house_id UUID;
  v_assignment_id UUID;
  v_record_id UUID;
  v_entry_type TEXT;
  v_result JSONB;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED';
  END IF;
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_guard_session(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Catatan pos hanya dari HP pos atau akun satpam.';
  END IF;
  IF p_event_type IS NULL OR p_event_type NOT IN ('extra_activity', 'guest_visit', 'logbook') THEN
    RAISE EXCEPTION 'INVALID_EVENT_TYPE';
  END IF;

  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id
    AND complex_id = v_complex_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  BEGIN
    v_guard_id := NULLIF(v_payload->>'guardId', '')::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    v_guard_id := NULL;
  END;
  IF v_guard_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = v_guard_id
      AND complex_id = v_complex_id
      AND (app.is_pos_device(v_complex_id) OR user_id = v_user_id)
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Satpam tidak dikenal di komplek ini.';
  END IF;

  IF p_event_type = 'extra_activity' THEN
    -- Poin selalu menunggu persetujuan pengurus dan dibatasi 0–20.
    INSERT INTO extra_activities (
      complex_id, guard_id, activity_type, before_photo_url, after_photo_url,
      points_awarded, status, activity_date
    ) VALUES (
      v_complex_id,
      v_guard_id,
      left(COALESCE(NULLIF(trim(v_payload->>'activityType'), ''), 'Aktivitas tambahan'), 120),
      COALESCE(v_payload->>'beforePhotoUrl', ''),
      COALESCE(v_payload->>'afterPhotoUrl', ''),
      LEAST(GREATEST(COALESCE((v_payload->>'pointsAwarded')::INTEGER, 5), 0), 20),
      'pending',
      (v_recorded_at AT TIME ZONE 'Asia/Jakarta')::DATE
    )
    RETURNING id INTO v_record_id;

  ELSIF p_event_type = 'guest_visit' THEN
    BEGIN
      v_house_id := NULLIF(v_payload->>'houseId', '')::UUID;
    EXCEPTION WHEN invalid_text_representation THEN
      v_house_id := NULL;
    END;
    IF v_house_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM houses WHERE id = v_house_id AND complex_id = v_complex_id
    ) THEN
      RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tujuan tamu tidak ada di komplek ini.';
    END IF;
    INSERT INTO guest_visits (
      complex_id, guest_name, target_house_id, purpose, visitor_count,
      plate_normalized, status, checked_in_at, expires_at
    ) VALUES (
      v_complex_id,
      left(COALESCE(NULLIF(trim(v_payload->>'guestName'), ''), 'Tamu'), 120),
      v_house_id,
      left(COALESCE(NULLIF(trim(v_payload->>'purpose'), ''), 'Bertamu'), 200),
      LEAST(GREATEST(COALESCE((v_payload->>'visitorCount')::INTEGER, 1), 1), 50),
      NULLIF(upper(regexp_replace(COALESCE(v_payload->>'vehiclePlate', ''), '[^A-Za-z0-9]', '', 'g')), ''),
      'allowed',
      v_recorded_at,
      v_recorded_at + INTERVAL '12 hours'
    )
    RETURNING id INTO v_record_id;

  ELSE -- logbook
    SELECT a.assignment_id INTO v_assignment_id
    FROM attendance a
    WHERE a.complex_id = v_complex_id
      AND a.guard_id = v_guard_id
      AND a.assignment_id IS NOT NULL
    ORDER BY a.login_at DESC
    LIMIT 1;
    IF v_assignment_id IS NULL THEN
      RAISE EXCEPTION 'NO_ACTIVE_SHIFT' USING HINT = 'Masuk shift dulu sebelum menulis buku jaga.';
    END IF;
    v_entry_type := lower(COALESCE(v_payload->>'entryType', 'incident'));
    IF v_entry_type NOT IN ('handover', 'incident', 'confidential') THEN
      v_entry_type := 'incident';
    END IF;
    INSERT INTO guard_logbook (
      complex_id, assignment_id, guard_id, entry_type, notes, incident_at
    ) VALUES (
      v_complex_id,
      v_assignment_id,
      v_guard_id,
      v_entry_type,
      left(COALESCE(NULLIF(trim(v_payload->>'summary'), ''), NULLIF(trim(v_payload->>'notes'), ''), 'Catatan pos'), 2000),
      v_recorded_at
    )
    RETURNING id INTO v_record_id;
  END IF;

  v_result := jsonb_build_object(
    'ok', TRUE,
    'event_type', p_event_type,
    'record_id', v_record_id,
    'synced_at', NOW()
  );

  INSERT INTO sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, client_recorded_at, result_payload
  ) VALUES (
    p_client_operation_id, v_complex_id, v_user_id, 'offline_' || p_event_type, v_recorded_at, v_result
  );

  RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Metrik kapasitas: hanya pengurus, dan angka per komplek sendiri.
--    Ukuran database tetap global karena kuota free-tier dibagi bersama.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.get_system_capacity_metrics()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT has_committee_role(
    v_complex_id,
    ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  RETURN jsonb_build_object(
    'db_size_bytes', pg_database_size(current_database()),
    'db_free_limit_bytes', 524288000,
    'complex_count', 1,
    'active_users_count', (SELECT count(*) FROM users WHERE complex_id = v_complex_id AND is_active = TRUE),
    'pending_notifications', (
      SELECT count(*) FROM notification_outbox
      WHERE complex_id = v_complex_id AND status = 'pending'
    ),
    'patrol_photos_unarchived', (
      SELECT count(*) FROM patrol_photos
      WHERE complex_id = v_complex_id AND deleted_from_storage_at IS NULL
    ),
    'measured_at', NOW()
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 6b. RETURNS TABLE (complex_id, ...) bentrok dengan nama kolom di
--     ON CONFLICT (complex_id, ...) -> "column reference complex_id is
--     ambiguous". Akibatnya create_complex dan pair_pos_device selalu gagal.
--     Semua pemakaian nama itu di badan fungsi memang bermaksud kolom.
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  v_sig TEXT;
  v_def TEXT;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.create_complex(text, text, text, bigint, bigint)',
    'public.create_pos_pairing_code()',
    'public.pair_pos_device(text, text, text)',
    'public.add_guard_quick(text, text, text, text)'
  ]
  LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    IF v_def NOT LIKE '%#variable_conflict%' THEN
      v_def := regexp_replace(
        v_def,
        'AS \$function\$',
        E'AS $function$\n#variable_conflict use_column'
      );
      EXECUTE v_def;
    END IF;
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. search_path: tambahkan `extensions` (pgcrypto di Supabase) ke semua
--    fungsi kita, dan kunci search_path fungsi yang belum punya.
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  r RECORD;
  v_path TEXT;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, p.proconfig, p.prosecdef
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'app')
      AND p.prokind = 'f'
      AND NOT EXISTS (
        SELECT 1 FROM pg_depend d
        WHERE d.objid = p.oid AND d.deptype = 'e'
      )
  LOOP
    SELECT substring(c FROM length('search_path=') + 1)
    INTO v_path
    FROM unnest(COALESCE(r.proconfig, ARRAY[]::TEXT[])) AS c
    WHERE c LIKE 'search_path=%';

    IF v_path IS NULL THEN
      v_path := 'public, app, extensions';
    ELSIF v_path NOT LIKE '%extensions%' THEN
      v_path := v_path || ', extensions';
    ELSE
      CONTINUE;
    END IF;

    EXECUTE format('ALTER FUNCTION %s SET search_path = %s', r.sig, v_path);
  END LOOP;
END;
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0015', 'Multi-komplek: tutup RPC lama, hak tulis langsung, kolom rahasia, peran satpam, search_path pgcrypto')
ON CONFLICT (version) DO NOTHING;
