-- TA-03: tambah satpam + gaji dalam satu transaksi, idempoten.
--
-- Sebelumnya aplikasi memanggil add_guard_quick lalu set_guard_rate terpisah.
-- Kalau panggilan kedua gagal, satpam ada tanpa gaji; menekan "Tambah" lagi
-- membuat satpam ganda. `add_guard()` menggabungkan keduanya:
--   * satu transaksi (gagal di gaji = satpam juga batal),
--   * `p_client_operation_id` yang sama mengembalikan satpam yang sama
--     (`replayed = TRUE`, PIN tidak dikirim ulang karena hanya hash yang
--     disimpan; buat PIN baru dari daftar satpam),
--   * nama + nomor HP yang sama dengan satpam aktif ditolak (`GUARD_EXISTS`).

ALTER TABLE public.guards
  ADD COLUMN IF NOT EXISTS creation_op_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS guards_complex_creation_op_uidx
  ON public.guards (complex_id, creation_op_id)
  WHERE creation_op_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.add_guard(
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent',
  p_initial_pin TEXT DEFAULT NULL,
  p_base_salary_idr BIGINT DEFAULT NULL,
  p_reserve_shift_rate_idr BIGINT DEFAULT NULL,
  p_client_operation_id TEXT DEFAULT NULL
)
RETURNS TABLE (guard_id UUID, initial_pin TEXT, invite_code TEXT, replayed BOOLEAN)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_op TEXT := NULLIF(trim(coalesce(p_client_operation_id, '')), '');
  v_existing UUID;
  v_phone TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_new RECORD;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang dapat menambah satpam.';
  END IF;
  IF v_op IS NOT NULL AND length(v_op) > 80 THEN
    RAISE EXCEPTION 'INVALID_OPERATION_ID';
  END IF;

  -- Satu penambahan satpam per komplek pada satu waktu: dua ketukan cepat
  -- atau dua pengurus bersamaan tidak lolos cek ganda.
  PERFORM pg_advisory_xact_lock(hashtext('add_guard:' || v_complex_id::text));

  IF v_op IS NOT NULL THEN
    SELECT g.id INTO v_existing FROM guards g
    WHERE g.complex_id = v_complex_id AND g.creation_op_id = v_op;
    IF FOUND THEN
      RETURN QUERY SELECT v_existing, NULL::TEXT,
        (SELECT ci.code FROM complex_invites ci
         WHERE ci.guard_id = v_existing ORDER BY ci.created_at DESC LIMIT 1),
        TRUE;
      RETURN;
    END IF;
  END IF;

  IF length(v_phone) >= 9 AND EXISTS (
    SELECT 1 FROM guards g JOIN users u ON u.id = g.user_id
    WHERE g.complex_id = v_complex_id
      AND g.is_active
      AND lower(trim(u.full_name)) = lower(trim(coalesce(p_full_name, '')))
      AND regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g') = v_phone
  ) THEN
    RAISE EXCEPTION 'GUARD_EXISTS'
      USING HINT = 'Satpam dengan nama dan nomor HP ini sudah terdaftar. Buka daftar satpam.';
  END IF;

  SELECT * INTO v_new FROM public.add_guard_quick(
    p_full_name, p_phone, p_phone_mode, p_guard_type, p_initial_pin);

  IF v_op IS NOT NULL THEN
    UPDATE guards SET creation_op_id = v_op WHERE id = v_new.guard_id;
  END IF;

  IF p_base_salary_idr IS NOT NULL OR p_reserve_shift_rate_idr IS NOT NULL THEN
    PERFORM public.set_guard_rate(
      v_new.guard_id,
      coalesce(p_base_salary_idr, 0),
      coalesce(p_reserve_shift_rate_idr, 0));
  END IF;

  RETURN QUERY SELECT v_new.guard_id, v_new.initial_pin, v_new.invite_code, FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.add_guard(TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_guard(TEXT, TEXT, TEXT, TEXT, TEXT, BIGINT, BIGINT, TEXT)
  TO authenticated, service_role;
