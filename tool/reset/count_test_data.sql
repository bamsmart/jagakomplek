-- Ringkasan isi database sebelum reset.
SELECT 'komplek' AS data, count(*) AS jumlah FROM public.complexes
UNION ALL SELECT 'akun warga/pengurus', count(*) FROM public.users
UNION ALL SELECT 'rumah', count(*) FROM public.houses
UNION ALL SELECT 'tagihan', count(*) FROM public.bills
UNION ALL SELECT 'pembayaran', count(*) FROM public.payments
UNION ALL SELECT 'satpam', count(*) FROM public.guards
UNION ALL SELECT 'HP pos', count(*) FROM public.pos_devices;
