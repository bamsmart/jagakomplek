-- 0132_selfie_absen_asli_jam_server.sql
-- Selfie absen harus foto baru milik satpam yang absen, menurut jam server.
--   * Sebelum kamera dibuka, aplikasi meminta tiket selfie. Umur selfie
--     dihitung dari jam server saat tiket dibuat, jadi mengubah jam HP atau
--     menyimpan foto dari rumah tidak ada gunanya.
--   * Satu tiket untuk satu satpam, satu HP, dan satu absen (10 menit).
--   * Berkas foto yang sama tidak pernah diterima dua kali di satu komplek.
--   * Aplikasi lama tetap bisa absen. HP yang pernah memakai tiket tidak bisa
--     kembali ke cara lama.
--   * Bisa dimatikan pengurus (app.check_in_rules). Saat mati, hanya aturan lama
--     0101 yang berlaku: selfie baru diunggah dari HP itu.
--   * Wajah yang tidak terbaca di HP tidak membuat satpam buntu: absen
--     diterima dan pengurus diminta memeriksa fotonya.

CREATE TABLE app.check_in_selfies (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES public.guards(id) ON DELETE CASCADE,
  session_sub TEXT,
  is_ticket BOOLEAN NOT NULL DEFAULT TRUE,
  issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  face_missing BOOLEAN NOT NULL DEFAULT FALSE,
  etag TEXT,
  used_at TIMESTAMPTZ
);
CREATE INDEX check_in_selfies_session_idx ON app.check_in_selfies (session_sub, issued_at DESC);
CREATE INDEX check_in_selfies_etag_idx ON app.check_in_selfies (complex_id, etag) WHERE used_at IS NOT NULL;
ALTER TABLE app.check_in_selfies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app.check_in_selfies FROM PUBLIC, anon, authenticated;

-- Nomor tiket adalah nama berkasnya: <komplek>/<tahun>/<bulan>/<tiket>.jpg
CREATE OR REPLACE FUNCTION app.selfie_ticket_id(p_path TEXT)
RETURNS UUID
LANGUAGE sql
IMMUTABLE
SET search_path = public, app, pg_temp
AS $$
  SELECT substring(lower(COALESCE(p_path, '')) FROM
    '/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.jpg$')::UUID;
$$;
REVOKE ALL ON FUNCTION app.selfie_ticket_id(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.selfie_problem(p_complex_id UUID, p_path TEXT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_path TEXT := NULLIF(btrim(COALESCE(p_path, '')), '');
  v_obj RECORD;
  v_ticket app.check_in_selfies%ROWTYPE;
  v_strict BOOLEAN := app.check_in_rule_on(p_complex_id, 'selfie');
BEGIN
  IF v_path IS NULL THEN
    RETURN 'Selfie awal shift wajib diambil.';
  END IF;
  IF v_path ~* '^[a-z][a-z0-9+.-]*:'
     OR position('..' IN v_path) > 0
     OR split_part(v_path, '/', 1) <> p_complex_id::text
     OR length(v_path) > 300 THEN
    RETURN 'Selfie tidak valid. Ambil selfie lagi dari aplikasi.';
  END IF;

  SELECT * INTO v_ticket FROM app.check_in_selfies
  WHERE id = app.selfie_ticket_id(v_path) AND is_ticket;
  IF NOT v_strict THEN
    NULL;
  ELSIF v_ticket.id IS NOT NULL THEN
    IF v_ticket.complex_id <> p_complex_id
       OR v_ticket.session_sub IS DISTINCT FROM app.current_sub() THEN
      RETURN 'Selfie harus diambil dari HP ini. Ambil selfie lagi.';
    END IF;
    IF v_ticket.used_at IS NOT NULL THEN
      RETURN 'Selfie ini sudah dipakai absen. Ambil selfie baru.';
    END IF;
    IF v_ticket.issued_at < NOW() - INTERVAL '10 minutes' THEN
      RETURN 'Selfie sudah lebih dari 10 menit. Ambil selfie baru.';
    END IF;
  ELSIF EXISTS (
    SELECT 1 FROM app.check_in_selfies
    WHERE session_sub = app.current_sub() AND is_ticket
  ) THEN
    RETURN 'Selfie harus diambil langsung dari kamera aplikasi. Ambil selfie lagi.';
  END IF;

  IF to_regclass('storage.objects') IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT o.owner_id::text AS owner_id, o.created_at,
         NULLIF(btrim(COALESCE(o.metadata ->> 'eTag', ''), '"'), '') AS etag
  INTO v_obj
  FROM storage.objects o
  WHERE o.bucket_id = 'selfies' AND o.name = v_path
  LIMIT 1;
  IF NOT FOUND THEN
    RETURN 'Selfie belum terkirim. Periksa internet lalu coba lagi.';
  END IF;
  IF v_obj.owner_id IS DISTINCT FROM app.current_sub() THEN
    RETURN 'Selfie harus diambil dari HP ini. Ambil selfie lagi.';
  END IF;
  IF v_obj.created_at < NOW() - INTERVAL '10 minutes' THEN
    RETURN 'Selfie sudah lebih dari 10 menit. Ambil selfie baru.';
  END IF;
  IF v_strict AND v_obj.etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM app.check_in_selfies
    WHERE complex_id = p_complex_id AND etag = v_obj.etag AND used_at IS NOT NULL
  ) THEN
    RETURN 'Foto ini sudah pernah dipakai absen. Ambil selfie baru.';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.selfie_problem(UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- Saat absen tersimpan: tiket habis dan sidik berkasnya dicatat. Penolakan di
-- sini membatalkan absennya, jadi dua absen bersamaan tidak bisa berbagi foto.
CREATE OR REPLACE FUNCTION app.consume_check_in_selfie()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_ticket app.check_in_selfies%ROWTYPE;
  v_etag TEXT;
  v_name TEXT;
  v_user UUID;
BEGIN
  IF NOT app.check_in_rule_on(NEW.complex_id, 'selfie') THEN
    RETURN NEW;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('check_in_selfies:' || NEW.complex_id::TEXT, 0));
  IF to_regclass('storage.objects') IS NOT NULL THEN
    SELECT NULLIF(btrim(COALESCE(o.metadata ->> 'eTag', ''), '"'), '') INTO v_etag
    FROM storage.objects o
    WHERE o.bucket_id = 'selfies' AND o.name = btrim(NEW.selfie_url)
    LIMIT 1;
  END IF;
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM app.check_in_selfies
    WHERE complex_id = NEW.complex_id AND etag = v_etag AND used_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'SELFIE_REQUIRED' USING HINT = 'Foto ini sudah pernah dipakai absen. Ambil selfie baru.';
  END IF;

  SELECT * INTO v_ticket FROM app.check_in_selfies
  WHERE id = app.selfie_ticket_id(NEW.selfie_url) AND is_ticket AND complex_id = NEW.complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etag IS NOT NULL THEN
      INSERT INTO app.check_in_selfies (complex_id, guard_id, session_sub, is_ticket, etag, used_at)
      VALUES (NEW.complex_id, NEW.guard_id, NEW.session_sub, FALSE, v_etag, NOW());
    END IF;
    RETURN NEW;
  END IF;

  IF v_ticket.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'SELFIE_REQUIRED' USING HINT = 'Selfie ini sudah dipakai absen. Ambil selfie baru.';
  END IF;
  IF v_ticket.guard_id <> NEW.guard_id THEN
    RAISE EXCEPTION 'SELFIE_REQUIRED' USING HINT = 'Selfie ini milik satpam lain. Ambil selfie Anda sendiri.';
  END IF;
  UPDATE app.check_in_selfies SET used_at = NOW(), etag = v_etag WHERE id = v_ticket.id;

  IF v_ticket.face_missing THEN
    SELECT u.full_name, u.id INTO v_name, v_user
    FROM public.guards g JOIN public.users u ON u.id = g.user_id WHERE g.id = NEW.guard_id;
    PERFORM app.notify_committee(
      NEW.complex_id, ARRAY[v_user],
      'Periksa selfie absen satpam',
      format('Wajah tidak terbaca di selfie masuk shift %s. Periksa fotonya di menu Satpam, bagian Selfie absen terakhir.', COALESCE(v_name, 'satpam')),
      jsonb_build_object('type', 'check_in_selfie_review', 'attendance_id', NEW.id)
    );
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.consume_check_in_selfie() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER attendance_consume_selfie
  AFTER INSERT ON public.attendance
  FOR EACH ROW EXECUTE FUNCTION app.consume_check_in_selfie();

-- Dipanggil tepat sebelum kamera dibuka.
CREATE OR REPLACE FUNCTION public.begin_check_in_selfie(p_guard_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_id UUID;
BEGIN
  IF app.is_revoked_pos_device() THEN
    RAISE EXCEPTION 'POS_REVOKED' USING HINT = 'Perangkat HP Pos ini telah dicabut aksesnya oleh pengurus.';
  END IF;
  IF v_complex_id IS NULL OR NOT app.is_guard_session(v_complex_id)
     OR NOT app.check_in_guard_allowed(v_complex_id, p_guard_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Selfie absen hanya dari HP pos atau akun satpam itu sendiri.';
  END IF;
  IF NOT app.check_in_rule_on(v_complex_id, 'selfie') THEN
    RETURN jsonb_build_object('ticket_id', NULL, 'server_time', NOW());
  END IF;
  IF (SELECT count(*) FROM app.check_in_selfies
      WHERE session_sub = app.current_sub() AND issued_at > NOW() - INTERVAL '10 minutes') >= 30 THEN
    RAISE EXCEPTION 'TOO_MANY_SELFIES' USING HINT = 'Terlalu banyak selfie dari HP ini. Tunggu 10 menit lalu coba lagi.';
  END IF;
  INSERT INTO app.check_in_selfies (complex_id, guard_id, session_sub)
  VALUES (v_complex_id, p_guard_id, app.current_sub())
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ticket_id', v_id, 'server_time', NOW());
END;
$$;

-- Satpam tetap memakai foto yang wajahnya tidak terbaca: pengurus diberi tahu
-- saat absennya diterima.
CREATE OR REPLACE FUNCTION public.flag_check_in_selfie(p_ticket_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  UPDATE app.check_in_selfies SET face_missing = TRUE
  WHERE id = p_ticket_id AND is_ticket AND used_at IS NULL
    AND complex_id = current_user_complex_id() AND session_sub = app.current_sub();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'SELFIE_REQUIRED' USING HINT = 'Selfie ini tidak berlaku lagi. Ambil selfie baru.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.begin_check_in_selfie(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.flag_check_in_selfie(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.begin_check_in_selfie(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.flag_check_in_selfie(UUID) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION app.job_cleanup_growing_tables()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_receipts INTEGER;
  v_previews INTEGER;
  v_checks INTEGER;
BEGIN
  -- Antrean offline di HP dikirim dalam hitungan hari; 30 hari cukup untuk
  -- menolak kiriman ganda.
  DELETE FROM public.sync_queue_receipts
  WHERE server_received_at < NOW() - INTERVAL '30 days';
  GET DIAGNOSTICS v_receipts = ROW_COUNT;

  DELETE FROM public.invite_preview_attempts
  WHERE attempted_at < NOW() - INTERVAL '7 days';
  GET DIAGNOSTICS v_previews = ROW_COUNT;

  -- 0131: catatan lokasi absen disimpan 90 hari, sama seperti selfie.
  DELETE FROM app.check_in_permits WHERE requested_at < NOW() - INTERVAL '90 days';
  DELETE FROM app.check_in_location_checks WHERE created_at < NOW() - INTERVAL '90 days';
  GET DIAGNOSTICS v_checks = ROW_COUNT;

  -- 0132: tiket yang tidak terpakai cukup 2 hari; sidik foto terpakai disimpan
  -- setahun. Tiket terakhir tiap HP disimpan supaya HP itu tidak bisa kembali
  -- ke cara lama.
  DELETE FROM app.check_in_selfies c
  WHERE c.issued_at < NOW() - CASE WHEN c.used_at IS NULL THEN INTERVAL '2 days' ELSE INTERVAL '1 year' END
    AND EXISTS (
      SELECT 1 FROM app.check_in_selfies n
      WHERE n.session_sub = c.session_sub AND n.is_ticket AND n.issued_at > c.issued_at
    );

  RETURN jsonb_build_object(
    'sync_queue_receipts_deleted', v_receipts,
    'invite_preview_attempts_deleted', v_previews,
    'check_in_location_checks_deleted', v_checks
  );
END;
$function$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0132', 'Selfie absen: tiket jam server, sekali pakai, foto tidak bisa dipakai ulang')
ON CONFLICT (version) DO NOTHING;
