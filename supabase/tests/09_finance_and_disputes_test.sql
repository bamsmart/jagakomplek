-- supabase/tests/09_finance_and_disputes_test.sql
-- pgTAP regression tests for migration 0044 (T31).

BEGIN;
SELECT plan(5);

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_sub TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'role', 'authenticated', 'kind', 'user')::text,
    TRUE
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;
GRANT EXECUTE ON FUNCTION pg_temp.as_user(TEXT) TO PUBLIC;

SELECT pg_temp.as_user('f09_ketua');
SELECT complex_id AS cx FROM create_complex('Komplek T31', 'Ketua 9', '0811000099', 100000, 50000) \gset
RESET ROLE;

INSERT INTO bank_accounts (id, complex_id, holder_user_id, bank_name, account_number_masked, holder_name, holder_role_label)
VALUES
  ('90000000-0000-0000-0000-000000000301', :'cx', (SELECT id FROM users WHERE auth_uid = 'f09_ketua'), 'BCA', '****1111', 'Ketua 9', 'Ketua'),
  ('90000000-0000-0000-0000-000000000302', :'cx', (SELECT id FROM users WHERE auth_uid = 'f09_ketua'), 'Kas Tunai', '-', 'Ketua 9', 'Ketua');

INSERT INTO houses (id, complex_id, block, number, gang, unique_code, status) VALUES
  ('90000000-0000-0000-0000-000000000001', :'cx', 'E', '1', 'Gang 1', 41, 'occupied');

-- 1-2. Other income & account transfer
SELECT pg_temp.as_user('f09_ketua');
SELECT isnt(
  record_other_income('90000000-0000-0000-0000-000000000301', 'Sumbangan', 250000, 'Donasi warga')::UUID,
  NULL,
  'ketua dapat mencatat pemasukan lain'
);
SELECT lives_ok(
  $$SELECT create_account_transfer('90000000-0000-0000-0000-000000000301', '90000000-0000-0000-0000-000000000302', 100000, 'Tarik tunai kas')$$,
  'ketua dapat melakukan transfer antar rekening'
);

-- 3-4. Reconciliation & monthly book close
SELECT isnt(
  submit_reconciliation('90000000-0000-0000-0000-000000000301', 150000, 'Cocok')::UUID,
  NULL,
  'ketua dapat mengirim rekonsiliasi'
);
SELECT isnt(
  close_monthly_book((date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta') - INTERVAL '1 month')::DATE, 'Tutup buku bulan lalu')::UUID,
  NULL,
  'ketua dapat menutup buku bulanan'
);

-- 5. Ad-hoc fee creates bills
SELECT isnt(
  (create_ad_hoc_fee('Iuran 17-an', 50000, date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta')::date, 1, ARRAY['occupied'])->>'component_id')::UUID,
  NULL,
  'ketua dapat membuat iuran tambahan dan tagihan'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
