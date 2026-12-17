-- 0125: Pengurus bisa mengubah nama perumahan/komplek.
--
-- Nama komplek (complexes.name) hanya diisi saat komplek dibuat. Kebijakan
-- RLS untuk mengubah tabel complexes sudah dicabut (0015), jadi perubahan
-- nama lewat RPC ini saja:
--   - hanya pengurus pengelola aktif (app.is_executive_committee: ketua,
--     sekretaris, bendahara, koordinator keamanan; pemeriksa kas hanya bila
--     auditor_can_manage dinyalakan);
--   - nama 3 sampai 80 huruf, spasi berlebih dirapikan;
--   - paling banyak 5 kali per hari per komplek;
--   - setiap perubahan tercatat di audit_logs dengan nama lama dan baru.

CREATE OR REPLACE FUNCTION public.rename_complex(p_name TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_name TEXT := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_old TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang bisa mengubah nama perumahan.';
  END IF;
  IF length(v_name) < 3 OR length(v_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_COMPLEX_NAME'
      USING HINT = 'Nama perumahan 3 sampai 80 huruf.';
  END IF;

  SELECT name INTO v_old FROM complexes WHERE id = v_complex_id FOR UPDATE;
  IF v_old IS NOT DISTINCT FROM v_name THEN
    RETURN jsonb_build_object('name', v_name, 'changed', FALSE);
  END IF;

  BEGIN
    PERFORM app.check_rate_limit('rename_complex:' || v_complex_id::text, 5, INTERVAL '1 day');
  EXCEPTION WHEN raise_exception THEN
    RAISE EXCEPTION 'RATE_LIMITED'
      USING HINT = 'Nama perumahan paling banyak diubah 5 kali sehari. Coba lagi besok.';
  END;

  UPDATE complexes SET name = v_name WHERE id = v_complex_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id,
    action, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id,
    coalesce((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'settings', 'complexes', v_complex_id,
    format('Ubah nama perumahan → %s', v_name),
    jsonb_build_object('name', v_old),
    jsonb_build_object('name', v_name)
  );

  RETURN jsonb_build_object('name', v_name, 'changed', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.rename_complex(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rename_complex(TEXT) TO authenticated;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0125', 'Pengurus bisa mengubah nama perumahan (rename_complex) dengan audit log')
ON CONFLICT (version) DO NOTHING;
