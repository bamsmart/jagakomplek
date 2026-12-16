-- Patroli "Keliling komplek" sebelum titik patroli disimpan.
--
-- Sebelum koordinator menyimpan titik patroli, aplikasi memakai satu titik
-- virtual "Keliling komplek" (id lokal `cp_keliling_<complex>`) supaya satpam
-- tetap bisa foto patroli sejak hari pertama. Titik itu tidak ada di tabel
-- checkpoints, jadi foto dari HP satpam gagal tersinkron karena
-- patrol_photos.checkpoint_id NOT NULL. Mulai 0077 foto seperti itu disimpan
-- dengan checkpoint_id = NULL (submit_patrol_photo_idempotent sudah
-- menerima NULL sejak 0015; foreign key tetap berlaku untuk nilai non-NULL).

ALTER TABLE public.patrol_photos
  ALTER COLUMN checkpoint_id DROP NOT NULL;

COMMENT ON COLUMN public.patrol_photos.checkpoint_id IS
  'Titik patroli. NULL = foto "Keliling komplek" sebelum ada titik patroli tersimpan.';

INSERT INTO public.schema_migrations (version, description)
VALUES ('0077', 'Foto patroli "Keliling komplek" boleh tanpa titik (patrol_photos.checkpoint_id nullable)')
ON CONFLICT (version) DO NOTHING;
