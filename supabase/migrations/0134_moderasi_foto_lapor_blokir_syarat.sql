-- 0134_moderasi_foto_lapor_blokir_syarat.sql
-- Syarat Google Play untuk aplikasi berisi kiriman pengguna:
--   1. Foto keluhan dari warga ditahan sampai pengurus menampilkannya.
--      Keluhannya sendiri tetap langsung terlihat. Foto yang ditahan tidak
--      bisa dibuka warga lain, juga tidak lewat alamat file.
--   2. Warga bisa melaporkan keluhan, pengirimnya, atau pengumuman. Pengurus
--      memutuskan: sembunyikan/hapus, atau abaikan.
--   3. Warga bisa memblokir pengirim keluhan.
--   4. Persetujuan syarat penggunaan dicatat per akun.
--
-- Foto keluhan anonim tidak perlu diperiksa: keluhannya hanya terlihat pengurus.
-- Foto keluhan lama belum pernah diperiksa, jadi ikut menunggu pengurus.
-- Foto "sesudah" dari satpam/pengurus tidak ditahan, tetapi bisa dilaporkan.

-- ---------------------------------------------------------------------------
-- 1. Kolom dan tabel
-- ---------------------------------------------------------------------------
ALTER TABLE public.complaints
  ADD COLUMN IF NOT EXISTS before_photo_status TEXT NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS is_hidden BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.complaints DROP CONSTRAINT IF EXISTS complaints_before_photo_status_check;
ALTER TABLE public.complaints ADD CONSTRAINT complaints_before_photo_status_check
  CHECK (before_photo_status IN ('none', 'pending', 'approved', 'rejected'));

UPDATE public.complaints
SET before_photo_status = CASE WHEN is_anonymous THEN 'approved' ELSE 'pending' END
WHERE NULLIF(btrim(before_photo_url), '') IS NOT NULL
  AND before_photo_status = 'none';

-- Pengumuman yang ditindak disembunyikan, bukan dihapus barisnya, supaya HP
-- warga lain ikut memuat ulang (get_changes_since hanya melihat updated_at).
ALTER TABLE public.announcements ADD COLUMN IF NOT EXISTS removed_at TIMESTAMPTZ;
DROP POLICY IF EXISTS rls_announcements_not_removed ON public.announcements;
CREATE POLICY rls_announcements_not_removed ON public.announcements
AS RESTRICTIVE FOR SELECT USING (removed_at IS NULL);

CREATE INDEX IF NOT EXISTS complaints_before_photo_idx
  ON public.complaints (before_photo_url) WHERE before_photo_url IS NOT NULL;
CREATE INDEX IF NOT EXISTS complaints_after_photo_idx
  ON public.complaints (after_photo_url) WHERE after_photo_url IS NOT NULL;

CREATE TABLE IF NOT EXISTS app.terms_acceptances (
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  version TEXT NOT NULL,
  accepted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, version)
);

CREATE TABLE IF NOT EXISTS app.user_blocks (
  blocker_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (blocker_user_id, blocked_user_id),
  CHECK (blocker_user_id <> blocked_user_id)
);

CREATE TABLE IF NOT EXISTS app.content_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  target_type TEXT NOT NULL CHECK (target_type IN ('complaint', 'complaint_author', 'announcement')),
  -- Id keluhan atau pengumuman yang dilaporkan.
  target_id UUID NOT NULL,
  author_user_id UUID REFERENCES public.users(id) ON DELETE SET NULL,
  reporter_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL CHECK (reason IN ('pornografi', 'kekerasan', 'kebencian', 'penipuan', 'data_pribadi', 'lainnya')),
  note TEXT NOT NULL DEFAULT '',
  -- Salinan singkat, supaya laporan tetap terbaca setelah kiriman dihapus.
  excerpt TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'removed', 'dismissed')),
  decided_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  decided_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS content_reports_one_open_idx
  ON app.content_reports (reporter_user_id, target_type, target_id) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS content_reports_open_idx
  ON app.content_reports (complex_id, created_at DESC) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS content_reports_reporter_idx
  ON app.content_reports (reporter_user_id, created_at DESC);

-- Pengirim yang melanggar: keluhannya tetap sampai ke pengurus, tetapi tidak
-- ditampilkan ke warga lain sampai tanggal ini.
CREATE TABLE IF NOT EXISTS app.content_restrictions (
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  restricted_until TIMESTAMPTZ NOT NULL,
  created_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, complex_id)
);

REVOKE ALL ON app.terms_acceptances, app.user_blocks, app.content_reports, app.content_restrictions
  FROM PUBLIC, anon, authenticated;
GRANT ALL ON app.terms_acceptances, app.user_blocks, app.content_reports, app.content_restrictions
  TO service_role;

-- Hapus akun hanya menganonimkan baris users, jadi ON DELETE CASCADE tidak
-- jalan. Daftar blokir dan persetujuan syarat dihapus di sini.
CREATE OR REPLACE FUNCTION app.trg_clear_content_safety_of_deleted_account()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  DELETE FROM app.terms_acceptances WHERE user_id = NEW.id;
  DELETE FROM app.user_blocks WHERE blocker_user_id = NEW.id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_clear_content_safety_of_deleted_account() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_clear_content_safety_of_deleted_account ON public.users;
CREATE TRIGGER trg_clear_content_safety_of_deleted_account
  AFTER UPDATE OF auth_uid, is_active ON public.users
  FOR EACH ROW
  WHEN (OLD.auth_uid IS NOT NULL AND NEW.auth_uid IS NULL AND NEW.is_active = FALSE)
  EXECUTE FUNCTION app.trg_clear_content_safety_of_deleted_account();

-- ---------------------------------------------------------------------------
-- 2. Status awal keluhan baru
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.trg_complaints_moderation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  IF NULLIF(btrim(COALESCE(NEW.before_photo_url, '')), '') IS NULL THEN
    NEW.before_photo_status := 'none';
  ELSIF NEW.is_anonymous
        OR app.is_executive_member(NEW.complex_id, NEW.reporter_user_id) THEN
    -- Keluhan anonim tidak terlihat warga; pengurus inti pemeriksanya sendiri.
    NEW.before_photo_status := 'approved';
  ELSE
    NEW.before_photo_status := 'pending';
  END IF;

  IF NEW.reporter_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM app.content_restrictions r
    WHERE r.user_id = NEW.reporter_user_id AND r.complex_id = NEW.complex_id
      AND r.restricted_until > NOW()
  ) THEN
    NEW.is_hidden := TRUE;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION app.trg_complaints_moderation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_complaints_moderation ON public.complaints;
CREATE TRIGGER trg_complaints_moderation
BEFORE INSERT ON public.complaints
FOR EACH ROW EXECUTE FUNCTION app.trg_complaints_moderation();

-- ---------------------------------------------------------------------------
-- 3. Siapa yang bisa membaca keluhan dan fotonya
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.my_blocked_user_ids()
RETURNS SETOF UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT b.blocked_user_id FROM app.user_blocks b
  WHERE b.blocker_user_id = public.current_app_user_id();
$$;
REVOKE ALL ON FUNCTION app.my_blocked_user_ids() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.my_blocked_user_ids() TO authenticated;

DROP POLICY IF EXISTS rls_complaints_read ON public.complaints;
CREATE POLICY rls_complaints_read ON public.complaints
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (
      is_anonymous = FALSE
      AND is_hidden = FALSE
      AND reporter_user_id NOT IN (SELECT app.my_blocked_user_ids())
    )
    OR (is_anonymous = FALSE AND (SELECT app.is_guard_session((SELECT public.current_user_complex_id()))))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR reporter_user_id = (SELECT public.current_app_user_id())
    OR id IN (SELECT app.my_anonymous_complaint_ids())
  )
);

-- Foto di bucket 'complaints': pengurus dan pengunggah selalu bisa; satpam pada
-- keluhan yang bernama; warga lain hanya foto yang sudah ditampilkan pada keluhan yang terlihat.
CREATE OR REPLACE FUNCTION app.can_view_complaint_photo(p_name TEXT, p_owner TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE(p_owner = app.current_sub(), FALSE)
    OR COALESCE(app.is_any_committee(public.current_user_complex_id()), FALSE)
    OR EXISTS (
      SELECT 1 FROM public.complaints c
      WHERE c.complex_id = public.current_user_complex_id()
        AND (c.before_photo_url = p_name OR c.after_photo_url = p_name)
        AND (
          c.reporter_user_id = public.current_app_user_id()
          OR c.id IN (SELECT app.my_anonymous_complaint_ids())
          OR (c.is_anonymous = FALSE AND app.is_guard_session(c.complex_id))
          OR (
            c.is_anonymous = FALSE
            AND c.is_hidden = FALSE
            AND c.reporter_user_id NOT IN (SELECT app.my_blocked_user_ids())
            AND (c.after_photo_url = p_name OR c.before_photo_status = 'approved')
          )
        )
    );
$$;
REVOKE ALL ON FUNCTION app.can_view_complaint_photo(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.can_view_complaint_photo(TEXT, TEXT) TO authenticated;

-- Pengunggah boleh mengganti filenya sendiri (0100). Setelah foto dipakai pada
-- keluhan, isinya tidak boleh diganti lagi: kalau boleh, foto yang sudah
-- ditampilkan pengurus bisa ditukar dengan foto lain.
CREATE OR REPLACE FUNCTION app.is_complaint_photo_in_use(p_name TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (SELECT 1 FROM public.complaints c WHERE c.before_photo_url = p_name)
      OR EXISTS (SELECT 1 FROM public.complaints c WHERE c.after_photo_url = p_name);
$$;
REVOKE ALL ON FUNCTION app.is_complaint_photo_in_use(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app.is_complaint_photo_in_use(TEXT) TO authenticated;

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complaint_photo_locked ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complaint_photo_locked ON storage.objects
      AS RESTRICTIVE
      FOR UPDATE TO authenticated
      USING (bucket_id <> 'complaints' OR NOT app.is_complaint_photo_in_use(name))
      WITH CHECK (bucket_id <> 'complaints' OR NOT app.is_complaint_photo_in_use(name))
    $pol$;
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complaint_photo_no_reuse ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complaint_photo_no_reuse ON storage.objects
      AS RESTRICTIVE
      FOR INSERT TO authenticated
      WITH CHECK (bucket_id <> 'complaints' OR NOT app.is_complaint_photo_in_use(name))
    $pol$;
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complaint_photo_moderation ON storage.objects';
    -- RESTRICTIVE: menambah syarat di atas policy baca yang sudah ada.
    EXECUTE $pol$
      CREATE POLICY rls_storage_complaint_photo_moderation ON storage.objects
      AS RESTRICTIVE
      FOR SELECT TO authenticated
      USING (bucket_id <> 'complaints' OR app.can_view_complaint_photo(name, owner_id::text))
    $pol$;
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 4. Pengurus: tampilkan atau tolak foto keluhan
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.moderate_complaint_photo(p_complaint_id UUID, p_approve BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_row public.complaints%ROWTYPE;
  v_status TEXT := CASE WHEN COALESCE(p_approve, FALSE) THEN 'approved' ELSE 'rejected' END;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memeriksa foto keluhan.';
  END IF;
  SELECT * INTO v_row FROM public.complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;
  IF v_row.before_photo_status = v_status THEN
    RETURN jsonb_build_object('complaint_id', p_complaint_id, 'before_photo_status', v_status);
  END IF;
  IF v_row.before_photo_status NOT IN ('pending', 'approved') THEN
    RAISE EXCEPTION 'PHOTO_NOT_AVAILABLE' USING HINT = 'Foto keluhan ini sudah tidak ada.';
  END IF;

  -- Foto yang ditolak dilepas dari keluhan; filenya dibersihkan cleanup-uploads.
  UPDATE public.complaints
  SET before_photo_status = v_status,
      before_photo_url = CASE WHEN v_status = 'rejected' THEN NULL ELSE before_photo_url END
  WHERE id = p_complaint_id;

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'complaints',
          CASE WHEN v_status = 'approved' THEN 'Tampilkan foto keluhan ke warga' ELSE 'Tolak foto keluhan' END,
          'complaints', p_complaint_id, '{}'::jsonb);

  IF v_status = 'rejected' THEN
    PERFORM app.notify_user(
      v_complex_id, app.complaint_reporter_id(p_complaint_id),
      'Foto keluhan tidak ditampilkan',
      'Pengurus menolak foto pada keluhan Anda. Keluhannya tetap diproses.',
      jsonb_build_object('type', 'complaint', 'complaint_id', p_complaint_id)
    );
  END IF;
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'before_photo_status', v_status);
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Laporan
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_content_report(
  p_target_type TEXT,
  p_target_id UUID,
  p_reason TEXT,
  p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_author UUID;
  v_excerpt TEXT;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF p_target_type IN ('complaint', 'complaint_author') THEN
    SELECT c.reporter_user_id, left(c.description, 200) INTO v_author, v_excerpt
    FROM public.complaints c
    WHERE c.id = p_target_id AND c.complex_id = v_complex_id AND c.is_anonymous = FALSE
      AND (p_target_type = 'complaint_author' OR c.is_hidden = FALSE);
  ELSIF p_target_type = 'announcement' THEN
    SELECT a.published_by, left(a.title || ': ' || a.body, 200) INTO v_author, v_excerpt
    FROM public.announcements a
    WHERE a.id = p_target_id AND a.complex_id = v_complex_id AND a.is_held = FALSE
      AND a.removed_at IS NULL;
  ELSE
    RAISE EXCEPTION 'INVALID_REPORT' USING HINT = 'Jenis laporan tidak dikenal. Perbarui aplikasi.';
  END IF;
  IF v_author IS NULL THEN
    RAISE EXCEPTION 'REPORT_TARGET_GONE' USING HINT = 'Kiriman ini sudah tidak ada.';
  END IF;
  IF v_author = v_user_id THEN
    RAISE EXCEPTION 'SELF_REPORT' USING HINT = 'Ini kiriman Anda sendiri.';
  END IF;
  IF p_reason IS NULL OR p_reason NOT IN ('pornografi', 'kekerasan', 'kebencian', 'penipuan', 'data_pribadi', 'lainnya') THEN
    RAISE EXCEPTION 'INVALID_REPORT' USING HINT = 'Pilih alasan laporan dulu.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('content_report:' || v_user_id::text));
  SELECT r.id INTO v_id FROM app.content_reports r
  WHERE r.reporter_user_id = v_user_id AND r.target_type = p_target_type
    AND r.target_id = p_target_id AND r.status = 'open';
  IF FOUND THEN
    RETURN jsonb_build_object('report_id', v_id, 'duplicate', TRUE);
  END IF;
  IF (SELECT count(*) FROM app.content_reports r
      WHERE r.reporter_user_id = v_user_id AND r.created_at > NOW() - INTERVAL '24 hours') >= 10 THEN
    RAISE EXCEPTION 'RATE_LIMITED' USING HINT = 'Batas 10 laporan per hari sudah tercapai. Coba lagi besok.';
  END IF;

  INSERT INTO app.content_reports (complex_id, target_type, target_id, author_user_id, reporter_user_id, reason, note, excerpt)
  VALUES (v_complex_id, p_target_type, p_target_id, v_author, v_user_id, p_reason,
          left(btrim(COALESCE(p_note, '')), 500), COALESCE(v_excerpt, ''))
  RETURNING id INTO v_id;

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id, v_author],
    'Ada kiriman yang dilaporkan',
    'Seorang warga melaporkan kiriman. Buka Keluhan & pengumuman untuk memeriksanya.',
    jsonb_build_object('type', 'content_reported', 'report_id', v_id)
  );
  RETURN jsonb_build_object('report_id', v_id);
END;
$$;

-- Nama pelapor sengaja tidak dikembalikan ke pengurus.
CREATE OR REPLACE FUNCTION public.list_content_reports()
RETURNS TABLE (
  report_id UUID,
  target_type TEXT,
  target_id UUID,
  author_name TEXT,
  reason TEXT,
  note TEXT,
  excerpt TEXT,
  created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa melihat laporan.';
  END IF;
  RETURN QUERY
  SELECT r.id, r.target_type, r.target_id, app.user_display_name(r.author_user_id),
         r.reason, r.note, r.excerpt, r.created_at
  FROM app.content_reports r
  WHERE r.complex_id = v_complex_id AND r.status = 'open'
  ORDER BY r.created_at DESC
  LIMIT 100;
END;
$$;

CREATE OR REPLACE FUNCTION public.decide_content_report(p_report_id UUID, p_remove BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_rep app.content_reports%ROWTYPE;
  v_remove BOOLEAN := COALESCE(p_remove, FALSE);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa memutuskan laporan.';
  END IF;
  SELECT * INTO v_rep FROM app.content_reports
  WHERE id = p_report_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND OR v_rep.status <> 'open' THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING HINT = 'Laporan ini sudah diproses. Muat ulang halaman.';
  END IF;
  -- Pengurus tidak memutuskan laporan tentang dirinya bila ada pengurus lain.
  IF v_rep.author_user_id = v_user_id AND app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    RAISE EXCEPTION 'SELF_REPORT' USING HINT = 'Laporan ini tentang kiriman Anda. Minta pengurus lain yang memutuskan.';
  END IF;

  IF v_remove THEN
    IF v_rep.target_type = 'complaint' THEN
      UPDATE public.complaints SET is_hidden = TRUE
      WHERE id = v_rep.target_id AND complex_id = v_complex_id;
    ELSIF v_rep.target_type = 'complaint_author' AND v_rep.author_user_id IS NOT NULL THEN
      UPDATE public.complaints SET is_hidden = TRUE
      WHERE complex_id = v_complex_id AND reporter_user_id = v_rep.author_user_id AND is_hidden = FALSE;
      INSERT INTO app.content_restrictions (user_id, complex_id, restricted_until, created_by)
      VALUES (v_rep.author_user_id, v_complex_id, NOW() + INTERVAL '30 days', v_user_id)
      ON CONFLICT (user_id, complex_id) DO UPDATE
        SET restricted_until = EXCLUDED.restricted_until, created_by = EXCLUDED.created_by;
    ELSIF v_rep.target_type = 'announcement' THEN
      UPDATE public.announcements SET removed_at = NOW()
      WHERE id = v_rep.target_id AND complex_id = v_complex_id;
    END IF;
  END IF;

  -- Laporan lain untuk kiriman yang sama ikut selesai.
  UPDATE app.content_reports
  SET status = CASE WHEN v_remove THEN 'removed' ELSE 'dismissed' END,
      decided_by = v_user_id, decided_at = NOW()
  WHERE complex_id = v_complex_id AND status = 'open'
    AND (
      (target_type = v_rep.target_type AND target_id = v_rep.target_id)
      OR (v_rep.target_type = 'complaint_author' AND author_user_id = v_rep.author_user_id
          -- Pengirim dibatasi: semua keluhannya sudah tersembunyi.
          AND (target_type = 'complaint_author' OR (v_remove AND target_type = 'complaint')))
    );

  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'complaints',
          CASE
            WHEN NOT v_remove THEN 'Abaikan laporan kiriman'
            WHEN v_rep.target_type = 'announcement' THEN 'Hapus pengumuman yang dilaporkan'
            WHEN v_rep.target_type = 'complaint_author' THEN 'Batasi pengirim keluhan 30 hari'
            ELSE 'Sembunyikan keluhan yang dilaporkan'
          END,
          'content_reports', v_rep.id,
          jsonb_build_object('reason', replace(v_rep.reason, '_', ' '), 'description', v_rep.excerpt));

  IF v_remove AND v_rep.author_user_id IS DISTINCT FROM v_user_id THEN
    PERFORM app.notify_user(
      v_complex_id, v_rep.author_user_id,
      'Kiriman Anda tidak ditampilkan lagi',
      CASE v_rep.target_type
        WHEN 'announcement' THEN 'Pengumuman Anda dihapus karena melanggar syarat penggunaan.'
        WHEN 'complaint_author' THEN 'Karena melanggar syarat penggunaan, keluhan Anda hanya terlihat pengurus dan satpam selama 30 hari.'
        ELSE 'Keluhan Anda disembunyikan dari warga lain karena melanggar syarat penggunaan. Pengurus tetap bisa melihatnya.'
      END,
      jsonb_build_object('type', CASE WHEN v_rep.target_type = 'announcement' THEN 'announcement' ELSE 'complaint' END)
    );
  END IF;
  RETURN jsonb_build_object('report_id', v_rep.id, 'status', CASE WHEN v_remove THEN 'removed' ELSE 'dismissed' END);
END;
$$;

-- Salah menyembunyikan: keluhan tampil lagi dan batasan pengirimnya dicabut.
CREATE OR REPLACE FUNCTION public.restore_complaint(p_complaint_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_row public.complaints%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL OR NOT COALESCE(app.is_executive_committee(v_complex_id), FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa menampilkan lagi keluhan.';
  END IF;
  SELECT * INTO v_row FROM public.complaints
  WHERE id = p_complaint_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Keluhan tidak ditemukan.';
  END IF;
  IF v_row.reporter_user_id = v_user_id AND app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    RAISE EXCEPTION 'SELF_REPORT' USING HINT = 'Ini keluhan Anda sendiri. Minta pengurus lain yang memutuskan.';
  END IF;
  IF NOT v_row.is_hidden THEN
    RETURN jsonb_build_object('complaint_id', p_complaint_id, 'is_hidden', FALSE);
  END IF;
  UPDATE public.complaints SET is_hidden = FALSE WHERE id = p_complaint_id;
  DELETE FROM app.content_restrictions
  WHERE user_id = v_row.reporter_user_id AND complex_id = v_complex_id;
  INSERT INTO public.audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value)
  VALUES (v_complex_id, v_user_id, app.session_actor_label(v_complex_id), 'complaints',
          'Tampilkan lagi keluhan yang disembunyikan', 'complaints', p_complaint_id, '{}'::jsonb);
  RETURN jsonb_build_object('complaint_id', p_complaint_id, 'is_hidden', FALSE);
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Blokir dan syarat penggunaan
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.block_complaint_author(p_complaint_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_author UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  SELECT c.reporter_user_id INTO v_author FROM public.complaints c
  WHERE c.id = p_complaint_id AND c.complex_id = v_complex_id AND c.is_anonymous = FALSE;
  IF v_author IS NULL THEN
    RAISE EXCEPTION 'REPORT_TARGET_GONE' USING HINT = 'Kiriman ini sudah tidak ada.';
  END IF;
  IF v_author = v_user_id THEN
    RAISE EXCEPTION 'SELF_REPORT' USING HINT = 'Ini kiriman Anda sendiri.';
  END IF;
  INSERT INTO app.user_blocks (blocker_user_id, blocked_user_id, complex_id)
  VALUES (v_user_id, v_author, v_complex_id)
  ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('blocked_user_id', v_author);
END;
$$;

CREATE OR REPLACE FUNCTION public.unblock_user(p_user_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, app
AS $$
  DELETE FROM app.user_blocks
  WHERE blocker_user_id = public.current_app_user_id() AND blocked_user_id = p_user_id;
$$;

CREATE OR REPLACE FUNCTION public.accept_terms(p_version TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_user_id UUID := current_app_user_id();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  -- Versi = tanggal berlaku syarat. Rentangnya dibatasi supaya tabel ini tidak
  -- bisa diisi baris sembarang.
  IF COALESCE(p_version, '') !~ '^\d{4}-\d{2}-\d{2}$'
     OR p_version < '2026-12-01'
     OR p_version > to_char(NOW() + INTERVAL '31 days', 'YYYY-MM-DD') THEN
    RAISE EXCEPTION 'INVALID_INPUT';
  END IF;
  INSERT INTO app.terms_acceptances (user_id, version) VALUES (v_user_id, p_version)
  ON CONFLICT DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_my_content_safety()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT jsonb_build_object(
    'accepted_terms', COALESCE((
      SELECT jsonb_agg(DISTINCT t.version)
      FROM app.terms_acceptances t
      WHERE t.user_id = public.current_app_user_id()
    ), '[]'::jsonb),
    'blocked', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('user_id', b.blocked_user_id, 'name', app.user_display_name(b.blocked_user_id))
                       ORDER BY b.created_at DESC)
      FROM app.user_blocks b
      WHERE b.blocker_user_id = public.current_app_user_id()
    ), '[]'::jsonb)
  );
$$;

DO $$
DECLARE
  f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.moderate_complaint_photo(UUID, BOOLEAN)',
    'public.submit_content_report(TEXT, UUID, TEXT, TEXT)',
    'public.list_content_reports()',
    'public.decide_content_report(UUID, BOOLEAN)',
    'public.restore_complaint(UUID)',
    'public.block_complaint_author(UUID)',
    'public.unblock_user(UUID)',
    'public.accept_terms(TEXT)',
    'public.get_my_content_safety()'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0134', 'Foto keluhan dimoderasi, lapor, blokir, dan persetujuan syarat penggunaan')
ON CONFLICT (version) DO NOTHING;
