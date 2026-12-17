-- 0120_peringatan_rumah_ganda_pengurus.sql
-- Peringatan rumah ganda di dasbor ketua (lihat docs/usecase/Onboarding.md, K4).
--
-- Sejak 0118, satu rumah hanya boleh satu pengurus. Pengurus yang sudah
-- serumah sebelum aturan itu ada tidak diubah otomatis, karena membetulkannya
-- berarti memberhentikan salah satu pengurus atau mengganti rumahnya, dan itu
-- keputusan ketua. Fungsi ini hanya MEMBACA: ia mendaftar rumah yang dipakai
-- dua pengurus aktif atau lebih, beserta nama dan jabatan masing-masing, agar
-- dasbor pengurus inti bisa menampilkan peringatan. Tidak ada data yang diubah.
--
-- "Memakai rumah" memakai definisi yang sama dengan app.house_committee_holder
-- (0118): anggota rumah aktif, atau pendaftaran rumahnya masih menunggu.
-- Blok dan nomor dibandingkan setelah dinormalkan, jadi "a-1" dan "A-01"
-- dianggap rumah yang sama.

CREATE OR REPLACE FUNCTION public.list_shared_committee_houses()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus inti yang bisa melihat peringatan ini.';
  END IF;

  RETURN coalesce((
    WITH officers AS (
      SELECT DISTINCT ON (u.id)
             u.id AS user_id, u.full_name,
             coalesce(cr.display_name, cr.code) AS role_label,
             cr.code = 'ketua' AS is_ketua
      FROM committee_terms ct
      JOIN committee_roles cr ON cr.id = ct.role_id
      JOIN users u ON u.id = ct.user_id AND u.is_active = TRUE
      WHERE ct.complex_id = v_complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      ORDER BY u.id, cr.code = 'ketua' DESC, cr.code
    ),
    officer_houses AS (
      SELECT o.user_id, o.full_name, o.role_label, o.is_ketua,
             app.normalize_house_block(h.block) AS b,
             app.normalize_house_number(h.number) AS n,
             h.block AS raw_block, h.number AS raw_number
      FROM officers o
      JOIN house_members hm ON hm.user_id = o.user_id
       AND hm.complex_id = v_complex_id AND hm.is_active = TRUE
      JOIN houses h ON h.id = hm.house_id
      UNION
      SELECT o.user_id, o.full_name, o.role_label, o.is_ketua,
             app.normalize_house_block(coalesce(h.block, rr.proposed_block)),
             app.normalize_house_number(coalesce(h.number, rr.proposed_number)),
             coalesce(h.block, rr.proposed_block),
             coalesce(h.number, rr.proposed_number)
      FROM officers o
      JOIN registration_requests rr ON rr.user_id = o.user_id
       AND rr.complex_id = v_complex_id AND rr.status = 'pending'
      LEFT JOIN houses h ON h.id = rr.house_id
    ),
    per_officer AS (
      -- Satu baris per pengurus per rumah, walau tercatat lewat dua jalur.
      SELECT DISTINCT ON (b, n, user_id)
             b, n, user_id, full_name, role_label, is_ketua, raw_block, raw_number
      FROM officer_houses
      WHERE b IS NOT NULL AND b <> '' AND n IS NOT NULL AND n <> ''
      ORDER BY b, n, user_id
    ),
    shared AS (
      SELECT b, n,
             min(upper(trim(raw_block))) || '-' || min(trim(raw_number)) AS house_label,
             jsonb_agg(
               jsonb_build_object(
                 'user_id', user_id,
                 'full_name', full_name,
                 'role_label', role_label
               )
               ORDER BY is_ketua DESC, full_name
             ) AS officers
      FROM per_officer
      GROUP BY b, n
      HAVING count(*) >= 2
    )
    SELECT jsonb_agg(
             jsonb_build_object('house_label', house_label, 'officers', officers)
             ORDER BY house_label
           )
    FROM shared
  ), '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.list_shared_committee_houses() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_shared_committee_houses() TO authenticated;

COMMENT ON FUNCTION public.list_shared_committee_houses() IS
  'Hanya baca. Rumah yang dipakai dua pengurus aktif atau lebih, untuk peringatan di dasbor pengurus inti (0120).';

INSERT INTO public.schema_migrations (version, description)
VALUES ('0120', 'Peringatan rumah ganda pengurus di dasbor ketua (hanya baca)')
ON CONFLICT (version) DO NOTHING;
