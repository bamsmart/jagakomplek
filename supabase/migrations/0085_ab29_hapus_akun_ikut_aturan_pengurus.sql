-- 0085_ab29_hapus_akun_ikut_aturan_pengurus.sql
-- AB-29: hapus akun mengikuti aturan berhenti jadi pengurus.
--
-- 1. `app.assert_can_leave_committee(complex, user)`: cek yang sama dengan
--    resign_from_committee (LAST_COMMITTEE, LAST_KETUA, HANDOVER_IN_PROGRESS).
--    Pengecualian: komplek yang tidak punya warga aktif lain tetap bisa
--    dihapus akunnya, supaya pendiri komplek kosong tidak terkunci.
-- 2. `request_account_deletion` menjalankan cek itu untuk setiap komplek
--    tempat dia menjabat, mengakhiri jabatan dengan benar (is_active = FALSE),
--    dan memberi tahu pengurus lain bila yang dihapus adalah pengurus.
-- 3. Nama asli pengurus disimpan di tabel tertutup
--    `app.deleted_officer_records` (hanya service role) untuk keperluan
--    pembukuan, sebelum data pribadinya dianonimkan.

CREATE TABLE IF NOT EXISTS app.deleted_officer_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL,
  user_id UUID NOT NULL,
  full_name TEXT NOT NULL,
  role_codes TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  deleted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
REVOKE ALL ON app.deleted_officer_records FROM PUBLIC, anon, authenticated;
GRANT SELECT ON app.deleted_officer_records TO service_role;

CREATE OR REPLACE FUNCTION app.assert_can_leave_committee(p_complex_id UUID, p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
BEGIN
  -- Komplek tanpa warga aktif lain: tidak ada yang bisa dirugikan.
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.complex_id = p_complex_id AND u.id <> p_user_id
      AND u.is_active = TRUE AND u.is_approved = TRUE
  ) THEN
    RETURN;
  END IF;

  IF app.is_executive_member(p_complex_id, p_user_id)
     AND NOT app.has_other_executive_committee(p_complex_id, p_user_id) THEN
    RAISE EXCEPTION 'LAST_COMMITTEE'
      USING HINT = 'Anda pengurus terakhir yang bisa mengatur komplek. Ajak pengurus lain dulu sebelum menghapus akun.';
  END IF;

  IF app.active_term_id(p_complex_id, p_user_id, 'ketua') IS NOT NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.committee_terms ct
       JOIN public.committee_roles cr ON cr.id = ct.role_id
       JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
       WHERE ct.complex_id = p_complex_id
         AND ct.user_id <> p_user_id
         AND cr.code = 'ketua'
         AND ct.is_active = TRUE
         AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
     ) THEN
    RAISE EXCEPTION 'LAST_KETUA'
      USING HINT = 'Komplek tidak boleh tanpa ketua. Serahkan jabatan ketua dulu sebelum menghapus akun.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.committee_handovers h
    WHERE h.complex_id = p_complex_id
      AND (h.from_user_id = p_user_id OR h.to_user_id = p_user_id)
      AND h.status = ANY(app.handover_active_statuses())
  ) THEN
    RAISE EXCEPTION 'HANDOVER_IN_PROGRESS'
      USING HINT = 'Selesaikan atau batalkan serah terima jabatan dulu sebelum menghapus akun.';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION app.assert_can_leave_committee(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.request_account_deletion()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_sub TEXT := app.current_sub();
  v_user RECORD;
  v_roles TEXT[];
BEGIN
  IF v_sub IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  -- Periksa semua komplek dulu; jangan hapus sebagian.
  FOR v_user IN
    SELECT id, complex_id FROM public.users WHERE auth_uid = v_sub
  LOOP
    IF EXISTS (
      SELECT 1 FROM public.committee_terms ct
      WHERE ct.complex_id = v_user.complex_id AND ct.user_id = v_user.id AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    ) THEN
      PERFORM app.assert_can_leave_committee(v_user.complex_id, v_user.id);
    END IF;
  END LOOP;

  -- Simpan catatan keuangan & audit, hapus data pribadi (UU PDP).
  FOR v_user IN
    SELECT id, complex_id, full_name FROM public.users WHERE auth_uid = v_sub
  LOOP
    SELECT coalesce(array_agg(DISTINCT cr.code), ARRAY[]::TEXT[]) INTO v_roles
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = v_user.complex_id AND ct.user_id = v_user.id AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

    IF coalesce(array_length(v_roles, 1), 0) > 0 THEN
      INSERT INTO app.deleted_officer_records (complex_id, user_id, full_name, role_codes)
      VALUES (v_user.complex_id, v_user.id, coalesce(v_user.full_name, ''), v_roles);

      PERFORM app.notify_committee(
        v_user.complex_id, ARRAY[v_user.id],
        'Pengurus menghapus akun',
        format('%s menghapus akunnya dan berhenti dari jabatan %s.',
          coalesce(nullif(trim(v_user.full_name), ''), 'Seorang pengurus'),
          array_to_string(v_roles, ', ')),
        jsonb_build_object('type', 'committee_account_deleted', 'user_id', v_user.id)
      );
    END IF;

    DELETE FROM public.push_tokens WHERE user_id = v_user.id;
    PERFORM app.end_committee_terms(v_user.complex_id, v_user.id);
    UPDATE public.committee_terms
    SET end_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
    WHERE user_id = v_user.id AND end_date IS NULL;

    UPDATE public.users
    SET full_name = 'Mantan Warga',
        phone = '',
        email = NULL,
        auth_uid = NULL,
        is_active = FALSE
    WHERE id = v_user.id;

    INSERT INTO public.audit_logs (
      complex_id, actor_user_id, actor_label, module, action, target_table, target_id, new_value
    ) VALUES (
      v_user.complex_id, v_user.id, 'Mantan Warga', 'privasi',
      'Permintaan hapus akun & anonimisasi data pribadi (UU PDP)',
      'users', v_user.id,
      jsonb_build_object('anonymized', TRUE, 'ended_roles', to_jsonb(v_roles))
    );
  END LOOP;

  DELETE FROM public.user_active_complex WHERE auth_uid = v_sub;
END;
$$;

REVOKE ALL ON FUNCTION public.request_account_deletion() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_account_deletion() TO authenticated;
