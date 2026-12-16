-- Menghapus semua akun Supabase Auth (identitas, sesi, dan token ikut
-- terhapus lewat foreign key bawaan Supabase). Akun login Firebase tidak
-- disentuh. Dipanggil oleh tool/reset/reset_staging.sh.
\set ON_ERROR_STOP 1
BEGIN;
DELETE FROM auth.users;
COMMIT;
