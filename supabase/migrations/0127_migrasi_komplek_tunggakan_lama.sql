-- 0127_migrasi_komplek_tunggakan_lama.sql
-- ML-01..ML-07: Migrasi komplek lama & tunggakan periode sebelumnya.
--
-- Rujukan: docs/usecase/Migrasi_komplek_dan_tunggakan_lama.md,
--          docs/tasklist-migrasi-tunggakan-lama.md.
--
-- Ringkasan:
--   ML-01  Kolom `bill_origin`, `legacy_note`, `created_by` pada `bills`,
--          indeks unik satu baris lama per (rumah, bulan, asal), tabel
--          `legacy_bill_disputes` (RLS initPlan, Realtime, delta sync).
--   ML-02  Kunci pengaturan AB-30 baru, `finance_approvals.kind`
--          `legacy_bill_adjust`, `list_finance_approvals()`,
--          `decide_finance_approval()`, & ringkasan keuangan mingguan.
--   ML-03  `set_complex_cutoff_month`, `confirm_no_legacy_arrears`,
--          `upsert_house_legacy_bills`, `batch_save_legacy_arrears`.
--   ML-04  `exempt_or_adjust_legacy_bill` (AB-26 setelah dikunci),
--          `submit_legacy_dispute`, `decide_legacy_dispute`.
--   ML-05  `get_complex_readiness()` mengembalikan `tunggakan_lama`,
--          `lock_initial_setup()` mengunci saldo awal & data migrasi.
--   ML-06  Satu pintu untuk SEMUA generator tagihan rutin
--          (`issue_house_bills_single_month`, `generate_monthly_bills`,
--          `job_generate_monthly_bills`, `approve_registration`,
--          `decide_committee_join_request`, `import_houses`, dsb.):
--          trigger BEFORE INSERT `trg_bills_legacy_guard` melewati tagihan
--          rutin pada bulan yang sudah `legacy_prepaid` dan bulan sebelum
--          `app_start_month`. Tagihan historis `legacy_*` tidak pernah
--          disentuh generator mana pun karena generator hanya INSERT.
--   ML-07  `get_yearly_house_status_matrix(p_year)` tanpa nominal Rupiah,
--          sanggahan `pending` otomatis ditutup saat tagihan dilunasi lewat
--          jalur mana pun (trigger AFTER UPDATE pada `bills`), dan
--          `app.handover_report_snapshot()` memuat ringkasan tunggakan lama.
--
-- Integritas: tagihan historis tidak pernah membuat `transactions` dan tidak
-- memotong `house_credits` (uangnya sudah tercatat di `opening_balances`).

-- =============================================================================
-- 1. ML-01: Skema `bills` & tabel `legacy_bill_disputes`
-- =============================================================================

ALTER TABLE public.bills
  ADD COLUMN IF NOT EXISTS bill_origin TEXT NOT NULL DEFAULT 'routine',
  ADD COLUMN IF NOT EXISTS legacy_note TEXT,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.users(id);

ALTER TABLE public.bills DROP CONSTRAINT IF EXISTS bills_bill_origin_check;
ALTER TABLE public.bills ADD CONSTRAINT bills_bill_origin_check
  CHECK (bill_origin IN ('routine', 'legacy_arrears', 'legacy_lumpsum', 'legacy_prepaid'));

ALTER TABLE public.bills DROP CONSTRAINT IF EXISTS bills_legacy_note_length_check;
ALTER TABLE public.bills ADD CONSTRAINT bills_legacy_note_length_check
  CHECK (legacy_note IS NULL OR length(legacy_note) <= 500);

-- Satu baris lama per (rumah, bulan, asal). Tunggakan gelondongan boleh
-- berdampingan dengan tunggakan per bulan pada bulan yang sama.
CREATE UNIQUE INDEX IF NOT EXISTS bills_legacy_one_per_month
  ON public.bills (house_id, billing_month, bill_origin)
  WHERE bill_origin <> 'routine';

CREATE INDEX IF NOT EXISTS idx_bills_complex_origin
  ON public.bills (complex_id, bill_origin)
  WHERE bill_origin <> 'routine';

CREATE TABLE IF NOT EXISTS public.legacy_bill_disputes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES public.houses(id) ON DELETE CASCADE,
  bill_id UUID NOT NULL REFERENCES public.bills(id) ON DELETE CASCADE,
  submitted_by UUID NOT NULL REFERENCES public.users(id),
  reason TEXT NOT NULL CHECK (length(btrim(reason)) BETWEEN 5 AND 500),
  proof_path TEXT CHECK (proof_path IS NULL OR length(proof_path) <= 300),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  decided_by UUID REFERENCES public.users(id),
  decided_at TIMESTAMPTZ,
  decision_note TEXT CHECK (decision_note IS NULL OR length(decision_note) <= 500),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Satu sanggahan menunggu per tagihan.
CREATE UNIQUE INDEX IF NOT EXISTS legacy_bill_disputes_one_pending
  ON public.legacy_bill_disputes (bill_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_legacy_bill_disputes_complex_status
  ON public.legacy_bill_disputes (complex_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_legacy_bill_disputes_complex_updated
  ON public.legacy_bill_disputes (complex_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_legacy_bill_disputes_house
  ON public.legacy_bill_disputes (house_id);

DROP TRIGGER IF EXISTS trg_legacy_bill_disputes_updated_at ON public.legacy_bill_disputes;
CREATE TRIGGER trg_legacy_bill_disputes_updated_at
  BEFORE UPDATE ON public.legacy_bill_disputes
  FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at();

ALTER TABLE public.legacy_bill_disputes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.legacy_bill_disputes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.legacy_bill_disputes TO authenticated;

-- Warga membaca sanggahan rumahnya sendiri; pengurus (termasuk pemeriksa kas)
-- membaca semua di kompleknya. Perubahan hanya lewat RPC SECURITY DEFINER.
DROP POLICY IF EXISTS rls_legacy_bill_disputes_read ON public.legacy_bill_disputes;
CREATE POLICY rls_legacy_bill_disputes_read ON public.legacy_bill_disputes
  FOR SELECT
  USING (
    complex_id = (SELECT public.current_user_complex_id())
    AND (
      (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
      OR EXISTS (
        SELECT 1 FROM public.house_members hm
        WHERE hm.house_id = legacy_bill_disputes.house_id
          AND hm.user_id = (SELECT public.current_app_user_id())
          AND hm.is_active = TRUE
      )
    )
  );

-- Realtime (pola 0030).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND puballtables)
     AND NOT EXISTS (
       SELECT 1 FROM pg_publication_tables
       WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
         AND tablename = 'legacy_bill_disputes'
     ) THEN
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE public.legacy_bill_disputes';
  END IF;
END;
$$;

-- =============================================================================
-- 2. ML-02: Kunci pengaturan (AB-30) & helper konfigurasi migrasi
-- =============================================================================

-- Kunci migrasi diubah lewat RPC khususnya (`set_complex_cutoff_month`,
-- `confirm_no_legacy_arrears`, `lock_initial_setup`) yang memvalidasi
-- tanggal & status kunci, sehingga terdaftar sebagai `reserved`.
-- `legacy_default_rate_idr` hanya nilai bantu pengisian (int, uang).
CREATE OR REPLACE FUNCTION app.config_key_rule(p_key TEXT)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
SET search_path = public, app
AS $$
  SELECT CASE p_key
    -- Jalur khusus: tidak boleh lewat update_complex_config.
    WHEN 'auditor_can_manage' THEN '{"type":"reserved"}'
    WHEN 'locked_rating_months' THEN '{"type":"reserved"}'
    WHEN 'initial_setup_locked' THEN '{"type":"reserved"}'
    WHEN 'app_start_month' THEN '{"type":"reserved"}'
    WHEN 'legacy_setup_locked' THEN '{"type":"reserved"}'
    WHEN 'legacy_locked_at' THEN '{"type":"reserved"}'
    WHEN 'legacy_dispute_deadline' THEN '{"type":"reserved"}'
    WHEN 'legacy_none_confirmed' THEN '{"type":"reserved"}'
    -- Dikirim aplikasi bersama pengaturan lain; tidak dipakai server.
    WHEN 'complexId' THEN '{"type":"ignore"}'
    WHEN 'complexName' THEN '{"type":"ignore"}'
    WHEN 'auditorCanManage' THEN '{"type":"ignore"}'
    -- Patroli.
    WHEN 'patrol_interval_hours' THEN '{"type":"int","min":1,"max":24}'
    WHEN 'patrolIntervalHours' THEN '{"type":"int","min":1,"max":24}'
    WHEN 'patrol_tolerance_minutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'patrolToleranceMinutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'patrol_min_photos_per_checkpoint' THEN '{"type":"int","min":1,"max":10}'
    WHEN 'patrolMinPhotosPerCheckpoint' THEN '{"type":"int","min":1,"max":10}'
    WHEN 'patrol_photo_min_gap_seconds' THEN '{"type":"int","min":0,"max":300}'
    WHEN 'patrolPhotoMinGapSeconds' THEN '{"type":"int","min":0,"max":300}'
    WHEN 'shiftCheckInEarlyMinutes' THEN '{"type":"int","min":0,"max":180}'
    WHEN 'late_tolerance_minutes' THEN '{"type":"int","min":0,"max":120}'
    WHEN 'maxGpsAccuracyWarningMeters' THEN '{"type":"number","min":5,"max":500}'
    -- Poin dan bonus satpam.
    WHEN 'points_per_patrol_round' THEN '{"type":"int","min":0,"max":20}'
    WHEN 'pointsPerPatrolRound' THEN '{"type":"int","min":0,"max":20}'
    WHEN 'points_per_extra_activity' THEN '{"type":"int","min":0,"max":50}'
    WHEN 'pointsPerExtraActivity' THEN '{"type":"int","min":0,"max":50}'
    WHEN 'max_extra_activities_per_day' THEN '{"type":"int","min":0,"max":5}'
    WHEN 'maxExtraActivitiesPerDay' THEN '{"type":"int","min":0,"max":5}'
    WHEN 'idr_per_point' THEN '{"type":"int","min":0,"max":50000,"money":true}'
    WHEN 'idrPerPoint' THEN '{"type":"int","min":0,"max":50000,"money":true}'
    WHEN 'missed_round_deduction_idr' THEN '{"type":"int","min":0,"max":500000,"money":true}'
    WHEN 'missedRoundDeductionIdr' THEN '{"type":"int","min":0,"max":500000,"money":true}'
    WHEN 'missed_round_deduction_cap_percent' THEN '{"type":"int","min":0,"max":50,"money":true}'
    WHEN 'missedRoundDeductionCapPercent' THEN '{"type":"int","min":0,"max":50,"money":true}'
    WHEN 'max_monthly_bonus_idr' THEN '{"type":"int","min":0,"max":5000000,"money":true}'
    WHEN 'maxMonthlyBonusIdr' THEN '{"type":"int","min":0,"max":5000000,"money":true}'
    -- Kas.
    WHEN 'expense_dual_approval_threshold_idr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'expenseDualApprovalThresholdIdr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'cash_register_max_idr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'cashRegisterMaxIdr' THEN '{"type":"int","min":0,"max":50000000,"money":true}'
    WHEN 'handover_variance_tolerance_idr' THEN '{"type":"int","min":0,"max":100000,"money":true,"handover":true}'
    -- Migrasi komplek lama (nilai bantu tarif periode sebelumnya).
    WHEN 'legacy_default_rate_idr' THEN '{"type":"int","min":1,"max":50000000,"money":true}'
    -- Warga.
    WHEN 'maxAnonymousComplaintsPerMonth' THEN '{"type":"int","min":0,"max":10}'
    WHEN 'minCitizenVotesForWeightedRating' THEN '{"type":"int","min":1,"max":100}'
    WHEN 'citizenWinnerCooldownMonths' THEN '{"type":"int","min":0,"max":24}'
    -- Modul pelengkap: objek berisi true/false saja.
    WHEN 'feature_flags' THEN '{"type":"flags"}'
    WHEN 'featureFlags' THEN '{"type":"flags"}'
    ELSE NULL
  END::jsonb;
$$;

REVOKE ALL ON FUNCTION app.config_key_rule(TEXT) FROM PUBLIC, anon, authenticated;

-- Simpan satu nilai konfigurasi milik server (bukan lewat AB-30).
CREATE OR REPLACE FUNCTION app.legacy_set_config(
  p_complex_id UUID, p_key TEXT, p_value JSONB, p_user_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF p_value IS NULL OR p_value = 'null'::jsonb THEN
    DELETE FROM public.configurations WHERE complex_id = p_complex_id AND config_key = p_key;
    RETURN;
  END IF;
  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (p_complex_id, p_key, p_value, p_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = EXCLUDED.config_value, updated_by = p_user_id, updated_at = NOW();
END;
$$;
REVOKE ALL ON FUNCTION app.legacy_set_config(UUID, TEXT, JSONB, UUID) FROM PUBLIC, anon, authenticated;

-- Bulan mulai aplikasi: kunci `app_start_month`, atau bulan komplek dibuat (WIB).
CREATE OR REPLACE FUNCTION app.legacy_app_start_month(p_complex_id UUID)
RETURNS DATE
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT COALESCE(
    (SELECT CASE
              WHEN (cfg.config_value #>> '{}') ~ '^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$'
              THEN date_trunc('month', ((cfg.config_value #>> '{}') || CASE
                     WHEN length(cfg.config_value #>> '{}') = 7 THEN '-01' ELSE '' END)::date)::date
            END
     FROM public.configurations cfg
     WHERE cfg.complex_id = p_complex_id AND cfg.config_key = 'app_start_month'),
    (SELECT date_trunc('month', c.created_at AT TIME ZONE 'Asia/Jakarta')::date
     FROM public.complexes c WHERE c.id = p_complex_id)
  );
$$;
REVOKE ALL ON FUNCTION app.legacy_app_start_month(UUID) FROM PUBLIC, anon, authenticated;

-- True bila pengurus menetapkan bulan mulai secara eksplisit.
CREATE OR REPLACE FUNCTION app.legacy_has_explicit_start(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.configurations
    WHERE complex_id = p_complex_id AND config_key = 'app_start_month'
  );
$$;
REVOKE ALL ON FUNCTION app.legacy_has_explicit_start(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.legacy_is_locked(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT COALESCE((
    SELECT (cfg.config_value #>> '{}') = 'true'
    FROM public.configurations cfg
    WHERE cfg.complex_id = p_complex_id AND cfg.config_key = 'legacy_setup_locked'
  ), FALSE);
$$;
REVOKE ALL ON FUNCTION app.legacy_is_locked(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app.legacy_dispute_deadline(p_complex_id UUID)
RETURNS DATE
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
  SELECT CASE
           WHEN (cfg.config_value #>> '{}') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
           THEN (cfg.config_value #>> '{}')::date
         END
  FROM public.configurations cfg
  WHERE cfg.complex_id = p_complex_id AND cfg.config_key = 'legacy_dispute_deadline';
$$;
REVOKE ALL ON FUNCTION app.legacy_dispute_deadline(UUID) FROM PUBLIC, anon, authenticated;

-- Parse 'YYYY-MM' / 'YYYY-MM-DD' menjadi tanggal awal bulan; NULL bila tidak valid.
CREATE OR REPLACE FUNCTION app.legacy_parse_month(p_value TEXT)
RETURNS DATE
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v TEXT := btrim(COALESCE(p_value, ''));
BEGIN
  IF v ~ '^[0-9]{4}-[0-9]{2}$' THEN
    v := v || '-01';
  END IF;
  IF v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    RETURN NULL;
  END IF;
  IF substr(v, 6, 2)::int NOT BETWEEN 1 AND 12 THEN
    RETURN NULL;
  END IF;
  RETURN date_trunc('month', v::date)::date;
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION app.legacy_parse_month(TEXT) FROM PUBLIC, anon, authenticated;

-- Label bulan Indonesia singkat, mis. 'Okt 2026'.
CREATE OR REPLACE FUNCTION app.legacy_month_label(p_month DATE)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, app, pg_temp
AS $$
  SELECT (ARRAY['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'])
           [extract(month FROM p_month)::int] || ' ' || extract(year FROM p_month)::int;
$$;
REVOKE ALL ON FUNCTION app.legacy_month_label(DATE) FROM PUBLIC, anon, authenticated;

-- =============================================================================
-- 3. ML-06: Satu pintu penerbitan tagihan rutin (semua generator)
-- =============================================================================

-- BEFORE INSERT: tagihan rutin (komponen rutin, bukan selisih kenaikan tarif)
-- dilewati bila bulan itu sudah `legacy_prepaid` atau sebelum `app_start_month`
-- yang ditetapkan eksplisit. Berlaku untuk ketiga generator tagihan
-- (`issue_house_bills_single_month`, `generate_monthly_bills`,
-- `job_generate_monthly_bills`) serta semua pemanggilnya
-- (`approve_registration`, `decide_committee_join_request`, `import_houses`,
-- `trg_fee_rates_issue_bills`, tagihan on-demand `record_committee_payment`).
CREATE OR REPLACE FUNCTION app.trg_bills_legacy_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.bill_origin <> 'routine' OR NEW.is_rate_hike_diff OR NEW.component_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.fee_components fc
    WHERE fc.id = NEW.component_id AND fc.is_routine = TRUE
  ) THEN
    RETURN NEW;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.house_id = NEW.house_id
      AND b.billing_month = NEW.billing_month
      AND b.bill_origin = 'legacy_prepaid'
  ) THEN
    RETURN NULL;
  END IF;
  IF app.legacy_has_explicit_start(NEW.complex_id)
     AND NEW.billing_month < app.legacy_app_start_month(NEW.complex_id) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_bills_legacy_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_bills_legacy_guard ON public.bills;
CREATE TRIGGER trg_bills_legacy_guard
  BEFORE INSERT ON public.bills
  FOR EACH ROW EXECUTE FUNCTION app.trg_bills_legacy_guard();

-- ML-07: Tagihan yang lunas lewat jalur mana pun (verifikasi transfer,
-- catat pengurus, tunai, saldo kredit) menutup sanggahan `pending`-nya.
CREATE OR REPLACE FUNCTION app.trg_bills_close_legacy_disputes()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF NEW.status = 'paid' AND OLD.status IS DISTINCT FROM 'paid' THEN
    UPDATE public.legacy_bill_disputes
    SET status = 'rejected',
        decided_by = COALESCE(public.current_app_user_id(), decided_by),
        decided_at = NOW(),
        decision_note = 'Ditutup otomatis karena tagihan sudah dilunasi'
    WHERE bill_id = NEW.id AND status = 'pending';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_bills_close_legacy_disputes() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_bills_close_legacy_disputes ON public.bills;
CREATE TRIGGER trg_bills_close_legacy_disputes
  AFTER UPDATE OF status ON public.bills
  FOR EACH ROW
  WHEN (NEW.bill_origin <> 'routine')
  EXECUTE FUNCTION app.trg_bills_close_legacy_disputes();

-- =============================================================================
-- 4. ML-03: Cut-off, konfirmasi tanpa tunggakan, & pencatatan tunggakan lama
-- =============================================================================

CREATE OR REPLACE FUNCTION public.set_complex_cutoff_month(
  p_start_month DATE,
  p_default_legacy_rate_idr BIGINT DEFAULT NULL,
  p_dispute_deadline DATE DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_start DATE := date_trunc('month', p_start_month)::date;
  v_old_start DATE;
  v_removed INTEGER := 0;
  v_issued INTEGER := 0;
  v_month DATE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat mengatur bulan mulai aplikasi.';
  END IF;
  IF app.legacy_is_locked(v_complex_id) THEN
    RAISE EXCEPTION 'LEGACY_LOCKED'
      USING HINT = 'Data awal sudah dikunci. Bulan mulai aplikasi tidak dapat diubah.';
  END IF;
  IF v_start IS NULL
     OR v_start < (v_this_month - INTERVAL '36 months')::date
     OR v_start > (v_this_month + INTERVAL '12 months')::date THEN
    RAISE EXCEPTION 'INVALID_MONTH'
      USING HINT = 'Bulan mulai aplikasi harus dalam 3 tahun ke belakang sampai 1 tahun ke depan.';
  END IF;
  IF p_default_legacy_rate_idr IS NOT NULL
     AND (p_default_legacy_rate_idr <= 0 OR p_default_legacy_rate_idr > 50000000) THEN
    RAISE EXCEPTION 'INVALID_LEGACY_AMOUNT'
      USING HINT = 'Nominal tunggakan harus lebih dari Rp0 dan dalam batas wajar.';
  END IF;
  IF p_dispute_deadline IS NOT NULL AND p_dispute_deadline < v_today THEN
    RAISE EXCEPTION 'INVALID_DEADLINE'
      USING HINT = 'Batas masa review warga tidak boleh di masa lalu.';
  END IF;

  -- Data lama yang sudah tercatat harus tetap di sisi yang benar dari cut-off.
  IF EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.complex_id = v_complex_id
      AND ((b.bill_origin = 'legacy_arrears' AND b.billing_month >= v_start)
        OR (b.bill_origin = 'legacy_lumpsum' AND b.billing_month >= v_start)
        OR (b.bill_origin = 'legacy_prepaid' AND b.billing_month < v_start))
  ) THEN
    RAISE EXCEPTION 'CUTOFF_CONFLICT'
      USING HINT = 'Sudah ada tunggakan lama atau bayar di muka yang bertabrakan dengan bulan mulai ini. Ubah datanya dulu.';
  END IF;

  -- Tagihan rutin sebelum bulan mulai yang sudah dibayar/diproses tidak boleh hilang.
  IF EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.complex_id = v_complex_id
      AND b.bill_origin = 'routine'
      AND b.billing_month < v_start
      AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0
           OR EXISTS (SELECT 1 FROM public.payment_allocations pa WHERE pa.bill_id = b.id)
           OR EXISTS (SELECT 1 FROM public.house_credit_usages hu WHERE hu.bill_id = b.id))
  ) THEN
    RAISE EXCEPTION 'CUTOFF_LOCKED'
      USING HINT = 'Bulan mulai aplikasi tidak dapat dimundurkan karena sudah ada pembayaran sebelum bulan tersebut.';
  END IF;

  SELECT app.legacy_app_start_month(v_complex_id) INTO v_old_start;

  -- Tagihan rutin otomatis yang belum tersentuh sebelum bulan mulai diganti
  -- oleh catatan tunggakan lama (bila ada) supaya tidak tertagih ganda.
  WITH removed AS (
    DELETE FROM public.bills b
    WHERE b.complex_id = v_complex_id
      AND b.bill_origin = 'routine'
      AND b.billing_month < v_start
      AND b.status = 'unpaid'
      AND b.paid_amount_idr = 0
    RETURNING b.id
  )
  SELECT count(*) INTO v_removed FROM removed;

  PERFORM app.legacy_set_config(v_complex_id, 'app_start_month', to_jsonb(to_char(v_start, 'YYYY-MM')), v_user_id);
  IF p_default_legacy_rate_idr IS NOT NULL THEN
    PERFORM app.legacy_set_config(v_complex_id, 'legacy_default_rate_idr', to_jsonb(p_default_legacy_rate_idr), v_user_id);
  END IF;
  PERFORM app.legacy_set_config(
    v_complex_id, 'legacy_dispute_deadline',
    -- Kosong (bukan hapus baris) supaya HP lain ikut tahu lewat delta sync.
    to_jsonb(COALESCE(to_char(p_dispute_deadline, 'YYYY-MM-DD'), '')),
    v_user_id
  );

  -- Bulan mulai dimajukan ke belakang: bulan di antara bulan mulai baru dan
  -- lama (sampai bulan berjalan) kini ditagih aplikasi, jadi terbitkan
  -- tagihan rutinnya. Tanpa ini bulan-bulan itu kosong: bukan tunggakan
  -- lama (sudah >= bulan mulai) dan tidak pernah diterbitkan generator.
  IF v_old_start IS NOT NULL AND v_start < v_old_start THEN
    v_month := v_start;
    WHILE v_month < v_old_start AND v_month <= v_this_month LOOP
      v_issued := v_issued + app.generate_monthly_bills_impl(v_complex_id, v_month);
      v_month := (v_month + INTERVAL '1 month')::date;
    END LOOP;
  END IF;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    'Atur bulan mulai aplikasi ' || app.legacy_month_label(v_start),
    'configurations',
    jsonb_build_object('app_start_month', to_char(v_old_start, 'YYYY-MM')),
    jsonb_build_object(
      'app_start_month', to_char(v_start, 'YYYY-MM'),
      'legacy_default_rate_idr', p_default_legacy_rate_idr,
      'legacy_dispute_deadline', p_dispute_deadline,
      'tagihan_rutin_dihapus', v_removed,
      'tagihan_rutin_diterbitkan', v_issued
    )
  );

  RETURN jsonb_build_object(
    'app_start_month', to_char(v_start, 'YYYY-MM'),
    'legacy_default_rate_idr', p_default_legacy_rate_idr,
    'legacy_dispute_deadline', p_dispute_deadline,
    'removed_routine_bills', v_removed,
    'issued_routine_bills', v_issued
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_complex_cutoff_month(DATE, BIGINT, DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_complex_cutoff_month(DATE, BIGINT, DATE) TO authenticated;

CREATE OR REPLACE FUNCTION public.confirm_no_legacy_arrears()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat mengonfirmasi data awal.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.bills
    WHERE complex_id = v_complex_id
      AND bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
      AND status IN ('unpaid', 'pending_verification')
  ) THEN
    RAISE EXCEPTION 'LEGACY_DATA_EXISTS'
      USING HINT = 'Masih ada tunggakan lama yang tercatat. Bebaskan atau hapus dulu bila memang tidak ada.';
  END IF;
  PERFORM app.legacy_set_config(v_complex_id, 'legacy_none_confirmed', 'true'::jsonb, v_user_id);
  UPDATE public.complexes
  SET setup_dismissed = array_remove(setup_dismissed, 'tunggakan_lama')
  WHERE id = v_complex_id;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    'Konfirmasi tidak ada tunggakan lama', 'configurations'
  );
  RETURN jsonb_build_object('confirmed', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_no_legacy_arrears() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_no_legacy_arrears() TO authenticated;

-- Catatan lunas di muka dihapus: bulan itu (>= bulan mulai) kembali ditagih
-- aplikasi, jadi terbitkan ulang tagihan rutinnya bila bulan itu sudah masuk
-- periode terbit (bulan berjalan atau sebelumnya, atau rumah sudah punya
-- tagihan rutin bulan sesudahnya). Bulan yang lebih jauh diterbitkan
-- generator biasa saat waktunya tiba.
CREATE OR REPLACE FUNCTION app.legacy_reissue_routine_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_month DATE := date_trunc('month', p_month)::date;
BEGIN
  IF v_month <= date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date
     OR EXISTS (
       SELECT 1 FROM public.bills b
       WHERE b.house_id = p_house_id AND b.bill_origin = 'routine'
         AND b.billing_month > v_month
     ) THEN
    RETURN public.issue_house_bills_single_month(p_house_id, v_month);
  END IF;
  RETURN 0;
END;
$$;
REVOKE ALL ON FUNCTION app.legacy_reissue_routine_month(UUID, DATE) FROM PUBLIC, anon, authenticated;

-- Inti penyimpanan data lama untuk satu rumah. Dipanggil oleh RPC per rumah
-- dan batch. Tidak membuat `transactions`, tidak memotong `house_credits`.
--
-- p_items: [{ "kind": "arrears"|"lumpsum"|"prepaid", "month": "YYYY-MM",
--             "amount_idr": 150000, "paid_amount_idr": 0, "note": "..." }]
-- p_mode : 'skip_existing' (default) | 'replace' (perbarui tunggakan lama
--          `unpaid` yang ada dan hapus tunggakan/bayar di muka lama rumah ini
--          yang tidak ada di daftar).
-- p_strict: TRUE = tolak dengan error (edit per rumah); FALSE = catat konflik
--          lalu lanjut (impor batch).
CREATE OR REPLACE FUNCTION app.legacy_save_house_items(
  p_complex_id UUID,
  p_house_id UUID,
  p_items JSONB,
  p_mode TEXT,
  p_user_id UUID,
  p_strict BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_start DATE := app.legacy_app_start_month(p_complex_id);
  v_house RECORD;
  v_item JSONB;
  v_kind TEXT;
  v_origin TEXT;
  v_month DATE;
  v_amount BIGINT;
  v_paid BIGINT;
  v_note TEXT;
  v_label TEXT;
  v_existing public.bills%ROWTYPE;
  v_own BOOLEAN := app.is_own_house(p_house_id);
  v_inserted INTEGER := 0;
  v_updated INTEGER := 0;
  v_skipped INTEGER := 0;
  v_deleted INTEGER := 0;
  v_conflicts JSONB := '[]'::jsonb;
  v_keep_ids UUID[] := ARRAY[]::UUID[];
  v_new_id UUID;
  v_err TEXT;
  v_gone RECORD;
BEGIN
  SELECT id, block, number, merged_into_house_id INTO v_house
  FROM public.houses WHERE id = p_house_id AND complex_id = p_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;
  IF v_house.merged_into_house_id IS NOT NULL THEN
    IF p_strict THEN
      RAISE EXCEPTION 'HOUSE_MERGED'
        USING HINT = 'Rumah ini sudah digabung ke rumah lain. Catat tunggakan di rumah induknya.';
    END IF;
    RETURN jsonb_build_object('inserted', 0, 'updated', 0, 'skipped', 0, 'deleted', 0,
      'conflicts', jsonb_build_array(jsonb_build_object('house_id', p_house_id, 'code', 'HOUSE_MERGED')));
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ITEMS' USING HINT = 'Daftar bulan tidak terbaca.';
  END IF;
  IF jsonb_array_length(p_items) > 120 THEN
    RAISE EXCEPTION 'TOO_MANY_MONTHS' USING HINT = 'Maksimal 120 baris data lama per rumah.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    v_err := NULL;
    v_kind := lower(btrim(COALESCE(v_item->>'kind', 'arrears')));
    v_origin := CASE v_kind
      WHEN 'arrears' THEN 'legacy_arrears'
      WHEN 'lumpsum' THEN 'legacy_lumpsum'
      WHEN 'prepaid' THEN 'legacy_prepaid'
    END;
    IF v_origin IS NULL THEN
      RAISE EXCEPTION 'INVALID_ITEMS' USING HINT = 'Jenis data lama tidak dikenal.';
    END IF;
    v_month := CASE WHEN v_origin = 'legacy_lumpsum' AND NULLIF(btrim(COALESCE(v_item->>'month', '')), '') IS NULL
                    THEN (v_start - INTERVAL '1 month')::date
                    ELSE app.legacy_parse_month(v_item->>'month') END;
    IF v_month IS NULL THEN
      RAISE EXCEPTION 'INVALID_MONTH' USING HINT = 'Format bulan harus TTTT-BB, mis. 2026-10.';
    END IF;
    BEGIN
      v_amount := NULLIF(v_item->>'amount_idr', '')::BIGINT;
      v_paid := COALESCE(NULLIF(v_item->>'paid_amount_idr', '')::BIGINT, 0);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'INVALID_LEGACY_AMOUNT' USING HINT = 'Nominal tunggakan harus berupa angka.';
    END;
    IF v_amount IS NULL OR v_amount <= 0 OR v_amount > 50000000 THEN
      RAISE EXCEPTION 'INVALID_LEGACY_AMOUNT'
        USING HINT = 'Nominal tunggakan harus lebih dari Rp0 dan dalam batas wajar.';
    END IF;
    IF v_origin = 'legacy_prepaid' THEN
      v_paid := v_amount;
    ELSIF v_paid < 0 OR v_paid >= v_amount THEN
      RAISE EXCEPTION 'INVALID_LEGACY_AMOUNT'
        USING HINT = 'Bagian yang sudah dibayar harus lebih kecil dari nominal tagihan.';
    END IF;
    v_note := NULLIF(left(btrim(COALESCE(v_item->>'note', '')), 500), '');

    IF v_origin IN ('legacy_arrears', 'legacy_lumpsum') THEN
      IF v_month >= v_start THEN
        RAISE EXCEPTION 'LEGACY_MONTH_NOT_PAST'
          USING HINT = 'Tunggakan lama hanya untuk bulan sebelum aplikasi mulai dipakai.';
      END IF;
      IF v_month < (v_start - INTERVAL '60 months')::date THEN
        RAISE EXCEPTION 'INVALID_MONTH'
          USING HINT = 'Tunggakan lama paling jauh 5 tahun sebelum bulan mulai aplikasi.';
      END IF;
    ELSE
      IF v_month < v_start THEN
        RAISE EXCEPTION 'PREPAID_MONTH_PAST'
          USING HINT = 'Bulan sebelum aplikasi mulai dipakai cukup tidak dimasukkan sebagai tunggakan.';
      END IF;
      IF v_month >= (v_start + INTERVAL '24 months')::date THEN
        RAISE EXCEPTION 'INVALID_MONTH'
          USING HINT = 'Bayar di muka paling jauh 24 bulan setelah bulan mulai aplikasi.';
      END IF;
      IF v_own THEN
        v_err := 'SELF_HOUSE';
      END IF;
    END IF;

    v_label := CASE v_origin
      WHEN 'legacy_arrears' THEN 'IPL pra-aplikasi'
      WHEN 'legacy_lumpsum' THEN 'Tunggakan lama sebelum aplikasi'
      ELSE 'Lunas pra-aplikasi'
    END;

    SELECT * INTO v_existing FROM public.bills
    WHERE house_id = p_house_id AND billing_month = v_month AND bill_origin = v_origin
    FOR UPDATE;

    IF v_err IS NULL AND FOUND THEN
      v_keep_ids := v_keep_ids || v_existing.id;
      IF v_existing.status <> 'unpaid' OR p_mode <> 'replace' THEN
        v_skipped := v_skipped + 1;
        CONTINUE;
      END IF;
      IF v_own AND (v_amount - v_paid) < (v_existing.amount_idr - v_existing.paid_amount_idr) THEN
        v_err := 'SELF_HOUSE';
      ELSE
        UPDATE public.bills
        SET amount_idr = v_amount,
            paid_amount_idr = v_paid,
            legacy_note = COALESCE(v_note, legacy_note)
        WHERE id = v_existing.id;
        v_updated := v_updated + 1;
        CONTINUE;
      END IF;
    END IF;

    IF v_err IS NULL AND v_origin IN ('legacy_arrears', 'legacy_lumpsum') AND v_origin = 'legacy_arrears'
       AND EXISTS (
         SELECT 1 FROM public.bills b
         WHERE b.house_id = p_house_id AND b.billing_month = v_month AND b.bill_origin = 'routine'
           AND b.component_id IS NOT NULL
       ) THEN
      v_err := 'DUPLICATE_BILL_MONTH';
    END IF;

    IF v_err IS NULL AND v_origin = 'legacy_prepaid' THEN
      -- Tagihan rutin otomatis yang belum tersentuh diganti catatan lunas di muka.
      IF EXISTS (
        SELECT 1 FROM public.bills b
        WHERE b.house_id = p_house_id AND b.billing_month = v_month AND b.bill_origin = 'routine'
          AND (b.status <> 'unpaid' OR b.paid_amount_idr > 0
               OR EXISTS (SELECT 1 FROM public.payment_allocations pa WHERE pa.bill_id = b.id)
               OR EXISTS (SELECT 1 FROM public.house_credit_usages hu WHERE hu.bill_id = b.id))
      ) THEN
        v_err := 'DUPLICATE_BILL_MONTH';
      ELSE
        DELETE FROM public.bills b
        WHERE b.house_id = p_house_id AND b.billing_month = v_month AND b.bill_origin = 'routine'
          AND b.is_rate_hike_diff = FALSE;
      END IF;
    END IF;

    IF v_err IS NOT NULL THEN
      IF p_strict THEN
        IF v_err = 'SELF_HOUSE' THEN
          RAISE EXCEPTION 'SELF_HOUSE'
            USING HINT = 'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.';
        ELSE
          RAISE EXCEPTION 'DUPLICATE_BILL_MONTH'
            USING HINT = format('Rumah ini sudah memiliki tagihan untuk %s.', app.legacy_month_label(v_month));
        END IF;
      END IF;
      v_conflicts := v_conflicts || jsonb_build_object(
        'house_id', p_house_id, 'month', to_char(v_month, 'YYYY-MM'), 'kind', v_kind, 'code', v_err);
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;

    INSERT INTO public.bills (
      complex_id, house_id, billing_month, component_id, item_label, amount_idr,
      paid_amount_idr, status, bill_origin, legacy_note, created_by
    ) VALUES (
      p_complex_id, p_house_id, v_month, NULL, v_label, v_amount,
      v_paid, CASE WHEN v_origin = 'legacy_prepaid' THEN 'paid' ELSE 'unpaid' END,
      v_origin, v_note, p_user_id
    )
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_new_id;
    IF v_new_id IS NULL THEN
      v_skipped := v_skipped + 1;
    ELSE
      v_keep_ids := v_keep_ids || v_new_id;
      v_inserted := v_inserted + 1;
    END IF;
    v_new_id := NULL;
  END LOOP;

  -- Mode ganti: hapus data lama rumah ini yang tidak ada lagi di daftar.
  IF p_mode = 'replace' THEN
    IF v_own AND EXISTS (
      SELECT 1 FROM public.bills b
      WHERE b.house_id = p_house_id
        AND b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
        AND b.status = 'unpaid'
        AND NOT (b.id = ANY(v_keep_ids))
    ) THEN
      IF p_strict THEN
        RAISE EXCEPTION 'SELF_HOUSE'
          USING HINT = 'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.';
      END IF;
      v_conflicts := v_conflicts || jsonb_build_object('house_id', p_house_id, 'code', 'SELF_HOUSE');
    ELSE
      FOR v_gone IN
        DELETE FROM public.bills b
        WHERE b.house_id = p_house_id
          AND NOT (b.id = ANY(v_keep_ids))
          AND ((b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum') AND b.status = 'unpaid')
            OR (b.bill_origin = 'legacy_prepaid' AND b.status = 'paid'))
          AND NOT EXISTS (SELECT 1 FROM public.payment_allocations pa WHERE pa.bill_id = b.id)
          AND NOT EXISTS (SELECT 1 FROM public.house_credit_usages hu WHERE hu.bill_id = b.id)
          AND NOT EXISTS (SELECT 1 FROM public.legacy_bill_disputes d WHERE d.bill_id = b.id AND d.status = 'pending')
        RETURNING b.billing_month, b.bill_origin
      LOOP
        v_deleted := v_deleted + 1;
        IF v_gone.bill_origin = 'legacy_prepaid' THEN
          PERFORM app.legacy_reissue_routine_month(p_house_id, v_gone.billing_month);
        END IF;
      END LOOP;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'house_id', p_house_id,
    'inserted', v_inserted,
    'updated', v_updated,
    'skipped', v_skipped,
    'deleted', v_deleted,
    'conflicts', v_conflicts
  );
END;
$$;
REVOKE ALL ON FUNCTION app.legacy_save_house_items(UUID, UUID, JSONB, TEXT, UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;

-- Pagar bersama: sesi, peran eksekutif, kunci data awal, idempotensi.
CREATE OR REPLACE FUNCTION app.legacy_guard_write(p_complex_id UUID, p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
BEGIN
  IF p_complex_id IS NULL OR p_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(p_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat mencatat tunggakan lama.';
  END IF;
  IF app.legacy_is_locked(p_complex_id) THEN
    RAISE EXCEPTION 'LEGACY_LOCKED'
      USING HINT = 'Data awal sudah dikunci. Perubahan memerlukan persetujuan pengurus kedua.';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.legacy_guard_write(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.upsert_house_legacy_bills(
  p_house_id UUID,
  p_items JSONB,
  p_replace BOOLEAN DEFAULT FALSE,
  p_client_operation_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_result JSONB;
  v_house RECORD;
BEGIN
  PERFORM app.legacy_guard_write(v_complex_id, v_user_id);
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND user_id = v_user_id
      AND operation_type = 'upsert_house_legacy_bills'
      AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_existing;
    END IF;
  END IF;
  PERFORM app.check_rate_limit('legacy_upsert:' || v_user_id::text, 600, INTERVAL '1 hour');

  v_result := app.legacy_save_house_items(
    v_complex_id, p_house_id, COALESCE(p_items, '[]'::jsonb),
    CASE WHEN COALESCE(p_replace, FALSE) THEN 'replace' ELSE 'skip_existing' END,
    v_user_id, TRUE
  );

  SELECT block, number INTO v_house FROM public.houses WHERE id = p_house_id;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    format('Catat tunggakan lama Rumah %s-%s', v_house.block, v_house.number),
    'bills', p_house_id, v_result
  );

  IF p_client_operation_id IS NOT NULL THEN
    INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
    VALUES (p_client_operation_id, v_complex_id, v_user_id, 'upsert_house_legacy_bills', v_result)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_house_legacy_bills(UUID, JSONB, BOOLEAN, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_house_legacy_bills(UUID, JSONB, BOOLEAN, UUID) TO authenticated;

-- p_entries: [{ "house_id": "...", "items": [...] }
--             | { "block": "A", "number": "4", "gang": "...", "status": "occupied", "items": [...] }]
-- p_mode   : 'skip_existing' (default) | 'replace_legacy_unpaid'.
-- Rumah yang belum ada dibuat lewat `import_houses` (satu panggilan).
CREATE OR REPLACE FUNCTION public.batch_save_legacy_arrears(
  p_entries JSONB,
  p_mode TEXT DEFAULT 'skip_existing',
  p_client_operation_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_existing JSONB;
  v_entry JSONB;
  v_house_id UUID;
  v_block TEXT;
  v_number TEXT;
  v_missing JSONB := '[]'::jsonb;
  v_created INTEGER := 0;
  v_res JSONB;
  v_inserted INTEGER := 0;
  v_updated INTEGER := 0;
  v_skipped INTEGER := 0;
  v_deleted INTEGER := 0;
  v_houses INTEGER := 0;
  v_conflicts JSONB := '[]'::jsonb;
  v_mode TEXT := CASE WHEN p_mode = 'replace_legacy_unpaid' THEN 'replace' ELSE 'skip_existing' END;
  v_result JSONB;
BEGIN
  PERFORM app.legacy_guard_write(v_complex_id, v_user_id);
  IF p_entries IS NULL OR jsonb_typeof(p_entries) <> 'array' OR jsonb_array_length(p_entries) = 0 THEN
    RAISE EXCEPTION 'EMPTY_IMPORT' USING HINT = 'Data tunggakan lama masih kosong.';
  END IF;
  IF jsonb_array_length(p_entries) > 1000 THEN
    RAISE EXCEPTION 'IMPORT_TOO_LARGE' USING HINT = 'Maksimal 1.000 rumah per simpan.';
  END IF;
  IF p_mode IS NOT NULL AND p_mode NOT IN ('skip_existing', 'replace_legacy_unpaid') THEN
    RAISE EXCEPTION 'INVALID_MODE' USING HINT = 'Mode simpan tidak dikenal.';
  END IF;
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND user_id = v_user_id
      AND operation_type = 'batch_save_legacy_arrears'
      AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_existing;
    END IF;
  END IF;
  PERFORM app.check_rate_limit('legacy_batch:' || v_user_id::text, 30, INTERVAL '1 hour');

  -- Rumah yang belum ada: buat sekaligus.
  FOR v_entry IN SELECT * FROM jsonb_array_elements(p_entries) LOOP
    IF NULLIF(v_entry->>'house_id', '') IS NULL THEN
      v_block := upper(regexp_replace(btrim(COALESCE(v_entry->>'block', '')), '\s+', ' ', 'g'));
      v_number := regexp_replace(upper(regexp_replace(btrim(COALESCE(v_entry->>'number', '')), '\s+', '', 'g')), '^0+(?=[0-9])', '');
      IF v_block = '' OR v_number = '' THEN
        RAISE EXCEPTION 'INVALID_ROW' USING HINT = 'Blok dan nomor rumah wajib diisi.';
      END IF;
      IF NOT EXISTS (
        SELECT 1 FROM public.houses h
        WHERE h.complex_id = v_complex_id AND upper(h.block) = v_block
          AND upper(regexp_replace(h.number, '^0+(?=[0-9])', '')) = v_number
      ) THEN
        v_missing := v_missing || jsonb_build_object(
          'block', v_block, 'number', v_number,
          'gang', v_entry->>'gang', 'status', v_entry->>'status');
      END IF;
    END IF;
  END LOOP;
  IF jsonb_array_length(v_missing) > 0 THEN
    v_created := public.import_houses(v_missing);
  END IF;

  FOR v_entry IN SELECT * FROM jsonb_array_elements(p_entries) LOOP
    IF NULLIF(v_entry->>'house_id', '') IS NOT NULL THEN
      BEGIN
        v_house_id := (v_entry->>'house_id')::uuid;
      EXCEPTION WHEN OTHERS THEN
        RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
      END;
    ELSE
      v_block := upper(regexp_replace(btrim(COALESCE(v_entry->>'block', '')), '\s+', ' ', 'g'));
      v_number := regexp_replace(upper(regexp_replace(btrim(COALESCE(v_entry->>'number', '')), '\s+', '', 'g')), '^0+(?=[0-9])', '');
      SELECT h.id INTO v_house_id FROM public.houses h
      WHERE h.complex_id = v_complex_id AND upper(h.block) = v_block
        AND upper(regexp_replace(h.number, '^0+(?=[0-9])', '')) = v_number
      ORDER BY (h.merged_into_house_id IS NULL) DESC, h.created_at
      LIMIT 1;
    END IF;
    IF v_house_id IS NULL THEN
      RAISE EXCEPTION 'HOUSE_NOT_FOUND' USING HINT = 'Rumah tidak ditemukan di komplek ini.';
    END IF;
    IF COALESCE(jsonb_array_length(v_entry->'items'), 0) = 0 AND v_mode <> 'replace' THEN
      v_house_id := NULL;
      CONTINUE;
    END IF;
    v_res := app.legacy_save_house_items(
      v_complex_id, v_house_id, COALESCE(v_entry->'items', '[]'::jsonb), v_mode, v_user_id, FALSE);
    v_houses := v_houses + 1;
    v_inserted := v_inserted + (v_res->>'inserted')::int;
    v_updated := v_updated + (v_res->>'updated')::int;
    v_skipped := v_skipped + (v_res->>'skipped')::int;
    v_deleted := v_deleted + (v_res->>'deleted')::int;
    v_conflicts := v_conflicts || COALESCE(v_res->'conflicts', '[]'::jsonb);
    v_house_id := NULL;
  END LOOP;

  v_result := jsonb_build_object(
    'houses', v_houses,
    'houses_created', v_created,
    'inserted', v_inserted,
    'updated', v_updated,
    'skipped', v_skipped,
    'deleted', v_deleted,
    'conflicts', v_conflicts
  );

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    format('Simpan tunggakan lama (%s rumah, %s bulan)', v_houses, v_inserted + v_updated),
    'bills', v_result
  );

  IF p_client_operation_id IS NOT NULL THEN
    INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
    VALUES (p_client_operation_id, v_complex_id, v_user_id, 'batch_save_legacy_arrears', v_result)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.batch_save_legacy_arrears(JSONB, TEXT, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batch_save_legacy_arrears(JSONB, TEXT, UUID) TO authenticated;

-- =============================================================================
-- 5. ML-04: Koreksi/pembebasan tunggakan lama & sanggahan data awal warga
-- =============================================================================

-- Eksekutor koreksi (langsung sebelum dikunci, atau setelah disetujui
-- pengurus kedua). Tidak pernah membuat `transactions`.
CREATE OR REPLACE FUNCTION app.exec_legacy_bill_adjust(
  p_complex_id UUID,
  p_bill_id UUID,
  p_action TEXT,
  p_new_amount_idr BIGINT,
  p_reason TEXT,
  p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_bill public.bills%ROWTYPE;
  v_house RECORD;
  v_label TEXT;
  v_member RECORD;
BEGIN
  SELECT * INTO v_bill FROM public.bills
  WHERE id = p_bill_id AND complex_id = p_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_bill.bill_origin = 'routine' THEN
    RAISE EXCEPTION 'NOT_LEGACY_BILL' USING HINT = 'Tagihan ini bukan data tunggakan lama.';
  END IF;
  IF v_bill.bill_origin = 'legacy_prepaid' THEN
    IF p_action <> 'delete' THEN
      RAISE EXCEPTION 'INVALID_ACTION' USING HINT = 'Catatan lunas di muka hanya bisa dihapus.';
    END IF;
  ELSIF v_bill.status <> 'unpaid' THEN
    RAISE EXCEPTION 'BILL_ALREADY_PROCESSED'
      USING HINT = 'Tagihan sudah dilunasi atau sedang diproses pembayaran lain. Muat ulang halaman.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.payment_allocations pa WHERE pa.bill_id = v_bill.id)
     OR EXISTS (SELECT 1 FROM public.house_credit_usages hu WHERE hu.bill_id = v_bill.id) THEN
    RAISE EXCEPTION 'BILL_ALREADY_PROCESSED'
      USING HINT = 'Tagihan ini sudah menerima pembayaran sehingga tidak bisa dikoreksi langsung.';
  END IF;

  SELECT block, number INTO v_house FROM public.houses WHERE id = v_bill.house_id;
  v_label := app.legacy_month_label(v_bill.billing_month);

  IF p_action = 'exempt' THEN
    UPDATE public.bills
    SET status = 'exempt',
        legacy_note = left(concat_ws(' · ', legacy_note, 'Dibebaskan: ' || p_reason), 500)
    WHERE id = v_bill.id;
  ELSIF p_action = 'adjust' THEN
    IF p_new_amount_idr IS NULL OR p_new_amount_idr <= v_bill.paid_amount_idr OR p_new_amount_idr > 50000000 THEN
      RAISE EXCEPTION 'INVALID_LEGACY_AMOUNT'
        USING HINT = 'Nominal baru harus lebih besar dari bagian yang sudah dibayar dan dalam batas wajar.';
    END IF;
    UPDATE public.bills
    SET amount_idr = p_new_amount_idr,
        legacy_note = left(concat_ws(' · ', legacy_note, 'Koreksi: ' || p_reason), 500)
    WHERE id = v_bill.id;
  ELSIF p_action = 'delete' THEN
    IF EXISTS (SELECT 1 FROM public.legacy_bill_disputes d WHERE d.bill_id = v_bill.id AND d.status = 'pending') THEN
      RAISE EXCEPTION 'PENDING_LEGACY_DISPUTES'
        USING HINT = 'Masih ada sanggahan warga untuk bulan ini. Putuskan sanggahannya dulu.';
    END IF;
    DELETE FROM public.legacy_bill_disputes WHERE bill_id = v_bill.id;
    DELETE FROM public.bills WHERE id = v_bill.id;
    IF v_bill.bill_origin = 'legacy_prepaid' THEN
      PERFORM app.legacy_reissue_routine_month(v_bill.house_id, v_bill.billing_month);
    END IF;
  ELSE
    RAISE EXCEPTION 'INVALID_ACTION' USING HINT = 'Aksi koreksi tidak dikenal.';
  END IF;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id,
    old_value, new_value, reason
  ) VALUES (
    p_complex_id, p_actor_id, COALESCE(app.user_display_name(p_actor_id), 'Pengurus'), 'billing',
    format('Koreksi tunggakan lama Rumah %s-%s %s', v_house.block, v_house.number, v_label),
    'bills', v_bill.id,
    jsonb_build_object('status', v_bill.status, 'amount_idr', v_bill.amount_idr, 'bill_origin', v_bill.bill_origin),
    jsonb_build_object('action', p_action, 'amount_idr', p_new_amount_idr),
    p_reason
  );

  FOR v_member IN
    SELECT DISTINCT hm.user_id FROM public.house_members hm
    WHERE hm.house_id = v_bill.house_id AND hm.is_active = TRUE
  LOOP
    PERFORM app.notify_user(
      p_complex_id, v_member.user_id,
      'Catatan iuran awal diperbarui',
      format('Pengurus memperbarui catatan iuran %s rumah Anda. Alasan: %s', v_label, p_reason),
      jsonb_build_object('type', 'legacy_bill_adjusted', 'bill_id', v_bill.id)
    );
  END LOOP;

  RETURN jsonb_build_object('bill_id', v_bill.id, 'action', p_action, 'applied', TRUE);
END;
$$;
REVOKE ALL ON FUNCTION app.exec_legacy_bill_adjust(UUID, UUID, TEXT, BIGINT, TEXT, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.exempt_or_adjust_legacy_bill(
  p_bill_id UUID,
  p_action TEXT,
  p_new_amount_idr BIGINT DEFAULT NULL,
  p_reason TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_reason TEXT := NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_action TEXT := lower(btrim(COALESCE(p_action, '')));
  v_bill public.bills%ROWTYPE;
  v_house RECORD;
  v_existing JSONB;
  v_result JSONB;
  v_approval_id UUID;
  v_reduces BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat mengoreksi tunggakan lama.';
  END IF;
  IF v_action NOT IN ('exempt', 'adjust', 'delete') THEN
    RAISE EXCEPTION 'INVALID_ACTION' USING HINT = 'Aksi koreksi tidak dikenal.';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED' USING HINT = 'Tulis alasan koreksi minimal 3 huruf.';
  END IF;
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND user_id = v_user_id
      AND operation_type = 'exempt_or_adjust_legacy_bill'
      AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_existing;
    END IF;
  END IF;

  SELECT * INTO v_bill FROM public.bills WHERE id = p_bill_id AND complex_id = v_complex_id;
  IF NOT FOUND OR v_bill.bill_origin = 'routine' THEN
    RAISE EXCEPTION 'NOT_LEGACY_BILL' USING HINT = 'Tagihan ini bukan data tunggakan lama.';
  END IF;
  IF v_bill.bill_origin <> 'legacy_prepaid' AND v_bill.status <> 'unpaid' THEN
    RAISE EXCEPTION 'BILL_NOT_UNPAID'
      USING HINT = 'Tagihan ini sudah dilunasi atau sedang diproses sehingga tidak bisa dikoreksi.';
  END IF;

  -- Mengurangi kewajiban rumah sendiri wajib lewat pengurus lain.
  v_reduces := v_bill.bill_origin <> 'legacy_prepaid' AND (
    v_action IN ('exempt', 'delete')
    OR (v_action = 'adjust' AND COALESCE(p_new_amount_idr, 0) < v_bill.amount_idr)
  );
  IF v_reduces AND app.is_own_house(v_bill.house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain.';
  END IF;

  IF NOT app.legacy_is_locked(v_complex_id) THEN
    v_result := app.exec_legacy_bill_adjust(v_complex_id, p_bill_id, v_action, p_new_amount_idr, v_reason, v_user_id);
  ELSE
    IF app.executive_committee_count(v_complex_id) <= 1 THEN
      RAISE EXCEPTION 'SECOND_OFFICER_REQUIRED'
        USING HINT = 'Koreksi data yang sudah dikunci butuh pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu.';
    END IF;
    SELECT block, number INTO v_house FROM public.houses WHERE id = v_bill.house_id;
    v_approval_id := app.queue_finance_approval(
      v_complex_id,
      'legacy_bill_adjust',
      p_bill_id::text,
      jsonb_build_object(
        'bill_id', p_bill_id,
        'house_id', v_bill.house_id,
        'action', v_action,
        'old_amount_idr', v_bill.amount_idr,
        'new_amount_idr', p_new_amount_idr,
        'billing_month', to_char(v_bill.billing_month, 'YYYY-MM'),
        'reason', v_reason
      ),
      format('%s tunggakan lama Rumah %s-%s %s%s. Alasan: %s',
        CASE v_action WHEN 'exempt' THEN 'Bebaskan' WHEN 'delete' THEN 'Hapus' ELSE 'Koreksi' END,
        v_house.block, v_house.number, app.legacy_month_label(v_bill.billing_month),
        CASE WHEN v_action = 'adjust'
             THEN format(' dari %s menjadi %s', app.rupiah(v_bill.amount_idr), app.rupiah(p_new_amount_idr))
             ELSE '' END,
        v_reason)
    );
    v_result := jsonb_build_object('bill_id', p_bill_id, 'action', v_action, 'applied', FALSE,
                                   'pending_approval', TRUE, 'approval_id', v_approval_id);
  END IF;

  IF p_client_operation_id IS NOT NULL THEN
    INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
    VALUES (p_client_operation_id, v_complex_id, v_user_id, 'exempt_or_adjust_legacy_bill', v_result)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.exempt_or_adjust_legacy_bill(UUID, TEXT, BIGINT, TEXT, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exempt_or_adjust_legacy_bill(UUID, TEXT, BIGINT, TEXT, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_legacy_dispute(
  p_bill_id UUID,
  p_reason TEXT,
  p_proof_path TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_reason TEXT := btrim(COALESCE(p_reason, ''));
  v_bill public.bills%ROWTYPE;
  v_house RECORD;
  v_path TEXT;
  v_deadline DATE;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_bill FROM public.bills WHERE id = p_bill_id AND complex_id = v_complex_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BILL_NOT_FOUND' USING HINT = 'Tagihan tidak ditemukan.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_bill.house_id AND hm.user_id = v_user_id AND hm.is_active = TRUE
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Sanggahan hanya untuk tagihan rumah Anda sendiri.';
  END IF;
  IF v_bill.bill_origin NOT IN ('legacy_arrears', 'legacy_lumpsum') THEN
    RAISE EXCEPTION 'NOT_LEGACY_BILL'
      USING HINT = 'Sanggahan data awal hanya untuk tunggakan dari catatan lama.';
  END IF;
  v_deadline := app.legacy_dispute_deadline(v_complex_id);
  IF app.legacy_is_locked(v_complex_id) OR (v_deadline IS NOT NULL AND v_today > v_deadline) THEN
    RAISE EXCEPTION 'DISPUTE_WINDOW_CLOSED'
      USING HINT = 'Masa review data awal sudah ditutup. Hubungi pengurus bila masih ada kekeliruan.';
  END IF;
  IF v_bill.status <> 'unpaid' THEN
    RAISE EXCEPTION 'BILL_NOT_UNPAID'
      USING HINT = 'Tagihan ini tidak lagi berstatus belum bayar sehingga tidak perlu disanggah.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.legacy_bill_disputes WHERE bill_id = p_bill_id AND status = 'pending') THEN
    RAISE EXCEPTION 'DISPUTE_ALREADY_PENDING'
      USING HINT = 'Sanggahan untuk bulan tersebut masih diperiksa pengurus.';
  END IF;
  IF length(v_reason) < 5 OR length(v_reason) > 500 THEN
    RAISE EXCEPTION 'REASON_REQUIRED' USING HINT = 'Tulis alasan sanggahan 5 sampai 500 huruf.';
  END IF;
  PERFORM app.check_rate_limit('legacy_dispute:' || v_user_id::text, 30, INTERVAL '1 day');
  v_path := app.assert_own_upload(v_complex_id, 'payment-proofs', p_proof_path);

  INSERT INTO public.legacy_bill_disputes (complex_id, house_id, bill_id, submitted_by, reason, proof_path)
  VALUES (v_complex_id, v_bill.house_id, v_bill.id, v_user_id, v_reason, v_path)
  RETURNING id INTO v_id;

  SELECT block, number INTO v_house FROM public.houses WHERE id = v_bill.house_id;
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    format('Sanggah data awal Rumah %s-%s %s', v_house.block, v_house.number, app.legacy_month_label(v_bill.billing_month)),
    'legacy_bill_disputes', v_id, v_reason
  );
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Sanggahan data awal',
    format('Rumah %s-%s menyanggah catatan tunggakan %s. Periksa di Keuangan.',
           v_house.block, v_house.number, app.legacy_month_label(v_bill.billing_month)),
    jsonb_build_object('type', 'legacy_dispute_submitted', 'dispute_id', v_id)
  );
  RETURN jsonb_build_object('dispute_id', v_id, 'status', 'pending');
END;
$$;

REVOKE ALL ON FUNCTION public.submit_legacy_dispute(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_legacy_dispute(UUID, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_legacy_dispute(
  p_dispute_id UUID,
  p_approve BOOLEAN,
  p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_note TEXT := NULLIF(left(btrim(COALESCE(p_note, '')), 500), '');
  v_dispute public.legacy_bill_disputes%ROWTYPE;
  v_bill public.bills%ROWTYPE;
  v_house RECORD;
  v_label TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang dapat memutus sanggahan.';
  END IF;
  SELECT * INTO v_dispute FROM public.legacy_bill_disputes
  WHERE id = p_dispute_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_dispute.status <> 'pending' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Sanggahan ini sudah diproses atau tidak ada.';
  END IF;
  IF app.is_own_house(v_dispute.house_id) OR v_dispute.submitted_by = v_user_id THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Sanggahan untuk rumah Anda sendiri harus diputus pengurus lain.';
  END IF;
  IF NOT COALESCE(p_approve, FALSE) AND (v_note IS NULL OR length(v_note) < 3) THEN
    RAISE EXCEPTION 'REASON_REQUIRED' USING HINT = 'Tulis alasan penolakan minimal 3 huruf.';
  END IF;

  SELECT * INTO v_bill FROM public.bills WHERE id = v_dispute.bill_id FOR UPDATE;
  IF COALESCE(p_approve, FALSE) AND (NOT FOUND OR v_bill.status <> 'unpaid') THEN
    RAISE EXCEPTION 'BILL_ALREADY_PROCESSED'
      USING HINT = 'Tagihan sudah dilunasi atau sedang diproses pembayaran lain. Muat ulang halaman.';
  END IF;

  UPDATE public.legacy_bill_disputes
  SET status = CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END,
      decided_by = v_user_id,
      decided_at = NOW(),
      decision_note = v_note
  WHERE id = v_dispute.id;

  -- Disetujui: bulan itu dianggap lunas sebelum aplikasi. Status `exempt`
  -- (bukan `paid`) karena uangnya tidak pernah masuk rekening aplikasi;
  -- tidak ada `transactions` baru.
  IF COALESCE(p_approve, FALSE) THEN
    UPDATE public.bills
    SET status = 'exempt',
        legacy_note = left(concat_ws(' · ', legacy_note, 'Lunas pra-aplikasi (sanggahan disetujui)'), 500)
    WHERE id = v_bill.id;
  END IF;

  SELECT block, number INTO v_house FROM public.houses WHERE id = v_dispute.house_id;
  v_label := app.legacy_month_label(v_bill.billing_month);
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Sanggahan data awal disetujui' ELSE 'Sanggahan data awal ditolak' END
      || format(' Rumah %s-%s %s', v_house.block, v_house.number, v_label),
    'legacy_bill_disputes', v_dispute.id, v_note
  );
  PERFORM app.notify_user(
    v_complex_id, v_dispute.submitted_by,
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Sanggahan disetujui' ELSE 'Sanggahan ditolak' END,
    CASE WHEN COALESCE(p_approve, FALSE)
      THEN format('Catatan iuran %s rumah Anda sudah diperbaiki.', v_label)
      ELSE format('Sanggahan iuran %s ditolak. Alasan: %s', v_label, v_note) END,
    jsonb_build_object('type', 'legacy_dispute_decided', 'dispute_id', v_dispute.id,
                       'approved', COALESCE(p_approve, FALSE))
  );
  RETURN jsonb_build_object('dispute_id', v_dispute.id, 'approved', COALESCE(p_approve, FALSE));
END;
$$;

REVOKE ALL ON FUNCTION public.decide_legacy_dispute(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.decide_legacy_dispute(UUID, BOOLEAN, TEXT) TO authenticated;

-- =============================================================================
-- 6. ML-05: Kesiapan komplek & penguncian data awal
-- =============================================================================

CREATE OR REPLACE FUNCTION public.get_complex_readiness()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_complex RECORD;
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(
    v_complex_id, ARRAY['ketua', 'sekretaris', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT setup_dismissed, resident_link_shared_at INTO v_complex FROM complexes WHERE id = v_complex_id;

  RETURN jsonb_build_object(
    'pengurus_bergabung', (
      SELECT count(DISTINCT ct.user_id) > 1 FROM committee_terms ct
      WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= v_today)),
    'hp_satpam_aktif', (
      EXISTS (SELECT 1 FROM pos_devices WHERE complex_id = v_complex_id AND is_active = TRUE)
      OR EXISTS (
        SELECT 1 FROM devices d JOIN guards g ON g.user_id = d.user_id AND g.complex_id = d.complex_id
        WHERE d.complex_id = v_complex_id AND d.is_active = TRUE AND d.is_post_shared = FALSE
          AND g.is_active = TRUE)),
    'satpam_terdaftar', EXISTS (SELECT 1 FROM guards WHERE complex_id = v_complex_id AND is_active = TRUE),
    'titik_patroli', EXISTS (SELECT 1 FROM checkpoints WHERE complex_id = v_complex_id AND is_active = TRUE),
    'jadwal_shift', EXISTS (
      SELECT 1 FROM shift_assignments
      WHERE complex_id = v_complex_id AND is_published = TRUE AND shift_date >= v_today AND guard_id IS NOT NULL),
    'masuk_shift_pertama', EXISTS (SELECT 1 FROM attendance WHERE complex_id = v_complex_id),
    'rekening', EXISTS (
      SELECT 1 FROM bank_accounts WHERE complex_id = v_complex_id AND is_active = TRUE AND is_cash_register = FALSE),
    'saldo_awal', EXISTS (SELECT 1 FROM opening_balances WHERE complex_id = v_complex_id),
    'link_warga_dibagikan', v_complex.resident_link_shared_at IS NOT NULL
      OR EXISTS (SELECT 1 FROM registration_requests WHERE complex_id = v_complex_id),
    'warga_pertama_disetujui', EXISTS (
      SELECT 1 FROM registration_requests rr
      WHERE rr.complex_id = v_complex_id AND rr.status = 'approved'
        AND NOT EXISTS (
          SELECT 1 FROM committee_terms ct WHERE ct.user_id = rr.user_id AND ct.is_active = TRUE)),
    'info_komplek', EXISTS (SELECT 1 FROM links WHERE complex_id = v_complex_id),
    -- ML-05: selesai bila ada data lama, sudah dikonfirmasi tanpa tunggakan, atau sudah dikunci.
    'tunggakan_lama', (
      app.legacy_is_locked(v_complex_id)
      OR EXISTS (SELECT 1 FROM bills b WHERE b.complex_id = v_complex_id AND b.bill_origin <> 'routine')
      OR EXISTS (
        SELECT 1 FROM configurations cfg
        WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'legacy_none_confirmed'
          AND (cfg.config_value #>> '{}') = 'true')),
    'dismissed', to_jsonb(coalesce(v_complex.setup_dismissed, '{}'::TEXT[]))
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_complex_readiness() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_complex_readiness() TO authenticated;

CREATE OR REPLACE FUNCTION public.lock_initial_setup()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_pending INTEGER;
  v_summary JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengunci setup awal.';
  END IF;
  SELECT count(*) INTO v_pending FROM public.legacy_bill_disputes
  WHERE complex_id = v_complex_id AND status = 'pending';
  IF v_pending > 0 THEN
    RAISE EXCEPTION 'PENDING_LEGACY_DISPUTES'
      USING HINT = format('Masih ada %s sanggahan warga yang belum diputus. Selesaikan dulu sebelum mengunci.', v_pending);
  END IF;

  PERFORM app.legacy_set_config(v_complex_id, 'initial_setup_locked', 'true'::jsonb, v_user_id);
  PERFORM app.legacy_set_config(v_complex_id, 'legacy_setup_locked', 'true'::jsonb, v_user_id);
  PERFORM app.legacy_set_config(v_complex_id, 'legacy_locked_at', to_jsonb(to_char(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')), v_user_id);
  IF NOT app.legacy_has_explicit_start(v_complex_id) THEN
    PERFORM app.legacy_set_config(
      v_complex_id, 'app_start_month',
      to_jsonb(to_char(app.legacy_app_start_month(v_complex_id), 'YYYY-MM')), v_user_id);
  END IF;
  UPDATE public.opening_balances SET is_locked = TRUE
  WHERE complex_id = v_complex_id AND is_locked = FALSE;

  SELECT jsonb_build_object(
    'rumah_menunggak', count(DISTINCT b.house_id) FILTER (WHERE b.status = 'unpaid'),
    'bulan_menunggak', count(*) FILTER (WHERE b.status = 'unpaid'),
    'bulan_lunas_di_muka', count(*) FILTER (WHERE b.bill_origin = 'legacy_prepaid')
  ) INTO v_summary
  FROM public.bills b
  WHERE b.complex_id = v_complex_id AND b.bill_origin <> 'routine';

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'billing',
    'Kunci data awal (saldo awal & tunggakan lama)', 'configurations', v_summary
  );
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Data awal dikunci',
    'Saldo awal dan tunggakan lama sudah dikunci. Koreksi berikutnya butuh persetujuan pengurus kedua.',
    jsonb_build_object('type', 'legacy_setup_locked')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.lock_initial_setup() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.lock_initial_setup() TO authenticated;

-- =============================================================================
-- 7. ML-07: Matriks tahunan read-only & ringkasan serah terima
-- =============================================================================

-- Status agregat per rumah per bulan TANPA nominal Rupiah:
--   pending | underpaid | unpaid | exempt | paid_legacy | paid
CREATE OR REPLACE FUNCTION public.get_yearly_house_status_matrix(p_year INT)
RETURNS TABLE (
  house_id UUID,
  block TEXT,
  number TEXT,
  gang TEXT,
  billing_month DATE,
  aggregate_status TEXT,
  is_pre_app BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_start DATE;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF app.is_guard_session(v_complex_id) AND NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Matriks iuran hanya untuk warga dan pengurus.';
  END IF;
  IF p_year IS NULL OR p_year < 2000 OR p_year > 2100 THEN
    RAISE EXCEPTION 'INVALID_YEAR' USING HINT = 'Tahun tidak valid.';
  END IF;
  v_start := app.legacy_app_start_month(v_complex_id);

  RETURN QUERY
  SELECT h.id, h.block, h.number, h.gang, b.billing_month,
    CASE
      WHEN bool_or(b.status = 'pending_verification') THEN 'pending'
      WHEN bool_or(b.status = 'unpaid' AND b.paid_amount_idr > 0) THEN 'underpaid'
      WHEN bool_or(b.status = 'unpaid') THEN 'unpaid'
      WHEN bool_and(b.status = 'exempt') THEN 'exempt'
      WHEN bool_or(b.bill_origin = 'legacy_prepaid') THEN 'paid_legacy'
      ELSE 'paid'
    END,
    b.billing_month < v_start
  FROM public.houses h
  JOIN public.bills b ON b.house_id = h.id
  WHERE h.complex_id = v_complex_id
    AND h.merged_into_house_id IS NULL
    AND b.billing_month >= make_date(p_year, 1, 1)
    AND b.billing_month < make_date(p_year + 1, 1, 1)
  GROUP BY h.id, h.block, h.number, h.gang, b.billing_month
  ORDER BY h.block, h.number, b.billing_month;
END;
$$;

REVOKE ALL ON FUNCTION public.get_yearly_house_status_matrix(INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_yearly_house_status_matrix(INT) TO authenticated;

-- Serah terima: jumlah rumah & bulan tunggakan lama yang masih terbuka.
CREATE OR REPLACE FUNCTION app.handover_report_snapshot(p_complex_id uuid, p_user_id uuid, p_role_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $$
DECLARE
  v_accounts UUID[];
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  SELECT COALESCE(array_agg(a), ARRAY[]::UUID[]) INTO v_accounts
  FROM app.handover_owned_accounts(p_complex_id, p_user_id, p_role_code) a;

  RETURN jsonb_build_object(
    'generated_at', NOW(),
    'role_code', p_role_code,
    'role_label', app.committee_role_label(p_complex_id, p_role_code),
    'accounts', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'account_id', ba.id,
        'label', app.bank_account_label(ba.id),
        'is_cash', ba.is_cash_register,
        'balance_idr', COALESCE(app.bank_account_balance(ba.id), 0)
      ) ORDER BY ba.is_cash_register, ba.created_at)
      FROM public.bank_accounts ba WHERE ba.id = ANY(v_accounts)
    ), '[]'::jsonb),
    'total_balance_idr', COALESCE((
      SELECT SUM(COALESCE(app.bank_account_balance(a), 0)) FROM unnest(v_accounts) a
    ), 0),
    'pending_payments_count', (
      SELECT count(*) FROM public.payments p
      WHERE p.complex_id = p_complex_id AND p.status = 'pending' AND p.bank_account_id = ANY(v_accounts)
    ),
    'pending_payments_idr', COALESCE((
      SELECT SUM(p.total_transfer_idr) FROM public.payments p
      WHERE p.complex_id = p_complex_id AND p.status = 'pending' AND p.bank_account_id = ANY(v_accounts)
    ), 0),
    'pending_expenses_count', (
      SELECT count(*) FROM public.transactions t
      WHERE t.complex_id = p_complex_id AND t.tx_type = 'expense'
        AND t.requires_second_approval = TRUE AND t.second_approved_by IS NULL
    ),
    'pending_cash_advances_count', (
      SELECT count(*) FROM public.cash_advances c
      WHERE c.complex_id = p_complex_id AND c.status = 'pending'
    ),
    'open_complaints_assigned_count', (
      SELECT count(*) FROM public.complaints c
      WHERE c.complex_id = p_complex_id AND c.assigned_to = p_user_id
        AND c.status IN ('received', 'in_progress')
    ),
    'houses_in_arrears_count', (
      SELECT count(DISTINCT b.house_id) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid' AND b.billing_month < v_month
    ),
    'legacy_arrears_houses_count', (
      SELECT count(DISTINCT b.house_id) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid'
        AND b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
    ),
    'legacy_arrears_months_count', (
      SELECT count(*) FROM public.bills b
      WHERE b.complex_id = p_complex_id AND b.status = 'unpaid'
        AND b.bill_origin IN ('legacy_arrears', 'legacy_lumpsum')
    ),
    'legacy_disputes_pending_count', (
      SELECT count(*) FROM public.legacy_bill_disputes d
      WHERE d.complex_id = p_complex_id AND d.status = 'pending'
    ),
    'last_reconciliation_at', (
      SELECT max(r.created_at) FROM public.reconciliations r
      WHERE r.complex_id = p_complex_id AND r.bank_account_id = ANY(v_accounts)
    ),
    'snapshot_date', v_today
  );
END;
$$;
REVOKE ALL ON FUNCTION app.handover_report_snapshot(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;

-- Delta sync (pola 0116): perubahan sanggahan ikut slice `paymentsAndBills`.
CREATE OR REPLACE FUNCTION public.get_changes_since(p_since timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app', 'pg_temp'
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_is_committee BOOLEAN;
  v_is_guard BOOLEAN;
  v_since TIMESTAMPTZ := COALESCE(p_since, to_timestamp(0)) - INTERVAL '2 minutes';
  v_tables TEXT[] := ARRAY[]::TEXT[];
  v_slices TEXT[] := ARRAY[]::TEXT[];
  v_has_row BOOLEAN;
  v_check RECORD;
  v_col TEXT;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  v_is_committee := app.is_any_committee(v_complex_id);
  v_is_guard := app.is_guard_session(v_complex_id);

  -- Pembayaran warga: hanya rumah sendiri, kecuali pengurus.
  IF NOT v_is_guard OR v_is_committee THEN
    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.complex_id = v_complex_id
        AND p.updated_at > v_since
        AND (
          v_is_committee
          OR EXISTS (
            SELECT 1 FROM public.house_members hm
            WHERE hm.house_id = p.house_id
              AND hm.user_id = v_user_id
              AND hm.is_active = TRUE
          )
        )
    ) INTO v_has_row;
    IF v_has_row THEN
      v_tables := array_append(v_tables, 'payments');
      v_slices := array_append(v_slices, 'paymentsAndBills');
    END IF;
  END IF;

  -- Tabel lain: (tabel, slice aplikasi, siapa yang perlu tahu).
  --   all       : semua sesi di komplek
  --   no_guard  : warga dan pengurus (bukan HP Pos / satpam murni)
  --   guard     : satpam, HP Pos, dan pengurus
  --   committee : pengurus saja
  FOR v_check IN
    SELECT * FROM (VALUES
      ('attendance', 'attendance', 'all'),
      ('emergency_alerts', 'emergency', 'all'),
      ('bills', 'paymentsAndBills', 'no_guard'),
      ('legacy_bill_disputes', 'paymentsAndBills', 'no_guard'),
      ('transactions', 'finance', 'no_guard'),
      ('bank_accounts', 'finance', 'no_guard'),
      ('opening_balances', 'finance', 'no_guard'),
      ('fee_components', 'finance', 'no_guard'),
      ('fee_rates', 'finance', 'no_guard'),
      ('houses', 'residents', 'all'),
      ('house_members', 'residents', 'all'),
      ('users', 'residents', 'all'),
      ('registration_requests', 'residents', 'committee'),
      ('shifts', 'schedule', 'all'),
      ('shift_assignments', 'schedule', 'all'),
      ('shift_offers', 'schedule', 'all'),
      ('patrol_rounds', 'patrol', 'guard'),
      ('patrol_photos', 'patrol', 'guard'),
      ('extra_activities', 'patrol', 'guard'),
      ('point_ledger', 'patrol', 'guard'),
      ('house_watches', 'houseWatch', 'guard'),
      ('house_watch_checks', 'houseWatch', 'guard'),
      ('announcements', 'community', 'all'),
      ('complaints', 'community', 'all'),
      ('links', 'community', 'all'),
      ('guards', 'governance', 'all'),
      ('checkpoints', 'governance', 'all'),
      ('configurations', 'governance', 'all'),
      ('committee_terms', 'governance', 'all'),
      ('complex_invites', 'governance', 'committee')
    ) AS t(tbl, slice, audience)
  LOOP
    CONTINUE WHEN v_check.slice = ANY(v_slices);
    CONTINUE WHEN v_check.audience = 'no_guard' AND v_is_guard AND NOT v_is_committee;
    CONTINUE WHEN v_check.audience = 'guard' AND NOT (v_is_guard OR v_is_committee);
    CONTINUE WHEN v_check.audience = 'committee' AND NOT v_is_committee;

    SELECT c.column_name INTO v_col
    FROM information_schema.columns c
    WHERE c.table_schema = 'public' AND c.table_name = v_check.tbl
      AND c.column_name IN ('updated_at', 'created_at')
    ORDER BY (c.column_name = 'updated_at') DESC
    LIMIT 1;
    CONTINUE WHEN v_col IS NULL;

    EXECUTE format(
      'SELECT EXISTS (SELECT 1 FROM public.%I WHERE complex_id = $1 AND %I > $2)',
      v_check.tbl, v_col
    ) INTO v_has_row USING v_complex_id, v_since;
    IF v_has_row THEN
      v_tables := array_append(v_tables, v_check.tbl);
      v_slices := array_append(v_slices, v_check.slice);
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'server_time', NOW(),
    'changed_tables', to_jsonb(v_tables),
    'changed_slices', (
      SELECT COALESCE(jsonb_agg(DISTINCT s ORDER BY s), '[]'::jsonb)
      FROM unnest(v_slices) AS s
    )
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_changes_since(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_changes_since(TIMESTAMPTZ) TO authenticated;

-- =============================================================================
-- 8. ML-02: Persetujuan dua pengurus `legacy_bill_adjust` & ringkasan mingguan
-- =============================================================================

ALTER TABLE app.finance_approvals DROP CONSTRAINT IF EXISTS finance_approvals_kind_check;
ALTER TABLE app.finance_approvals ADD CONSTRAINT finance_approvals_kind_check
  CHECK (kind IN (
    'merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee',
    'overpayment_credit', 'revision_reset', 'owner_registration',
    'announcement', 'reverse_committee_payment', 'legacy_bill_adjust'
  ));

CREATE OR REPLACE FUNCTION public.list_finance_approvals()
RETURNS TABLE (
  approval_id UUID,
  kind TEXT,
  summary TEXT,
  requested_by_name TEXT,
  requested_at TIMESTAMPTZ,
  can_decide BOOLEAN,
  unpaid_idr BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT fa.id, fa.kind, fa.summary,
         COALESCE(app.user_display_name(fa.requested_by), 'Pengurus'),
         fa.requested_at,
         (
           fa.requested_by <> v_user_id
           AND NOT (
             (fa.kind IN ('house_vacant', 'overpayment_credit', 'reverse_committee_payment', 'legacy_bill_adjust')
              AND (fa.payload ? 'house_id')
              AND app.is_own_house((fa.payload->>'house_id')::uuid))
             OR (fa.kind = 'merge_houses'
              AND (app.is_own_house((fa.payload->>'child_house_id')::uuid)
                   OR app.is_own_house((fa.payload->>'target_house_id')::uuid)))
           )
         ),
         CASE WHEN fa.kind = 'merge_houses' THEN (
           SELECT COALESCE(sum(b.amount_idr - b.paid_amount_idr), 0)::BIGINT
           FROM public.bills b
           WHERE b.complex_id = v_complex_id
             AND b.house_id = (fa.payload->>'child_house_id')::uuid
             AND b.status = 'unpaid'
         ) ELSE 0::BIGINT END
  FROM app.finance_approvals fa
  WHERE fa.complex_id = v_complex_id
    AND fa.status = 'pending'
    AND app.finance_approval_is_live(fa.requested_at)
  ORDER BY fa.requested_at;
END;
$$;

REVOKE ALL ON FUNCTION public.list_finance_approvals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_finance_approvals() TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_finance_approval(
  p_approval_id UUID,
  p_approve BOOLEAN,
  p_writeoff_unpaid BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req app.finance_approvals%ROWTYPE;
  v_p JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memberi persetujuan.';
  END IF;
  SELECT * INTO v_req FROM app.finance_approvals
  WHERE id = p_approval_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Permintaan ini sudah diproses atau tidak ada.';
  END IF;
  IF NOT app.finance_approval_is_live(v_req.requested_at) THEN
    UPDATE app.finance_approvals SET status = 'rejected', decided_at = NOW() WHERE id = v_req.id;
    RAISE EXCEPTION 'APPROVAL_EXPIRED' USING HINT = 'Permintaan ini sudah lewat 7 hari. Minta diajukan ulang.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SELF_APPROVAL' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengajukan.';
  END IF;
  v_p := v_req.payload;

  -- Cek `SELF_HOUSE` pada penyetuju untuk pembatalan pembayaran pengurus
  -- (berlaku baik saat menyetujui maupun menolak).
  IF v_req.kind IN ('reverse_committee_payment', 'legacy_bill_adjust')
     AND app.is_own_house((v_p->>'house_id')::uuid) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
  END IF;

  IF COALESCE(p_approve, FALSE) THEN
    IF v_req.kind = 'merge_houses' THEN
      IF app.is_own_house((v_p->>'child_house_id')::uuid) OR app.is_own_house((v_p->>'target_house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_merge_houses(v_complex_id, (v_p->>'child_house_id')::uuid,
                                         (v_p->>'target_house_id')::uuid, COALESCE(p_writeoff_unpaid, FALSE));
    ELSIF v_req.kind = 'house_vacant' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab26_exec_house_status(v_complex_id, (v_p->>'house_id')::uuid, 'vacant',
                                         (v_p->>'heir_process')::boolean, v_p->>'agreement_note');
    ELSIF v_req.kind = 'fee_rate' THEN
      PERFORM app.ab26_exec_fee_rate((v_p->>'component_id')::uuid, (v_p->>'amount_idr')::bigint,
                                     (v_p->>'effective_month')::date);
    ELSIF v_req.kind = 'overpayment_credit' THEN
      IF app.is_own_house((v_p->>'house_id')::uuid) THEN
        RAISE EXCEPTION 'SELF_HOUSE' USING HINT = 'Rumah ini rumah Anda sendiri. Minta pengurus lain yang memutuskan.';
      END IF;
      PERFORM app.ab08_apply_overpayment_credit(v_complex_id, v_p);
    ELSIF v_req.kind = 'owner_registration' THEN
      PERFORM app.ab09_approve_registration_impl((v_p->>'request_id')::uuid, TRUE, NULL);
    ELSIF v_req.kind = 'revision_reset' THEN
      PERFORM app.ab08_exec_revision_reset(v_complex_id, (v_p->>'house_id')::uuid, (v_p->>'billing_month')::date);
    ELSIF v_req.kind = 'announcement' THEN
      PERFORM app.ab24_release_announcement(v_complex_id, (v_p->>'announcement_id')::uuid);
    ELSIF v_req.kind = 'reverse_committee_payment' THEN
      PERFORM app.exec_reverse_committee_payment(
        v_complex_id,
        (v_p->>'payment_id')::uuid,
        COALESCE(v_p->>'reason', 'Pembatalan disetujui pengurus kedua'),
        v_user_id
      );
    ELSIF v_req.kind = 'legacy_bill_adjust' THEN
      PERFORM app.exec_legacy_bill_adjust(
        v_complex_id,
        (v_p->>'bill_id')::uuid,
        v_p->>'action',
        NULLIF(v_p->>'new_amount_idr', '')::bigint,
        COALESCE(v_p->>'reason', 'Koreksi disetujui pengurus kedua'),
        v_user_id
      );
    ELSIF v_req.kind = 'ad_hoc_fee' THEN
      PERFORM app.ab26_exec_ad_hoc_fee(
        v_p->>'name', (v_p->>'amount_idr')::bigint, (v_p->>'start_month')::date,
        (v_p->>'installment_months')::integer,
        ARRAY(SELECT jsonb_array_elements_text(v_p->'target_statuses'))
      );
    END IF;
  END IF;

  -- AB-24: pengumuman yang ditolak tidak pernah tampil ke warga, jadi dihapus.
  IF NOT COALESCE(p_approve, FALSE) AND v_req.kind = 'announcement' THEN
    DELETE FROM public.announcements
    WHERE id = (v_p->>'announcement_id')::uuid
      AND complex_id = v_complex_id
      AND is_held;
  END IF;

  UPDATE app.finance_approvals
  SET status = CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END,
      decided_by = v_user_id, decided_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'approvals',
          CASE WHEN COALESCE(p_approve, FALSE) THEN 'Setujui: ' ELSE 'Tolak: ' END || v_req.summary,
          'finance_approvals', v_req.id,
          jsonb_build_object('hapus_tagihan_lama', COALESCE(p_writeoff_unpaid, FALSE)));

  PERFORM app.notify_user(
    v_complex_id, v_req.requested_by,
    CASE WHEN COALESCE(p_approve, FALSE) THEN 'Permintaan disetujui' ELSE 'Permintaan ditolak' END,
    v_req.summary || CASE WHEN COALESCE(p_approve, FALSE)
      THEN ' Sudah disetujui pengurus lain dan sudah berlaku.'
      ELSE ' Ditolak pengurus lain.' END,
    jsonb_build_object('type', 'finance_approval_decided', 'approval_id', v_req.id)
  );

  RETURN jsonb_build_object('approval_id', v_req.id, 'approved', COALESCE(p_approve, FALSE));
END;
$$;

REVOKE ALL ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_finance_approval(UUID, BOOLEAN, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION app.send_weekly_finance_summary()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_row RECORD;
  v_parts TEXT[];
  v_sent INTEGER := 0;
BEGIN
  FOR v_row IN
    SELECT al.complex_id,
      count(*) FILTER (WHERE al.action = 'Catat bayar tunai') AS cash,
      count(*) FILTER (WHERE al.action = 'Catat transfer warga') AS committee_transfers,
      count(*) FILTER (WHERE al.target_table = 'payments'
                         AND al.action IN ('Batalkan pencatatan bayar tunai', 'Batalkan pencatatan pembayaran')) AS payments_reversed,
      count(*) FILTER (WHERE al.action LIKE 'Koreksi tunggakan lama%') AS legacy_adjusts,
      count(*) FILTER (WHERE al.action LIKE 'Sanggahan data awal disetujui%') AS legacy_disputes,
      count(*) FILTER (WHERE al.action LIKE 'Gabungkan rumah%') AS merges,
      count(*) FILTER (WHERE al.action LIKE 'Ubah status rumah%') AS statuses,
      count(*) FILTER (WHERE al.target_table = 'cash_advances') AS advances,
      count(*) FILTER (WHERE al.target_table = 'opening_balances') AS balances,
      count(*) FILTER (WHERE al.target_table IN ('fee_rates', 'fee_components')) AS fees
    FROM public.audit_logs al
    WHERE al.created_at >= NOW() - INTERVAL '7 days'
    GROUP BY al.complex_id
  LOOP
    v_parts := ARRAY[]::TEXT[];
    IF v_row.cash > 0 THEN v_parts := v_parts || (v_row.cash || ' bayar tunai'); END IF;
    IF v_row.committee_transfers > 0 THEN v_parts := v_parts || (v_row.committee_transfers || ' catat transfer warga'); END IF;
    IF v_row.payments_reversed > 0 THEN v_parts := v_parts || (v_row.payments_reversed || ' pencatatan pembayaran dibatalkan'); END IF;
    IF v_row.legacy_adjusts > 0 THEN v_parts := v_parts || (v_row.legacy_adjusts || ' koreksi tunggakan lama'); END IF;
    IF v_row.legacy_disputes > 0 THEN v_parts := v_parts || (v_row.legacy_disputes || ' sanggahan data awal disetujui'); END IF;
    IF v_row.merges > 0 THEN v_parts := v_parts || (v_row.merges || ' gabung rumah'); END IF;
    IF v_row.statuses > 0 THEN v_parts := v_parts || (v_row.statuses || ' ubah status rumah'); END IF;
    IF v_row.advances > 0 THEN v_parts := v_parts || (v_row.advances || ' catatan kasbon'); END IF;
    IF v_row.balances > 0 THEN v_parts := v_parts || (v_row.balances || ' ubah saldo awal'); END IF;
    IF v_row.fees > 0 THEN v_parts := v_parts || (v_row.fees || ' ubah tarif atau iuran tambahan'); END IF;
    CONTINUE WHEN cardinality(v_parts) = 0;
    PERFORM app.notify_committee(
      v_row.complex_id, NULL,
      'Ringkasan keuangan minggu ini',
      'Seminggu terakhir ada ' || array_to_string(v_parts, ', ')
        || '. Rinciannya ada di Riwayat Perubahan.',
      jsonb_build_object('type', 'weekly_finance_summary')
    );
    v_sent := v_sent + 1;
  END LOOP;
  RETURN v_sent;
END;
$$;

REVOKE ALL ON FUNCTION app.send_weekly_finance_summary() FROM PUBLIC, anon, authenticated;

-- =============================================================================
-- 9. Registrasi versi migrasi
-- =============================================================================

INSERT INTO public.schema_migrations (version, description)
VALUES ('0127', 'ML-01..ML-07: migrasi komplek lama & tunggakan periode sebelumnya (bill_origin, sanggahan, cut-off, kunci data awal, matriks tahunan)')
ON CONFLICT (version) DO NOTHING;
