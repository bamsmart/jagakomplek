-- 0143_warga_lihat_wajah_satpam_bertugas.sql
-- Kartu "Satpam bertugas sekarang" menampilkan selfie absen, tetapi hanya
-- pengurus dan satpam yang boleh membuka bucket `selfies`. Warga biasa melihat
-- inisial nama saja.
--   * Warga boleh membuka selfie dari absen yang sedang berjalan di kompleknya.
--   * Selfie lama, absen yang sudah ditutup, dan absen yang dilaporkan
--     "Bukan saya" tetap tertutup untuk warga.

SET search_path = public, app;

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_on_duty_selfie_read ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_on_duty_selfie_read ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id = 'selfies'
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND (SELECT public.current_app_user_id()) IS NOT NULL
        AND EXISTS (
          SELECT 1 FROM public.attendance a
          WHERE a.complex_id = (SELECT public.current_user_complex_id())
            AND a.selfie_url = objects.name
            AND a.logout_at IS NULL
            AND a.hijack_reported_at IS NULL
            -- Absen yang lupa ditutup tidak membuka foto berhari-hari.
            AND a.login_at > NOW() - INTERVAL '24 hours'
        )
      )
    $pol$;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS attendance_open_selfie_idx
  ON public.attendance (complex_id, selfie_url) WHERE logout_at IS NULL;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0143', 'Warga melihat selfie satpam yang sedang bertugas')
ON CONFLICT (version) DO NOTHING;
