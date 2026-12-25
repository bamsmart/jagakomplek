-- 0144: SOS memanggil petugas dan mengabari semua warga.
-- HP Pos, satpam, dan pengurus menerima alarm (kanal 'darurat', berdering di
-- aplikasi Android). Warga lain menerima notifikasi biasa berisi nomor rumah.

CREATE OR REPLACE FUNCTION public.trg_outbox_on_emergency_alert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public, app
AS $function$
DECLARE
  v_incident TEXT := NULLIF(trim(COALESCE(NEW.incident_type, '')), '');
  v_body TEXT;
  v_payload JSONB;
  v_house_label TEXT;
BEGIN
  SELECT NULLIF(concat_ws('-', NULLIF(trim(h.block), ''), NULLIF(trim(h.number), '')), '')
  INTO v_house_label
  FROM houses h WHERE h.id = NEW.house_id;

  IF COALESCE(NEW.needs_confirmation, FALSE) THEN
    -- Satu ringkasan per jam per akun untuk pengurus, lewat kanal biasa.
    IF NOT EXISTS (
      SELECT 1 FROM emergency_alerts ea
      WHERE ea.triggered_by = NEW.triggered_by
        AND ea.id <> NEW.id
        AND ea.needs_confirmation = TRUE
        AND ea.created_at > NOW() - INTERVAL '1 hour'
    ) THEN
      PERFORM app.notify_committee(
        NEW.complex_id,
        ARRAY[NEW.triggered_by],
        'Tombol darurat ditekan berulang',
        'Akun dari rumah ' || COALESCE(v_house_label, '-')
          || ' menekan tombol darurat berkali-kali. Alarm berikutnya dicatat tanpa membunyikan HP Pos. Mohon cek ke warga tersebut.',
        jsonb_build_object('type', 'emergency_needs_confirmation', 'alert_id', NEW.id)
      );
    END IF;
    RETURN NEW;
  END IF;

  v_body := CASE
    WHEN v_house_label IS NOT NULL THEN 'Rumah ' || v_house_label
    ELSE 'Warga'
  END || ' menekan tombol darurat'
    || COALESCE(' (' || v_incident || ')', '') || '. Segera cek lokasi!';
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
    -- HP penekan tidak ikut berdering: bisa membahayakannya saat ada maling.
    AND u.id IS DISTINCT FROM NEW.triggered_by
    AND EXISTS (
      SELECT 1 FROM committee_terms ct
      WHERE ct.user_id = u.id
        AND ct.complex_id = NEW.complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    )
    AND NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.user_id = u.id
        AND g.complex_id = NEW.complex_id
        AND g.is_active = TRUE
    );

  -- Warga lain: notifikasi biasa berisi nomor rumah, tanpa bunyi alarm.
  -- Jenis kejadian tidak disebut karena bisa menyangkut kesehatan penghuni.
  INSERT INTO notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    'SOS dari ' || COALESCE('rumah ' || v_house_label, 'warga'),
    'Satpam dan pengurus sudah dipanggil. Bila aman, bantu tetangga Anda.',
    jsonb_build_object('type', 'emergency_neighbor', 'alert_id', NEW.id)
  FROM users u
  WHERE u.complex_id = NEW.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.id IS DISTINCT FROM NEW.triggered_by
    AND NOT EXISTS (
      SELECT 1 FROM guards g
      WHERE g.user_id = u.id
        AND g.complex_id = NEW.complex_id
        AND g.is_active = TRUE
    )
    AND NOT EXISTS (
      SELECT 1 FROM committee_terms ct
      WHERE ct.user_id = u.id
        AND ct.complex_id = NEW.complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    );

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.trg_outbox_on_emergency_alert() FROM PUBLIC, anon, authenticated;

-- Sama dengan 0140, ditambah 'emergency_neighbor'.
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
      'emergency_neighbor',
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
VALUES ('0144', 'SOS: petugas menerima alarm berisi nomor rumah, warga lain menerima notifikasi')
ON CONFLICT (version) DO NOTHING;
