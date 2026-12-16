-- Migration 0078: Pergantian pengurus (serah terima jabatan) versi 2.
--
-- Sumber: docs/usecase/Pergantian_pengurus.md (PP-01 .. PP-15, keputusan K1..K5).
--
-- Sebelumnya serah terima hanya berita acara: penerus berupa teks bebas,
-- jabatan/rekening/akses tidak ikut pindah, dan ketua tidak bisa diganti.
-- Mulai 0078:
--   1. Satu serah terima = satu jabatan, ke warga terdaftar di komplek yang
--      sama, dan penerus harus menerima dulu (7 hari).
--   2. Jabatan pemegang uang: tiap rekening/kas yang dipegang pengurus lama
--      dicatat per baris (committee_handover_accounts). Pengurus lama mencatat
--      transfer + bukti, penerus mengonfirmasi saldo diterima. Selisih kecil
--      (<= configurations.handover_variance_tolerance_idr, bawaan Rp10.000)
--      dicatat otomatis sebagai biaya bank (K5); di atasnya wajib dijelaskan.
--   3. Selesai = satu transaksi: masa jabatan lama berakhir, masa jabatan
--      baru dibuka melanjutkan sisa periode (K1), jabatan pemeriksa kas
--      penerus diakhiri bila menerima jabatan pengelola (K2), rekening lama
--      dinonaktifkan untuk pembayaran baru, kas tunai pindah pemegang,
--      usulan pemberhentian ditutup, audit log, notifikasi, dan pengumuman
--      otomatis ke warga (K4).
--   4. HANDOVER_IN_PROGRESS kini per (orang, jabatan), bukan per komplek.
--   5. Ketua bisa diserahkan lewat serah terima (link undangan tetap menolak
--      ketua), dan ketua terakhir tidak bisa mundur (LAST_KETUA).
--   6. Serah terima paksa (K3) belum termasuk; kolom is_forced disiapkan.
--
-- RPC lama initiate_committee_handover tetap ada untuk aplikasi versi lama
-- (USANG); complete_committee_handover tetap bertipe VOID supaya klien lama
-- tidak rusak.
--
-- Tabel `handovers` (0001) tidak dipakai lagi; dibiarkan dan ditandai usang.

-- =============================================================================
-- 1. Kolom baru committee_handovers + backfill (PP-01)
-- =============================================================================

ALTER TABLE public.committee_handovers
  ADD COLUMN IF NOT EXISTS role_code TEXT,
  ADD COLUMN IF NOT EXISTS status TEXT,
  ADD COLUMN IF NOT EXISTS initiated_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS term_end_date DATE,
  ADD COLUMN IF NOT EXISTS note TEXT,
  ADD COLUMN IF NOT EXISTS report_snapshot JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS responded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS response_reason TEXT,
  ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS cancel_reason TEXT,
  ADD COLUMN IF NOT EXISTS completed_by UUID REFERENCES public.users(id),
  ADD COLUMN IF NOT EXISTS is_forced BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS announcement_id UUID REFERENCES public.announcements(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

UPDATE public.committee_handovers
SET role_code = CASE
      WHEN lower(position_label) LIKE 'ketua%' THEN 'ketua'
      WHEN lower(position_label) LIKE 'bendahara%' THEN 'bendahara'
      WHEN lower(position_label) LIKE 'koordinator%' THEN 'koordinator_keamanan'
      WHEN lower(position_label) LIKE 'sekretaris%' THEN 'sekretaris'
      WHEN lower(position_label) LIKE 'pemeriksa%' THEN 'pemeriksa_kas'
      ELSE NULL
    END
WHERE role_code IS NULL;

UPDATE public.committee_handovers
SET status = CASE WHEN completed_at IS NULL THEN 'menunggu_penerus' ELSE 'selesai' END
WHERE status IS NULL;

UPDATE public.committee_handovers SET initiated_by = from_user_id WHERE initiated_by IS NULL;
UPDATE public.committee_handovers SET expires_at = created_at + INTERVAL '7 days' WHERE expires_at IS NULL;

ALTER TABLE public.committee_handovers
  ALTER COLUMN status SET DEFAULT 'menunggu_penerus',
  ALTER COLUMN status SET NOT NULL,
  ALTER COLUMN expires_at SET DEFAULT NOW() + INTERVAL '7 days';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'committee_handovers_status_check'
  ) THEN
    ALTER TABLE public.committee_handovers
      ADD CONSTRAINT committee_handovers_status_check CHECK (status IN (
        'menunggu_penerus', 'ditolak', 'diterima', 'menunggu_saldo',
        'menunggu_konfirmasi_saldo', 'menunggu_penjelasan', 'siap_selesai',
        'selesai', 'selesai_paksa', 'dibatalkan', 'kedaluwarsa'
      ));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'committee_handovers_role_code_check'
  ) THEN
    ALTER TABLE public.committee_handovers
      ADD CONSTRAINT committee_handovers_role_code_check CHECK (
        role_code IS NULL
        OR role_code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas')
      );
  END IF;
END $$;

COMMENT ON COLUMN public.committee_handovers.status IS
  'menunggu_penerus -> (ditolak | kedaluwarsa | dibatalkan) atau diterima -> menunggu_saldo -> menunggu_konfirmasi_saldo -> menunggu_penjelasan -> siap_selesai -> selesai. incoming_confirmed/completed_at tetap diisi untuk klien lama.';
COMMENT ON COLUMN public.committee_handovers.to_officer_name IS
  'Nama penerus saat serah terima dibuat. Sejak 0078 diisi dari users.full_name penerus.';
COMMENT ON TABLE public.handovers IS
  'USANG sejak 0045/0078: tidak dipakai aplikasi. Pakai committee_handovers.';

-- Satu serah terima aktif per (komplek, orang, jabatan) (PP-03).
CREATE UNIQUE INDEX IF NOT EXISTS committee_handovers_one_active_idx
  ON public.committee_handovers (complex_id, from_user_id, role_code)
  WHERE status IN (
    'menunggu_penerus', 'diterima', 'menunggu_saldo',
    'menunggu_konfirmasi_saldo', 'menunggu_penjelasan', 'siap_selesai'
  );
CREATE INDEX IF NOT EXISTS committee_handovers_to_user_idx
  ON public.committee_handovers (to_user_id, status);
CREATE INDEX IF NOT EXISTS committee_handovers_complex_updated_idx
  ON public.committee_handovers (complex_id, updated_at DESC);

-- =============================================================================
-- 2. Tabel anak: satu baris per rekening/kas yang diserahkan (PP-02)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.committee_handover_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  handover_id UUID NOT NULL REFERENCES public.committee_handovers(id) ON DELETE CASCADE,
  from_account_id UUID NOT NULL REFERENCES public.bank_accounts(id),
  is_cash BOOLEAN NOT NULL DEFAULT FALSE,
  account_label TEXT NOT NULL,
  app_balance_idr BIGINT NOT NULL DEFAULT 0,
  to_account_id UUID REFERENCES public.bank_accounts(id),
  transferred_idr BIGINT CHECK (transferred_idr IS NULL OR transferred_idr >= 0),
  proof_path TEXT,
  recorded_by UUID REFERENCES public.users(id),
  recorded_at TIMESTAMPTZ,
  received_idr BIGINT CHECK (received_idr IS NULL OR received_idr >= 0),
  confirmed_by UUID REFERENCES public.users(id),
  confirmed_at TIMESTAMPTZ,
  variance_idr BIGINT,
  needs_explanation BOOLEAN NOT NULL DEFAULT FALSE,
  variance_note TEXT,
  explained_at TIMESTAMPTZ,
  account_transfer_id UUID REFERENCES public.account_transfers(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (handover_id, from_account_id)
);

CREATE INDEX IF NOT EXISTS committee_handover_accounts_handover_idx
  ON public.committee_handover_accounts (handover_id);

-- =============================================================================
-- 3. RLS: pengurus komplek + penerus boleh membaca barisnya (PP-04)
-- =============================================================================

ALTER TABLE public.committee_handover_accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rls_committee_handovers_read ON public.committee_handovers;
CREATE POLICY rls_committee_handovers_read ON public.committee_handovers
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR to_user_id = (SELECT public.current_app_user_id())
  )
);

DROP POLICY IF EXISTS rls_committee_handover_accounts_read ON public.committee_handover_accounts;
CREATE POLICY rls_committee_handover_accounts_read ON public.committee_handover_accounts
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.committee_handovers h
      WHERE h.id = handover_id
        AND h.to_user_id = (SELECT public.current_app_user_id())
    )
  )
);

REVOKE ALL ON public.committee_handover_accounts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.committee_handover_accounts TO authenticated;
GRANT ALL ON public.committee_handover_accounts TO service_role;

-- updated_at untuk delta sync (pola 0066).
DROP TRIGGER IF EXISTS trg_committee_handovers_updated_at ON public.committee_handovers;
CREATE TRIGGER trg_committee_handovers_updated_at
  BEFORE UPDATE ON public.committee_handovers
  FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at();
DROP TRIGGER IF EXISTS trg_committee_handover_accounts_updated_at ON public.committee_handover_accounts;
CREATE TRIGGER trg_committee_handover_accounts_updated_at
  BEFORE UPDATE ON public.committee_handover_accounts
  FOR EACH ROW EXECUTE FUNCTION app.trg_set_updated_at();

-- Realtime: aplikasi penerus & pengurus langsung melihat perubahan status.
DO $$
DECLARE
  v_table TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND puballtables) THEN
    FOREACH v_table IN ARRAY ARRAY['committee_handovers', 'committee_handover_accounts'] LOOP
      IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = v_table
      ) THEN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
      END IF;
    END LOOP;
  END IF;
END $$;

-- =============================================================================
-- 4. Helper (PP-05)
-- =============================================================================

CREATE OR REPLACE FUNCTION app.handover_active_statuses()
RETURNS TEXT[]
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT ARRAY[
    'menunggu_penerus', 'diterima', 'menunggu_saldo',
    'menunggu_konfirmasi_saldo', 'menunggu_penjelasan', 'siap_selesai'
  ];
$$;

-- Jabatan pengelola tetap (untuk aturan konflik pemeriksa kas, K2).
CREATE OR REPLACE FUNCTION app.handover_role_is_executive(p_role_code TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT p_role_code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris');
$$;

CREATE OR REPLACE FUNCTION app.committee_role_label(p_complex_id UUID, p_role_code TEXT)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (SELECT cr.display_name FROM public.committee_roles cr
     WHERE cr.complex_id = p_complex_id AND cr.code = p_role_code),
    CASE p_role_code
      WHEN 'ketua' THEN 'Ketua'
      WHEN 'bendahara' THEN 'Bendahara'
      WHEN 'koordinator_keamanan' THEN 'Koordinator Keamanan'
      WHEN 'sekretaris' THEN 'Sekretaris'
      WHEN 'pemeriksa_kas' THEN 'Pemeriksa Kas'
      ELSE 'Pengurus'
    END
  );
$$;

-- Masa jabatan aktif seseorang untuk satu jabatan.
CREATE OR REPLACE FUNCTION app.active_term_id(p_complex_id UUID, p_user_id UUID, p_role_code TEXT)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT ct.id
  FROM public.committee_terms ct
  JOIN public.committee_roles cr ON cr.id = ct.role_id
  WHERE ct.complex_id = p_complex_id
    AND ct.user_id = p_user_id
    AND cr.code = p_role_code
    AND ct.is_active = TRUE
    AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
  ORDER BY ct.start_date DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION app.user_role_codes(p_complex_id UUID, p_user_id UUID)
RETURNS TEXT[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(array_agg(DISTINCT cr.code ORDER BY cr.code), ARRAY[]::TEXT[])
  FROM public.committee_terms ct
  JOIN public.committee_roles cr ON cr.id = ct.role_id
  WHERE ct.complex_id = p_complex_id
    AND ct.user_id = p_user_id
    AND ct.is_active = TRUE
    AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);
$$;

-- Akhiri SATU jabatan seseorang (app.end_committee_terms mengakhiri semua).
CREATE OR REPLACE FUNCTION app.end_committee_term(p_complex_id UUID, p_user_id UUID, p_role_code TEXT)
RETURNS INTEGER
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  UPDATE public.committee_terms ct
  SET is_active = FALSE,
      end_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
  FROM public.committee_roles cr
  WHERE cr.id = ct.role_id
    AND ct.complex_id = p_complex_id
    AND ct.user_id = p_user_id
    AND cr.code = p_role_code
    AND ct.is_active = TRUE;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION app.handover_variance_tolerance(p_complex_id UUID)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((
    SELECT CASE
      WHEN jsonb_typeof(c.config_value) = 'number' THEN (c.config_value #>> '{}')::numeric::bigint
      WHEN jsonb_typeof(c.config_value) = 'string' AND (c.config_value #>> '{}') ~ '^[0-9]+$'
        THEN (c.config_value #>> '{}')::bigint
      ELSE NULL
    END
    FROM public.configurations c
    WHERE c.complex_id = p_complex_id AND c.config_key = 'handover_variance_tolerance_idr'
  ), 10000);
$$;

-- Saldo aplikasi satu rekening (rumus sama dengan get_account_balances 0050).
CREATE OR REPLACE FUNCTION app.bank_account_balance(p_account_id UUID)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((SELECT ob.amount_idr FROM public.opening_balances ob WHERE ob.bank_account_id = ba.id), 0)
    + COALESCE((
        SELECT SUM(CASE WHEN t.tx_type = 'expense' THEN -t.amount_idr ELSE t.amount_idr END)
        FROM public.transactions t
        WHERE t.complex_id = ba.complex_id
          AND t.bank_account_id = ba.id
          AND (t.requires_second_approval = FALSE OR t.second_approved_by IS NOT NULL)
      ), 0)
  FROM public.bank_accounts ba
  WHERE ba.id = p_account_id;
$$;

CREATE OR REPLACE FUNCTION app.bank_account_label(p_account_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT CASE
    WHEN ba.is_cash_register THEN 'Kas tunai'
    ELSE ba.bank_name || ' •••• ' || right(ba.account_number_masked, 4)
  END
  FROM public.bank_accounts ba
  WHERE ba.id = p_account_id;
$$;

-- Rekening/kas aktif yang ikut diserahkan bersama satu jabatan.
-- Aturan: rekening milik pengurus lama ikut jabatan yang namanya cocok dengan
-- holder_role_label. Rekening yang labelnya tidak cocok dengan jabatan aktif
-- mana pun ikut "jabatan uang" utamanya: bendahara, lalu ketua, lalu jabatan
-- pertama yang ia pegang. Dengan begitu tidak ada rekening yang tertinggal.
CREATE OR REPLACE FUNCTION app.handover_owned_accounts(p_complex_id UUID, p_user_id UUID, p_role_code TEXT)
RETURNS SETOF UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_roles TEXT[] := app.user_role_codes(p_complex_id, p_user_id);
  v_money_role TEXT;
BEGIN
  v_money_role := CASE
    WHEN 'bendahara' = ANY(v_roles) THEN 'bendahara'
    WHEN 'ketua' = ANY(v_roles) THEN 'ketua'
    WHEN cardinality(v_roles) > 0 THEN v_roles[1]
    ELSE p_role_code
  END;

  RETURN QUERY
  SELECT ba.id
  FROM public.bank_accounts ba
  WHERE ba.complex_id = p_complex_id
    AND ba.holder_user_id = p_user_id
    AND ba.is_active = TRUE
    AND (
      app.handover_label_role(p_complex_id, ba.holder_role_label) = p_role_code
      OR (
        (app.handover_label_role(p_complex_id, ba.holder_role_label) IS NULL
         OR NOT (app.handover_label_role(p_complex_id, ba.holder_role_label) = ANY(v_roles)))
        AND v_money_role = p_role_code
      )
    )
  ORDER BY ba.is_cash_register, ba.created_at;
END;
$$;

CREATE OR REPLACE FUNCTION app.handover_label_role(p_complex_id UUID, p_label TEXT)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (SELECT cr.code FROM public.committee_roles cr
     WHERE cr.complex_id = p_complex_id
       AND lower(btrim(cr.display_name)) = lower(btrim(COALESCE(p_label, '')))
     LIMIT 1),
    CASE lower(replace(btrim(COALESCE(p_label, '')), '_', ' '))
      WHEN 'ketua' THEN 'ketua'
      WHEN 'bendahara' THEN 'bendahara'
      WHEN 'koordinator keamanan' THEN 'koordinator_keamanan'
      WHEN 'koordinator' THEN 'koordinator_keamanan'
      WHEN 'sekretaris' THEN 'sekretaris'
      WHEN 'pemeriksa kas' THEN 'pemeriksa_kas'
      ELSE NULL
    END
  );
$$;

-- Warga yang sah menjadi penerus (tanpa melihat jabatan yang diserahkan).
CREATE OR REPLACE FUNCTION app.handover_successor_eligible(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = p_user_id
      AND u.complex_id = p_complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND u.primary_role = 'warga'
      AND (
        EXISTS (
          SELECT 1 FROM public.house_members hm
          WHERE hm.user_id = u.id AND hm.complex_id = p_complex_id AND hm.is_active = TRUE
        )
        OR EXISTS (
          SELECT 1 FROM public.registration_requests rr
          WHERE rr.user_id = u.id AND rr.complex_id = p_complex_id AND rr.status = 'pending'
        )
        OR cardinality(app.user_role_codes(p_complex_id, u.id)) > 0
      )
  );
$$;

-- Laporan serah terima (§3.7).
CREATE OR REPLACE FUNCTION app.handover_report_snapshot(p_complex_id UUID, p_user_id UUID, p_role_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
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
    'last_reconciliation_at', (
      SELECT max(r.created_at) FROM public.reconciliations r
      WHERE r.complex_id = p_complex_id AND r.bank_account_id = ANY(v_accounts)
    ),
    'snapshot_date', v_today
  );
END;
$$;

-- Tandai kedaluwarsa (7 hari) dan batalkan otomatis bila penerus tidak sah
-- lagi (keluar komplek / akun nonaktif) sebelum ada saldo yang berpindah.
CREATE OR REPLACE FUNCTION app.expire_committee_handovers(p_complex_id UUID)
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  UPDATE public.committee_handovers
  SET status = 'kedaluwarsa'
  WHERE complex_id = p_complex_id
    AND status = 'menunggu_penerus'
    AND to_user_id IS NOT NULL
    AND expires_at < NOW();

  UPDATE public.committee_handovers h
  SET status = 'dibatalkan',
      cancel_reason = 'Penerus tidak lagi terdaftar di komplek ini.'
  WHERE h.complex_id = p_complex_id
    AND h.to_user_id IS NOT NULL
    AND h.status = ANY(app.handover_active_statuses())
    AND NOT app.handover_successor_eligible(p_complex_id, h.to_user_id)
    AND NOT EXISTS (
      SELECT 1 FROM public.committee_handover_accounts l
      WHERE l.handover_id = h.id AND l.account_transfer_id IS NOT NULL
    );
END;
$$;

-- Samakan daftar rekening serah terima dengan rekening yang kini dipegang.
CREATE OR REPLACE FUNCTION app.sync_handover_accounts(p_handover_id UUID)
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_h public.committee_handovers%ROWTYPE;
BEGIN
  SELECT * INTO v_h FROM public.committee_handovers WHERE id = p_handover_id;
  IF NOT FOUND OR v_h.role_code IS NULL THEN
    RETURN;
  END IF;

  INSERT INTO public.committee_handover_accounts (
    complex_id, handover_id, from_account_id, is_cash, account_label, app_balance_idr
  )
  SELECT v_h.complex_id, v_h.id, ba.id, ba.is_cash_register,
         app.bank_account_label(ba.id), COALESCE(app.bank_account_balance(ba.id), 0)
  FROM public.bank_accounts ba
  WHERE ba.id IN (SELECT app.handover_owned_accounts(v_h.complex_id, v_h.from_user_id, v_h.role_code))
  ON CONFLICT (handover_id, from_account_id) DO NOTHING;

  -- Saldo terbaru untuk baris yang belum dikonfirmasi.
  UPDATE public.committee_handover_accounts l
  SET app_balance_idr = COALESCE(app.bank_account_balance(l.from_account_id), 0)
  WHERE l.handover_id = v_h.id AND l.confirmed_at IS NULL;
END;
$$;

-- Hitung ulang status dari baris rekening (hanya untuk status saldo).
CREATE OR REPLACE FUNCTION app.refresh_handover_status(p_handover_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_h public.committee_handovers%ROWTYPE;
  v_status TEXT;
BEGIN
  SELECT * INTO v_h FROM public.committee_handovers WHERE id = p_handover_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  IF v_h.status NOT IN ('diterima', 'menunggu_saldo', 'menunggu_konfirmasi_saldo', 'menunggu_penjelasan', 'siap_selesai') THEN
    RETURN v_h.status;
  END IF;

  -- Baris bersaldo 0 dilewati otomatis.
  UPDATE public.committee_handover_accounts
  SET received_idr = 0, variance_idr = 0, needs_explanation = FALSE,
      confirmed_at = NOW(), confirmed_by = NULL
  WHERE handover_id = v_h.id AND confirmed_at IS NULL AND recorded_at IS NULL
    AND app_balance_idr = 0;

  v_status := CASE
    WHEN EXISTS (
      SELECT 1 FROM public.committee_handover_accounts l
      WHERE l.handover_id = v_h.id AND NOT l.is_cash
    ) AND NOT EXISTS (
      SELECT 1 FROM public.bank_accounts ba
      WHERE ba.complex_id = v_h.complex_id AND ba.holder_user_id = v_h.to_user_id
        AND ba.is_active = TRUE AND ba.is_cash_register = FALSE
    ) THEN 'menunggu_saldo'
    WHEN EXISTS (
      SELECT 1 FROM public.committee_handover_accounts l
      WHERE l.handover_id = v_h.id AND l.confirmed_at IS NULL AND l.recorded_at IS NULL
    ) THEN 'menunggu_saldo'
    WHEN EXISTS (
      SELECT 1 FROM public.committee_handover_accounts l
      WHERE l.handover_id = v_h.id AND l.confirmed_at IS NULL
    ) THEN 'menunggu_konfirmasi_saldo'
    WHEN EXISTS (
      SELECT 1 FROM public.committee_handover_accounts l
      WHERE l.handover_id = v_h.id AND l.needs_explanation AND l.variance_note IS NULL
    ) THEN 'menunggu_penjelasan'
    ELSE 'siap_selesai'
  END;

  IF v_status IS DISTINCT FROM v_h.status THEN
    UPDATE public.committee_handovers SET status = v_status WHERE id = v_h.id;
  END IF;
  RETURN v_status;
END;
$$;

-- Rp dengan titik ribuan, tidak bergantung locale server.
CREATE OR REPLACE FUNCTION app.format_idr(p_amount BIGINT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE WHEN p_amount < 0 THEN '-' ELSE '' END ||
    regexp_replace(reverse(regexp_replace(reverse(abs(COALESCE(p_amount, 0))::text), '(\d{3})(?=\d)', '\1.', 'g')), '^\.', '');
$$;

CREATE OR REPLACE FUNCTION app.notify_user(
  p_complex_id UUID,
  p_user_id UUID,
  p_title TEXT,
  p_body TEXT,
  p_payload JSONB
)
RETURNS VOID
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  SELECT p_complex_id, p_user_id, 'umum', p_title, p_body, p_payload
  WHERE p_user_id IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION app.user_display_name(p_user_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((SELECT full_name FROM public.users WHERE id = p_user_id), 'Pengurus');
$$;

-- Perpindahan jabatan atomik (PP-10). Dipanggil dari complete_committee_handover
-- dan dari langkah penerus yang otomatis menyelesaikan serah terima.
CREATE OR REPLACE FUNCTION app.complete_committee_handover_impl(p_handover_id UUID, p_actor UUID)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_h public.committee_handovers%ROWTYPE;
  v_status TEXT;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_role_id UUID;
  v_role_label TEXT;
  v_from_name TEXT;
  v_to_name TEXT;
  v_tol BIGINT;
  v_line RECORD;
  v_to_account UUID;
  v_ended_auditor BOOLEAN := FALSE;
  v_total_app BIGINT := 0;
  v_total_received BIGINT := 0;
  v_total_variance BIGINT := 0;
  v_lines JSONB := '[]'::jsonb;
  v_body TEXT;
  v_ann_id UUID;
BEGIN
  SELECT * INTO v_h FROM public.committee_handovers WHERE id = p_handover_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.status IN ('selesai', 'selesai_paksa') THEN
    RETURN jsonb_build_object('handover_id', v_h.id, 'status', v_h.status, 'already', TRUE);
  END IF;

  v_status := app.refresh_handover_status(v_h.id);
  IF v_status = 'menunggu_penerus' THEN
    RAISE EXCEPTION 'NOT_ACCEPTED' USING HINT = 'Penerus belum menerima jabatan ini.';
  ELSIF v_status IN ('menunggu_saldo', 'menunggu_konfirmasi_saldo') THEN
    RAISE EXCEPTION 'BALANCE_NOT_SETTLED' USING HINT = 'Saldo rekening belum dipindahkan dan dikonfirmasi penerus.';
  ELSIF v_status = 'menunggu_penjelasan' THEN
    RAISE EXCEPTION 'VARIANCE_UNEXPLAINED' USING HINT = 'Ada selisih saldo yang belum dijelaskan pengurus lama.';
  ELSIF v_status NOT IN ('siap_selesai', 'diterima') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Serah terima ini sudah tidak berjalan.';
  END IF;

  IF NOT app.handover_successor_eligible(v_h.complex_id, v_h.to_user_id) THEN
    RAISE EXCEPTION 'INVALID_SUCCESSOR' USING HINT = 'Penerus tidak lagi terdaftar di komplek ini.';
  END IF;
  IF app.active_term_id(v_h.complex_id, v_h.to_user_id, v_h.role_code) IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_HOLDS_ROLE' USING HINT = 'Penerus sudah memegang jabatan ini.';
  END IF;
  IF v_h.role_code = 'pemeriksa_kas' AND EXISTS (
    SELECT 1 FROM unnest(app.user_role_codes(v_h.complex_id, v_h.to_user_id)) r
    WHERE app.handover_role_is_executive(r)
  ) THEN
    RAISE EXCEPTION 'AUDITOR_CONFLICT' USING HINT = 'Pengurus pengelola tidak boleh merangkap pemeriksa kas.';
  END IF;

  v_role_label := app.committee_role_label(v_h.complex_id, v_h.role_code);
  v_from_name := app.user_display_name(v_h.from_user_id);
  v_to_name := app.user_display_name(v_h.to_user_id);
  v_tol := app.handover_variance_tolerance(v_h.complex_id);

  -- 1. Jabatan: akhiri yang lama, buka yang baru melanjutkan sisa periode (K1).
  PERFORM app.end_committee_term(v_h.complex_id, v_h.from_user_id, v_h.role_code);
  IF app.handover_role_is_executive(v_h.role_code)
     AND app.active_term_id(v_h.complex_id, v_h.to_user_id, 'pemeriksa_kas') IS NOT NULL THEN
    PERFORM app.end_committee_term(v_h.complex_id, v_h.to_user_id, 'pemeriksa_kas');
    v_ended_auditor := TRUE;
  END IF;

  SELECT id INTO v_role_id FROM public.committee_roles
  WHERE complex_id = v_h.complex_id AND code = v_h.role_code;
  IF v_role_id IS NULL THEN
    INSERT INTO public.committee_roles (complex_id, code, display_name)
    VALUES (v_h.complex_id, v_h.role_code, v_role_label)
    RETURNING id INTO v_role_id;
  END IF;

  INSERT INTO public.committee_terms (complex_id, user_id, role_id, start_date, end_date, is_active)
  VALUES (
    v_h.complex_id, v_h.to_user_id, v_role_id, v_today,
    CASE WHEN v_h.term_end_date IS NOT NULL AND v_h.term_end_date >= v_today THEN v_h.term_end_date END,
    TRUE
  );

  -- 2. Rekening & kas.
  FOR v_line IN
    SELECT * FROM public.committee_handover_accounts
    WHERE handover_id = v_h.id
    ORDER BY is_cash, created_at
  LOOP
    v_total_app := v_total_app + COALESCE(v_line.app_balance_idr, 0);
    v_total_received := v_total_received + COALESCE(v_line.received_idr, 0);
    v_total_variance := v_total_variance + COALESCE(v_line.variance_idr, 0);

    IF COALESCE(v_line.variance_idr, 0) > 0 THEN
      -- Uang kurang: catat sebagai pengeluaran di rekening/kas lama.
      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES (
        v_h.complex_id, v_line.from_account_id, 'expense',
        CASE WHEN v_line.variance_idr <= v_tol THEN 'Biaya Bank' ELSE 'Selisih Serah Terima' END,
        v_line.variance_idr, v_today,
        left('Selisih serah terima ' || v_role_label || ': ' || COALESCE(v_line.variance_note, 'biaya bank'), 300),
        COALESCE(p_actor, v_h.to_user_id)
      );
    ELSIF COALESCE(v_line.variance_idr, 0) < 0 THEN
      -- Uang lebih: catat sebagai pemasukan di rekening/kas penerus.
      v_to_account := CASE WHEN v_line.is_cash THEN v_line.from_account_id ELSE COALESCE(v_line.to_account_id, v_line.from_account_id) END;
      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES (
        v_h.complex_id, v_to_account, 'income', 'Selisih Serah Terima',
        -v_line.variance_idr, v_today,
        left('Selisih lebih serah terima ' || v_role_label || ': ' || COALESCE(v_line.variance_note, '-'), 300),
        COALESCE(p_actor, v_h.to_user_id)
      );
    END IF;

    IF v_line.is_cash THEN
      UPDATE public.bank_accounts
      SET holder_user_id = v_h.to_user_id, holder_name = v_to_name, holder_role_label = v_role_label
      WHERE id = v_line.from_account_id;
    ELSE
      UPDATE public.bank_accounts SET is_active = FALSE WHERE id = v_line.from_account_id;
    END IF;

    v_lines := v_lines || jsonb_build_object(
      'label', v_line.account_label,
      'is_cash', v_line.is_cash,
      'app_balance_idr', v_line.app_balance_idr,
      'received_idr', COALESCE(v_line.received_idr, 0),
      'variance_idr', COALESCE(v_line.variance_idr, 0),
      'variance_note', v_line.variance_note
    );
  END LOOP;

  -- 3. Usulan pemberhentian untuk pengurus lama ditutup bila ia tak lagi pengurus.
  IF cardinality(app.user_role_codes(v_h.complex_id, v_h.from_user_id)) = 0 THEN
    UPDATE public.committee_removal_requests
    SET status = 'cancelled', decided_by = COALESCE(p_actor, v_h.to_user_id), decided_at = NOW(), updated_at = NOW()
    WHERE complex_id = v_h.complex_id AND target_user_id = v_h.from_user_id AND status = 'pending';
  END IF;

  -- 4. Pengumuman otomatis ke warga (K4).
  v_body := v_role_label || ' berganti: ' || v_from_name || ' → ' || v_to_name || '.';
  IF jsonb_array_length(v_lines) > 0 THEN
    v_body := v_body || E'\n' || 'Saldo menurut aplikasi Rp' || app.format_idr(v_total_app) ||
      ', diterima penerus Rp' || app.format_idr(v_total_received) ||
      CASE WHEN v_total_variance = 0 THEN ', tanpa selisih.'
        ELSE ', selisih Rp' || app.format_idr(abs(v_total_variance)) ||
          CASE WHEN v_total_variance > 0 THEN ' (kurang).' ELSE ' (lebih).' END
      END;
    v_body := v_body || E'\n' || 'Mulai sekarang bayar iuran ke rekening yang tampil di aplikasi.';
  END IF;

  INSERT INTO public.announcements (complex_id, title, body, is_important, published_by)
  VALUES (
    v_h.complex_id, left(v_role_label || ' berganti', 160), left(v_body, 2000),
    jsonb_array_length(v_lines) > 0, COALESCE(p_actor, v_h.to_user_id)
  )
  RETURNING id INTO v_ann_id;

  -- 5. Tutup serah terima.
  UPDATE public.committee_handovers
  SET status = 'selesai',
      incoming_confirmed = TRUE,
      completed_at = NOW(),
      completed_by = p_actor,
      announcement_id = v_ann_id,
      verified_balance_idr = v_total_app,
      variance_note = CASE WHEN v_total_variance = 0 THEN variance_note
                           ELSE 'Selisih Rp' || v_total_variance::text END,
      report_snapshot = COALESCE(report_snapshot, '{}'::jsonb) || jsonb_build_object(
        'final', jsonb_build_object(
          'completed_at', NOW(),
          'lines', v_lines,
          'total_app_balance_idr', v_total_app,
          'total_received_idr', v_total_received,
          'total_variance_idr', v_total_variance,
          'ended_auditor_term', v_ended_auditor
        )
      )
  WHERE id = v_h.id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value
  ) VALUES (
    v_h.complex_id, p_actor, app.user_display_name(p_actor), 'pengurus',
    'Serah terima ' || v_role_label || ' selesai', 'committee_handovers', v_h.id,
    jsonb_build_object('holder', v_from_name),
    jsonb_build_object('holder', v_to_name, 'total_variance_idr', v_total_variance, 'ended_auditor_term', v_ended_auditor)
  );

  PERFORM app.notify_committee(
    v_h.complex_id, ARRAY[v_h.to_user_id],
    v_role_label || ' berganti',
    v_from_name || ' sudah menyerahkan jabatan ' || v_role_label || ' ke ' || v_to_name || '.',
    jsonb_build_object('type', 'committee_handover_completed', 'handover_id', v_h.id)
  );
  PERFORM app.notify_user(
    v_h.complex_id, v_h.to_user_id,
    'Anda kini ' || v_role_label,
    'Serah terima dari ' || v_from_name || ' selesai. Menu pengurus sudah aktif di aplikasi Anda.',
    jsonb_build_object('type', 'committee_handover_completed', 'handover_id', v_h.id)
  );
  IF cardinality(app.user_role_codes(v_h.complex_id, v_h.from_user_id)) = 0 THEN
    PERFORM app.notify_user(
      v_h.complex_id, v_h.from_user_id,
      'Serah terima selesai',
      'Jabatan ' || v_role_label || ' sudah dipegang ' || v_to_name || '. Terima kasih atas pengabdian Anda.',
      jsonb_build_object('type', 'committee_handover_completed', 'handover_id', v_h.id)
    );
  END IF;

  RETURN jsonb_build_object(
    'handover_id', v_h.id,
    'status', 'selesai',
    'announcement_id', v_ann_id,
    'ended_auditor_term', v_ended_auditor
  );
END;
$$;

REVOKE ALL ON FUNCTION app.handover_active_statuses() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_role_is_executive(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.committee_role_label(UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.active_term_id(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.user_role_codes(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.end_committee_term(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_variance_tolerance(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.bank_account_balance(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.bank_account_label(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_owned_accounts(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_label_role(UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_successor_eligible(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.handover_report_snapshot(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.expire_committee_handovers(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.sync_handover_accounts(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.refresh_handover_status(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.format_idr(BIGINT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.notify_user(UUID, UUID, TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.user_display_name(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.complete_committee_handover_impl(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.complete_committee_handover_impl(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION app.end_committee_term(UUID, UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION app.expire_committee_handovers(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION app.handover_report_snapshot(UUID, UUID, TEXT) TO service_role;

-- =============================================================================
-- 5. RPC
-- =============================================================================

-- PP-06: calon penerus untuk jabatan yang saya pegang.
CREATE OR REPLACE FUNCTION public.list_handover_candidates(p_role_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF p_role_code IS NULL OR app.active_term_id(v_complex_id, v_user_id, p_role_code) IS NULL THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Anda tidak memegang jabatan ini.';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(c ORDER BY c ->> 'full_name')
    FROM (
      SELECT jsonb_build_object(
        'user_id', u.id,
        'full_name', u.full_name,
        'house_label', (
          SELECT h.block || '-' || h.number
          FROM public.house_members hm JOIN public.houses h ON h.id = hm.house_id
          WHERE hm.user_id = u.id AND hm.complex_id = v_complex_id AND hm.is_active = TRUE
          ORDER BY hm.created_at LIMIT 1
        ),
        'positions', to_jsonb(app.user_role_codes(v_complex_id, u.id)),
        'auditor_conflict', (
          p_role_code = 'pemeriksa_kas' AND EXISTS (
            SELECT 1 FROM unnest(app.user_role_codes(v_complex_id, u.id)) r
            WHERE app.handover_role_is_executive(r)
          )
        ),
        'will_end_auditor', (
          app.handover_role_is_executive(p_role_code)
          AND 'pemeriksa_kas' = ANY(app.user_role_codes(v_complex_id, u.id))
        )
      ) AS c
      FROM public.users u
      WHERE u.complex_id = v_complex_id
        AND u.id <> v_user_id
        AND app.handover_successor_eligible(v_complex_id, u.id)
        AND app.active_term_id(v_complex_id, u.id, p_role_code) IS NULL
      LIMIT 500
    ) s
  ), '[]'::jsonb);
END;
$$;

-- PP-07: mulai serah terima satu jabatan ke warga terdaftar.
CREATE OR REPLACE FUNCTION public.initiate_committee_handover_v2(
  p_role_code TEXT,
  p_to_user_id UUID,
  p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_term_id UUID;
  v_term_end DATE;
  v_role_label TEXT;
  v_from_name TEXT;
  v_to_name TEXT;
  v_note TEXT := NULLIF(left(btrim(COALESCE(p_note, '')), 300), '');
  v_id UUID;
  v_expires TIMESTAMPTZ;
  v_has_money BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF p_role_code IS NULL
     OR p_role_code NOT IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas') THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Jabatan tidak dikenal.';
  END IF;
  v_term_id := app.active_term_id(v_complex_id, v_user_id, p_role_code);
  IF v_term_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING HINT = 'Anda tidak memegang jabatan ini.';
  END IF;

  PERFORM app.expire_committee_handovers(v_complex_id);

  IF p_to_user_id IS NULL OR p_to_user_id = v_user_id
     OR NOT app.handover_successor_eligible(v_complex_id, p_to_user_id) THEN
    RAISE EXCEPTION 'INVALID_SUCCESSOR'
      USING HINT = 'Pilih warga terdaftar di komplek ini, bukan diri sendiri atau satpam.';
  END IF;
  IF app.active_term_id(v_complex_id, p_to_user_id, p_role_code) IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_HOLDS_ROLE' USING HINT = 'Warga ini sudah memegang jabatan yang sama.';
  END IF;
  IF p_role_code = 'pemeriksa_kas' AND EXISTS (
    SELECT 1 FROM unnest(app.user_role_codes(v_complex_id, p_to_user_id)) r
    WHERE app.handover_role_is_executive(r)
  ) THEN
    RAISE EXCEPTION 'AUDITOR_CONFLICT'
      USING HINT = 'Pengurus pengelola tidak boleh menerima jabatan pemeriksa kas.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.committee_handovers
    WHERE complex_id = v_complex_id AND from_user_id = v_user_id AND role_code = p_role_code
      AND status = ANY(app.handover_active_statuses())
  ) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS'
      USING HINT = 'Serah terima jabatan ini masih berjalan. Selesaikan atau batalkan dulu.';
  END IF;

  SELECT end_date INTO v_term_end FROM public.committee_terms WHERE id = v_term_id;
  v_role_label := app.committee_role_label(v_complex_id, p_role_code);
  v_from_name := app.user_display_name(v_user_id);
  v_to_name := app.user_display_name(p_to_user_id);

  INSERT INTO public.committee_handovers (
    complex_id, from_user_id, to_user_id, to_officer_name, position_label,
    verified_balance_idr, role_code, status, initiated_by, term_end_date, note,
    report_snapshot, expires_at
  ) VALUES (
    v_complex_id, v_user_id, p_to_user_id, left(v_to_name, 60), left(v_role_label, 60),
    0, p_role_code, 'menunggu_penerus', v_user_id, v_term_end, v_note,
    app.handover_report_snapshot(v_complex_id, v_user_id, p_role_code),
    NOW() + INTERVAL '7 days'
  )
  RETURNING id, expires_at INTO v_id, v_expires;

  PERFORM app.sync_handover_accounts(v_id);

  UPDATE public.committee_handovers
  SET verified_balance_idr = COALESCE((
    SELECT SUM(app_balance_idr) FROM public.committee_handover_accounts WHERE handover_id = v_id
  ), 0)
  WHERE id = v_id;

  v_has_money := EXISTS (SELECT 1 FROM public.committee_handover_accounts WHERE handover_id = v_id);

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value, reason
  ) VALUES (
    v_complex_id, v_user_id, v_from_name, 'pengurus',
    'Mulai serah terima ' || v_role_label || ' ke ' || v_to_name,
    'committee_handovers', v_id,
    jsonb_build_object('role_code', p_role_code, 'to_user_id', p_to_user_id),
    v_note
  );

  PERFORM app.notify_user(
    v_complex_id, p_to_user_id,
    'Tawaran jabatan ' || v_role_label,
    v_from_name || ' ingin menyerahkan jabatan ' || v_role_label || ' kepada Anda. Buka aplikasi untuk menerima atau menolak dalam 7 hari.',
    jsonb_build_object('type', 'committee_handover_offer', 'handover_id', v_id)
  );

  RETURN jsonb_build_object(
    'handover_id', v_id,
    'status', 'menunggu_penerus',
    'expires_at', v_expires,
    'has_money', v_has_money
  );
END;
$$;

-- PP-08: penerus menerima atau menolak.
CREATE OR REPLACE FUNCTION public.respond_committee_handover(
  p_handover_id UUID,
  p_accept BOOLEAN,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_reason TEXT := NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_role_label TEXT;
  v_to_name TEXT;
  v_status TEXT;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;

  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Tawaran jabatan tidak ditemukan.';
  END IF;
  IF v_h.to_user_id IS DISTINCT FROM v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Tawaran ini bukan untuk Anda.';
  END IF;
  IF v_h.status = 'kedaluwarsa' OR (v_h.status = 'menunggu_penerus' AND v_h.expires_at < NOW()) THEN
    RAISE EXCEPTION 'HANDOVER_EXPIRED' USING HINT = 'Tawaran sudah lewat 7 hari. Minta pengurus mengirim ulang.';
  END IF;
  IF v_h.status <> 'menunggu_penerus' THEN
    RAISE EXCEPTION 'NOT_PENDING' USING HINT = 'Tawaran ini sudah dijawab atau dibatalkan.';
  END IF;

  v_role_label := app.committee_role_label(v_complex_id, v_h.role_code);
  v_to_name := app.user_display_name(v_user_id);

  IF NOT COALESCE(p_accept, FALSE) THEN
    UPDATE public.committee_handovers
    SET status = 'ditolak', responded_at = NOW(), response_reason = v_reason
    WHERE id = v_h.id;

    INSERT INTO public.audit_logs (
      complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
    ) VALUES (
      v_complex_id, v_user_id, v_to_name, 'pengurus',
      'Tolak jabatan ' || v_role_label, 'committee_handovers', v_h.id, v_reason
    );
    PERFORM app.notify_user(
      v_complex_id, v_h.from_user_id,
      'Tawaran ' || v_role_label || ' ditolak',
      v_to_name || ' menolak jabatan ' || v_role_label ||
        COALESCE(': ' || v_reason, '.') || ' Anda bisa memilih penerus lain.',
      jsonb_build_object('type', 'committee_handover_rejected', 'handover_id', v_h.id)
    );
    RETURN jsonb_build_object('handover_id', v_h.id, 'status', 'ditolak');
  END IF;

  IF app.active_term_id(v_complex_id, v_user_id, v_h.role_code) IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_HOLDS_ROLE' USING HINT = 'Anda sudah memegang jabatan ini.';
  END IF;
  IF v_h.role_code = 'pemeriksa_kas' AND EXISTS (
    SELECT 1 FROM unnest(app.user_role_codes(v_complex_id, v_user_id)) r
    WHERE app.handover_role_is_executive(r)
  ) THEN
    RAISE EXCEPTION 'AUDITOR_CONFLICT' USING HINT = 'Pengurus pengelola tidak boleh menerima jabatan pemeriksa kas.';
  END IF;

  UPDATE public.committee_handovers
  SET status = 'diterima', responded_at = NOW(), response_reason = v_reason
  WHERE id = v_h.id;

  PERFORM app.sync_handover_accounts(v_h.id);
  v_status := app.refresh_handover_status(v_h.id);

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id
  ) VALUES (
    v_complex_id, v_user_id, v_to_name, 'pengurus',
    'Terima jabatan ' || v_role_label, 'committee_handovers', v_h.id
  );

  IF v_status = 'siap_selesai' THEN
    -- Jabatan tanpa uang (atau semua saldo Rp0): persetujuan penerus sudah
    -- memenuhi syarat "bukan yang menyerahkan", jadi langsung selesai.
    v_result := app.complete_committee_handover_impl(v_h.id, v_user_id);
    RETURN v_result;
  END IF;

  PERFORM app.notify_user(
    v_complex_id, v_h.from_user_id,
    v_to_name || ' menerima jabatan ' || v_role_label,
    'Langkah berikutnya: pindahkan saldo rekening ke rekening penerus dan unggah buktinya.',
    jsonb_build_object('type', 'committee_handover_accepted', 'handover_id', v_h.id)
  );
  RETURN jsonb_build_object('handover_id', v_h.id, 'status', v_status);
END;
$$;

-- Penerus mendaftarkan rekening barunya (sebelum menjadi pengurus).
CREATE OR REPLACE FUNCTION public.add_handover_successor_account(
  p_handover_id UUID,
  p_bank_name TEXT,
  p_account_number TEXT,
  p_holder_name TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_account TEXT := regexp_replace(COALESCE(p_account_number, ''), '[^0-9]', '', 'g');
  v_id UUID;
  v_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.to_user_id IS DISTINCT FROM v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya penerus yang bisa menambah rekening di sini.';
  END IF;
  IF v_h.status NOT IN ('diterima', 'menunggu_saldo', 'menunggu_konfirmasi_saldo', 'menunggu_penjelasan', 'siap_selesai') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Terima jabatan dulu sebelum menambah rekening.';
  END IF;
  IF length(btrim(COALESCE(p_bank_name, ''))) < 2 OR length(btrim(COALESCE(p_holder_name, ''))) < 3
     OR length(v_account) NOT BETWEEN 6 AND 20 THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT'
      USING HINT = 'Periksa rekening: nama bank, nama pemilik, dan nomor 6 sampai 20 angka.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.bank_accounts
    WHERE complex_id = v_complex_id AND is_active = TRUE AND account_number_masked = v_account
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_ACCOUNT' USING HINT = 'Nomor rekening ini sudah terdaftar.';
  END IF;

  INSERT INTO public.bank_accounts (complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
  VALUES (
    v_complex_id, v_user_id, upper(btrim(p_bank_name)), v_account, btrim(p_holder_name),
    app.committee_role_label(v_complex_id, v_h.role_code)
  )
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (
    v_complex_id, v_user_id, app.user_display_name(v_user_id), 'finance', 'Tambah rekening penerus',
    'bank_accounts', v_id, jsonb_build_object('bank', upper(btrim(p_bank_name)), 'akhiran', right(v_account, 4), 'handover_id', v_h.id)
  );

  v_status := app.refresh_handover_status(v_h.id);
  IF v_status = 'siap_selesai' THEN
    PERFORM app.complete_committee_handover_impl(v_h.id, v_user_id);
    v_status := 'selesai';
  END IF;
  RETURN jsonb_build_object('bank_account_id', v_id, 'status', v_status);
END;
$$;

-- PP-09a: pengurus lama mencatat transfer saldo (atau hitung fisik kas tunai).
CREATE OR REPLACE FUNCTION public.record_handover_balance_transfer(
  p_handover_id UUID,
  p_from_account_id UUID,
  p_to_account_id UUID,
  p_amount_idr BIGINT,
  p_proof_path TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_line public.committee_handover_accounts%ROWTYPE;
  v_proof TEXT := btrim(COALESCE(p_proof_path, ''));
  v_balance BIGINT;
  v_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.from_user_id <> v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang menyerahkan yang mencatat transfer saldo.';
  END IF;
  IF v_h.status NOT IN ('menunggu_saldo', 'menunggu_konfirmasi_saldo') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Langkah saldo belum dibuka atau sudah lewat.';
  END IF;

  SELECT * INTO v_line FROM public.committee_handover_accounts
  WHERE handover_id = v_h.id AND from_account_id = p_from_account_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening ini tidak termasuk serah terima.';
  END IF;
  IF v_line.confirmed_at IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_CONFIRMED' USING HINT = 'Saldo rekening ini sudah dikonfirmasi penerus.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Nominal tidak boleh kosong atau minus.';
  END IF;
  v_balance := COALESCE(app.bank_account_balance(v_line.from_account_id), 0);
  IF p_amount_idr > GREATEST(v_balance, 0) THEN
    RAISE EXCEPTION 'INSUFFICIENT_BALANCE' USING HINT = 'Nominal lebih besar dari saldo rekening di aplikasi.';
  END IF;
  IF char_length(v_proof) < 5 OR char_length(v_proof) > 500
     OR split_part(v_proof, '/', 1) <> v_complex_id::text
     OR length(split_part(v_proof, '/', 2)) = 0 THEN
    RAISE EXCEPTION 'INVALID_PROOF_PATH' USING HINT = 'Unggah foto bukti transfer atau berita acara hitung kas.';
  END IF;

  IF v_line.is_cash THEN
    IF p_to_account_id IS NOT NULL AND p_to_account_id <> v_line.from_account_id THEN
      RAISE EXCEPTION 'INVALID_TARGET_ACCOUNT' USING HINT = 'Kas tunai dipindah pemegangnya, bukan ditransfer.';
    END IF;
  ELSE
    IF p_to_account_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.bank_accounts
      WHERE id = p_to_account_id AND complex_id = v_complex_id AND is_active = TRUE
        AND is_cash_register = FALSE AND holder_user_id = v_h.to_user_id
    ) THEN
      RAISE EXCEPTION 'INVALID_TARGET_ACCOUNT' USING HINT = 'Pilih rekening milik penerus sebagai tujuan.';
    END IF;
  END IF;

  UPDATE public.committee_handover_accounts
  SET to_account_id = CASE WHEN v_line.is_cash THEN NULL ELSE p_to_account_id END,
      transferred_idr = p_amount_idr,
      proof_path = v_proof,
      app_balance_idr = v_balance,
      recorded_by = v_user_id,
      recorded_at = NOW()
  WHERE id = v_line.id;

  v_status := app.refresh_handover_status(v_h.id);

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.user_display_name(v_user_id), 'pengurus',
    'Catat pemindahan saldo ' || v_line.account_label, 'committee_handovers', v_h.id,
    jsonb_build_object('amount_idr', p_amount_idr, 'app_balance_idr', v_balance)
  );
  PERFORM app.notify_user(
    v_complex_id, v_h.to_user_id,
    'Cek saldo yang Anda terima',
    app.user_display_name(v_user_id) || ' mencatat pemindahan ' || v_line.account_label ||
      ' sebesar Rp' || app.format_idr(p_amount_idr) || '. Konfirmasi nominal yang benar-benar Anda terima.',
    jsonb_build_object('type', 'committee_handover_transfer_recorded', 'handover_id', v_h.id)
  );

  RETURN jsonb_build_object('handover_id', v_h.id, 'status', v_status);
END;
$$;

-- PP-09b: penerus mengonfirmasi saldo diterima per rekening.
CREATE OR REPLACE FUNCTION public.confirm_handover_balance(
  p_handover_id UUID,
  p_account_id UUID,
  p_received_idr BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_line public.committee_handover_accounts%ROWTYPE;
  v_balance BIGINT;
  v_moved BIGINT;
  v_variance BIGINT;
  v_tol BIGINT;
  v_transfer_id UUID;
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
  v_status TEXT;
  v_note TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.to_user_id IS DISTINCT FROM v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya penerus yang mengonfirmasi saldo diterima.';
  END IF;
  IF v_h.status NOT IN ('menunggu_saldo', 'menunggu_konfirmasi_saldo') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Tidak ada saldo yang menunggu konfirmasi.';
  END IF;

  SELECT * INTO v_line FROM public.committee_handover_accounts
  WHERE handover_id = v_h.id AND from_account_id = p_account_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening ini tidak termasuk serah terima.';
  END IF;
  IF v_line.confirmed_at IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_CONFIRMED' USING HINT = 'Saldo rekening ini sudah dikonfirmasi.';
  END IF;
  IF v_line.recorded_at IS NULL THEN
    RAISE EXCEPTION 'TRANSFER_NOT_RECORDED' USING HINT = 'Pengurus lama belum mencatat pemindahan saldo rekening ini.';
  END IF;
  IF p_received_idr IS NULL OR p_received_idr < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT' USING HINT = 'Isi nominal yang Anda terima (boleh 0).';
  END IF;

  v_balance := GREATEST(COALESCE(app.bank_account_balance(v_line.from_account_id), 0), 0);
  v_variance := v_balance - p_received_idr;
  v_tol := app.handover_variance_tolerance(v_complex_id);
  v_note := left('Serah terima ' || app.committee_role_label(v_complex_id, v_h.role_code) || ' ' ||
    app.user_display_name(v_h.from_user_id) || ' ke ' || app.user_display_name(v_h.to_user_id), 300);

  IF NOT v_line.is_cash THEN
    -- Yang dibukukan pindah = yang benar-benar diterima, paling banyak saldo aplikasi.
    v_moved := LEAST(p_received_idr, v_balance);
    IF v_moved > 0 THEN
      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, proof_url, input_by)
      VALUES
        (v_complex_id, v_line.from_account_id, 'expense', 'Transfer Keluar', v_moved, v_today, v_note, v_line.proof_path, v_user_id),
        (v_complex_id, v_line.to_account_id, 'income', 'Transfer Masuk', v_moved, v_today, v_note, v_line.proof_path, v_user_id);
      INSERT INTO public.account_transfers (
        complex_id, from_account_id, to_account_id, amount_idr, transfer_date, proof_url, notes,
        created_by, confirmed_by, confirmed_at
      ) VALUES (
        v_complex_id, v_line.from_account_id, v_line.to_account_id, v_moved, v_today, v_line.proof_path, v_note,
        v_line.recorded_by, v_user_id, NOW()
      )
      RETURNING id INTO v_transfer_id;
    END IF;
  END IF;

  UPDATE public.committee_handover_accounts
  SET app_balance_idr = v_balance,
      received_idr = p_received_idr,
      variance_idr = v_variance,
      needs_explanation = (v_variance < 0 OR v_variance > v_tol),
      confirmed_by = v_user_id,
      confirmed_at = NOW(),
      account_transfer_id = v_transfer_id
  WHERE id = v_line.id;

  v_status := app.refresh_handover_status(v_h.id);

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
  ) VALUES (
    v_complex_id, v_user_id, app.user_display_name(v_user_id), 'pengurus',
    'Konfirmasi saldo diterima ' || v_line.account_label, 'committee_handovers', v_h.id,
    jsonb_build_object('app_balance_idr', v_balance, 'received_idr', p_received_idr, 'variance_idr', v_variance)
  );

  IF v_variance < 0 OR v_variance > v_tol THEN
    PERFORM app.notify_user(
      v_complex_id, v_h.from_user_id,
      'Ada selisih saldo serah terima',
      'Saldo ' || v_line.account_label || ' berselisih Rp' || app.format_idr(abs(v_variance)) ||
        '. Tulis penjelasannya supaya serah terima bisa selesai.',
      jsonb_build_object('type', 'committee_handover_variance', 'handover_id', v_h.id)
    );
  END IF;

  IF v_status = 'siap_selesai' THEN
    RETURN app.complete_committee_handover_impl(v_h.id, v_user_id);
  END IF;
  RETURN jsonb_build_object('handover_id', v_h.id, 'status', v_status, 'variance_idr', v_variance);
END;
$$;

-- PP-09c: pengurus lama menjelaskan selisih.
CREATE OR REPLACE FUNCTION public.explain_handover_variance(
  p_handover_id UUID,
  p_account_id UUID,
  p_note TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_line public.committee_handover_accounts%ROWTYPE;
  v_note TEXT := btrim(COALESCE(p_note, ''));
  v_status TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.from_user_id <> v_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Selisih dijelaskan oleh pengurus yang menyerahkan.';
  END IF;
  IF v_h.status NOT IN ('menunggu_konfirmasi_saldo', 'menunggu_penjelasan') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Tidak ada selisih yang menunggu penjelasan.';
  END IF;
  SELECT * INTO v_line FROM public.committee_handover_accounts
  WHERE handover_id = v_h.id AND from_account_id = p_account_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_line.needs_explanation THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING HINT = 'Rekening ini tidak punya selisih yang perlu dijelaskan.';
  END IF;
  IF char_length(v_note) < 5 OR char_length(v_note) > 300 THEN
    RAISE EXCEPTION 'INVALID_REASON' USING HINT = 'Tulis penjelasan 5 sampai 300 huruf.';
  END IF;

  UPDATE public.committee_handover_accounts
  SET variance_note = v_note, explained_at = NOW()
  WHERE id = v_line.id;

  v_status := app.refresh_handover_status(v_h.id);

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, app.user_display_name(v_user_id), 'pengurus',
    'Jelaskan selisih ' || v_line.account_label, 'committee_handovers', v_h.id, v_note
  );
  IF v_status = 'siap_selesai' THEN
    PERFORM app.notify_user(
      v_complex_id, v_h.to_user_id,
      'Serah terima siap diselesaikan',
      'Penjelasan selisih sudah diisi. Tekan "Selesaikan serah terima" di aplikasi.',
      jsonb_build_object('type', 'committee_handover_ready', 'handover_id', v_h.id)
    );
  END IF;
  RETURN jsonb_build_object('handover_id', v_h.id, 'status', v_status);
END;
$$;

-- PP-10: selesaikan (versi lama tetap VOID supaya klien lama tidak rusak).
CREATE OR REPLACE FUNCTION public.complete_committee_handover(p_handover_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;

  SELECT * INTO v_h
  FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  IF v_h.status IN ('selesai', 'selesai_paksa') OR v_h.completed_at IS NOT NULL THEN
    RETURN; -- idempoten: panggilan kedua tidak berbuat apa-apa
  END IF;

  IF v_user_id IS DISTINCT FROM v_h.to_user_id THEN
    IF NOT app.is_executive_committee(v_complex_id) THEN
      RAISE EXCEPTION 'FORBIDDEN: Hanya penerus atau pengurus yang dapat menyelesaikan serah terima.';
    END IF;
    -- Kalau masih ada pengurus pengelola lain, yang menyerahkan tidak boleh
    -- mengonfirmasi sendiri. Komplek dengan satu pengurus tetap bisa serah terima.
    IF v_h.from_user_id = v_user_id
       AND app.has_other_executive_committee(v_complex_id, v_user_id) THEN
      RAISE EXCEPTION 'SAME_OFFICER'
        USING HINT = 'Serah terima dikonfirmasi oleh penerima atau pengurus lain, bukan yang menyerahkan.';
    END IF;
  END IF;

  -- Baris lama (sebelum 0078) tanpa penerus terdaftar: hanya berita acara.
  IF v_h.to_user_id IS NULL OR v_h.role_code IS NULL THEN
    UPDATE public.committee_handovers
    SET incoming_confirmed = TRUE, completed_at = NOW(), status = 'selesai', completed_by = v_user_id
    WHERE id = v_h.id;
    RETURN;
  END IF;

  IF v_h.status IN ('ditolak', 'dibatalkan', 'kedaluwarsa') THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Serah terima ini sudah tidak berjalan.';
  END IF;

  PERFORM app.complete_committee_handover_impl(v_h.id, v_user_id);
END;
$$;

-- PP-11: batal.
CREATE OR REPLACE FUNCTION public.cancel_committee_handover(p_handover_id UUID, p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
  v_reason TEXT := NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '');
  v_role_label TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  SELECT * INTO v_h FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Serah terima tidak ditemukan.';
  END IF;
  IF v_h.from_user_id <> v_user_id AND NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang menyerahkan atau pengurus lain yang bisa membatalkan.';
  END IF;
  IF NOT (v_h.status = ANY(app.handover_active_statuses())) THEN
    RAISE EXCEPTION 'NOT_ACTIVE' USING HINT = 'Serah terima ini sudah selesai atau tidak berjalan.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.committee_handover_accounts
    WHERE handover_id = v_h.id AND account_transfer_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'BALANCE_MOVED'
      USING HINT = 'Sebagian saldo sudah dipindahkan dan dikonfirmasi. Lanjutkan serah terima sampai selesai.';
  END IF;

  UPDATE public.committee_handovers
  SET status = 'dibatalkan', cancelled_by = v_user_id, cancel_reason = v_reason
  WHERE id = v_h.id;

  v_role_label := app.committee_role_label(v_complex_id, v_h.role_code);
  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, app.user_display_name(v_user_id), 'pengurus',
    'Batalkan serah terima ' || v_role_label, 'committee_handovers', v_h.id, v_reason
  );
  IF v_h.to_user_id IS NOT NULL AND v_h.to_user_id <> v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_h.to_user_id,
      'Serah terima ' || v_role_label || ' dibatalkan',
      app.user_display_name(v_user_id) || ' membatalkan serah terima jabatan ' || v_role_label || '.',
      jsonb_build_object('type', 'committee_handover_cancelled', 'handover_id', v_h.id)
    );
  END IF;
  IF v_h.from_user_id <> v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_h.from_user_id,
      'Serah terima ' || v_role_label || ' dibatalkan',
      app.user_display_name(v_user_id) || ' membatalkan serah terima jabatan Anda.',
      jsonb_build_object('type', 'committee_handover_cancelled', 'handover_id', v_h.id)
    );
  END IF;
END;
$$;

-- Daftar serah terima yang melibatkan saya; pengurus melihat semua (UC-08).
CREATE OR REPLACE FUNCTION public.list_my_handovers()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_is_committee BOOLEAN;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  PERFORM app.expire_committee_handovers(v_complex_id);
  v_is_committee := app.is_any_committee(v_complex_id);

  RETURN COALESCE((
    SELECT jsonb_agg(row_json ORDER BY sort_active DESC, created_at DESC)
    FROM (
      SELECT
        (h.status = ANY(app.handover_active_statuses())) AS sort_active,
        h.created_at,
        jsonb_build_object(
          'id', h.id,
          'role_code', h.role_code,
          'role_label', COALESCE(app.committee_role_label(v_complex_id, h.role_code), h.position_label),
          'status', h.status,
          'from_user_id', h.from_user_id,
          'from_name', app.user_display_name(h.from_user_id),
          'to_user_id', h.to_user_id,
          'to_name', COALESCE(app.user_display_name(h.to_user_id), h.to_officer_name),
          'note', h.note,
          'created_at', h.created_at,
          'expires_at', h.expires_at,
          'responded_at', h.responded_at,
          'response_reason', h.response_reason,
          'completed_at', h.completed_at,
          'cancel_reason', h.cancel_reason,
          'term_end_date', h.term_end_date,
          'is_forced', h.is_forced,
          'my_side', CASE
            WHEN h.from_user_id = v_user_id THEN 'from'
            WHEN h.to_user_id = v_user_id THEN 'to'
            ELSE 'committee'
          END,
          'will_end_auditor', (
            app.handover_role_is_executive(h.role_code)
            AND h.to_user_id IS NOT NULL
            AND 'pemeriksa_kas' = ANY(app.user_role_codes(v_complex_id, h.to_user_id))
          ),
          'variance_tolerance_idr', app.handover_variance_tolerance(v_complex_id),
          'report', h.report_snapshot,
          'accounts', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'account_id', l.from_account_id,
              'label', l.account_label,
              'is_cash', l.is_cash,
              'app_balance_idr', l.app_balance_idr,
              'to_account_id', l.to_account_id,
              'to_label', app.bank_account_label(l.to_account_id),
              'transferred_idr', l.transferred_idr,
              'has_proof', l.proof_path IS NOT NULL,
              'recorded_at', l.recorded_at,
              'received_idr', l.received_idr,
              'confirmed_at', l.confirmed_at,
              'variance_idr', l.variance_idr,
              'needs_explanation', l.needs_explanation,
              'variance_note', l.variance_note
            ) ORDER BY l.is_cash, l.created_at)
            FROM public.committee_handover_accounts l WHERE l.handover_id = h.id
          ), '[]'::jsonb),
          'successor_accounts', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'account_id', ba.id, 'label', app.bank_account_label(ba.id)
            ) ORDER BY ba.created_at)
            FROM public.bank_accounts ba
            WHERE h.to_user_id IS NOT NULL
              AND ba.complex_id = v_complex_id AND ba.holder_user_id = h.to_user_id
              AND ba.is_active = TRUE AND ba.is_cash_register = FALSE
          ), '[]'::jsonb)
        ) AS row_json
      FROM public.committee_handovers h
      WHERE h.complex_id = v_complex_id
        AND (
          h.from_user_id = v_user_id
          OR h.to_user_id = v_user_id
          OR v_is_committee
        )
        AND (
          h.status = ANY(app.handover_active_statuses())
          OR h.created_at > NOW() - INTERVAL '365 days'
        )
      ORDER BY h.created_at DESC
      LIMIT 50
    ) s
  ), '[]'::jsonb);
END;
$$;

-- PP-12: mundur ditolak bila masih memegang uang dalam serah terima aktif,
-- atau bila ia ketua terakhir.
CREATE OR REPLACE FUNCTION public.resign_from_committee(p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT public.has_committee_role(
    v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE' USING HINT = 'Anda bukan pengurus aktif di komplek ini.';
  END IF;
  IF app.is_executive_member(v_complex_id, v_user_id)
     AND NOT app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    RAISE EXCEPTION 'LAST_COMMITTEE'
      USING HINT = 'Anda pengurus terakhir yang bisa mengatur komplek. Ajak pengurus lain dulu sebelum mundur.';
  END IF;
  IF app.active_term_id(v_complex_id, v_user_id, 'ketua') IS NOT NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.committee_terms ct
       JOIN public.committee_roles cr ON cr.id = ct.role_id
       JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
       WHERE ct.complex_id = v_complex_id
         AND ct.user_id <> v_user_id
         AND cr.code = 'ketua'
         AND ct.is_active = TRUE
         AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
     ) THEN
    RAISE EXCEPTION 'LAST_KETUA'
      USING HINT = 'Komplek tidak boleh tanpa ketua. Serahkan jabatan ketua dulu lewat serah terima.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.committee_handovers h
    WHERE h.complex_id = v_complex_id AND h.from_user_id = v_user_id
      AND h.status = ANY(app.handover_active_statuses())
      AND EXISTS (SELECT 1 FROM public.committee_handover_accounts l WHERE l.handover_id = h.id)
  ) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS'
      USING HINT = 'Selesaikan atau batalkan serah terima dulu, karena Anda masih memegang rekening.';
  END IF;

  SELECT full_name INTO v_name FROM public.users WHERE id = v_user_id;

  PERFORM app.end_committee_terms(v_complex_id, v_user_id);

  UPDATE public.committee_removal_requests
  SET status = 'cancelled', decided_by = v_user_id, decided_at = NOW(), updated_at = NOW()
  WHERE complex_id = v_complex_id AND target_user_id = v_user_id AND status = 'pending';

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, COALESCE(v_name, 'Pengurus'),
    'pengurus', 'Mundur dari pengurus', 'committee_terms', v_user_id,
    NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '')
  );

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Pengurus mundur',
    COALESCE(v_name, 'Seorang pengurus') || ' mundur dari pengurus.',
    jsonb_build_object('type', 'committee_resigned', 'user_id', v_user_id)
  );
END;
$$;

-- RPC lama: USANG, dipakai aplikasi versi lama. Pemeriksaan "masih ada serah
-- terima" kini per (orang, jabatan), bukan seluruh komplek.
CREATE OR REPLACE FUNCTION public.initiate_committee_handover(
  p_to_officer_name TEXT,
  p_position_label TEXT,
  p_verified_balance_idr BIGINT,
  p_variance_note TEXT DEFAULT NULL,
  p_to_user_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_role_code TEXT := app.handover_label_role(current_user_complex_id(), p_position_label);
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat memulai serah terima.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.committee_handovers
    WHERE complex_id = v_complex_id AND from_user_id = v_user_id
      AND role_code IS NOT DISTINCT FROM v_role_code
      AND status = ANY(app.handover_active_statuses())
  ) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS: Masih ada serah terima jabatan ini yang belum selesai.';
  END IF;
  INSERT INTO public.committee_handovers (
    complex_id, from_user_id, to_user_id, to_officer_name, position_label, verified_balance_idr,
    variance_note, role_code, status, initiated_by
  ) VALUES (
    v_complex_id, v_user_id, NULL, left(btrim(p_to_officer_name), 60),
    left(btrim(p_position_label), 60), COALESCE(p_verified_balance_idr, 0),
    NULLIF(btrim(COALESCE(p_variance_note, '')), ''), v_role_code, 'menunggu_penerus', v_user_id
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Transfer lanjutan dari rekening lama yang sudah dinonaktifkan (edge case
-- "warga transfer ke rekening lama"): rekening asal boleh nonaktif, rekening
-- tujuan tetap harus aktif.
CREATE OR REPLACE FUNCTION public.create_account_transfer(
  p_from_account_id UUID,
  p_to_account_id UUID,
  p_amount_idr BIGINT,
  p_note TEXT,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_clean_note TEXT := left(btrim(COALESCE(p_note, 'Transfer antar rekening')), 300);
  v_from_balance BIGINT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus komplek yang dapat melakukan transfer.';
  END IF;
  IF p_from_account_id = p_to_account_id THEN
    RAISE EXCEPTION 'SAME_ACCOUNT: Pilih rekening asal dan tujuan yang berbeda.';
  END IF;
  IF p_amount_idr IS NULL OR p_amount_idr <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Nominal transfer harus lebih dari 0.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.sync_queue_receipts
    WHERE complex_id = v_complex_id AND operation_type = 'account_transfer'
      AND user_id = v_user_id AND client_operation_id = v_op_id
  ) THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_from_account_id AND complex_id = v_complex_id)
     OR NOT EXISTS (SELECT 1 FROM public.bank_accounts WHERE id = p_to_account_id AND complex_id = v_complex_id AND is_active = TRUE) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND: Rekening asal atau tujuan tidak ditemukan atau nonaktif.';
  END IF;
  v_from_balance := COALESCE(app.bank_account_balance(p_from_account_id), 0);
  IF v_from_balance < p_amount_idr THEN
    RAISE EXCEPTION 'INSUFFICIENT_BALANCE: Saldo rekening asal tidak mencukupi untuk transfer.';
  END IF;
  INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
  VALUES
    (v_complex_id, p_from_account_id, 'expense', 'Transfer Keluar', p_amount_idr, v_today, v_clean_note, v_user_id),
    (v_complex_id, p_to_account_id, 'income', 'Transfer Masuk', p_amount_idr, v_today, v_clean_note, v_user_id);
  INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, user_id, operation_type, result_payload)
  VALUES (v_op_id, v_complex_id, v_user_id, 'account_transfer', jsonb_build_object('ok', TRUE))
  ON CONFLICT DO NOTHING;
END;
$$;

-- =============================================================================
-- 6. Hak eksekusi (PP-14)
-- =============================================================================

REVOKE ALL ON FUNCTION public.list_handover_candidates(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.initiate_committee_handover_v2(TEXT, UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.respond_committee_handover(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_handover_successor_account(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_handover_balance_transfer(UUID, UUID, UUID, BIGINT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.confirm_handover_balance(UUID, UUID, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.explain_handover_variance(UUID, UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_committee_handover(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_committee_handover(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_my_handovers() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.resign_from_committee(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.initiate_committee_handover(TEXT, TEXT, BIGINT, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT, UUID) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.list_handover_candidates(TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.initiate_committee_handover_v2(TEXT, UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.respond_committee_handover(UUID, BOOLEAN, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.add_handover_successor_account(UUID, TEXT, TEXT, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_handover_balance_transfer(UUID, UUID, UUID, BIGINT, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.confirm_handover_balance(UUID, UUID, BIGINT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.explain_handover_variance(UUID, UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.complete_committee_handover(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cancel_committee_handover(UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_my_handovers() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.resign_from_committee(TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.initiate_committee_handover(TEXT, TEXT, BIGINT, TEXT, UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_account_transfer(UUID, UUID, BIGINT, TEXT, UUID) TO authenticated, service_role;

COMMENT ON FUNCTION public.initiate_committee_handover(TEXT, TEXT, BIGINT, TEXT, UUID) IS
  'USANG sejak 0078: hanya berita acara tanpa perpindahan jabatan. Pakai initiate_committee_handover_v2.';

INSERT INTO public.schema_migrations (version, description)
VALUES ('0078', 'Pergantian pengurus v2: serah terima per jabatan ke warga terdaftar, persetujuan penerus, pemindahan saldo, perpindahan jabatan atomik, LAST_KETUA')
ON CONFLICT (version) DO NOTHING;
