-- 0099_ab15_batas_keluhan_dan_pelapor_anonim.sql
-- AB-15: keluhan tidak bisa dipakai untuk spam, dan pelapor keluhan tanpa nama
-- tidak bisa dilihat pengurus.
--
-- Isi:
--   1. Tabel app.complaint_reporters: pelapor keluhan tanpa nama disimpan di
--      sini (tidak terbaca lewat REST). complaints.reporter_user_id untuk
--      keluhan tanpa nama diisi NULL, termasuk data lama.
--   2. submit_complaint: maks 5 keluhan per akun per hari (pengurus inti
--      tidak dibatasi), keluhan serupa dalam 24 jam digabung ke yang lama,
--      foto "sebelum" wajib file keluhan milik akun sendiri di komplek ini.
--   3. reopen_complaint: hanya keluhan selesai, maks 3 kali per keluhan dan
--      paling lambat 14 hari setelah selesai (pengurus inti tidak dibatasi).
--   4. resolve_complaint: notifikasi ke pelapor tanpa nama tetap jalan lewat
--      tabel terpisah, tanpa menulis pelapor ke riwayat.
--   5. Tanda terima sinkron keluhan tidak bisa dibaca pengurus lain.

-- ---------------------------------------------------------------------------
-- 1. Pelapor keluhan tanpa nama
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS app.complaint_reporters (
  complaint_id UUID PRIMARY KEY REFERENCES public.complaints(id) ON DELETE CASCADE,
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS complaint_reporters_user_idx
  ON app.complaint_reporters (user_id, created_at DESC);
REVOKE ALL ON app.complaint_reporters FROM PUBLIC, anon, authenticated;
GRANT ALL ON app.complaint_reporters TO service_role;

ALTER TABLE public.complaints ALTER COLUMN reporter_user_id DROP NOT NULL;

-- Data lama: pindahkan pelapor keluhan tanpa nama lalu kosongkan kolomnya.
INSERT INTO app.complaint_reporters (complaint_id, complex_id, user_id, created_at)
SELECT c.id, c.complex_id, c.reporter_user_id, c.created_at
FROM public.complaints c
WHERE c.is_anonymous = TRUE AND c.reporter_user_id IS NOT NULL
ON CONFLICT (complaint_id) DO NOTHING;

UPDATE public.complaints
SET reporter_user_id = NULL
WHERE is_anonymous = TRUE AND reporter_user_id IS NOT NULL;

-- Keluhan bernama wajib punya pelapor; keluhan tanpa nama wajib kosong.
ALTER TABLE public.complaints DROP CONSTRAINT IF EXISTS complaints_reporter_by_anonymity;
ALTER TABLE public.complaints ADD CONSTRAINT complaints_reporter_by_anonymity CHECK (
  (is_anonymous = TRUE AND reporter_user_id IS NULL)
  OR (is_anonymous = FALSE AND reporter_user_id IS NOT NULL)
);

-- Pelapor sebenarnya (bernama atau tanpa nama). Hanya untuk fungsi server.
CREATE OR REPLACE FUNCTION app.complaint_reporter_id(p_complaint_id UUID)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(
    (SELECT c.reporter_user_id FROM public.complaints c WHERE c.id = p_complaint_id),
    (SELECT cr.user_id FROM app.complaint_reporters cr WHERE cr.complaint_id = p_complaint_id)
  );
$$;
REVOKE ALL ON FUNCTION app.complaint_reporter_id(UUID) FROM PUBLIC, anon, authenticated;

-- Id keluhan tanpa nama milik pemanggil, untuk policy baca.
CREATE OR REPLACE FUNCTION app.my_anonymous_complaint_ids()
RETURNS SETOF UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT cr.complaint_id
  FROM app.complaint_reporters cr
  WHERE cr.user_id = public.current_app_user_id()
    AND cr.complex_id = public.current_user_complex_id();
$$;
REVOKE ALL ON FUNCTION app.my_anonymous_complaint_ids() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.my_anonymous_complaint_ids() TO authenticated;

DROP POLICY IF EXISTS rls_complaints_read ON public.complaints;
CREATE POLICY rls_complaints_read ON public.complaints
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    is_anonymous = FALSE
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR id IN (SELECT app.my_anonymous_complaint_ids())
  )
);

-- Tanda terima sinkron keluhan berisi id pengirim. Pengurus tetap bisa membaca
-- tanda terima lain, tetapi tidak milik keluhan orang lain.
DROP POLICY IF EXISTS rls_sync_queue_receipts_read ON public.sync_queue_receipts;
CREATE POLICY rls_sync_queue_receipts_read ON public.sync_queue_receipts
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    user_id = (SELECT public.current_app_user_id())
    OR (
      operation_type <> 'submit_complaint'
      AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    )
  )
);

-- ---------------------------------------------------------------------------
-- 2. Cek jalur foto keluhan
-- ---------------------------------------------------------------------------
-- Foto harus file di bucket 'complaints', di folder komplek pemanggil, dan
-- diunggah akun pemanggil. Untuk keluhan tanpa nama, nama file tidak boleh
-- memuat id akun (supaya pelapor tidak terbaca dari nama file).
CREATE OR REPLACE FUNCTION app.assert_complaint_photo(
  p_complex_id UUID,
  p_path TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_path TEXT := NULLIF(btrim(COALESCE(p_path, '')), '');
  v_sub TEXT := app.current_sub();
  v_owner TEXT;
BEGIN
  IF v_path IS NULL THEN
    RETURN NULL;
  END IF;
  IF v_path ~* '^[a-z][a-z0-9+.-]*:'
     OR v_path LIKE '/%'
     OR v_path LIKE '%\\%'
     OR position('..' IN v_path) > 0
     OR split_part(v_path, '/', 1) <> p_complex_id::text
     OR length(v_path) > 300 THEN
    RAISE EXCEPTION 'INVALID_PHOTO_PATH'
      USING HINT = 'Foto keluhan tidak valid. Ambil foto lagi dari aplikasi.';
  END IF;
  IF COALESCE(p_is_anonymous, FALSE) AND v_sub IS NOT NULL
     AND position(lower(v_sub) IN lower(v_path)) > 0 THEN
    RAISE EXCEPTION 'INVALID_PHOTO_PATH'
      USING HINT = 'Foto keluhan tanpa nama tidak boleh memuat identitas akun. Perbarui aplikasi lalu coba lagi.';
  END IF;
  IF to_regclass('storage.objects') IS NOT NULL THEN
    SELECT o.owner_id::text INTO v_owner
    FROM storage.objects o
    WHERE o.bucket_id = 'complaints' AND o.name = v_path
    LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_PHOTO_PATH'
        USING HINT = 'Foto keluhan belum ada di server. Coba kirim lagi.';
    END IF;
    IF v_owner IS NOT NULL AND v_owner IS DISTINCT FROM v_sub THEN
      RAISE EXCEPTION 'INVALID_PHOTO_PATH'
        USING HINT = 'Foto keluhan harus foto yang Anda ambil sendiri.';
    END IF;
  END IF;
  RETURN v_path;
END;
$$;
REVOKE ALL ON FUNCTION app.assert_complaint_photo(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon, authenticated;

-- Teks keluhan untuk membandingkan keluhan serupa.
CREATE OR REPLACE FUNCTION app.normalize_complaint_text(p_text TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT btrim(regexp_replace(lower(COALESCE(p_text, '')), '[^a-z0-9]+', ' ', 'g'));
$$;

-- ---------------------------------------------------------------------------
-- 3. submit_complaint
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_complaint(
  p_house_id UUID,
  p_category TEXT,
  p_description TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE,
  p_location_label TEXT DEFAULT NULL,
  p_before_photo_url TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := left(trim(COALESCE(p_category, 'umum')), 60);
  v_anon BOOLEAN := COALESCE(p_is_anonymous, FALSE);
  v_norm TEXT;
  v_anon_count INTEGER;
  v_today_count INTEGER;
  v_photo TEXT;
  v_dup RECORD;
  v_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'submit_complaint'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  -- Kunci per akun supaya dua kiriman bersamaan tidak sama-sama lolos batas.
  PERFORM pg_advisory_xact_lock(hashtext('submit_complaint:' || v_user_id::text));

  -- AB-15: keluhan serupa dari akun yang sama dalam 24 jam digabung ke yang lama.
  v_norm := app.normalize_complaint_text(v_desc);
  SELECT c.id, c.status INTO v_dup
  FROM public.complaints c
  LEFT JOIN app.complaint_reporters cr ON cr.complaint_id = c.id
  WHERE c.complex_id = v_complex_id
    AND COALESCE(c.reporter_user_id, cr.user_id) = v_user_id
    AND c.created_at > NOW() - INTERVAL '24 hours'
    AND c.status IN ('received', 'in_progress')
    AND c.category = v_cat
    AND c.house_id IS NOT DISTINCT FROM p_house_id
    AND c.is_anonymous = v_anon
    AND (
      app.normalize_complaint_text(c.description) = v_norm
      OR left(app.normalize_complaint_text(c.description), 30) = left(v_norm, 30)
    )
  ORDER BY c.created_at DESC
  LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'complaint_id', v_dup.id,
      'status', v_dup.status,
      'duplicate', TRUE
    );
  END IF;

  -- AB-15: maks 5 keluhan per akun per hari (WIB). Pengurus inti tidak dibatasi.
  IF NOT app.is_executive_committee(v_complex_id) THEN
    SELECT COUNT(*) INTO v_today_count
    FROM public.complaints c
    LEFT JOIN app.complaint_reporters cr ON cr.complaint_id = c.id
    WHERE c.complex_id = v_complex_id
      AND COALESCE(c.reporter_user_id, cr.user_id) = v_user_id
      AND (c.created_at AT TIME ZONE 'Asia/Jakarta')::date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
    IF v_today_count >= 5 THEN
      RAISE EXCEPTION 'RATE_LIMITED'
        USING HINT = 'Batas 5 keluhan per hari sudah tercapai. Tambahkan keterangan ke keluhan yang sudah ada, atau kirim lagi besok.';
    END IF;
  END IF;

  IF v_anon THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM app.complaint_reporters cr
    WHERE cr.complex_id = v_complex_id
      AND cr.user_id = v_user_id
      AND date_trunc('month', cr.created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  -- AB-15: foto harus file keluhan milik akun ini.
  v_photo := app.assert_complaint_photo(v_complex_id, p_before_photo_url, v_anon);

  INSERT INTO complaints (
    complex_id, house_id, reporter_user_id, is_anonymous, category,
    description, location_label, before_photo_url, status
  ) VALUES (
    v_complex_id, p_house_id,
    CASE WHEN v_anon THEN NULL ELSE v_user_id END,
    v_anon,
    v_cat, left(v_desc, 2000),
    CASE WHEN v_anon THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    v_photo,
    'received'
  )
  RETURNING id INTO v_id;

  IF v_anon THEN
    INSERT INTO app.complaint_reporters (complaint_id, complex_id, user_id)
    VALUES (v_id, v_complex_id, v_user_id);
  END IF;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, v_id, NULL, 'received', 'Laporan diterima',
    CASE WHEN v_anon THEN NULL ELSE v_user_id END
  );

  v_result := jsonb_build_object('complaint_id', v_id, 'status', 'received');

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'submit_complaint', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. reopen_complaint
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reopen_complaint(p_complaint_id UUID, p_reason TEXT DEFAULT '')
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_row public.complaints%ROWTYPE;
  v_reporter_id UUID;
  v_is_exec BOOLEAN;
  v_reopen_count INTEGER;
  v_resolved_at TIMESTAMPTZ;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak valid.';
  END IF;
  SELECT * INTO v_row
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;
  v_reporter_id := app.complaint_reporter_id(p_complaint_id);
  v_is_exec := COALESCE(app.is_executive_committee(v_complex_id), FALSE);
  IF NOT (v_reporter_id = v_user_id OR v_is_exec) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pelapor atau pengurus yang dapat membuka ulang keluhan.';
  END IF;

  -- AB-15: yang dibuka ulang hanya keluhan yang sudah selesai.
  IF v_row.status NOT IN ('resolved', 'rejected') THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_CLOSED'
      USING HINT = 'Keluhan ini masih diproses, jadi belum perlu dibuka ulang.';
  END IF;

  IF NOT v_is_exec THEN
    SELECT COUNT(*) INTO v_reopen_count
    FROM public.complaint_history h
    WHERE h.complaint_id = p_complaint_id
      AND h.old_status IN ('resolved', 'rejected')
      AND h.new_status = 'in_progress';
    IF v_reopen_count >= 3 THEN
      RAISE EXCEPTION 'REOPEN_LIMIT'
        USING HINT = 'Keluhan ini sudah dibuka ulang 3 kali. Buat keluhan baru atau hubungi pengurus langsung.';
    END IF;

    SELECT MAX(h.changed_at) INTO v_resolved_at
    FROM public.complaint_history h
    WHERE h.complaint_id = p_complaint_id
      AND h.new_status IN ('resolved', 'rejected');
    IF COALESCE(v_resolved_at, v_row.created_at) < NOW() - INTERVAL '14 days' THEN
      RAISE EXCEPTION 'REOPEN_TOO_LATE'
        USING HINT = 'Keluhan yang selesai lebih dari 14 hari tidak bisa dibuka ulang. Buat keluhan baru.';
    END IF;
  END IF;

  UPDATE public.complaints SET status = 'in_progress' WHERE id = p_complaint_id AND complex_id = v_complex_id;
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_row.status, 'in_progress',
          COALESCE(NULLIF(btrim(p_reason), ''), 'Keluhan dibuka ulang oleh pelapor/pengurus.'),
          -- Pelapor keluhan tanpa nama tidak ditulis ke riwayat.
          CASE WHEN v_row.is_anonymous AND NOT v_is_exec THEN NULL ELSE v_user_id END);
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'in_progress');
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. resolve_complaint (versi 0088 + notifikasi pelapor tanpa nama)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_complaint(p_complaint_id uuid, p_after_photo_url text, p_note text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app'
AS $function$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_old_status TEXT;
  v_assigned_to UUID;
  v_reporter_id UUID;
  v_notify_id UUID;
  v_changed_by UUID;
  v_category TEXT;
  v_is_committee BOOLEAN;
BEGIN
  IF v_complex_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Komplek tidak aktif.';
  END IF;
  IF NULLIF(btrim(p_after_photo_url), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_INPUT: Foto bukti penyelesaian (after) wajib dilampirkan.';
  END IF;
  IF split_part(p_after_photo_url, '/', 1) <> v_complex_id::text THEN
    RAISE EXCEPTION 'INVALID_PATH: Path foto harus diawali dengan ID komplek.';
  END IF;
  SELECT status, assigned_to, reporter_user_id, category
  INTO v_old_status, v_assigned_to, v_reporter_id, v_category
  FROM public.complaints WHERE id = p_complaint_id AND complex_id = v_complex_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan di komplek ini.';
  END IF;
  -- AB-15: pelapor keluhan anonim disimpan terpisah; hanya dipakai untuk notifikasi.
  v_notify_id := app.complaint_reporter_id(p_complaint_id);
  v_is_committee := COALESCE(app.is_executive_committee(v_complex_id), FALSE);
  IF NOT v_is_committee THEN
    -- AB-31: keluhan keamanan (termasuk tentang satpam) hanya ditutup pengurus.
    IF v_category = 'keamanan' THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Keluhan keamanan hanya bisa ditutup pengurus.';
    END IF;
    -- AB-31: satpam hanya menutup keluhan yang ditugaskan kepadanya.
    IF NOT (
      (v_user_id IS NOT NULL AND v_assigned_to = v_user_id)
      OR (
        v_assigned_to IS NOT NULL
        AND app.is_pos_device(v_complex_id)
        AND EXISTS (
          SELECT 1 FROM public.attendance a
          JOIN public.guards g ON g.id = a.guard_id
          WHERE a.complex_id = v_complex_id
            AND g.user_id = v_assigned_to
            AND a.session_sub = app.current_sub()
            AND a.logout_at IS NULL
            AND a.login_at > NOW() - INTERVAL '16 hours'
        )
      )
    ) THEN
      RAISE EXCEPTION 'FORBIDDEN'
        USING HINT = 'Keluhan ini hanya bisa ditutup oleh satpam yang ditugaskan atau pengurus.';
    END IF;
  END IF;
  UPDATE public.complaints SET status = 'resolved', after_photo_url = btrim(p_after_photo_url)
  WHERE id = p_complaint_id AND complex_id = v_complex_id;
  v_changed_by := COALESCE(
    v_user_id, v_assigned_to,
    (SELECT ct.user_id FROM public.committee_terms ct WHERE ct.complex_id = v_complex_id AND ct.is_active = TRUE LIMIT 1),
    v_reporter_id
  );
  INSERT INTO public.complaint_history (complex_id, complaint_id, old_status, new_status, note, changed_by)
  VALUES (v_complex_id, p_complaint_id, v_old_status, 'resolved',
          COALESCE(NULLIF(btrim(p_note), ''), 'Selesai ditangani dengan bukti foto.'), v_changed_by);
  -- AB-31: pelapor selalu diberi tahu dan bisa membuka ulang.
  IF v_notify_id IS NOT NULL AND v_notify_id IS DISTINCT FROM v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_notify_id,
      'Keluhan ditandai selesai',
      format('Keluhan Anda ditandai selesai oleh %s. Bila belum beres, buka lagi dari halaman keluhan.',
             app.session_actor_label(v_complex_id)),
      jsonb_build_object('type', 'complaint_resolved', 'complaint_id', p_complaint_id)
    );
  END IF;
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'status', 'resolved', 'after_photo_url', btrim(p_after_photo_url));
END;
$function$;

REVOKE ALL ON FUNCTION public.submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_complaint(UUID, TEXT, TEXT, BOOLEAN, TEXT, TEXT, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.reopen_complaint(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reopen_complaint(UUID, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_complaint(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION app.normalize_complaint_text(TEXT) FROM PUBLIC, anon, authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0099', 'AB-15: batas keluhan, gabung keluhan serupa, foto keluhan milik sendiri, pelapor tanpa nama disimpan terpisah')
ON CONFLICT (version) DO NOTHING;
