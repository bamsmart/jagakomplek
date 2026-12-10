-- 0022_rotate_join_code.sql
-- Onboarding Tahap 6.3 (UC-10): ketua bisa mengganti kode komplek kalau link
-- warga tersebar ke orang yang tidak berhak. Kode lama langsung tidak berlaku;
-- pendaftaran yang sudah masuk tetap ada dan tetap perlu disetujui.

CREATE OR REPLACE FUNCTION rotate_join_code()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_old TEXT;
  v_code TEXT;
  i INTEGER;
BEGIN
  IF v_complex_id IS NULL OR NOT has_committee_role(v_complex_id, ARRAY['ketua']) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya ketua yang bisa mengganti kode komplek.';
  END IF;
  SELECT join_code INTO v_old FROM complexes WHERE id = v_complex_id FOR UPDATE;
  FOR i IN 1..20 LOOP
    v_code := generate_join_code(6);
    EXIT WHEN v_code <> coalesce(v_old, '')
      AND NOT EXISTS (SELECT 1 FROM complexes WHERE join_code = v_code);
    v_code := NULL;
  END LOOP;
  IF v_code IS NULL THEN
    RAISE EXCEPTION 'CODE_GENERATION_FAILED' USING HINT = 'Coba lagi sebentar.';
  END IF;
  UPDATE complexes
  SET join_code = v_code, resident_link_shared_at = NULL
  WHERE id = v_complex_id;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action,
                          target_table, target_id, old_value, new_value)
  VALUES (v_complex_id, current_app_user_id(), 'Ketua', 'setup', 'Ganti kode komplek',
          'complexes', v_complex_id, to_jsonb(v_old), to_jsonb(v_code));
  RETURN v_code;
END;
$$;

REVOKE ALL ON FUNCTION rotate_join_code() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION rotate_join_code() TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0022', 'Ketua bisa mengganti kode komplek (link warga)')
ON CONFLICT (version) DO NOTHING;
