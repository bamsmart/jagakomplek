-- 0104_ab20_batas_komplek_baru.sql
-- AB-20: komplek palsu massal dengan banyak akun Google.
--
--   1. Batas pembuatan komplek per jaringan (IP): 3 per hari.
--   2. Batas seluruh server: 50 komplek baru per hari. Sisanya diminta
--      mencoba lagi besok (belum ada antrean persetujuan admin).
--   3. Komplek yang 30 hari tidak terpakai (hanya pendiri, paling banyak
--      satu rumah) ditandai tidur dan dilewati cron tagihan bulanan. Tanda
--      hilang sendiri begitu ada warga atau rumah lain.
--
-- Batas dipasang sebagai trigger pada INSERT ke complexes, jadi berlaku untuk
-- create_complex dan create_complex_v2. Trigger jalan setelah semua validasi
-- formulir, dan hitungan batas ikut dibatalkan bila pembuatan gagal, jadi
-- salah isi formulir tidak menghabiskan jatah.

ALTER TABLE public.complexes ADD COLUMN IF NOT EXISTS dormant_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS complexes_created_at_idx ON public.complexes (created_at);

CREATE OR REPLACE FUNCTION app.trg_limit_new_complexes()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_ip TEXT;
BEGIN
  -- Hanya permintaan dari aplikasi (ada akun yang masuk). Job dan migrasi
  -- tidak dibatasi.
  IF app.current_sub() IS NULL THEN
    RETURN NEW;
  END IF;

  v_ip := app.client_ip();
  IF v_ip IS NOT NULL THEN
    BEGIN
      PERFORM app.check_rate_limit('complex_create_ip:' || v_ip, 3, INTERVAL '1 day');
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM = 'RATE_LIMITED' THEN
        RAISE EXCEPTION 'RATE_LIMITED'
          USING HINT = 'Sudah banyak komplek baru dibuat dari jaringan ini hari ini. Coba lagi besok.';
      END IF;
      RAISE;
    END;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('ab20:complex_create_global'));
  IF (
    SELECT count(*) FROM public.complexes c
    WHERE c.created_at > NOW() - INTERVAL '1 day'
  ) >= 50 THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Pendaftaran komplek baru sedang penuh hari ini. Coba lagi besok.';
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_limit_new_complexes() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_limit_new_complexes ON public.complexes;
CREATE TRIGGER trg_limit_new_complexes
  BEFORE INSERT ON public.complexes
  FOR EACH ROW EXECUTE FUNCTION app.trg_limit_new_complexes();

-- ---------------------------------------------------------------------------
-- Komplek tidur
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.job_mark_dormant_complexes()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_marked INTEGER;
  v_woken INTEGER;
BEGIN
  WITH usage AS (
    SELECT
      c.id,
      c.created_at,
      (SELECT count(*) FROM public.users u
       WHERE u.complex_id = c.id AND u.is_active = TRUE
         AND u.auth_uid IS DISTINCT FROM c.created_by_auth_uid) AS other_users,
      (SELECT count(*) FROM public.houses h WHERE h.complex_id = c.id) AS houses
    FROM public.complexes c
  )
  UPDATE public.complexes c SET dormant_at = NOW()
  FROM usage
  WHERE usage.id = c.id
    AND c.dormant_at IS NULL
    AND usage.created_at < NOW() - INTERVAL '30 days'
    AND usage.other_users = 0
    AND usage.houses <= 1;
  GET DIAGNOSTICS v_marked = ROW_COUNT;

  -- Bangunkan lagi komplek yang sudah mulai dipakai.
  UPDATE public.complexes c SET dormant_at = NULL
  WHERE c.dormant_at IS NOT NULL
    AND (
      EXISTS (
        SELECT 1 FROM public.users u
        WHERE u.complex_id = c.id AND u.is_active = TRUE
          AND u.auth_uid IS DISTINCT FROM c.created_by_auth_uid
      )
      OR (SELECT count(*) FROM public.houses h WHERE h.complex_id = c.id) > 1
    );
  GET DIAGNOSTICS v_woken = ROW_COUNT;

  RETURN jsonb_build_object('marked_dormant', v_marked, 'woken', v_woken);
END;
$$;
REVOKE ALL ON FUNCTION app.job_mark_dormant_complexes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.job_mark_dormant_complexes() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- 20.45 UTC = 03.45 WIB
    PERFORM cron.schedule(
      'jk-dormant-complexes',
      '45 20 * * *',
      $cron$SELECT app.job_mark_dormant_complexes();$cron$
    );
  ELSE
    RAISE WARNING 'AB-20: pg_cron tidak ada; jadwalkan app.job_mark_dormant_complexes() tiap hari.';
  END IF;
END;
$$;

-- Cron tagihan bulanan melewati komplek tidur (salinan dari 0062, hanya
-- baris FOR ... LOOP yang berubah).
CREATE OR REPLACE FUNCTION public.job_generate_monthly_bills(
  p_target_month DATE DEFAULT date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_started TIMESTAMPTZ := NOW();
  v_inserted INTEGER := 0;
  v_complex RECORD;
  v_complex_inserted INTEGER := 0;
  v_bill_rec RECORD;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  FOR v_complex IN SELECT id FROM public.complexes WHERE dormant_at IS NULL LOOP
    BEGIN
      v_complex_inserted := 0;
      FOR v_bill_rec IN
        WITH active_rates AS (
          SELECT DISTINCT ON (fr.component_id)
            fr.component_id,
            fr.amount_idr,
            fc.name AS component_name
          FROM public.fee_rates fr
          JOIN public.fee_components fc ON fc.id = fr.component_id
          WHERE fr.complex_id = v_complex.id
            AND fc.complex_id = v_complex.id
            AND fr.effective_month <= p_target_month
            AND fc.is_routine = TRUE
            AND fc.is_active = TRUE
          ORDER BY fr.component_id, fr.effective_month DESC
        ),
        inserted_rows AS (
          INSERT INTO public.bills (
            complex_id, house_id, billing_month, component_id, item_label, amount_idr, status
          )
          SELECT
            h.complex_id,
            h.id,
            p_target_month,
            ar.component_id,
            ar.component_name,
            ar.amount_idr,
            'unpaid'
          FROM public.houses h
          JOIN active_rates ar ON TRUE
          WHERE h.complex_id = v_complex.id
            AND h.merged_into_house_id IS NULL
            AND h.status IN ('occupied', 'rented')
            AND ar.amount_idr > 0
            AND NOT EXISTS (
              SELECT 1 FROM public.bills b
              WHERE b.house_id = h.id
                AND b.component_id = ar.component_id
                AND b.billing_month = p_target_month
            )
          ON CONFLICT DO NOTHING
          RETURNING id, house_id
        )
        SELECT id FROM inserted_rows ORDER BY house_id, id
      LOOP
        v_complex_inserted := v_complex_inserted + 1;
        PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
      END LOOP;

      v_inserted := v_inserted + COALESCE(v_complex_inserted, 0);
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors || jsonb_build_object(
        'complex_id', v_complex.id,
        'error', SQLERRM
      );
    END;
  END LOOP;

  INSERT INTO public.job_runs (job_name, status, summary, started_at, finished_at)
  VALUES (
    'generate_monthly_bills',
    CASE WHEN jsonb_array_length(v_errors) > 0 THEN 'partial_error' ELSE 'success' END,
    jsonb_build_object(
      'billing_month', p_target_month,
      'bills_created', v_inserted,
      'errors', v_errors
    ),
    v_started,
    NOW()
  );

  RETURN jsonb_build_object(
    'billing_month', p_target_month,
    'bills_created', v_inserted,
    'errors', v_errors
  );
END;
$$;

REVOKE ALL ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) TO service_role;

REVOKE ALL ON FUNCTION public.job_generate_monthly_bills(DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.job_generate_monthly_bills(DATE) TO service_role;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0104', 'AB-20: batas komplek baru per jaringan dan per hari, komplek tidur dilewati tagihan')
ON CONFLICT (version) DO NOTHING;
