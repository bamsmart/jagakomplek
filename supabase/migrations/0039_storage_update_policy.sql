-- Migration 0039: Allow authenticated users/POS to UPDATE their own storage
-- objects (so `upsert: true` uploads never fail with 42501 RLS).

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_update ON storage.objects';
    EXECUTE '
      CREATE POLICY rls_storage_complex_update ON storage.objects
      FOR UPDATE TO authenticated
      USING (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (app.is_guard_session(current_user_complex_id()) OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''koordinator_keamanan''])))
          OR (bucket_id = ''payment-proofs'' AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          OR (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
      WITH CHECK (
        bucket_id IN (''patrol-photos'', ''selfies'', ''payment-proofs'', ''expense-receipts'', ''complaints'', ''avatars'')
        AND split_part(name, ''/'', 1) = current_user_complex_id()::text
        AND (
          (bucket_id IN (''patrol-photos'', ''selfies'') AND (app.is_guard_session(current_user_complex_id()) OR has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''koordinator_keamanan''])))
          OR (bucket_id = ''payment-proofs'' AND split_part(name, ''/'', 2) = current_app_user_id()::text)
          OR (bucket_id = ''expense-receipts'' AND has_committee_role(current_user_complex_id(), ARRAY[''ketua'', ''bendahara'']))
          OR (bucket_id IN (''complaints'', ''avatars'') AND (current_app_user_id() IS NOT NULL OR app.is_guard_session(current_user_complex_id())))
        )
      )
    ';
  END IF;
END $$;
