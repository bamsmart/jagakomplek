-- Pemindai QR patroli: satpam memindai stiker QR di tiap titik patroli.
--
-- * Tiap titik selalu punya rahasia QR (titik lama diisi, titik baru dapat
--   otomatis), jadi modul bisa dinyalakan kapan saja tanpa QR yang kosong.
-- * Selain isi QR lengkap, server menerima kode cadangan 8 huruf yang dicetak
--   di bawah QR, untuk dipakai bila kamera HP rusak atau stiker kotor.
-- * Daftar QR untuk dicetak pengurus ikut membawa kode cadangan itu.
-- * Pengecekan QR berlaku bila pengurus menyalakan "Wajib scan QR di pos"
--   (feature flag qrCheckpoint).

ALTER TABLE checkpoints
  ALTER COLUMN qr_secret SET DEFAULT encode(extensions.gen_random_bytes(24), 'hex');

UPDATE checkpoints
SET qr_secret = encode(extensions.gen_random_bytes(24), 'hex')
WHERE qr_secret IS NULL OR qr_secret = '';

-- Kode cadangan: 8 huruf pertama token QR, huruf besar.
CREATE OR REPLACE FUNCTION app.checkpoint_manual_code(p_checkpoint_id uuid, p_secret text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'app', 'extensions'
AS $$
  SELECT upper(substr(app.checkpoint_qr_token(p_checkpoint_id, p_secret), 1, 8));
$$;

REVOKE ALL ON FUNCTION app.checkpoint_manual_code(uuid, text) FROM PUBLIC, anon, authenticated;

-- Cocokkan isi pindaian / ketikan dengan titik. Menerima isi QR lengkap,
-- tokennya saja, atau kode cadangan (spasi dan tanda hubung diabaikan).
CREATE OR REPLACE FUNCTION app.checkpoint_qr_matches(
  p_checkpoint_id uuid,
  p_secret text,
  p_input text
)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'app', 'extensions'
AS $$
DECLARE
  v_token text := app.checkpoint_qr_token(p_checkpoint_id, p_secret);
  v_input text := lower(btrim(COALESCE(p_input, '')));
  v_short text;
BEGIN
  IF v_token IS NULL OR v_input = '' THEN
    RETURN FALSE;
  END IF;
  IF v_input = v_token
     OR v_input = 'jagakomplek:cp:' || p_checkpoint_id::text || ':' || v_token THEN
    RETURN TRUE;
  END IF;
  v_short := regexp_replace(v_input, '[\s-]', '', 'g');
  RETURN length(v_short) = 8 AND v_short = substr(v_token, 1, 8);
END;
$$;

REVOKE ALL ON FUNCTION app.checkpoint_qr_matches(uuid, text, text) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.list_checkpoint_qr_codes();

CREATE FUNCTION public.list_checkpoint_qr_codes()
RETURNS TABLE (checkpoint_id uuid, name text, qr_payload text, manual_code text)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $$
DECLARE
  v_complex_id uuid := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  UPDATE checkpoints
  SET qr_secret = encode(extensions.gen_random_bytes(24), 'hex')
  WHERE complex_id = v_complex_id
    AND (qr_secret IS NULL OR qr_secret = '');
  RETURN QUERY
  SELECT c.id, c.name,
         'jagakomplek:cp:' || c.id::text || ':' || app.checkpoint_qr_token(c.id, c.qr_secret),
         app.checkpoint_manual_code(c.id, c.qr_secret)
  FROM checkpoints c
  WHERE c.complex_id = v_complex_id AND c.is_active
  ORDER BY c.sort_order, c.name;
END;
$$;

REVOKE ALL ON FUNCTION public.list_checkpoint_qr_codes() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_checkpoint_qr_codes() TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_patrol_photo_idempotent(
  p_client_operation_id uuid,
  p_round_id uuid,
  p_checkpoint_id uuid,
  p_guard_id uuid,
  p_photo_url text,
  p_photo_sha256 text,
  p_photo_dhash text,
  p_latitude double precision,
  p_longitude double precision,
  p_gps_accuracy_meters double precision,
  p_is_mock_location boolean,
  p_device_uptime_ms bigint,
  p_client_captured_at timestamptz,
  p_is_offline_queued boolean DEFAULT false,
  p_assignment_id uuid DEFAULT NULL,
  p_round_number integer DEFAULT NULL,
  p_qr_token text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app', 'extensions'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_is_pos BOOLEAN;
  v_existing JSONB;
  v_secret TEXT;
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
  v_is_pos := COALESCE(app.is_pos_device(v_complex_id), FALSE);
  IF NOT EXISTS (
    SELECT 1 FROM guards
    WHERE id = p_guard_id
      AND complex_id = v_complex_id
      AND (v_is_pos OR user_id = current_app_user_id())
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Satpam tidak dikenal di komplek ini.';
  END IF;

  -- Kiriman ulang dari antrean offline yang sudah tercatat: kembalikan hasil lama.
  SELECT result_payload INTO v_existing
  FROM sync_queue_receipts
  WHERE client_operation_id = p_client_operation_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF p_client_captured_at IS NULL OR p_client_captured_at > NOW() + INTERVAL '10 minutes' THEN
    RAISE EXCEPTION 'INVALID_CAPTURE_TIME' USING HINT = 'Jam HP tidak sesuai. Atur jam otomatis lalu ulangi.';
  END IF;

  -- Satpam harus sedang bertugas saat foto diambil. Dari HP Pos, absennya
  -- harus dibuat di HP Pos ini juga.
  IF NOT EXISTS (
    SELECT 1 FROM attendance a
    WHERE a.complex_id = v_complex_id
      AND a.guard_id = p_guard_id
      AND a.login_at <= p_client_captured_at + INTERVAL '10 minutes'
      AND (a.logout_at IS NULL OR a.logout_at >= p_client_captured_at - INTERVAL '5 minutes')
      AND a.login_at > NOW() - INTERVAL '3 days'
      AND (NOT v_is_pos OR a.session_sub = app.current_sub())
  ) THEN
    RAISE EXCEPTION 'NO_ACTIVE_SHIFT' USING HINT = 'Satpam belum masuk shift.';
  END IF;

  IF p_checkpoint_id IS NULL THEN
    -- "Keliling komplek" hanya boleh selama komplek belum punya titik patroli
    -- (atau foto diambil sebelum titik pertama disimpan).
    IF EXISTS (
      SELECT 1 FROM checkpoints c
      WHERE c.complex_id = v_complex_id
        AND c.is_active
        AND c.updated_at <= p_client_captured_at
    ) THEN
      RAISE EXCEPTION 'CHECKPOINT_REQUIRED' USING HINT = 'Pilih titik patroli.';
    END IF;
  ELSE
    SELECT c.qr_secret INTO v_secret
    FROM checkpoints c
    WHERE c.id = p_checkpoint_id AND c.complex_id = v_complex_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'CHECKPOINT_NOT_FOUND' USING HINT = 'Titik patroli tidak ada di komplek ini.';
    END IF;
    IF app.feature_flag_on(v_complex_id, 'qrCheckpoint') THEN
      IF NULLIF(btrim(COALESCE(p_qr_token, '')), '') IS NULL THEN
        RAISE EXCEPTION 'QR_REQUIRED' USING HINT = 'Pindai QR di titik patroli dulu.';
      END IF;
      IF NOT app.checkpoint_qr_matches(p_checkpoint_id, v_secret, p_qr_token) THEN
        RAISE EXCEPTION 'QR_INVALID' USING HINT = 'QR bukan milik titik ini.';
      END IF;
    END IF;
  END IF;

  RETURN app._submit_patrol_photo_impl(
    p_client_operation_id, p_round_id, p_checkpoint_id, p_guard_id, p_photo_url,
    p_photo_sha256, p_photo_dhash, p_latitude, p_longitude, p_gps_accuracy_meters,
    p_is_mock_location, p_device_uptime_ms, p_client_captured_at, p_is_offline_queued,
    p_assignment_id, p_round_number
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.submit_patrol_photo_idempotent(
  uuid, uuid, uuid, uuid, text, text, text, double precision, double precision,
  double precision, boolean, bigint, timestamptz, boolean, uuid, integer, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_patrol_photo_idempotent(
  uuid, uuid, uuid, uuid, text, text, text, double precision, double precision,
  double precision, boolean, bigint, timestamptz, boolean, uuid, integer, text
) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0098', 'Pemindai QR patroli: kode cadangan, rahasia QR untuk semua titik')
ON CONFLICT (version) DO NOTHING;
