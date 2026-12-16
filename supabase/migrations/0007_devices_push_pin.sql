-- 0007_devices_push_pin.sql
-- F1.3 + F5.6 + F5.8 + F7.7:
--   - `push_tokens`: FCM registration tokens per user/device (Android & Web PWA).
--   - `notification_outbox`: Transactional push notification queue drained by `send-push`.
--   - `pos_devices` & `device_pairing_codes`: QR pairing for shared guard post phones (Firebase Anonymous).
--   - `guards` PIN lock audit timestamp (`pin_locked_at`, `pin_updated_at`).
--   - `client_errors`: Lightweight web & Android crash/error reporting.
--   - `job_runs`: Scheduled job execution log & failure alerting (P29).
--   - `complex_directory`: Optional P2 multi-server directory (`join_code` -> server URL + key).
--   - Archival columns on `patrol_photos` & `attendance` for Google Drive > 30-day archive.

-- 1. FCM push tokens
CREATE TABLE IF NOT EXISTS push_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID REFERENCES users(id) ON DELETE CASCADE,
  auth_sub TEXT NOT NULL,
  token TEXT NOT NULL UNIQUE,
  platform TEXT NOT NULL CHECK (platform IN ('android', 'web')),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Transactional notification outbox (drained by Edge Function `send-push`)
CREATE TABLE IF NOT EXISTS notification_outbox (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  recipient_user_id UUID REFERENCES users(id) ON DELETE CASCADE,
  recipient_role TEXT CHECK (
    recipient_role IS NULL
    OR recipient_role IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas', 'pos', 'all_warga')
  ),
  channel TEXT NOT NULL DEFAULT 'umum' CHECK (channel IN ('darurat', 'patroli', 'jadwal', 'iuran', 'umum')),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'sent', 'failed')),
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  client_op_id UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  sent_at TIMESTAMPTZ
);

-- 3. Shared POS device binding (Firebase Anonymous UID <-> Complex)
CREATE TABLE IF NOT EXISTS pos_devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  device_id UUID REFERENCES devices(id) ON DELETE SET NULL,
  firebase_anon_sub TEXT NOT NULL UNIQUE,
  label TEXT NOT NULL DEFAULT 'HP Pos',
  paired_by UUID REFERENCES users(id),
  paired_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. One-time QR pairing codes (expire in 10 minutes)
CREATE TABLE IF NOT EXISTS device_pairing_codes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  code TEXT NOT NULL UNIQUE,
  created_by UUID NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT NOW() + INTERVAL '10 minutes',
  used_by_sub TEXT,
  used_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ
);

-- 5. Server PIN metadata on guards (pin_hash already exists in 0001; never store plaintext PIN)
ALTER TABLE guards
  ADD COLUMN IF NOT EXISTS pin_locked_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pin_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- 6. Lightweight client error log (Android & Web)
CREATE TABLE IF NOT EXISTS client_errors (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID REFERENCES complexes(id) ON DELETE SET NULL,
  auth_sub TEXT,
  platform TEXT NOT NULL CHECK (platform IN ('android', 'web', 'ios', 'other')),
  app_version TEXT NOT NULL DEFAULT '',
  error_message TEXT NOT NULL,
  stack_trace TEXT,
  context JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. Scheduled job execution telemetry (F7.7 -> P29 system health)
CREATE TABLE IF NOT EXISTS job_runs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_name TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('running', 'success', 'failed')),
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  finished_at TIMESTAMPTZ,
  summary JSONB NOT NULL DEFAULT '{}'::jsonb,
  error_message TEXT
);

-- 8. Multi-server complex directory (F5.8 prep; inactive until complex outgrows shared tier)
CREATE TABLE IF NOT EXISTS complex_directory (
  join_code TEXT PRIMARY KEY,
  complex_name TEXT NOT NULL,
  supabase_url TEXT NOT NULL,
  supabase_publishable_key TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 9. Photo archival tracking for Google Drive > 30-day archive & > 90-day purge (F5.6)
ALTER TABLE patrol_photos
  ADD COLUMN IF NOT EXISTS drive_file_id TEXT,
  ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS deleted_from_storage_at TIMESTAMPTZ;

ALTER TABLE attendance
  ADD COLUMN IF NOT EXISTS selfie_drive_file_id TEXT,
  ADD COLUMN IF NOT EXISTS selfie_archived_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS selfie_deleted_from_storage_at TIMESTAMPTZ;

-- 10. Resolve active complex for BOTH authenticated residents/committee AND paired POS devices
CREATE OR REPLACE FUNCTION current_user_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (
      SELECT uac.complex_id
      FROM user_active_complex uac
      JOIN users u ON u.complex_id = uac.complex_id
                  AND u.auth_uid = uac.auth_uid
                  AND u.is_active = TRUE
      WHERE uac.auth_uid = app.current_sub()
    ),
    (
      SELECT complex_id FROM users
      WHERE auth_uid = app.current_sub() AND is_active = TRUE
      ORDER BY created_at
      LIMIT 1
    ),
    (
      SELECT complex_id FROM pos_devices
      WHERE firebase_anon_sub = app.current_sub() AND is_active = TRUE
      LIMIT 1
    )
  );
$$;

INSERT INTO schema_migrations (version, description)
VALUES ('0007', 'Push tokens, notification outbox, POS QR pairing, client errors, job runs, and photo archival fields')
ON CONFLICT (version) DO NOTHING;
