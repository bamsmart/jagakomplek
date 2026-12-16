-- 0107_ab22_penilaian_satpam_bulan_berjalan.sql
-- AB-22: penilaian satpam oleh warga hanya untuk bulan berjalan, dan hanya di
-- akhir bulan: tanggal 20 sampai akhir bulan (WIB).
--
--   1. p_month selain bulan berjalan (WIB) ditolak INVALID_MONTH.
--   2. Sebelum tanggal 20 ditolak RATING_NOT_OPEN. Setelah bulan berganti,
--      bulan itu tertutup dengan sendirinya. Pengurus tetap bisa mengunci lebih
--      awal (RATING_LOCKED).
--   3. Satpam yang dinilai harus satpam komplek ini, satu nilai per satpam,
--      paling banyak 50 satpam dalam satu kiriman.
--   4. Rumah yang baru disetujui kurang dari 14 hari tetap bisa mengirim nilai,
--      tetapi nilainya tidak dihitung (ratings.is_counted = FALSE), supaya rumah
--      baru/palsu tidak bisa memengaruhi bonus satpam.
--
-- Isi pemeriksaan ada di app.ab22_submit_guard_ratings dengan waktu sebagai
-- parameter supaya bisa diuji pada tanggal mana pun; warga hanya bisa memanggil
-- public.submit_guard_ratings, yang selalu memakai NOW().

ALTER TABLE public.ratings
  ADD COLUMN IF NOT EXISTS is_counted BOOLEAN NOT NULL DEFAULT TRUE;

CREATE OR REPLACE FUNCTION app.ab22_submit_guard_ratings(
  p_month DATE,
  p_ratings JSONB,
  p_now TIMESTAMPTZ
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_house_id UUID;
  v_today DATE := (p_now AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_this_month DATE := date_trunc('month', (p_now AT TIME ZONE 'Asia/Jakarta'))::DATE;
  v_month DATE;
  v_house_since TIMESTAMPTZ;
  v_counted BOOLEAN;
  v_item JSONB;
  v_guard_id UUID;
  v_stars NUMERIC;
  v_seen UUID[] := ARRAY[]::UUID[];
  v_count INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  v_month := date_trunc('month', p_month)::DATE;
  IF v_month IS NULL OR v_month <> v_this_month THEN
    RAISE EXCEPTION 'INVALID_MONTH'
      USING HINT = 'Penilaian satpam hanya untuk bulan berjalan.';
  END IF;
  IF extract(day FROM v_today) < 20 THEN
    RAISE EXCEPTION 'RATING_NOT_OPEN'
      USING HINT = format('Penilaian satpam bulan ini dibuka tanggal 20 sampai %s.',
                          to_char((v_this_month + INTERVAL '1 month' - INTERVAL '1 day')::DATE, 'DD'));
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.configurations c
    WHERE c.complex_id = v_complex_id
      AND c.config_key = 'locked_rating_months'
      AND c.config_value ? to_char(v_month, 'YYYY-MM')
  ) THEN
    RAISE EXCEPTION 'RATING_LOCKED: Penilaian satpam bulan ini sudah dikunci.';
  END IF;

  IF jsonb_typeof(COALESCE(p_ratings, '[]'::jsonb)) <> 'array'
     OR jsonb_array_length(COALESCE(p_ratings, '[]'::jsonb)) = 0
     OR jsonb_array_length(p_ratings) > 50 THEN
    RAISE EXCEPTION 'INVALID_RATING'
      USING HINT = 'Beri 1 sampai 5 bintang untuk tiap satpam.';
  END IF;

  SELECT hm.house_id INTO v_house_id
  FROM public.house_members hm
  WHERE hm.complex_id = v_complex_id
    AND hm.user_id = v_user_id
    AND hm.is_active = TRUE
  ORDER BY hm.created_at ASC
  LIMIT 1;

  IF v_house_id IS NULL THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND: Rumah Anda belum terdaftar.';
  END IF;

  -- Satu rumah satu kiriman per bulan, juga bila dua anggota rumah menekan
  -- kirim bersamaan.
  PERFORM pg_advisory_xact_lock(hashtext('rating:' || v_house_id::text || ':' || v_month::text));

  IF EXISTS (
    SELECT 1 FROM public.ratings r
    WHERE r.complex_id = v_complex_id
      AND r.period_month = v_month
      AND r.house_id = v_house_id
      AND r.is_coordinator_rating = FALSE
  ) THEN
    RAISE EXCEPTION 'ALREADY_RATED: Rumah Anda sudah mengirim penilaian untuk bulan ini.';
  END IF;

  -- Rumah dihitung sejak anggota pertamanya disetujui.
  SELECT min(COALESCE(hm.approved_at, hm.created_at)) INTO v_house_since
  FROM public.house_members hm
  WHERE hm.house_id = v_house_id;
  v_counted := v_house_since IS NULL OR v_house_since <= p_now - INTERVAL '14 days';

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    BEGIN
      v_guard_id := (v_item->>'guard_id')::UUID;
      v_stars := (v_item->>'stars')::NUMERIC;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Beri 1 sampai 5 bintang untuk tiap satpam.';
    END;
    IF v_stars IS NULL OR v_stars < 1 OR v_stars > 5 THEN
      RAISE EXCEPTION 'INVALID_RATING: Nilai bintang harus 1 sampai 5.';
    END IF;
    IF v_guard_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.guards g
      WHERE g.id = v_guard_id AND g.complex_id = v_complex_id
    ) THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Satpam yang dinilai tidak ditemukan di komplek ini.';
    END IF;
    IF v_guard_id = ANY(v_seen) THEN
      RAISE EXCEPTION 'INVALID_RATING'
        USING HINT = 'Setiap satpam cukup dinilai satu kali.';
    END IF;
    v_seen := v_seen || v_guard_id;

    INSERT INTO public.ratings (
      complex_id, period_month, guard_id, house_id, rater_user_id,
      is_coordinator_rating, stars, is_counted
    )
    VALUES (
      v_complex_id, v_month, v_guard_id, v_house_id, v_user_id,
      FALSE, v_stars, v_counted
    );
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION app.ab22_submit_guard_ratings(DATE, JSONB, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.submit_guard_ratings(
  p_month DATE,
  p_ratings JSONB
)
RETURNS INTEGER
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT app.ab22_submit_guard_ratings(p_month, p_ratings, NOW());
$$;

REVOKE ALL ON FUNCTION public.submit_guard_ratings(DATE, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_guard_ratings(DATE, JSONB) TO authenticated;

-- Pengingat bulanan ikut aturan baru: dikirim tanggal 20 pukul 08.00 WIB
-- (01.00 UTC) untuk bulan berjalan, bukan lagi tanggal 1 untuk bulan lalu.
CREATE OR REPLACE FUNCTION public.job_monthly_rating_reminder()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_notified INTEGER := 0;
BEGIN
  WITH inserted AS (
    INSERT INTO notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    SELECT u.complex_id, u.id, 'umum',
      'Penilaian satpam bulan ini sudah dibuka',
      'Berikan bintang untuk satpam yang bertugas bulan ini di menu Profil → Penilaian Satpam. Penilaian dibuka sampai akhir bulan.',
      jsonb_build_object('type', 'rating_reminder')
    FROM users u
    WHERE u.is_active = TRUE AND u.is_approved = TRUE AND u.primary_role = 'warga'
    RETURNING 1
  )
  SELECT count(*) INTO v_notified FROM inserted;

  INSERT INTO job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'monthly_rating_reminder',
    'success',
    jsonb_build_object('recipients', v_notified),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object('recipients', v_notified);
END;
$$;

REVOKE ALL ON FUNCTION public.job_monthly_rating_reminder() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.job_monthly_rating_reminder() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule(
      'jk-monthly-rating-reminder',
      '0 1 20 * *',
      $cron$SELECT job_monthly_rating_reminder();$cron$
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron reschedule skipped: %', SQLERRM;
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0107', 'AB-22: penilaian satpam hanya bulan berjalan tanggal 20 sampai akhir bulan; rumah baru < 14 hari tidak dihitung')
ON CONFLICT (version) DO NOTHING;
