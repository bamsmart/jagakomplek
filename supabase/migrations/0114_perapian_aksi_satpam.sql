-- 0114_perapian_aksi_satpam.sql
-- Perapian aksi satpam:
--   * claim_shift_offer_v2: HP Pos tadinya bisa mengambil tawaran shift atas
--     nama satpam mana pun. Sekarang sama dengan aturan AB-27: satpam itu
--     sendiri, HP Pos tempat satpam itu sedang masuk shift, atau pengurus inti.
--     Aplikasi sudah selalu memakai satpam yang sedang masuk shift.
--   * submit_patrol_photo_idempotent: hasil kiriman ulang hanya dicari di
--     komplek pemanggil.

CREATE OR REPLACE FUNCTION public.claim_shift_offer_v2(
  p_offer_id UUID,
  p_guard_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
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
  UPDATE public.shift_offers SET status = 'claimed', claimed_by_guard_id = p_guard_id, claimed_at = NOW()
  WHERE id = p_offer_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, COALESCE(v_user_id, v_guard_user_id), 'Satpam/Pengurus', 'schedule',
          'Ambil tawaran shift', 'shift_offers', p_offer_id, to_jsonb('claimed'::TEXT));
END;
$$;
REVOKE ALL ON FUNCTION public.claim_shift_offer_v2(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_shift_offer_v2(UUID, UUID) TO authenticated;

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
  -- AB-17
  v_meta JSONB;
  v_etag TEXT;
  v_flags TEXT[] := ARRAY[]::TEXT[];
  v_cp RECORD;
  v_distance DOUBLE PRECISION;
  v_result JSONB;
  v_photo_id UUID;
  v_reason TEXT;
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
  WHERE client_operation_id = p_client_operation_id
    AND complex_id = v_complex_id;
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

  -- AB-17: foto yang sama tidak boleh dipakai ulang oleh satpam yang sama
  -- selama 30 hari. Dicek dari eTag file di server, bukan hash dari aplikasi.
  PERFORM pg_advisory_xact_lock(hashtext('patrol_photo:' || p_guard_id::text));
  IF to_regclass('storage.objects') IS NOT NULL THEN
    SELECT o.metadata INTO v_meta
    FROM storage.objects o
    WHERE o.bucket_id = 'patrol-photos' AND o.name = p_photo_url
    LIMIT 1;
    IF NOT FOUND THEN
      v_flags := v_flags || 'Foto tidak ditemukan di server saat dikirim'::text;
    ELSE
      v_etag := NULLIF(btrim(COALESCE(v_meta ->> 'eTag', ''), '"'), '');
    END IF;
  END IF;
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM patrol_photos pp
    WHERE pp.complex_id = v_complex_id
      AND pp.guard_id = p_guard_id
      AND pp.server_etag = v_etag
      AND pp.server_received_at > NOW() - INTERVAL '30 days'
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PATROL_PHOTO'
      USING HINT = 'Foto ini sudah pernah dikirim. Ambil foto baru di titik patroli.';
  END IF;

  -- AB-17: foto lama tetap diterima tetapi ditandai untuk diperiksa.
  IF p_client_captured_at < NOW() - INTERVAL '2 hours' THEN
    v_flags := v_flags || CASE
      WHEN p_is_offline_queued THEN 'Foto dari antrean offline, diambil lebih dari 2 jam sebelum terkirim'
      ELSE 'Foto diambil lebih dari 2 jam sebelum dikirim'
    END;
  END IF;

  -- AB-17: lokasi foto dibandingkan dengan lokasi titik patroli di server.
  IF p_checkpoint_id IS NOT NULL THEN
    SELECT c.latitude, c.longitude, c.radius_meters INTO v_cp
    FROM checkpoints c WHERE c.id = p_checkpoint_id;
    IF FOUND AND NOT (v_cp.latitude = 0 AND v_cp.longitude = 0) THEN
      IF p_latitude IS NULL OR p_longitude IS NULL OR (p_latitude = 0 AND p_longitude = 0) THEN
        v_flags := v_flags || 'Lokasi GPS tidak terbaca'::text;
      ELSE
        v_distance := app.distance_meters(p_latitude, p_longitude, v_cp.latitude, v_cp.longitude);
        IF v_distance > GREATEST(75, COALESCE(v_cp.radius_meters, 0)) THEN
          v_flags := v_flags || format('Lokasi foto %s m dari titik patroli', round(v_distance)::bigint);
        END IF;
      END IF;
    END IF;
  END IF;
  IF p_gps_accuracy_meters IS NULL OR p_gps_accuracy_meters > 100 THEN
    v_flags := v_flags || 'Sinyal GPS kurang akurat (lebih dari 100 m)'::text;
  END IF;

  v_result := app._submit_patrol_photo_impl(
    p_client_operation_id, p_round_id, p_checkpoint_id, p_guard_id, p_photo_url,
    p_photo_sha256, p_photo_dhash, p_latitude, p_longitude, p_gps_accuracy_meters,
    p_is_mock_location, p_device_uptime_ms, p_client_captured_at, p_is_offline_queued,
    p_assignment_id, p_round_number
  );
  v_photo_id := NULLIF(v_result ->> 'photo_id', '')::uuid;
  IF v_photo_id IS NOT NULL THEN
    UPDATE patrol_photos pp
    SET server_etag = v_etag,
        is_flagged = pp.is_flagged OR cardinality(v_flags) > 0,
        flag_reason = NULLIF(concat_ws('; ', pp.flag_reason, NULLIF(array_to_string(v_flags, '; '), '')), '')
    WHERE pp.id = v_photo_id
    RETURNING pp.flag_reason INTO v_reason;
    IF cardinality(v_flags) > 0 THEN
      v_result := v_result || jsonb_build_object('is_flagged', TRUE, 'flag_reason', v_reason);
      UPDATE sync_queue_receipts
      SET result_payload = v_result
      WHERE client_operation_id = p_client_operation_id
        AND complex_id = v_complex_id;
    END IF;
  END IF;
  RETURN v_result;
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
VALUES ('0114', 'Perapian AB-27: ambil tawaran shift dari HP Pos hanya untuk satpam yang masuk shift')
ON CONFLICT (version) DO NOTHING;
