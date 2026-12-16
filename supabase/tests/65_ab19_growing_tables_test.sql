-- supabase/tests/65_ab19_growing_tables_test.sql
-- AB-19: pembersihan tabel yang tumbuh, sanggahan, umpan balik, laporan error.
BEGIN;
SELECT plan(16);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT, p_provider TEXT DEFAULT 'google.com')
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_sub, 'role', 'authenticated', 'email', p_sub || '@example.com',
    'email_verified', TRUE,
    'firebase', jsonb_build_object('sign_in_provider', p_provider))::text, TRUE);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT, TEXT) TO PUBLIC;

SELECT pg_temp.as_user('t65_ketua');
SELECT complex_id AS cx
FROM public.create_complex_v2(
  'Komplek T65', 'Ketua T65', '081265000101',
  'A', '01', 'occupied', 'BCA', '6512223334', 'Ketua T65',
  100000, 50000, 'op-t65-create'
) \gset
RESET ROLE;

SELECT id AS uid FROM public.users WHERE auth_uid = 't65_ketua' \gset
SELECT id AS house FROM public.houses WHERE complex_id = :'cx' LIMIT 1 \gset
SELECT id AS bank FROM public.bank_accounts WHERE complex_id = :'cx' LIMIT 1 \gset

INSERT INTO public.payments (id, complex_id, house_id, submitted_by, bank_account_id, billing_months,
  base_amount_idr, total_transfer_idr, status, rejection_reason)
VALUES ('65000000-0000-0000-0000-000000000001', :'cx', :'house', :'uid', :'bank',
  ARRAY['2026-11-01'::date], 100000, 100000, 'rejected', 'Bukti tidak jelas');

-- 1-3. Sanggahan pembayaran.
SELECT pg_temp.as_user('t65_ketua');
SELECT lives_ok($$SELECT public.submit_payment_dispute('65000000-0000-0000-0000-000000000001', 'Sudah transfer tanggal 2, mohon dicek')$$,
  '1. Sanggahan pertama diterima');
SELECT throws_ok($$SELECT public.submit_payment_dispute('65000000-0000-0000-0000-000000000001', 'Saya kirim lagi sanggahannya')$$,
  'P0001', 'DISPUTE_EXISTS', '2. Sanggahan kedua untuk pembayaran yang sama ditolak');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.payment_disputes WHERE payment_id = '65000000-0000-0000-0000-000000000001'),
  1, '3. Hanya satu sanggahan tersimpan');

-- 4-7. Umpan balik.
SELECT pg_temp.as_user('t65_ketua');
SELECT throws_ok($$SELECT public.submit_app_feedback(9, 'saran', 'Nilai aneh')$$,
  'P0001', 'INVALID_RATING', '4. Nilai di luar 1 sampai 5 ditolak');
SELECT lives_ok($$SELECT public.submit_app_feedback(NULL, 'saran', 'Tanpa nilai boleh')$$,
  '5. Umpan balik tanpa nilai tetap boleh');
SELECT public.submit_app_feedback(5, 'saran', 'Bagus ' || g) FROM generate_series(1, 2) g;
SELECT throws_ok($$SELECT public.submit_app_feedback(4, 'saran', 'Keempat')$$,
  'P0001', 'RATE_LIMITED', '6. Umpan balik keempat dalam sehari ditolak');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.app_feedback WHERE user_id = :'uid'), 3,
  '7. Tiga umpan balik tersimpan');

-- 8-11. Laporan error.
SELECT pg_temp.as_user('t65_tamu', 'anonymous');
SELECT lives_ok($$SELECT public.log_client_error('android', '1.0', '/', 'boom')$$,
  '8. Akun tamu tanpa komplek tidak mendapat error');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.client_errors WHERE auth_sub = 't65_tamu'), 0,
  '9. Laporan dari akun tamu tanpa komplek tidak disimpan');
SELECT pg_temp.as_user('t65_ketua');
SELECT public.log_client_error('android', '1.0', '/', 'boom');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.client_errors WHERE auth_sub = 't65_ketua'), 1,
  '10. Laporan dari anggota komplek tetap disimpan');
INSERT INTO public.client_errors (auth_sub, platform, error_message)
SELECT 'filler_' || g, 'android', 'x' FROM generate_series(1, 1000) g;
SELECT pg_temp.as_user('t65_ketua');
SELECT public.log_client_error('android', '1.0', '/', 'boom lagi');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.client_errors WHERE auth_sub = 't65_ketua'), 1,
  '11. Setelah 1.000 laporan dalam sejam, laporan baru diabaikan');

-- 12. Tulis langsung ke tabel ditolak.
SELECT pg_temp.as_user('t65_ketua');
SELECT throws_ok($$INSERT INTO public.client_errors (auth_sub, platform, error_message) VALUES ('t65_ketua', 'web', 'langsung')$$,
  '42501', NULL, '12. Tulis langsung ke client_errors ditolak');
RESET ROLE;

-- 13-15. Job pembersih.
INSERT INTO public.sync_queue_receipts (client_operation_id, complex_id, operation_type, server_received_at) VALUES
  ('65000000-0000-0000-0000-0000000000a1', :'cx', 't65_old', NOW() - INTERVAL '31 days'),
  ('65000000-0000-0000-0000-0000000000a2', :'cx', 't65_new', NOW() - INTERVAL '1 day');
INSERT INTO public.invite_preview_attempts (auth_sub, attempted_at) VALUES
  ('t65_old', NOW() - INTERVAL '8 days'),
  ('t65_new', NOW() - INTERVAL '1 day');
SELECT app.job_cleanup_growing_tables();
SELECT is((SELECT array_agg(operation_type ORDER BY operation_type) FROM public.sync_queue_receipts
           WHERE operation_type LIKE 't65_%'), ARRAY['t65_new'],
  '13. Tanda terima lebih dari 30 hari dihapus, yang baru tersisa');
SELECT is((SELECT array_agg(auth_sub ORDER BY auth_sub) FROM public.invite_preview_attempts
           WHERE auth_sub LIKE 't65_%'), ARRAY['t65_new'],
  '14. Percobaan buka undangan lebih dari 7 hari dihapus, yang baru tersisa');
SELECT ok(NOT has_function_privilege('authenticated', 'app.job_cleanup_growing_tables()', 'EXECUTE'),
  '15. Job pembersih tidak bisa dipanggil pengguna');

-- 16. Lima tabel terbesar.
SELECT is(jsonb_array_length(public.get_system_capacity_metrics_service() -> 'largest_tables'), 5,
  '16. Metrik kapasitas memuat lima tabel terbesar');

SELECT * FROM finish();
ROLLBACK;
