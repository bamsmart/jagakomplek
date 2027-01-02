-- supabase/tests/99_wajib_update_dan_ringkasan_error_test.sql
-- Versi minimal aplikasi dan ringkasan error harian (0145).
BEGIN;
SELECT plan(13);

-- 1. Versi minimal
SET LOCAL ROLE anon;
SELECT is(public.get_min_app_build('android'), '{"min_build": 0}'::jsonb,
  'Awalnya tidak ada HP yang diwajibkan update, dan bisa dibaca sebelum login');
SELECT is(public.get_min_app_build('ios'), '{"min_build": 0}'::jsonb,
  'Platform lain tidak pernah diwajibkan');
SELECT throws_ok('SELECT * FROM public.app_min_builds', '42501', NULL,
  'Tabel tidak bisa dibaca langsung');
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT throws_ok('UPDATE public.app_min_builds SET min_build = 999999', '42501', NULL,
  'Pengguna tidak bisa mengubah versi minimal');
SELECT throws_ok('SELECT public.client_error_daily_report()', '42501', NULL,
  'Pengguna tidak bisa membaca ringkasan error');
RESET ROLE;
UPDATE public.app_min_builds SET min_build = 10024 WHERE platform = 'android';
SET LOCAL ROLE anon;
SELECT is(public.get_min_app_build('Android'), '{"min_build": 10024}'::jsonb,
  'Versi minimal yang diatur sampai ke HP');
RESET ROLE;

-- 2. Ringkasan error, hari WIB 10 Jan 2027 = 9 Jan 17.00 s.d. 10 Jan 17.00 UTC
INSERT INTO public.client_errors (auth_sub, platform, app_version, error_message, context, created_at) VALUES
  ('a', 'android', '1.1.5+10024', 'Null check operator used on a null value', '{"route":"/warga/tagihan"}', '2027-01-09 17:00+00'),
  ('b', 'android', '1.1.4+10022', 'Null check operator used on a null value', '{"route":"/warga/tagihan"}', '2027-01-10 16:59+00'),
  ('b', 'web', 'Budi 0812', 'Rahasia: Budi 081234567890', '{"route":"/gabung/KODE12"}', '2027-01-10 03:00+00'),
  ('a', 'android', '1.1.5+10024', 'Bad state: luar hari', '{"route":"/warga"}', '2027-01-09 16:59+00'),
  ('a', 'android', '1.1.5+10024', 'Bad state: luar hari', '{"route":"/warga"}', '2027-01-10 17:00+00');

CREATE TEMP TABLE t99 AS SELECT public.client_error_daily_report('2027-01-10') AS r;
SELECT is((SELECT r ->> 'total' FROM t99), '3', 'Batas hari memakai WIB');
SELECT is((SELECT r ->> 'accounts' FROM t99), '2', 'Jumlah akun terdampak');
SELECT is((SELECT r -> 'groups' -> 0 FROM t99),
  '{"kind":"Data kosong tidak tertangani","route":"/warga/tagihan","platform":"android","count":2,"accounts":2,"versions":["1.1.4+10022","1.1.5+10024"]}'::jsonb,
  'Error yang sama dikelompokkan, akun terbanyak di atas');
SELECT is((SELECT r -> 'groups' -> 1 FROM t99),
  '{"kind":"Lainnya","route":"-","platform":"web","count":1,"accounts":1,"versions":["-"]}'::jsonb,
  'Teks yang tidak dikenal, kode undangan, dan versi aneh tidak ditampilkan');
SELECT unalike((SELECT r::text FROM t99), '%Budi%', 'Nama warga tidak bocor');
SELECT unalike((SELECT r::text FROM t99), '%0812%', 'Nomor HP tidak bocor');
SELECT is((public.client_error_daily_report('2020-01-01') ->> 'total'), '0', 'Hari tanpa error');

SELECT * FROM finish();
ROLLBACK;
