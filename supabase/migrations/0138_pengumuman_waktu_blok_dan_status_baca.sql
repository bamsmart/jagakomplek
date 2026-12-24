-- 0138: pengumuman punya waktu acara, bisa untuk blok tertentu, dan status
-- dibaca bisa dimuat aplikasi.
--
--   1. announcements.event_at: waktu acara (boleh kosong untuk pengumuman
--      biasa). Setelah lewat, pengumuman tidak lagi tampil di beranda warga.
--   2. announcements.target_blocks: NULL = seluruh warga (bawaan). Bila diisi,
--      hanya warga blok itu yang melihat dan menerima notifikasi.
--   3. list_announcement_reads(): rumah mana yang sudah membaca. Sebelumnya
--      status dibaca tersimpan di server tetapi tidak pernah dimuat lagi,
--      sehingga semua pengumuman kembali "Baru" setelah aplikasi dibuka ulang.
--   4. Notifikasi pengumuman langsung dikirim, tidak menunggu jadwal per menit.

ALTER TABLE public.announcements
  ADD COLUMN IF NOT EXISTS event_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS target_blocks TEXT[];

COMMENT ON COLUMN public.announcements.event_at IS
  'Waktu acara. NULL: pengumuman biasa tanpa waktu.';
COMMENT ON COLUMN public.announcements.target_blocks IS
  'Blok penerima. NULL: seluruh warga.';

-- ---------------------------------------------------------------------------
-- 1. Siapa yang boleh membaca
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.my_house_blocks()
RETURNS TEXT[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(array_agg(DISTINCT h.block), ARRAY[]::TEXT[])
  FROM public.house_members hm
  JOIN public.houses h ON h.id = hm.house_id
  WHERE hm.user_id = current_app_user_id()
    AND hm.complex_id = current_user_complex_id()
    AND hm.is_active = TRUE;
$$;
REVOKE ALL ON FUNCTION app.my_house_blocks() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.my_house_blocks() TO authenticated, service_role;

DROP POLICY IF EXISTS rls_announcements_read ON public.announcements;
CREATE POLICY rls_announcements_read ON public.announcements
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (
      is_held = FALSE
      AND (target_blocks IS NULL OR target_blocks && (SELECT app.my_house_blocks()))
    )
    OR (SELECT app.is_executive_committee(public.current_user_complex_id()))
  )
);

-- ---------------------------------------------------------------------------
-- 2. Notifikasi ke HP
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.format_event_time(p_at TIMESTAMPTZ)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
STRICT
AS $$
  SELECT format('%s, %s %s · %s WIB',
    (ARRAY['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'])[extract(dow FROM w)::int + 1],
    extract(day FROM w)::int,
    (ARRAY['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'])[extract(month FROM w)::int],
    to_char(w, 'HH24.MI'))
  FROM (SELECT p_at AT TIME ZONE 'Asia/Jakarta' AS w) t;
$$;
REVOKE ALL ON FUNCTION app.format_event_time(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.enqueue_announcement_push(p_announcement_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_a public.announcements%ROWTYPE;
BEGIN
  SELECT * INTO v_a FROM public.announcements WHERE id = p_announcement_id;
  IF NOT FOUND OR v_a.is_held THEN
    RETURN;
  END IF;
  -- Baru disetujui setelah acaranya lewat: tidak perlu membunyikan HP warga.
  IF v_a.event_at IS NOT NULL AND v_a.event_at <= NOW() THEN
    RETURN;
  END IF;
  -- AB-18: paling banyak 5 pengumuman per hari per komplek yang dikirim
  -- sebagai notifikasi. Selebihnya tetap terbit dan bisa dibaca di aplikasi.
  IF (
    SELECT count(*) FROM public.announcements a
    WHERE a.complex_id = v_a.complex_id
      AND a.id <> v_a.id
      AND NOT a.is_held
      AND a.published_at >= app.wib_day_start(v_a.published_at)
      AND a.published_at < app.wib_day_start(v_a.published_at) + INTERVAL '1 day'
  ) >= 5 THEN
    RETURN;
  END IF;

  INSERT INTO public.notification_outbox (
    complex_id, recipient_user_id, channel, title, body, payload
  )
  SELECT u.complex_id, u.id, 'umum',
    v_a.title,
    left(COALESCE(app.format_event_time(v_a.event_at) || E'\n', '') || v_a.body, 140),
    jsonb_build_object('type', 'announcement', 'announcement_id', v_a.id)
  FROM public.users u
  WHERE u.complex_id = v_a.complex_id
    AND u.is_active = TRUE
    AND u.is_approved = TRUE
    AND u.announcement_push_enabled = TRUE
    AND u.id <> coalesce(v_a.published_by, '00000000-0000-0000-0000-000000000000'::uuid)
    AND (
      v_a.target_blocks IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.house_members hm
        JOIN public.houses h ON h.id = hm.house_id
        WHERE hm.user_id = u.id
          AND hm.complex_id = v_a.complex_id
          AND hm.is_active = TRUE
          AND h.block = ANY (v_a.target_blocks)
      )
    );
END;
$function$;
REVOKE ALL ON FUNCTION app.enqueue_announcement_push(UUID) FROM PUBLIC, anon, authenticated;

-- Sama dengan 0123, ditambah 'announcement'. Satu panggilan per transaksi
-- (lihat app.trg_dispatch_urgent_outbox), jadi ratusan warga tetap satu panggilan.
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

-- ---------------------------------------------------------------------------
-- 3. Terbitkan pengumuman (aplikasi versi lama tetap bisa: dua isian baru
--    punya nilai bawaan)
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.publish_announcement(TEXT, TEXT, BOOLEAN);
CREATE OR REPLACE FUNCTION public.publish_announcement(
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE,
  p_event_at TIMESTAMPTZ DEFAULT NULL,
  p_target_blocks TEXT[] DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_title TEXT := left(trim(COALESCE(p_title, '')), 160);
  v_body TEXT := left(trim(COALESCE(p_body, '')), 2000);
  v_important BOOLEAN := COALESCE(p_is_important, FALSE);
  v_blocks TEXT[];
  v_downgraded BOOLEAN := FALSE;
  v_sensitive BOOLEAN;
  v_held BOOLEAN;
  v_today_count INTEGER;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang dapat menerbitkan pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;
  IF p_event_at IS NOT NULL AND p_event_at <= NOW() THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_TIME_PAST'
      USING HINT = 'Waktu acara sudah lewat. Pilih waktu yang akan datang.';
  END IF;

  -- Daftar kosong sama dengan seluruh warga.
  SELECT array_agg(DISTINCT b ORDER BY b) INTO v_blocks
  FROM unnest(p_target_blocks) AS b
  WHERE b IS NOT NULL;
  IF EXISTS (
    SELECT 1 FROM unnest(v_blocks) AS b
    WHERE NOT EXISTS (
      SELECT 1 FROM houses h WHERE h.complex_id = v_complex_id AND h.block = b
    )
  ) THEN
    RAISE EXCEPTION 'ANNOUNCEMENT_BLOCK_UNKNOWN'
      USING HINT = 'Blok yang dipilih tidak ada di komplek ini. Muat ulang lalu pilih lagi.';
  END IF;

  -- AB-24: link atau nomor panjang perlu dilihat pengurus lain dulu.
  v_sensitive := app.has_sensitive_content(v_title || E'\n' || v_body);
  v_held := v_sensitive AND app.executive_committee_count(v_complex_id) > 1;

  -- Urutkan penerbitan per komplek supaya hitungan harian tepat.
  PERFORM pg_advisory_xact_lock(hashtext('announcement:' || v_complex_id::text));

  -- AB-18: pengumuman penting paling banyak 1 per hari.
  IF v_important AND EXISTS (
    SELECT 1 FROM announcements a
    WHERE a.complex_id = v_complex_id
      AND a.is_important
      AND NOT a.is_held
      AND a.published_at >= app.wib_day_start()
  ) THEN
    v_important := FALSE;
    v_downgraded := TRUE;
  END IF;
  SELECT count(*) INTO v_today_count
  FROM announcements a
  WHERE a.complex_id = v_complex_id
    AND NOT a.is_held
    AND a.published_at >= app.wib_day_start();

  INSERT INTO announcements (
    complex_id, title, body, is_important, published_by, has_sensitive_content, is_held,
    event_at, target_blocks
  ) VALUES (
    v_complex_id, v_title, v_body, v_important, v_user_id, v_sensitive, v_held,
    p_event_at, v_blocks
  )
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'announcements', 'announcements', v_id,
    CASE WHEN v_held THEN 'Ajukan pengumuman (perlu persetujuan)' ELSE 'Terbitkan pengumuman' END,
    jsonb_strip_nulls(jsonb_build_object(
      'title', v_title, 'has_sensitive_content', v_sensitive,
      'event_at', p_event_at, 'target_blocks', to_jsonb(v_blocks)))
  );

  IF v_held THEN
    PERFORM app.queue_finance_approval(
      v_complex_id, 'announcement', v_id::text,
      jsonb_build_object('announcement_id', v_id, 'title', v_title),
      format('Pengumuman "%s" berisi link atau nomor panjang. Pastikan bukan rekening atau link palsu sebelum dikirim ke warga. Isinya: %s',
             left(v_title, 60), left(regexp_replace(v_body, '\s+', ' ', 'g'), 300))
    );
  END IF;

  RETURN jsonb_build_object(
    'announcement_id', v_id,
    'push_sent', NOT v_held AND v_today_count < 5,
    'important_downgraded', v_downgraded,
    'has_sensitive_content', v_sensitive,
    'needs_approval', v_held
  );
END;
$$;
REVOKE ALL ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN, TIMESTAMPTZ, TEXT[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_announcement(TEXT, TEXT, BOOLEAN, TIMESTAMPTZ, TEXT[]) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Status dibaca per rumah, untuk 30 pengumuman yang dimuat aplikasi.
--    SECURITY INVOKER: mengikuti RLS announcements dan announcement_reads.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_announcement_reads()
RETURNS TABLE (announcement_id UUID, house_ids UUID[])
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, app
AS $$
  SELECT r.announcement_id, array_agg(DISTINCT r.house_id)
  FROM (
    SELECT a.id, a.version
    FROM public.announcements a
    WHERE a.complex_id = (SELECT current_user_complex_id())
    ORDER BY a.published_at DESC
    LIMIT 30
  ) latest
  JOIN public.announcement_reads r
    ON r.announcement_id = latest.id AND r.announcement_version = latest.version
  GROUP BY r.announcement_id;
$$;
REVOKE ALL ON FUNCTION public.list_announcement_reads() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_announcement_reads() TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0138', 'Pengumuman: waktu acara, penerima per blok, status dibaca dimuat aplikasi, notifikasi langsung dikirim')
ON CONFLICT (version) DO NOTHING;
