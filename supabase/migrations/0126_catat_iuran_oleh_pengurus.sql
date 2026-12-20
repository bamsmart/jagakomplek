-- 0126_catat_iuran_oleh_pengurus.sql
-- CI-01..CI-05: Pencatatan pembayaran iuran oleh pengurus (Transfer Bank via WA & Tunai).
--
-- Ringkasan perubahan:
--   1. CI-01: Tambah kolom `payment_channel`, `recorded_by_committee`, `sender_name`
--      pada `public.payments`, backfill catatan tunai lama, serta buat tabel
--      `public.payment_allocations` (generalisasi `cash_payment_allocations`) untuk
--      alokasi multi-bulan tunai & transfer yang dapat dibatalkan secara presisi.
--      Perbarui `trg_outbox_on_payment_submitted` agar tidak mengirim notifikasi
--      "menunggu verifikasi" untuk pembayaran yang sudah dicatat langsung pengurus.
--   2. CI-02: Perbarui Storage RLS `rls_storage_complex_insert` di `storage.objects`
--      agar pengurus eksekutif dapat mengunggah bukti transfer warga ke folder
--      `payment-proofs/{complex_id}/{house_id}/...` (bukan rumah sendiri / lintas komplek),
--      dan tambah kuota `per_committee_daily = 300` pada `app.storage_quota_settings`.
--   3. CI-03: Tambah RPC `public.record_committee_payment(...)` (multi-bulan, transfer WA
--      & tunai, anti SELF_HOUSE, DATE_BEFORE_OPENING_BALANCE, BOOK_CLOSED, KP-1 bukti/ref,
--      AB-07 bukti & referensi ganda + dhash, 0112 pending transfer, on-demand tagihan impor,
--      AB-08 kelebihan bayar besar, auto-tutup sanggahan legacy_bill_disputes, notifikasi
--      warga KP-2, idempotensi penuh) dan delegasikan `public.record_cash_payment(...)`.
--   4. CI-04: Tambah RPC `public.reverse_committee_payment(...)` (<24 jam langsung balik,
--      >24 jam masuk `app.finance_approvals` kind `'reverse_committee_payment'` atau
--      tolak `SECOND_OFFICER_REQUIRED` jika pengurus hanya 1), perbarui
--      `list_finance_approvals()`, `decide_finance_approval()` (termasuk cek `SELF_HOUSE`
--      pada penyetuju), `app.send_weekly_finance_summary()`, & delegasikan
--      `public.reverse_cash_payment(...)`.
--   5. CI-05: Auto-materialisasi tagihan bulan berjalan saat `import_houses` dan saat
--      tarif rutin aktif pertama kali disimpan di `fee_rates` (melewati bulan prepaid).

-- =============================================================================
-- 1. CI-01: Skema `public.payments` & tabel `public.payment_allocations`
-- =============================================================================

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS payment_channel TEXT NOT NULL DEFAULT 'resident_app',
  ADD COLUMN IF NOT EXISTS recorded_by_committee BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS sender_name TEXT;

ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_payment_channel_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_payment_channel_check
  CHECK (payment_channel IN ('resident_app', 'committee_transfer', 'committee_cash'));

UPDATE public.payments
SET payment_channel = 'committee_cash',
    recorded_by_committee = TRUE
WHERE (is_cash_payment = TRUE OR COALESCE(receipt_number, '') LIKE 'TUNAI-%')
  AND (payment_channel = 'resident_app' OR recorded_by_committee = FALSE);

CREATE TABLE IF NOT EXISTS public.payment_allocations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  payment_id UUID NOT NULL REFERENCES public.payments(id) ON DELETE CASCADE,
  bill_id UUID NOT NULL REFERENCES public.bills(id) ON DELETE CASCADE,
  applied_amount_idr BIGINT NOT NULL CHECK (applied_amount_idr > 0),
  previous_status TEXT NOT NULL DEFAULT 'unpaid',
  previous_paid_amount_idr BIGINT NOT NULL DEFAULT 0 CHECK (previous_paid_amount_idr >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (payment_id, bill_id)
);

CREATE INDEX IF NOT EXISTS idx_payment_allocations_payment
  ON public.payment_allocations (payment_id);

CREATE INDEX IF NOT EXISTS idx_payment_allocations_bill
  ON public.payment_allocations (bill_id);

ALTER TABLE public.payment_allocations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.payment_allocations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.payment_allocations TO authenticated;

DROP POLICY IF EXISTS rls_payment_allocations_read ON public.payment_allocations;
CREATE POLICY rls_payment_allocations_read ON public.payment_allocations
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

-- Backfill alokasi tunai lama ke `public.payment_allocations`.
INSERT INTO public.payment_allocations (
  complex_id, payment_id, bill_id, applied_amount_idr, previous_status, previous_paid_amount_idr, created_at
)
SELECT
  cpa.complex_id,
  cpa.payment_id,
  cpa.bill_id,
  cpa.amount_idr,
  'unpaid',
  0,
  cpa.created_at
FROM public.cash_payment_allocations cpa
ON CONFLICT (payment_id, bill_id) DO NOTHING;

-- Pembayaran yang langsung dicatat pengurus sudah terverifikasi dan tidak perlu
-- memicu notifikasi "menunggu verifikasi 1 ketukan" ke pemegang rekening.
CREATE OR REPLACE FUNCTION public.trg_outbox_on_payment_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_holder UUID;
  v_is_active_bendahara BOOLEAN := FALSE;
BEGIN
  IF NEW.recorded_by_committee OR NEW.status <> 'pending' THEN
    RETURN NEW;
  END IF;

  SELECT holder_user_id INTO v_holder
  FROM public.bank_accounts
  WHERE id = NEW.bank_account_id;

  IF v_holder IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.committee_terms ct
      JOIN public.committee_roles cr ON cr.id = ct.role_id
      WHERE ct.complex_id = NEW.complex_id
        AND ct.user_id = v_holder
        AND ct.is_active = TRUE
        AND ct.end_date IS NULL
        AND cr.code = 'bendahara'
    ) INTO v_is_active_bendahara;

    IF NOT v_is_active_bendahara THEN
      INSERT INTO public.notification_outbox (
        complex_id, recipient_user_id, channel, title, body, payload
      ) VALUES (
        NEW.complex_id,
        v_holder,
        'iuran',
        'Bukti pembayaran iuran masuk',
        'Ada bukti transfer baru menunggu verifikasi 1 ketukan di dashboard bendahara.',
        jsonb_build_object('type', 'payment_submitted', 'payment_id', NEW.id)
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_outbox_on_payment_submitted() FROM PUBLIC, anon, authenticated;

-- =============================================================================
-- 2. CI-02: Storage RLS pengurus untuk `payment-proofs` & kuota harian AB-04
-- =============================================================================

ALTER TABLE app.storage_quota_settings
  ADD COLUMN IF NOT EXISTS per_committee_daily INT NOT NULL DEFAULT 300;

CREATE OR REPLACE FUNCTION app.storage_quota_ok(p_bucket_id TEXT, p_name TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_cx UUID;
  v_prefix TEXT;
  v_folder TEXT;
  v_cfg app.storage_quota_settings%ROWTYPE;
  v_all_buckets CONSTANT TEXT[] := ARRAY['patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars'];
  v_user_buckets CONSTANT TEXT[] := ARRAY['payment-proofs', 'expense-receipts', 'complaints', 'avatars'];
  v_count BIGINT;
  v_bytes BIGINT;
  v_limit INT;
BEGIN
  IF p_bucket_id IS NULL OR NOT (p_bucket_id = ANY (v_all_buckets)) THEN
    RETURN TRUE; -- bucket lain diatur policy lain
  END IF;
  IF v_sub IS NULL OR p_name IS NULL THEN
    RETURN FALSE;
  END IF;

  BEGIN
    v_cx := split_part(p_name, '/', 1)::uuid;
  EXCEPTION WHEN others THEN
    RETURN FALSE;
  END;
  v_prefix := v_cx::text || '/%';
  v_folder := split_part(p_name, '/', 2);

  SELECT * INTO v_cfg FROM app.storage_quota_settings WHERE id;

  -- Batas per akun dalam 24 jam:
  --   * HP Pos / satpam: `per_guard_daily` (400) untuk foto patroli & absen.
  --   * Pengurus eksekutif mengunggah bukti bayar ke folder rumah warga lain:
  --     `per_committee_daily` (300) agar rekap transfer WA tidak mentok di 30.
  --   * Warga / unggahan folder pribadi: `per_account_daily` (30).
  SELECT count(*) INTO v_count
  FROM storage.objects o
  WHERE o.bucket_id = ANY (v_all_buckets)
    AND o.name LIKE v_prefix
    AND o.owner_id = v_sub
    AND o.created_at > now() - interval '24 hours';

  v_limit := v_cfg.per_account_daily;
  IF app.is_guard_session(v_cx) THEN
    v_limit := v_cfg.per_guard_daily;
  ELSIF p_bucket_id = 'payment-proofs'
        AND app.is_executive_committee(v_cx)
        AND EXISTS (
          SELECT 1 FROM public.houses h
          WHERE h.complex_id = v_cx
            AND h.merged_into_house_id IS NULL
            AND h.id::text = v_folder
            AND NOT app.is_own_house(h.id)
        ) THEN
    v_limit := v_cfg.per_committee_daily;
  END IF;

  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Batas unggahan harian akun ini sudah tercapai.';
  END IF;

  -- Batas per komplek dalam 24 jam.
  SELECT count(*) INTO v_count
  FROM storage.objects o
  WHERE o.bucket_id = ANY (v_all_buckets)
    AND o.name LIKE v_prefix
    AND o.created_at > now() - interval '24 hours';

  IF v_count >= v_cfg.per_complex_daily THEN
    RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Batas unggahan harian komplek sudah tercapai.';
  END IF;

  -- Batas byte per komplek dalam 30 hari untuk bucket unggahan warga/pengurus.
  IF p_bucket_id = ANY (v_user_buckets) THEN
    SELECT COALESCE(sum(
             COALESCE(NULLIF(o.metadata ->> 'size', '')::bigint, v_cfg.assumed_object_bytes)
           ), 0)
    INTO v_bytes
    FROM storage.objects o
    WHERE o.bucket_id = ANY (v_user_buckets)
      AND o.name LIKE v_prefix
      AND o.created_at > now() - interval '30 days';

    IF v_bytes >= v_cfg.per_complex_30d_bytes THEN
      RAISE EXCEPTION 'STORAGE_QUOTA' USING HINT = 'Ruang unggahan komplek bulan ini sudah penuh.';
    END IF;
  END IF;

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION app.storage_quota_ok(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.storage_quota_ok(TEXT, TEXT) TO authenticated, service_role;

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND position('..' in name) = 0
        AND (
          (bucket_id IN ('patrol-photos', 'selfies') AND (
            (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
          ))
          OR (bucket_id = 'payment-proofs' AND (
            split_part(name, '/', 2) = (SELECT public.current_app_user_id())::text
            OR EXISTS (
              SELECT 1 FROM public.house_members hm
              WHERE hm.complex_id = (SELECT public.current_user_complex_id())
                AND hm.user_id = (SELECT public.current_app_user_id())
                AND hm.is_active = TRUE
                AND split_part(name, '/', 2) = hm.house_id::text
            )
            -- CI-02: pengurus eksekutif boleh mengunggah bukti transfer warga
            -- ke folder `{complex_id}/{house_id}/...` rumah aktif di kompleknya
            -- agar warga rumah tersebut otomatis berhak membacanya lewat RLS SELECT.
            OR (
              (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
              AND EXISTS (
                SELECT 1 FROM public.houses h
                WHERE h.complex_id = (SELECT public.current_user_complex_id())
                  AND h.merged_into_house_id IS NULL
                  AND split_part(name, '/', 2) = h.id::text
                  AND NOT EXISTS (
                    SELECT 1 FROM public.house_members hm
                    WHERE hm.complex_id = (SELECT public.current_user_complex_id())
                      AND hm.house_id = h.id
                      AND hm.user_id = (SELECT public.current_app_user_id())
                      AND hm.is_active = TRUE
                  )
              )
            )
          ))
          OR (bucket_id = 'expense-receipts' AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id()))))
          OR (bucket_id = 'complaints' AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
          -- AB-16: avatar hanya diunggah pengurus inti atau sesi satpam/HP Pos.
          OR (bucket_id = 'avatars' AND (
            (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
    $pol$;
  END IF;
END $$;

-- =============================================================================
-- 3. CI-05: Penerbitan tagihan bulan aktif saat impor rumah & tarif pertama
-- =============================================================================

-- Perbarui `issue_house_bills_single_month` agar melewati bulan yang sudah
-- ditandai lunas pra-aplikasi (`component_id IS NULL AND status = 'paid'`).
CREATE OR REPLACE FUNCTION public.issue_house_bills_single_month(p_house_id UUID, p_month DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_month DATE := date_trunc('month', p_month)::DATE;
  v_inserted INTEGER := 0;
  v_bill_rec RECORD;
BEGIN
  -- Lewati bulan yang sudah memiliki catatan lunas pra-aplikasi (`legacy_prepaid`).
  IF EXISTS (
    SELECT 1 FROM public.bills b
    WHERE b.house_id = p_house_id
      AND b.billing_month = v_month
      AND b.component_id IS NULL
      AND b.status = 'paid'
  ) THEN
    RETURN 0;
  END IF;

  FOR v_bill_rec IN
    WITH house AS (
      SELECT h.id, h.complex_id
      FROM public.houses h
      WHERE h.id = p_house_id
        AND h.status IN ('occupied', 'rented')
        AND h.merged_into_house_id IS NULL
    ),
    active_rates AS (
      SELECT DISTINCT ON (fr.component_id)
        fr.component_id,
        fr.amount_idr,
        fc.name AS component_name
      FROM public.fee_rates fr
      JOIN public.fee_components fc ON fc.id = fr.component_id
      JOIN house ON house.complex_id = fr.complex_id
      WHERE fr.effective_month <= v_month
        AND fc.is_routine = TRUE
        AND fc.is_active = TRUE
      ORDER BY fr.component_id, fr.effective_month DESC
    ),
    inserted_rows AS (
      INSERT INTO public.bills (complex_id, house_id, billing_month, component_id, item_label, amount_idr, status)
      SELECT house.complex_id, house.id, v_month, ar.component_id, ar.component_name, ar.amount_idr, 'unpaid'
      FROM house
      CROSS JOIN active_rates ar
      WHERE ar.amount_idr > 0
        AND NOT EXISTS (
          SELECT 1 FROM public.bills b
          WHERE b.house_id = house.id
            AND b.component_id = ar.component_id
            AND b.billing_month = v_month
        )
      ON CONFLICT (house_id, billing_month, item_label, is_rate_hike_diff) DO NOTHING
      RETURNING id
    )
    SELECT id FROM inserted_rows ORDER BY id
  LOOP
    v_inserted := v_inserted + 1;
    PERFORM app.apply_house_credits_to_bill_impl(v_bill_rec.id);
  END LOOP;

  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.issue_house_bills_single_month(UUID, DATE) TO service_role;

-- Perbarui `import_houses`: rumah berstatus terisi/disewa hasil impor langsung
-- diterbitkan tagihan bulan berjalan (sampai `dues_issued_until`) bila tarif aktif sudah ada.
CREATE OR REPLACE FUNCTION public.import_houses(p_rows JSONB)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_row JSONB;
  v_block TEXT;
  v_number TEXT;
  v_gang TEXT;
  v_status TEXT;
  v_next_code INTEGER;
  v_new_house_id UUID;
  v_inserted INTEGER := 0;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi pengguna tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengimpor data rumah.';
  END IF;
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) = 0 THEN
    RAISE EXCEPTION 'EMPTY_IMPORT: Data rumah masih kosong.';
  END IF;
  IF jsonb_array_length(p_rows) > 1000 THEN
    RAISE EXCEPTION 'IMPORT_TOO_LARGE: Maksimal 1.000 rumah per impor.';
  END IF;

  SELECT COALESCE(MAX(unique_code), 0) + 1 INTO v_next_code
  FROM public.houses WHERE complex_id = v_complex_id;

  FOR v_row IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_block := upper(regexp_replace(btrim(COALESCE(v_row->>'block', '')), '\s+', ' ', 'g'));
    v_number := upper(regexp_replace(btrim(COALESCE(v_row->>'number', '')), '\s+', '', 'g'));
    v_number := regexp_replace(v_number, '^0+(?=[0-9])', '');
    v_gang := btrim(COALESCE(v_row->>'gang', v_block));
    v_status := COALESCE(NULLIF(btrim(v_row->>'status'), ''), 'occupied');
    IF v_status NOT IN ('occupied', 'rented', 'vacant') THEN
      v_status := 'occupied';
    END IF;
    IF v_block = '' OR v_number = '' THEN
      RAISE EXCEPTION 'INVALID_ROW: Blok dan nomor rumah wajib diisi.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.houses h
      WHERE h.complex_id = v_complex_id
        AND upper(h.block) = v_block
        AND upper(regexp_replace(h.number, '^0+(?=[0-9])', '')) = v_number
    ) THEN
      CONTINUE;
    END IF;
    WHILE EXISTS (
      SELECT 1 FROM public.houses h
      WHERE h.complex_id = v_complex_id AND h.unique_code = v_next_code
    ) LOOP
      v_next_code := v_next_code + 1;
    END LOOP;
    IF v_next_code > 999 THEN
      RAISE EXCEPTION 'CODE_EXHAUSTED: Kode unik rumah (1-999) penuh.';
    END IF;

    INSERT INTO public.houses (complex_id, block, number, gang, unique_code, status)
    VALUES (v_complex_id, v_block, v_number, v_gang, v_next_code, v_status)
    RETURNING id INTO v_new_house_id;

    IF v_status IN ('occupied', 'rented') THEN
      PERFORM public.issue_house_bills_for_month(v_new_house_id, v_this_month);
    END IF;

    v_next_code := v_next_code + 1;
    v_inserted := v_inserted + 1;
  END LOOP;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'houses',
    'Impor data rumah (' || v_inserted || ' rumah baru)',
    'houses', to_jsonb(v_inserted)
  );
  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION public.import_houses(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.import_houses(JSONB) TO authenticated;

-- Trigger pada `fee_rates`: saat tarif rutin aktif pertama kali disimpan untuk
-- bulan berjalan (atau lebih awal), langsung terbitkan tagihan bulan berjalan
-- bagi rumah terisi/disewa hasil impor yang belum memiliki tagihan komponen itu.
CREATE OR REPLACE FUNCTION app.trg_fee_rates_issue_bills()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_is_routine_active BOOLEAN := FALSE;
  v_house RECORD;
BEGIN
  IF COALESCE(NEW.amount_idr, 0) <= 0 THEN
    RETURN NEW;
  END IF;
  IF NEW.effective_month > v_this_month THEN
    RETURN NEW;
  END IF;

  SELECT (fc.is_routine AND fc.is_active) INTO v_is_routine_active
  FROM public.fee_components fc
  WHERE fc.id = NEW.component_id;
  IF NOT COALESCE(v_is_routine_active, FALSE) THEN
    RETURN NEW;
  END IF;

  FOR v_house IN
    SELECT h.id
    FROM public.houses h
    WHERE h.complex_id = NEW.complex_id
      AND h.status IN ('occupied', 'rented')
      AND h.merged_into_house_id IS NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.bills b
        WHERE b.house_id = h.id
          AND b.billing_month = v_this_month
          AND (b.component_id = NEW.component_id OR (b.component_id IS NULL AND b.status = 'paid'))
      )
  LOOP
    PERFORM public.issue_house_bills_for_month(v_house.id, v_this_month);
  END LOOP;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION app.trg_fee_rates_issue_bills() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_fee_rates_issue_bills ON public.fee_rates;
CREATE TRIGGER trg_fee_rates_issue_bills
AFTER INSERT OR UPDATE OF amount_idr, effective_month ON public.fee_rates
FOR EACH ROW
EXECUTE FUNCTION app.trg_fee_rates_issue_bills();

-- =============================================================================
-- 4. CI-03: RPC `public.record_committee_payment(...)` & wrapper `record_cash_payment`
-- =============================================================================

CREATE OR REPLACE FUNCTION public.record_committee_payment(
  p_house_id UUID,
  p_billing_months DATE[],
  p_payment_method TEXT,
  p_bank_account_id UUID DEFAULT NULL,
  p_amount_idr BIGINT DEFAULT NULL,
  p_paid_at_date DATE DEFAULT NULL,
  p_proof_url TEXT DEFAULT NULL,
  p_proof_sha256 TEXT DEFAULT NULL,
  p_proof_dhash TEXT DEFAULT NULL,
  p_bank_reference TEXT DEFAULT NULL,
  p_sender_name TEXT DEFAULT NULL,
  p_receiver_label TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_sub TEXT := app.current_sub();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_method TEXT := lower(btrim(COALESCE(p_payment_method, '')));
  v_channel TEXT;
  v_today_wib DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_this_month DATE := date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_paid_date DATE := COALESCE(p_paid_at_date, v_today_wib);
  v_months DATE[];
  v_unpaid_months DATE[];
  v_start_month DATE;
  v_dues_until DATE;
  v_m DATE;
  v_house RECORD;
  v_acc RECORD;
  v_opening_date DATE;
  v_clean_proof TEXT := nullif(btrim(COALESCE(p_proof_url, '')), '');
  v_clean_ref TEXT := nullif(left(btrim(COALESCE(p_bank_reference, '')), 120), '');
  v_ref_norm TEXT := app.normalize_bank_reference(p_bank_reference);
  v_clean_sha256 TEXT := lower(nullif(btrim(COALESCE(p_proof_sha256, '')), ''));
  v_clean_dhash TEXT := lower(nullif(btrim(COALESCE(p_proof_dhash, '')), ''));
  v_storage_obj RECORD;
  v_etag TEXT;
  v_size BIGINT;
  v_similar RECORD;
  v_remaining_bill BIGINT := 0;
  v_paid_bill_count INTEGER := 0;
  v_pay_amount BIGINT := 0;
  v_surplus BIGINT := 0;
  v_credit_status TEXT := 'none';
  v_credit_approval_id UUID := NULL;
  v_status TEXT;
  v_receipt TEXT;
  v_pay_id UUID;
  v_actor_name TEXT;
  v_receiver TEXT;
  v_sender TEXT := nullif(left(btrim(COALESCE(p_sender_name, '')), 120), '');
  v_notes TEXT := nullif(left(btrim(COALESCE(p_notes, '')), 300), '');
  v_remaining_alloc BIGINT := 0;
  v_alloc BIGINT := 0;
  v_new_paid BIGINT := 0;
  v_new_bill_status TEXT;
  v_bill RECORD;
  v_paid_bill_ids UUID[] := ARRAY[]::UUID[];
  v_superseded RECORD;
  v_member RECORD;
  v_months_label TEXT;
  v_constraint TEXT;
  v_result JSONB;
BEGIN
  -- 1. Identitas & peran eksekutif.
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ROLE'
      USING HINT = 'Hanya pengurus komplek yang dapat mencatat pembayaran warga.';
  END IF;

  -- 2. Idempotensi penuh via `p_client_operation_id`.
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'record_committee_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND AND (v_existing ? 'payment_id') THEN
      RETURN v_existing;
    END IF;
  END IF;

  -- Rate limit ramah bendahara (120 pencatatan/jam per komplek).
  PERFORM app.check_rate_limit('record_committee_payment:' || v_complex_id::text, 120, INTERVAL '1 hour');

  -- 3. Validasi rumah & anti konflik kepentingan (`SELF_HOUSE`).
  SELECT id, block, number, status, merged_into_house_id
  INTO v_house
  FROM public.houses
  WHERE id = p_house_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CROSS_COMPLEX'
      USING HINT = 'Rumah tidak ditemukan di komplek ini.';
  END IF;
  IF v_house.merged_into_house_id IS NOT NULL THEN
    RAISE EXCEPTION 'HOUSE_MERGED'
      USING HINT = 'Rumah ini sudah digabungkan ke rumah lain.';
  END IF;
  IF app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus dicatat oleh pengurus lain.';
  END IF;

  -- 4. Validasi metode & daftar bulan.
  IF v_method NOT IN ('transfer', 'cash') THEN
    RAISE EXCEPTION 'INVALID_PAYMENT_METHOD'
      USING HINT = 'Pilih metode pembayaran transfer bank atau tunai.';
  END IF;
  v_channel := CASE WHEN v_method = 'cash' THEN 'committee_cash' ELSE 'committee_transfer' END;

  SELECT ARRAY(
    SELECT DISTINCT date_trunc('month', m)::DATE
    FROM unnest(COALESCE(p_billing_months, ARRAY[]::DATE[])) AS m
    WHERE m IS NOT NULL
    ORDER BY 1 ASC
  ) INTO v_months;

  IF COALESCE(array_length(v_months, 1), 0) = 0 THEN
    RAISE EXCEPTION 'NO_MONTH_SELECTED'
      USING HINT = 'Pilih minimal satu bulan tagihan.';
  END IF;
  IF array_length(v_months, 1) > 24 THEN
    RAISE EXCEPTION 'TOO_MANY_MONTHS'
      USING HINT = 'Maksimal 24 bulan dalam satu kali pencatatan.';
  END IF;

  -- 5. Validasi tanggal mutasi (WIB).
  IF v_paid_date > v_today_wib THEN
    RAISE EXCEPTION 'INVALID_DATE'
      USING HINT = 'Tanggal penerimaan dana tidak boleh di masa depan.';
  END IF;

  -- 6. Validasi & pemilihan rekening bank / kas tunai.
  IF v_method = 'transfer' THEN
    IF p_bank_account_id IS NULL THEN
      RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
        USING HINT = 'Pilih rekening bank tujuan transfer.';
    END IF;
    SELECT id, bank_name, is_cash_register, is_active INTO v_acc
    FROM public.bank_accounts
    WHERE id = p_bank_account_id AND complex_id = v_complex_id;
    IF NOT FOUND OR NOT v_acc.is_active OR v_acc.is_cash_register THEN
      RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
        USING HINT = 'Rekening tujuan tidak valid, tidak aktif, atau merupakan akun kas tunai.';
    END IF;
  ELSE
    IF p_bank_account_id IS NOT NULL THEN
      SELECT id, bank_name, is_cash_register, is_active INTO v_acc
      FROM public.bank_accounts
      WHERE id = p_bank_account_id AND complex_id = v_complex_id;
      IF NOT FOUND OR NOT v_acc.is_active OR NOT v_acc.is_cash_register THEN
        RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
          USING HINT = 'Akun kas tunai tidak valid atau sudah tidak aktif.';
      END IF;
    ELSE
      SELECT id, bank_name, is_cash_register, is_active INTO v_acc
      FROM public.bank_accounts
      WHERE complex_id = v_complex_id AND is_active = TRUE
      ORDER BY is_cash_register DESC, created_at ASC
      LIMIT 1;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'INVALID_BANK_ACCOUNT'
          USING HINT = 'Rekening/kas komplek tidak ditemukan.';
      END IF;
    END IF;
  END IF;

  -- Pagar anti dobel hitung Saldo Awal (`DATE_BEFORE_OPENING_BALANCE`).
  SELECT ob.balance_date INTO v_opening_date
  FROM public.opening_balances ob
  WHERE ob.complex_id = v_complex_id AND ob.bank_account_id = v_acc.id
  LIMIT 1;
  IF v_opening_date IS NOT NULL AND v_paid_date < v_opening_date THEN
    RAISE EXCEPTION 'DATE_BEFORE_OPENING_BALANCE'
      USING HINT = 'Tanggal mutasi lebih awal dari tanggal Saldo Awal rekening ini. Jika dananya sudah masuk di Saldo Awal, tandai sebagai Lunas Pra-Aplikasi agar saldo tidak terhitung ganda.';
  END IF;

  -- Pagar bulan tutup buku (`BOOK_CLOSED`).
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = v_complex_id
      AND date_trunc('month', pr.period_month)::DATE = date_trunc('month', v_paid_date)::DATE
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka dan tuliskan tanggal transfer asli di catatan.';
  END IF;

  -- 7. Validasi bukti & referensi transfer (`KP-1` + `AB-07`).
  IF v_method = 'transfer' AND v_clean_proof IS NULL
     AND (v_clean_ref IS NULL OR length(v_clean_ref) < 3) THEN
    RAISE EXCEPTION 'PROOF_OR_REF_REQUIRED'
      USING HINT = 'Lampirkan foto bukti transfer dari warga atau isi nomor referensi mutasi bank.';
  END IF;

  IF v_clean_proof IS NOT NULL THEN
    IF v_clean_proof ~* '^[a-z][a-z0-9+.-]*://'
       OR v_clean_proof LIKE '/%'
       OR v_clean_proof LIKE '%\\%'
       OR position('..' in v_clean_proof) > 0
       OR length(v_clean_proof) > 300 THEN
      RAISE EXCEPTION 'INVALID_PROOF_URL'
        USING HINT = 'Path bukti transfer tidak valid.';
    END IF;

    IF split_part(v_clean_proof, '/', 1) <> v_complex_id::text
       OR split_part(v_clean_proof, '/', 2) <> p_house_id::text
       OR length(split_part(v_clean_proof, '/', 3)) = 0 THEN
      RAISE EXCEPTION 'INVALID_PROOF_PATH'
        USING HINT = 'Path bukti transfer harus berada di folder komplek dan rumah tujuan.';
    END IF;

    IF to_regclass('storage.objects') IS NOT NULL THEN
      SELECT o.id, o.owner_id::text AS owner_id, o.metadata
      INTO v_storage_obj
      FROM storage.objects o
      WHERE o.bucket_id = 'payment-proofs'
        AND o.name = v_clean_proof
      LIMIT 1;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'PROOF_NOT_FOUND'
          USING HINT = 'File bukti transfer belum ditemukan di penyimpanan server.';
      END IF;

      IF v_storage_obj.owner_id IS NOT NULL
         AND v_sub IS NOT NULL
         AND v_storage_obj.owner_id <> v_sub THEN
        RAISE EXCEPTION 'PROOF_OWNER_MISMATCH'
          USING HINT = 'File bukti transfer harus diunggah dari akun pengurus yang sedang mencatat.';
      END IF;

      v_etag := nullif(btrim(COALESCE(v_storage_obj.metadata->>'eTag', ''), '"'), '');
      v_size := CASE WHEN COALESCE(v_storage_obj.metadata->>'size', '') ~ '^[0-9]+$'
                     THEN (v_storage_obj.metadata->>'size')::BIGINT END;
    END IF;
  END IF;

  -- 8. Cek bentrok bukti transfer warga `pending` (`0112`).
  PERFORM 1 FROM public.payments
  WHERE complex_id = v_complex_id AND house_id = p_house_id AND status = 'pending'
  FOR UPDATE;

  IF EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.complex_id = v_complex_id
      AND p.house_id = p_house_id
      AND p.status = 'pending'
      AND p.billing_months && v_months
      AND EXISTS (
        SELECT 1 FROM unnest(p.billing_months) AS pm
        WHERE NOT (pm = ANY(v_months))
      )
  ) THEN
    RAISE EXCEPTION 'PENDING_TRANSFER_OTHER_MONTHS'
      USING HINT = 'Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti di antrean verifikasi dulu.';
  END IF;

  -- Cek duplikasi bukti & referensi `AB-07` terhadap semua pembayaran aktif
  -- KECUALI kiriman warga `pending` untuk rumah & subset bulan yang sama
  -- (yang akan digantikan otomatis di transaksi ini).
  IF v_etag IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.proof_etag = v_etag
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.complex_id = v_complex_id
        AND p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
  END IF;

  IF v_clean_sha256 IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.complex_id = v_complex_id
      AND p.proof_sha256 = v_clean_sha256
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_PROOF'
      USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
  END IF;

  IF v_clean_dhash ~ '^[0-9a-f]{16}$' AND v_clean_dhash <> '0000000000000000' THEN
    SELECT p.id, h.block, h.number, p.billing_months INTO v_similar
    FROM (
      SELECT id, house_id, billing_months, proof_dhash
      FROM public.payments
      WHERE complex_id = v_complex_id
        AND status IN ('pending', 'approved', 'underpaid')
        AND proof_dhash ~ '^[0-9a-f]{16}$'
        AND NOT (
          house_id = p_house_id
          AND status = 'pending'
          AND billing_months <@ v_months
        )
      ORDER BY created_at DESC
      LIMIT 500
    ) p
    JOIN public.houses h ON h.id = p.house_id
    WHERE app.hex_hamming(p.proof_dhash, v_clean_dhash) <= 6
    LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = format(
          'Foto bukti mirip dengan bukti pembayaran Rumah %s-%s (%s).',
          v_similar.block, v_similar.number,
          COALESCE(to_char(v_similar.billing_months[1], 'MM/YYYY'), '-')
        );
    END IF;
  END IF;

  IF v_ref_norm IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.payments p
    WHERE p.bank_account_id = v_acc.id
      AND p.bank_reference_norm = v_ref_norm
      AND p.status IN ('pending', 'approved', 'underpaid')
      AND NOT (
        p.complex_id = v_complex_id
        AND p.house_id = p_house_id
        AND p.status = 'pending'
        AND p.billing_months <@ v_months
      )
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
      USING HINT = 'Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut.';
  END IF;

  -- 9. Auto-materialisasi tagihan bulan aktif untuk rumah impor yang belum punya `bills`.
  SELECT COALESCE(c.dues_issued_until, v_this_month) INTO v_dues_until
  FROM public.complexes c WHERE c.id = v_complex_id;
  v_dues_until := GREATEST(date_trunc('month', v_dues_until)::DATE, v_this_month);

  SELECT COALESCE(
    (SELECT (cfg.config_value #>> '{}')::DATE FROM public.configurations cfg
     WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'app_start_month'
       AND (cfg.config_value #>> '{}') ~ '^\d{4}-\d{2}-\d{2}$' LIMIT 1),
    (SELECT ((cfg.config_value #>> '{}') || '-01')::DATE FROM public.configurations cfg
     WHERE cfg.complex_id = v_complex_id AND cfg.config_key = 'app_start_month'
       AND (cfg.config_value #>> '{}') ~ '^\d{4}-\d{2}$' LIMIT 1),
    v_this_month
  ) INTO v_start_month;
  v_start_month := date_trunc('month', v_start_month)::DATE;

  IF v_house.status IN ('occupied', 'rented') THEN
    FOREACH v_m IN ARRAY v_months LOOP
      IF v_m >= v_start_month AND v_m <= v_dues_until THEN
        IF NOT EXISTS (
          SELECT 1 FROM public.bills b
          WHERE b.complex_id = v_complex_id
            AND b.house_id = p_house_id
            AND b.billing_month = v_m
        ) THEN
          PERFORM public.issue_house_bills_single_month(p_house_id, v_m);
        END IF;
      END IF;
    END LOOP;
  END IF;

  -- 10. Kunci tagihan & hitung total sisa belum lunas.
  PERFORM 1 FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(v_months)
  FOR UPDATE;

  SELECT
    COALESCE(SUM(GREATEST(amount_idr - paid_amount_idr, 0)) FILTER (WHERE status IN ('unpaid', 'pending_verification')), 0),
    COUNT(*) FILTER (WHERE status = 'paid')
  INTO v_remaining_bill, v_paid_bill_count
  FROM public.bills
  WHERE complex_id = v_complex_id
    AND house_id = p_house_id
    AND billing_month = ANY(v_months);

  IF v_remaining_bill <= 0 THEN
    IF v_paid_bill_count > 0 THEN
      RAISE EXCEPTION 'ALREADY_PAID'
        USING HINT = 'Seluruh tagihan pada bulan yang dipilih sudah lunas.';
    END IF;
    RAISE EXCEPTION 'NO_UNPAID_BILLS'
      USING HINT = 'Tidak ada tagihan belum lunas pada bulan yang dipilih.';
  END IF;

  v_pay_amount := COALESCE(p_amount_idr, v_remaining_bill);
  IF v_pay_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal pembayaran harus lebih dari Rp0.';
  END IF;
  IF v_pay_amount > GREATEST(v_remaining_bill, 100000) * 50 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT'
      USING HINT = 'Nominal pembayaran jauh melebihi batas kewajaran tagihan.';
  END IF;

  SELECT ARRAY(
    SELECT DISTINCT b.billing_month
    FROM public.bills b
    WHERE b.complex_id = v_complex_id
      AND b.house_id = p_house_id
      AND b.billing_month = ANY(v_months)
      AND b.status IN ('unpaid', 'pending_verification')
      AND GREATEST(b.amount_idr - b.paid_amount_idr, 0) > 0
    ORDER BY 1 ASC
  ) INTO v_unpaid_months;
  IF COALESCE(array_length(v_unpaid_months, 1), 0) = 0 THEN
    v_unpaid_months := v_months;
  END IF;

  -- Gantikan bukti warga `pending` yang tercakup sepenuhnya di `v_months`
  -- sebelum insert agar indeks parsial AB-07 bebas dan warga diberi tahu.
  FOR v_superseded IN
    UPDATE public.payments
    SET status = 'rejected',
        rejection_reason = CASE
          WHEN v_method = 'cash' THEN 'Digantikan pembayaran tunai oleh pengurus'
          ELSE 'Digantikan pencatatan transfer oleh pengurus'
        END,
        verified_by = v_user_id,
        verified_at = NOW(),
        revision_limit_reset_at = NOW()
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND status = 'pending'
      AND billing_months && v_months
    RETURNING id, submitted_by, billing_months
  LOOP
    IF v_superseded.submitted_by IS NOT NULL THEN
      INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
      VALUES (
        v_complex_id,
        v_superseded.submitted_by,
        'iuran',
        CASE WHEN v_method = 'cash' THEN 'Iuran dibayar tunai' ELSE 'Iuran sudah dicatat pengurus' END,
        CASE WHEN v_method = 'cash' THEN
          'Pengurus mencatat iuran bulan ' || to_char(v_superseded.billing_months[1], 'MM/YYYY')
            || ' dibayar tunai, jadi bukti transfer Anda untuk bulan itu tidak dipakai. Bila Anda sudah mentransfer, hubungi bendahara.'
        ELSE
          'Pengurus sudah mencatat pembayaran transfer iuran bulan ' || to_char(v_superseded.billing_months[1], 'MM/YYYY')
            || ', jadi kiriman bukti sebelumnya ditutup otomatis.'
        END,
        jsonb_build_object(
          'type', CASE WHEN v_method = 'cash' THEN 'payment_superseded_by_cash' ELSE 'payment_superseded_by_committee' END,
          'payment_id', v_superseded.id,
          'month', v_superseded.billing_months[1]
        )
      );
    END IF;
  END LOOP;

  -- 11. Insert `public.payments` (`unique_code_idr = 0`).
  v_status := CASE WHEN v_pay_amount < v_remaining_bill THEN 'underpaid' ELSE 'approved' END;
  v_receipt := (CASE WHEN v_method = 'cash' THEN 'TUNAI-' ELSE 'TRF-MNL-' END)
    || to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYYMMDDHH24MISS')
    || '-' || upper(substring(gen_random_uuid()::text, 1, 4));
  SELECT COALESCE(full_name, 'Pengurus') INTO v_actor_name FROM public.users WHERE id = v_user_id;
  v_receiver := COALESCE(nullif(left(btrim(COALESCE(p_receiver_label, '')), 120), ''), v_actor_name);

  BEGIN
    INSERT INTO public.payments (
      complex_id, house_id, submitted_by, bank_account_id, billing_months,
      base_amount_idr, unique_code_idr, total_transfer_idr,
      proof_url, proof_sha256, proof_dhash, bank_reference,
      proof_etag, proof_size, bank_reference_norm,
      status, verified_by, verified_at, receipt_number,
      is_cash_payment, payment_channel, recorded_by_committee,
      sender_name, paid_at_date, receiver_label, notes
    ) VALUES (
      v_complex_id, p_house_id, v_user_id, v_acc.id, v_unpaid_months,
      v_pay_amount, 0, v_pay_amount,
      v_clean_proof, v_clean_sha256, v_clean_dhash, v_clean_ref,
      v_etag, v_size, v_ref_norm,
      v_status, v_user_id, NOW(), v_receipt,
      (v_method = 'cash'), v_channel, TRUE,
      v_sender, v_paid_date, v_receiver, v_notes
    )
    RETURNING id INTO v_pay_id;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'payments_bank_reference_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE'
        USING HINT = 'Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut.';
    ELSIF v_constraint = 'payments_proof_etag_active_uidx' THEN
      RAISE EXCEPTION 'DUPLICATE_PROOF'
        USING HINT = 'Foto bukti ini sudah pernah dipakai di pembayaran lain.';
    END IF;
    RAISE;
  END;

  -- 12. Alokasi nominal secara kronologis (`oldest-first`) ke tagihan & simpan rincian.
  v_remaining_alloc := LEAST(v_pay_amount, v_remaining_bill);
  FOR v_bill IN
    SELECT id, amount_idr, paid_amount_idr, status
    FROM public.bills
    WHERE complex_id = v_complex_id
      AND house_id = p_house_id
      AND billing_month = ANY(v_unpaid_months)
      AND status IN ('unpaid', 'pending_verification')
    ORDER BY billing_month ASC, id ASC
    FOR UPDATE
  LOOP
    v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining_alloc);
    IF v_alloc > 0 THEN
      INSERT INTO public.payment_allocations (
        complex_id, payment_id, bill_id, applied_amount_idr, previous_status, previous_paid_amount_idr
      ) VALUES (
        v_complex_id, v_pay_id, v_bill.id, v_alloc,
        CASE WHEN v_bill.status = 'pending_verification' THEN 'unpaid' ELSE v_bill.status END,
        v_bill.paid_amount_idr
      );

      IF v_method = 'cash' THEN
        INSERT INTO public.cash_payment_allocations (complex_id, payment_id, bill_id, amount_idr)
        VALUES (v_complex_id, v_pay_id, v_bill.id, v_alloc)
        ON CONFLICT (payment_id, bill_id) DO NOTHING;
      END IF;

      v_new_paid := v_bill.paid_amount_idr + v_alloc;
      v_new_bill_status := CASE WHEN v_new_paid >= v_bill.amount_idr THEN 'paid' ELSE 'unpaid' END;

      UPDATE public.bills
      SET paid_amount_idr = v_new_paid,
          status = v_new_bill_status
      WHERE id = v_bill.id;

      IF v_new_bill_status = 'paid' THEN
        v_paid_bill_ids := array_append(v_paid_bill_ids, v_bill.id);
      END IF;

      v_remaining_alloc := v_remaining_alloc - v_alloc;
    ELSE
      UPDATE public.bills
      SET status = CASE WHEN status = 'pending_verification' THEN 'unpaid' ELSE status END
      WHERE id = v_bill.id;
    END IF;
  END LOOP;

  -- Tutup otomatis sanggahan data awal `pending` pada tagihan yang baru dilunasi (ML-01+).
  IF to_regclass('public.legacy_bill_disputes') IS NOT NULL
     AND COALESCE(array_length(v_paid_bill_ids, 1), 0) > 0 THEN
    EXECUTE $sql$
      UPDATE public.legacy_bill_disputes
      SET status = 'rejected',
          decided_by = $1,
          decided_at = NOW(),
          decision_note = 'Ditutup otomatis karena tagihan sudah dilunasi'
      WHERE complex_id = $2
        AND bill_id = ANY($3)
        AND status = 'pending'
    $sql$ USING v_user_id, v_complex_id, v_paid_bill_ids;
  END IF;

  -- 13. Kelebihan bayar (`house_credits` + pagar `AB-08`).
  v_surplus := GREATEST(v_pay_amount - v_remaining_bill, 0);
  IF v_surplus > 0 THEN
    IF app.overpayment_needs_second_approval(v_complex_id, v_surplus, v_remaining_bill) THEN
      v_credit_status := 'pending_approval';
      v_credit_approval_id := app.queue_overpayment_credit(
        v_complex_id, v_pay_id, p_house_id, v_surplus, v_user_id, 'with_bill'
      );
    ELSE
      v_credit_status := 'applied';
      INSERT INTO public.house_credits (
        complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
      ) VALUES (
        v_complex_id, p_house_id, v_surplus, v_surplus, v_pay_id,
        (CASE WHEN v_method = 'cash' THEN 'Kelebihan bayar tunai ' ELSE 'Kelebihan transfer ' END) || v_receipt,
        v_user_id
      )
      ON CONFLICT (source_payment_id) DO NOTHING;
    END IF;
  END IF;

  -- 14. Catat 1 baris `public.transactions` pada rekening/kas tujuan.
  SELECT string_agg(to_char(m, 'YYYY-MM'), ', ' ORDER BY m)
  INTO v_months_label
  FROM unnest(v_unpaid_months) AS m;

  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    v_complex_id,
    v_acc.id,
    'income',
    CASE WHEN v_method = 'cash' THEN 'Iuran Tunai' ELSE 'Iuran warga' END,
    v_pay_amount,
    v_paid_date,
    format(
      '%s Rumah %s-%s (%s)%s%s%s · %s',
      CASE WHEN v_method = 'cash' THEN 'Pembayaran tunai' ELSE 'Transfer warga (dicatat pengurus)' END,
      v_house.block, v_house.number, v_months_label,
      CASE
        WHEN v_method = 'cash' THEN ' · penerima: ' || v_receiver
        WHEN v_sender IS NOT NULL THEN ' · pengirim: ' || v_sender
        ELSE ''
      END,
      CASE WHEN v_notes IS NOT NULL THEN ' · ' || v_notes ELSE '' END,
      CASE
        WHEN v_credit_status = 'pending_approval' THEN
          format(' (kelebihan %s menunggu persetujuan pengurus lain)', app.rupiah(v_surplus))
        WHEN v_credit_status = 'applied' THEN
          format(' (kelebihan %s jadi saldo rumah)', app.rupiah(v_surplus))
        ELSE ''
      END,
      v_receipt
    ),
    v_user_id
  );

  -- 15. Audit log.
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id,
    v_user_id,
    v_receiver,
    'payments',
    CASE WHEN v_method = 'cash' THEN 'Catat bayar tunai' ELSE 'Catat transfer warga' END,
    'payments',
    v_pay_id,
    jsonb_build_object(
      'house_id', p_house_id,
      'house_label', v_house.block || '-' || v_house.number,
      'billing_months', v_unpaid_months,
      'payment_channel', v_channel,
      'bank_account_id', v_acc.id,
      'amount_idr', v_pay_amount,
      'surplus_idr', v_surplus,
      'credit_status', v_credit_status,
      'paid_at_date', v_paid_date,
      'sender_name', v_sender,
      'receiver', v_receiver,
      'bank_reference', v_clean_ref,
      'notes', v_notes,
      'receipt_number', v_receipt
    )
  );

  -- 16. Notifikasi ke akun warga aktif penghuni rumah (jika sudah terdaftar, KP-2).
  FOR v_member IN
    SELECT DISTINCT hm.user_id
    FROM public.house_members hm
    WHERE hm.complex_id = v_complex_id
      AND hm.house_id = p_house_id
      AND hm.is_active = TRUE
      AND hm.user_id IS NOT NULL
      AND hm.user_id <> v_user_id
  LOOP
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      v_complex_id,
      v_member.user_id,
      'iuran',
      'Pembayaran iuran dicatat',
      format(
        'Pembayaran iuran Rumah %s-%s (%s) sebesar %s (%s) telah dicatat oleh %s. Kuitansi: %s.',
        v_house.block, v_house.number, v_months_label, app.rupiah(v_pay_amount),
        CASE WHEN v_method = 'cash' THEN 'Tunai' ELSE 'Transfer Bank' END,
        v_actor_name, v_receipt
      ),
      jsonb_build_object(
        'type', 'committee_payment_recorded',
        'payment_id', v_pay_id,
        'house_id', p_house_id,
        'payment_channel', v_channel,
        'receipt_number', v_receipt
      )
    );
  END LOOP;

  -- 17. Simpan hasil idempotensi.
  v_result := jsonb_build_object(
    'payment_id', v_pay_id,
    'status', v_status,
    'payment_channel', v_channel,
    'receipt_number', v_receipt,
    'amount_idr', v_pay_amount,
    'allocated_idr', v_pay_amount - v_surplus,
    'surplus_idr', v_surplus,
    'credit_status', v_credit_status,
    'credit_approval_id', v_credit_approval_id,
    'bank_account_id', v_acc.id,
    'paid_at_date', v_paid_date,
    'billing_months', to_jsonb(v_unpaid_months)
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    v_op_id, v_complex_id, v_user_id, 'record_committee_payment', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.record_committee_payment(
  UUID, DATE[], TEXT, UUID, BIGINT, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_committee_payment(
  UUID, DATE[], TEXT, UUID, BIGINT, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID
) TO authenticated;

-- Pertahankan `record_cash_payment(...)` sebagai wrapper kompatibel mundur.
CREATE OR REPLACE FUNCTION public.record_cash_payment(
  p_house_id UUID,
  p_month DATE,
  p_amount_idr BIGINT DEFAULT NULL,
  p_paid_at_date DATE DEFAULT NULL,
  p_receiver_label TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_today_wib DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_existing JSONB;
  v_res JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat mencatat bayar tunai.';
  END IF;
  IF app.is_own_house(p_house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus dicatat pengurus lain.';
  END IF;
  IF p_paid_at_date IS NOT NULL AND p_paid_at_date > v_today_wib THEN
    RAISE EXCEPTION 'INVALID_DATE: Tanggal terima bayar tunai tidak boleh di masa depan.';
  END IF;

  -- Cek idempotensi lama bila ada transaksi sebelum migrasi 0126.
  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'record_cash_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND AND (v_existing ? 'payment_id') THEN
      RETURN (v_existing->>'payment_id')::UUID;
    END IF;
  END IF;

  v_res := public.record_committee_payment(
    p_house_id => p_house_id,
    p_billing_months => ARRAY[date_trunc('month', p_month)::DATE],
    p_payment_method => 'cash',
    p_bank_account_id => NULL,
    p_amount_idr => p_amount_idr,
    p_paid_at_date => p_paid_at_date,
    p_proof_url => NULL,
    p_proof_sha256 => NULL,
    p_proof_dhash => NULL,
    p_bank_reference => NULL,
    p_sender_name => NULL,
    p_receiver_label => p_receiver_label,
    p_notes => p_notes,
    p_client_operation_id => p_client_operation_id
  );
  RETURN (v_res->>'payment_id')::UUID;
END;
$$;

REVOKE ALL ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_cash_payment(UUID, DATE, BIGINT, DATE, TEXT, TEXT, UUID) TO authenticated;

-- =============================================================================
-- 5. CI-04: Pembatalan pencatatan (`reverse_committee_payment`), AB-26, & ringkasan
-- =============================================================================

ALTER TABLE app.finance_approvals DROP CONSTRAINT IF EXISTS finance_approvals_kind_check;
ALTER TABLE app.finance_approvals ADD CONSTRAINT finance_approvals_kind_check
  CHECK (kind IN (
    'merge_houses', 'house_vacant', 'fee_rate', 'ad_hoc_fee',
    'overpayment_credit', 'revision_reset', 'owner_registration',
    'announcement', 'reverse_committee_payment'
  ));

-- Eksekutor internal pembalikan pencatatan pembayaran oleh pengurus.
CREATE OR REPLACE FUNCTION app.exec_reverse_committee_payment(
  p_complex_id UUID,
  p_payment_id UUID,
  p_reason TEXT,
  p_actor_user_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_pay RECORD;
  v_credit RECORD;
  v_alloc RECORD;
  v_member RECORD;
  v_orig_tx_date DATE;
  v_actor_name TEXT;
BEGIN
  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = p_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF NOT (
    v_pay.recorded_by_committee
    OR v_pay.is_cash_payment
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TUNAI-%'
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TRF-MNL-%'
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE_PAYMENT'
      USING HINT = 'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.';
  END IF;
  IF v_pay.status = 'reversed' THEN
    RAISE EXCEPTION 'ALREADY_REVERSED'
      USING HINT = 'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.';
  END IF;
  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'INVALID_STATE'
      USING HINT = 'Status pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Tolak jika bulan transaksi asli atau bulan berjalan sudah tutup buku.
  v_orig_tx_date := COALESCE(v_pay.paid_at_date, (v_pay.created_at AT TIME ZONE 'Asia/Jakarta')::DATE);
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = p_complex_id
      AND date_trunc('month', pr.period_month)::DATE IN (
        date_trunc('month', v_orig_tx_date)::DATE,
        date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE)::DATE
      )
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan transaksi sudah ditutup sehingga pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Batalkan usulan `overpayment_credit` yang masih `pending` untuk pembayaran ini
  -- agar pengurus kedua tidak bisa menyetujui kredit dari pembayaran yang dibatalkan.
  UPDATE app.finance_approvals
  SET status = 'rejected',
      decided_by = p_actor_user_id,
      decided_at = NOW()
  WHERE complex_id = p_complex_id
    AND kind = 'overpayment_credit'
    AND target_key = p_payment_id::text
    AND status = 'pending';

  -- Pastikan saldo kredit yang dihasilkan pembayaran ini belum terpakai.
  SELECT * INTO v_credit
  FROM public.house_credits
  WHERE source_payment_id = p_payment_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_credit.remaining_idr < v_credit.amount_idr THEN
      RAISE EXCEPTION 'CREDIT_ALREADY_USED'
        USING HINT = 'Sebagian saldo kredit dari pembayaran ini sudah terpakai tagihan lain sehingga tidak dapat dibatalkan otomatis.';
    END IF;
    UPDATE public.house_credits
    SET remaining_idr = 0,
        note = left(note || ' [Dibatalkan: ' || p_reason || ']', 300)
    WHERE id = v_credit.id;
  END IF;

  -- Kembalikan `bills.paid_amount_idr` & `bills.status` sesuai tabel alokasi.
  IF EXISTS (SELECT 1 FROM public.payment_allocations WHERE payment_id = p_payment_id) THEN
    FOR v_alloc IN
      SELECT bill_id, applied_amount_idr AS amount_idr
      FROM public.payment_allocations
      WHERE payment_id = p_payment_id
    LOOP
      UPDATE public.bills
      SET paid_amount_idr = GREATEST(paid_amount_idr - v_alloc.amount_idr, 0),
          status = CASE
            WHEN GREATEST(paid_amount_idr - v_alloc.amount_idr, 0) >= amount_idr THEN 'paid'
            ELSE 'unpaid'
          END
      WHERE id = v_alloc.bill_id;
    END LOOP;
  ELSE
    FOR v_alloc IN
      SELECT bill_id, amount_idr
      FROM public.cash_payment_allocations
      WHERE payment_id = p_payment_id
    LOOP
      UPDATE public.bills
      SET paid_amount_idr = GREATEST(paid_amount_idr - v_alloc.amount_idr, 0),
          status = CASE
            WHEN GREATEST(paid_amount_idr - v_alloc.amount_idr, 0) >= amount_idr THEN 'paid'
            ELSE 'unpaid'
          END
      WHERE id = v_alloc.bill_id;
    END LOOP;
  END IF;

  -- Tandai `reversed` (otomatis membebaskan indeks parsial bukti/referensi AB-07).
  UPDATE public.payments
  SET status = 'reversed',
      reversed_at = NOW(),
      reversed_by = p_actor_user_id,
      reversal_reason = p_reason
  WHERE id = p_payment_id;

  -- Buat transaksi pembalikan pada rekening/kas yang sama.
  INSERT INTO public.transactions (
    complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by
  ) VALUES (
    p_complex_id,
    v_pay.bank_account_id,
    'expense',
    CASE WHEN v_pay.is_cash_payment THEN 'Pembatalan Iuran Tunai' ELSE 'Pembatalan Iuran Transfer' END,
    v_pay.total_transfer_idr,
    (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE,
    format(
      'Pembatalan %s %s: %s',
      CASE WHEN v_pay.is_cash_payment THEN 'bayar tunai' ELSE 'transfer warga' END,
      COALESCE(v_pay.receipt_number, p_payment_id::text),
      p_reason
    ),
    p_actor_user_id
  );

  SELECT COALESCE(full_name, 'Pengurus') INTO v_actor_name
  FROM public.users WHERE id = p_actor_user_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    p_complex_id,
    p_actor_user_id,
    v_actor_name,
    'payments',
    CASE WHEN v_pay.is_cash_payment THEN 'Batalkan pencatatan bayar tunai' ELSE 'Batalkan pencatatan pembayaran' END,
    'payments',
    p_payment_id,
    jsonb_build_object(
      'status', v_pay.status,
      'payment_channel', v_pay.payment_channel,
      'amount_idr', v_pay.total_transfer_idr,
      'receipt_number', v_pay.receipt_number
    ),
    jsonb_build_object('status', 'reversed', 'reason', p_reason)
  );

  -- Kirim notifikasi koreksi ke akun warga aktif rumah terkait (jika terdaftar).
  FOR v_member IN
    SELECT DISTINCT hm.user_id
    FROM public.house_members hm
    WHERE hm.complex_id = p_complex_id
      AND hm.house_id = v_pay.house_id
      AND hm.is_active = TRUE
      AND hm.user_id IS NOT NULL
      AND hm.user_id <> p_actor_user_id
  LOOP
    INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
    VALUES (
      p_complex_id,
      v_member.user_id,
      'iuran',
      'Pencatatan pembayaran dibatalkan',
      format(
        'Pencatatan pembayaran %s (%s) dibatalkan pengurus. Alasan: %s.',
        COALESCE(v_pay.receipt_number, '-'),
        app.rupiah(v_pay.total_transfer_idr),
        p_reason
      ),
      jsonb_build_object(
        'type', 'committee_payment_reversed',
        'payment_id', p_payment_id,
        'reason', p_reason
      )
    );
  END LOOP;

  RETURN jsonb_build_object(
    'success', TRUE,
    'pending_approval', FALSE,
    'payment_id', p_payment_id,
    'status', 'reversed',
    'reversed_amount_idr', v_pay.total_transfer_idr
  );
END;
$$;

REVOKE ALL ON FUNCTION app.exec_reverse_committee_payment(UUID, UUID, TEXT, UUID) FROM PUBLIC, anon, authenticated;

-- RPC publik pembatalan pencatatan pengurus (tunai & transfer WA).
CREATE OR REPLACE FUNCTION public.reverse_committee_payment(
  p_payment_id UUID,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_reason TEXT := nullif(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_existing JSONB;
  v_pay RECORD;
  v_house RECORD;
  v_credit RECORD;
  v_orig_tx_date DATE;
  v_approval_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ROLE'
      USING HINT = 'Hanya pengurus komplek yang dapat membatalkan pencatatan pembayaran.';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Isi alasan pembatalan minimal 3 huruf.';
  END IF;

  IF p_client_operation_id IS NOT NULL THEN
    SELECT result_payload INTO v_existing
    FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id
      AND user_id = v_user_id
      AND operation_type = 'reverse_committee_payment'
      AND client_operation_id = p_client_operation_id;
    IF FOUND THEN
      RETURN v_existing;
    END IF;
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = v_complex_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAYMENT_NOT_FOUND';
  END IF;
  IF app.is_own_house(v_pay.house_id) THEN
    RAISE EXCEPTION 'SELF_HOUSE'
      USING HINT = 'Pembayaran untuk rumah Anda sendiri harus diurus pengurus lain.';
  END IF;
  IF NOT (
    v_pay.recorded_by_committee
    OR v_pay.is_cash_payment
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TUNAI-%'
    OR COALESCE(v_pay.receipt_number, '') LIKE 'TRF-MNL-%'
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE_PAYMENT'
      USING HINT = 'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.';
  END IF;
  IF v_pay.status = 'reversed' THEN
    RAISE EXCEPTION 'ALREADY_REVERSED'
      USING HINT = 'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.';
  END IF;
  IF v_pay.status NOT IN ('approved', 'underpaid') THEN
    RAISE EXCEPTION 'INVALID_STATE'
      USING HINT = 'Status pembayaran tidak dapat dibatalkan.';
  END IF;

  -- Cek tutup buku & saldo kredit terpakai lebih awal sebelum membuat antrean AB-26.
  v_orig_tx_date := COALESCE(v_pay.paid_at_date, (v_pay.created_at AT TIME ZONE 'Asia/Jakarta')::DATE);
  IF EXISTS (
    SELECT 1 FROM public.published_reports pr
    WHERE pr.complex_id = v_complex_id
      AND date_trunc('month', pr.period_month)::DATE IN (
        date_trunc('month', v_orig_tx_date)::DATE,
        date_trunc('month', (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE)::DATE
      )
  ) THEN
    RAISE EXCEPTION 'BOOK_CLOSED'
      USING HINT = 'Buku kas bulan transaksi sudah ditutup sehingga pembayaran tidak dapat dibatalkan.';
  END IF;

  SELECT * INTO v_credit FROM public.house_credits WHERE source_payment_id = p_payment_id;
  IF FOUND AND v_credit.remaining_idr < v_credit.amount_idr THEN
    RAISE EXCEPTION 'CREDIT_ALREADY_USED'
      USING HINT = 'Sebagian saldo kredit dari pembayaran ini sudah terpakai tagihan lain sehingga tidak dapat dibatalkan otomatis.';
  END IF;

  IF NOW() <= v_pay.created_at + INTERVAL '24 hours' THEN
    v_result := app.exec_reverse_committee_payment(v_complex_id, p_payment_id, v_reason, v_user_id);
  ELSE
    -- Lewat 24 jam: wajib persetujuan pengurus inti kedua (`KP-4` / `AB-26`).
    IF app.executive_committee_count(v_complex_id) <= 1 THEN
      RAISE EXCEPTION 'SECOND_OFFICER_REQUIRED'
        USING HINT = 'Pembatalan lewat 24 jam butuh pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu.';
    END IF;

    SELECT block, number INTO v_house FROM public.houses WHERE id = v_pay.house_id;

    v_approval_id := app.queue_finance_approval(
      v_complex_id,
      'reverse_committee_payment',
      p_payment_id::text,
      jsonb_build_object(
        'payment_id', p_payment_id,
        'house_id', v_pay.house_id,
        'amount_idr', v_pay.total_transfer_idr,
        'receipt_number', v_pay.receipt_number,
        'reason', v_reason
      ),
      format(
        'Batalkan pencatatan pembayaran %s Rumah %s-%s (%s). Alasan: %s',
        COALESCE(v_pay.receipt_number, '-'),
        COALESCE(v_house.block, '?'), COALESCE(v_house.number, '?'),
        app.rupiah(v_pay.total_transfer_idr),
        v_reason
      )
    );

    v_result := jsonb_build_object(
      'success', TRUE,
      'pending_approval', TRUE,
      'approval_id', v_approval_id,
      'payment_id', p_payment_id,
      'status', v_pay.status,
      'reversed_amount_idr', 0
    );
  END IF;

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  ) VALUES (
    v_op_id, v_complex_id, v_user_id, 'reverse_committee_payment', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.reverse_committee_payment(UUID, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reverse_committee_payment(UUID, TEXT, UUID) TO authenticated;

-- Pertahankan `reverse_cash_payment(...)` sebagai wrapper kompatibel mundur.
CREATE OR REPLACE FUNCTION public.reverse_cash_payment(
  p_payment_id UUID,
  p_reason TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_pay RECORD;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat membatalkan pencatatan tunai.';
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id AND complex_id = v_complex_id;
  IF FOUND THEN
    IF app.is_own_house(v_pay.house_id) THEN
      RAISE EXCEPTION 'SELF_HOUSE'
        USING HINT = 'Pembayaran untuk rumah Anda sendiri harus diurus pengurus lain.';
    END IF;
    IF NOT (v_pay.is_cash_payment OR COALESCE(v_pay.receipt_number, '') LIKE 'TUNAI-%') THEN
      RAISE EXCEPTION 'NOT_CASH_PAYMENT: Hanya pencatatan bayar tunai yang dapat dibatalkan lewat menu ini.';
    END IF;
    IF v_pay.status IN ('approved', 'underpaid')
       AND NOW() > v_pay.created_at + INTERVAL '24 hours'
       AND app.executive_committee_count(v_complex_id) <= 1 THEN
      RAISE EXCEPTION 'REVERSAL_WINDOW_EXPIRED: Pembatalan pencatatan tunai hanya diperbolehkan dalam 24 jam setelah dicatat.';
    END IF;
  END IF;

  RETURN public.reverse_committee_payment(p_payment_id, p_reason, p_client_operation_id);
END;
$$;

REVOKE ALL ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reverse_cash_payment(UUID, TEXT, UUID) TO authenticated;

-- Perbarui `list_finance_approvals()` agar `can_decide` juga mematuhi `SELF_HOUSE`.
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
             (fa.kind IN ('house_vacant', 'overpayment_credit', 'reverse_committee_payment')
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

-- Perbarui `decide_finance_approval()` agar menangani `'reverse_committee_payment'`
-- serta memeriksa `SELF_HOUSE` pada penyetuju.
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
  IF v_req.kind = 'reverse_committee_payment' AND app.is_own_house((v_p->>'house_id')::uuid) THEN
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

-- Perbarui ringkasan mingguan otomatis agar mencakup pencatatan transfer warga
-- & pembatalan pencatatan pembayaran oleh pengurus.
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
-- 6. Registrasi versi migrasi
-- =============================================================================

INSERT INTO public.schema_migrations (version, description)
VALUES ('0126', 'CI-01..CI-05: pencatatan pembayaran iuran oleh pengurus (transfer WA & tunai), pembatalan 24j/AB-26, storage RLS & kuota pengurus, auto-tagihan impor')
ON CONFLICT (version) DO NOTHING;
