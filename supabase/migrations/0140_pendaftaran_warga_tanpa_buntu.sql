-- 0140_pendaftaran_warga_tanpa_buntu.sql
-- 1. preview_invite untuk kode warga menyebut status pembuka link sendiri
--    (my_status 'approved' atau 'pending'), supaya warga yang sudah diterima
--    langsung ke beranda dan yang masih menunggu ke layar menunggu, bukan ke
--    formulir pendaftaran lagi.
-- 2. Pendaftar mendapat notifikasi "Pendaftaran rumah terkirim" (tipe
--    registration_received) begitu HP-nya terdaftar untuk notifikasi. Token
--    baru bisa dicatat setelah pendaftaran ada, jadi pemicunya di push_tokens;
--    pemicu saat pendaftaran dibuat akan selalu terlalu cepat.

-- ---------------------------------------------------------------------------
-- 1. Status pembuka link warga
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.my_status_in_complex(p_complex_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT CASE
    -- Warga yang disetujui tetapi rumahnya sudah tidak aktif harus tetap bisa
    -- mendaftar rumah lagi, jadi tidak dianggap 'approved'.
    WHEN u.is_approved AND u.is_active AND (
      EXISTS (
        SELECT 1 FROM public.house_members hm
        WHERE hm.user_id = u.id AND hm.complex_id = u.complex_id AND hm.is_active
      )
      OR EXISTS (
        SELECT 1 FROM public.committee_terms ct
        WHERE ct.user_id = u.id AND ct.complex_id = u.complex_id AND ct.is_active
          AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      )
    ) THEN 'approved'
    WHEN EXISTS (
      SELECT 1 FROM public.registration_requests rr
      WHERE rr.user_id = u.id AND rr.complex_id = u.complex_id AND rr.status = 'pending'
    ) THEN 'pending'
  END
  FROM public.users u
  WHERE u.complex_id = p_complex_id AND u.auth_uid = app.current_sub()
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION app.my_status_in_complex(UUID) FROM PUBLIC, anon, authenticated;

-- Sama dengan 0123, ditambah my_status dan complex_id untuk kode warga.
CREATE OR REPLACE FUNCTION public.preview_invite(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT := app.client_ip();
  v_res JSONB;
  v_req committee_join_requests%ROWTYPE;
  v_complex_name TEXT;
  v_complex_id UUID;
  v_my_status TEXT;
BEGIN
  PERFORM app.require_real_account('Masuk dengan akun Google dulu untuk membuka undangan.');
  IF NOT app.invite_miss_budget_left() THEN
    RAISE EXCEPTION 'TOO_MANY_ATTEMPTS'
      USING HINT = 'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.';
  END IF;
  IF v_ip IS NOT NULL THEN
    PERFORM app.check_rate_limit('invite_preview_ip:' || v_ip, 600, INTERVAL '1 hour');
  END IF;

  v_res := app._preview_invite_impl(p_code);

  IF v_res ->> 'status' = 'not_found' THEN
    PERFORM app.record_invite_miss();
    RETURN v_res;
  END IF;

  IF v_res ->> 'status' = 'active' AND v_res ->> 'kind' = 'warga' THEN
    SELECT c.id INTO v_complex_id FROM public.complexes c WHERE c.join_code = v_res ->> 'code';
    v_my_status := app.my_status_in_complex(v_complex_id);
    IF v_my_status IS NOT NULL THEN
      v_res := v_res || jsonb_build_object('my_status', v_my_status, 'complex_id', v_complex_id);
    END IF;
    RETURN v_res;
  END IF;

  IF v_res ->> 'status' = 'used' AND v_res ->> 'kind' = 'pengurus' THEN
    SELECT r.* INTO v_req
    FROM committee_join_requests r
    JOIN complex_invites ci ON ci.id = r.invite_id
    WHERE ci.code = v_res ->> 'code' AND r.auth_uid = app.current_sub();
    IF FOUND THEN
      IF v_req.status = 'menunggu' AND v_req.requested_at < NOW() - INTERVAL '24 hours' THEN
        PERFORM app.expire_committee_join_requests(v_req.complex_id);
        v_req.status := 'kedaluwarsa';
      END IF;
      SELECT c.name INTO v_complex_name FROM public.complexes c WHERE c.id = v_req.complex_id;
      IF v_req.status = 'disetujui' THEN
        RETURN jsonb_build_object(
          'status', 'approved',
          'request_status', 'disetujui',
          'kind', 'pengurus',
          'code', v_res ->> 'code',
          'complex_id', v_req.complex_id,
          'complex_name', v_complex_name,
          'role_code', v_req.role_code
        );
      END IF;
      IF v_req.status IN ('menunggu', 'ditolak', 'kedaluwarsa', 'dibatalkan') THEN
        RETURN jsonb_build_object(
          'status', CASE v_req.status WHEN 'menunggu' THEN 'pending_approval' ELSE 'rejected' END,
          'request_status', v_req.status,
          'kind', 'pengurus',
          'code', v_res ->> 'code',
          'complex_id', v_req.complex_id,
          'complex_name', v_complex_name,
          'role_code', v_req.role_code
        );
      END IF;
    END IF;
  END IF;
  RETURN v_res;
END;
$$;
REVOKE ALL ON FUNCTION public.preview_invite(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preview_invite(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Notifikasi "Pendaftaran rumah terkirim"
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.trg_registration_received_push()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_req RECORD;
BEGIN
  IF NEW.user_id IS NULL THEN
    RETURN NULL;
  END IF;
  -- Dibatasi satu hari: outbox lama dibersihkan berkala, jadi pendaftaran yang
  -- lama menunggu tidak boleh dikabari ulang setiap token diperbarui.
  SELECT rr.id, rr.complex_id, rr.proposed_block, rr.proposed_number INTO v_req
  FROM public.registration_requests rr
  WHERE rr.user_id = NEW.user_id
    AND rr.complex_id = NEW.complex_id
    AND rr.status = 'pending'
    AND rr.created_at > NOW() - INTERVAL '1 day'
  ORDER BY rr.created_at DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.notification_outbox o
    WHERE o.recipient_user_id = NEW.user_id
      AND o.payload ->> 'type' = 'registration_received'
      AND o.payload ->> 'request_id' = v_req.id::text
  ) THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_req.complex_id, NEW.user_id, 'umum', 'Pendaftaran rumah terkirim',
    format('Rumah %s-%s sedang menunggu persetujuan pengurus. Kami kabari begitu diputuskan.',
           v_req.proposed_block, v_req.proposed_number),
    jsonb_build_object('type', 'registration_received', 'request_id', v_req.id)
  );
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_registration_received_push() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_push_tokens_registration_received ON public.push_tokens;
CREATE TRIGGER trg_push_tokens_registration_received
AFTER INSERT OR UPDATE OF user_id, last_seen_at ON public.push_tokens
FOR EACH ROW
EXECUTE FUNCTION app.trg_registration_received_push();

-- Sama dengan 0138, ditambah 'registration_received'.
DROP TRIGGER IF EXISTS trg_notification_outbox_urgent_dispatch ON public.notification_outbox;
CREATE TRIGGER trg_notification_outbox_urgent_dispatch
AFTER INSERT ON public.notification_outbox
FOR EACH ROW
WHEN (
  NEW.status = 'pending'
  AND (
    NEW.channel = 'darurat'
    OR COALESCE(NEW.payload ->> 'type', '') IN (
      'announcement',
      'committee_join_request',
      'committee_join_approved',
      'committee_join_rejected',
      'committee_joined',
      'registration_submitted',
      'registration_received',
      'registration_approved',
      'registration_rejected',
      'guard_link_pending',
      'guard_link_approved',
      'payment_submitted',
      'payment_verified',
      'shift_started',
      'shift_hijack_reported'
    )
  )
)
EXECUTE FUNCTION app.trg_dispatch_urgent_outbox();

INSERT INTO public.schema_migrations (version, description)
VALUES ('0140', 'Link warga menyebut status pembukanya; pendaftar dikabari saat pendaftaran terkirim')
ON CONFLICT (version) DO NOTHING;
