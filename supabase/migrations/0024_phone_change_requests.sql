-- Daftar permintaan ganti nomor WA untuk pengurus (ketua atau sekretaris).
-- Warga mengajukan lewat update_my_profile (0021); pengurus memutuskan lewat
-- review_phone_change (0021). Fungsi ini hanya membaca antreannya.

CREATE OR REPLACE FUNCTION list_phone_change_requests()
RETURNS TABLE (
  user_id UUID,
  full_name TEXT,
  house_label TEXT,
  current_phone TEXT,
  pending_phone TEXT,
  requested_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT has_committee_role(v_complex_id, ARRAY['ketua', 'sekretaris']) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya ketua atau sekretaris yang bisa melihat permintaan ganti nomor.';
  END IF;
  RETURN QUERY
  SELECT u.id, u.full_name,
         (SELECT h.block || '-' || h.number
            FROM house_members hm JOIN houses h ON h.id = hm.house_id
           WHERE hm.user_id = u.id AND hm.is_active
           ORDER BY hm.created_at LIMIT 1),
         u.phone, u.pending_phone, u.pending_phone_requested_at
  FROM users u
  WHERE u.complex_id = v_complex_id AND u.pending_phone IS NOT NULL AND u.is_active
  ORDER BY u.pending_phone_requested_at NULLS LAST;
END;
$$;

REVOKE ALL ON FUNCTION list_phone_change_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION list_phone_change_requests() TO authenticated;

INSERT INTO schema_migrations (version, description)
VALUES ('0024', 'Daftar permintaan ganti nomor WA untuk ketua/sekretaris')
ON CONFLICT (version) DO NOTHING;
