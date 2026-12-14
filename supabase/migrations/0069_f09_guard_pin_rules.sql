-- 0069_f09_guard_pin_rules.sql
-- F-09 (lanjutan 0058): PIN satpam yang diatur pengurus.
--   - aturan PIN lemah dipusatkan di app.is_weak_pin: angka kembar, urut naik/turun,
--     pola berulang (121212, 123123), daftar lama, dan 6 angka terakhir nomor HP satpam
--   - PIN tidak boleh sama dengan PIN satpam aktif lain di komplek yang sama (PIN_IN_USE),
--     karena di HP pos satpam memilih namanya lalu memasukkan PIN
--   - batas 10 kali atur/reset PIN per pengurus per jam (RATE_LIMITED)
--   - PIN acak juga dicek supaya tidak sama dengan satpam lain

-- ---------------------------------------------------------------------------
-- 1. Aturan PIN lemah
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.is_weak_pin(p_pin TEXT, p_phone TEXT DEFAULT NULL)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app
AS $$
DECLARE
  v_pin TEXT := coalesce(p_pin, '');
  v_digits TEXT := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_up BOOLEAN := TRUE;
  v_down BOOLEAN := TRUE;
  i INTEGER;
BEGIN
  IF v_pin !~ '^[0-9]{6}$' THEN
    RETURN TRUE;
  END IF;
  -- Daftar lama dari generate_safe_pin / validate_guard_pin.
  IF v_pin IN ('012345', '543210', '112233', '332211', '102030', '010203') THEN
    RETURN TRUE;
  END IF;
  -- Angka kembar (000000) dan urut naik/turun (123456, 987654).
  FOR i IN 2..6 LOOP
    IF substr(v_pin, i, 1)::int <> substr(v_pin, i - 1, 1)::int + 1 THEN
      v_up := FALSE;
    END IF;
    IF substr(v_pin, i, 1)::int <> substr(v_pin, i - 1, 1)::int - 1 THEN
      v_down := FALSE;
    END IF;
  END LOOP;
  IF v_up OR v_down THEN
    RETURN TRUE;
  END IF;
  -- Pola berulang: aaaaaa, ababab, abcabc.
  IF v_pin = repeat(substr(v_pin, 1, 1), 6)
     OR v_pin = repeat(substr(v_pin, 1, 2), 3)
     OR v_pin = repeat(substr(v_pin, 1, 3), 2) THEN
    RETURN TRUE;
  END IF;
  -- 6 angka terakhir nomor HP satpam itu sendiri.
  IF length(v_digits) >= 6 AND v_pin = right(v_digits, 6) THEN
    RETURN TRUE;
  END IF;
  RETURN FALSE;
END;
$$;

CREATE OR REPLACE FUNCTION app.validate_guard_pin(p_pin TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app
AS $$
DECLARE
  v_pin TEXT := trim(coalesce(p_pin, ''));
BEGIN
  IF v_pin !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'INVALID_PIN_FORMAT'
      USING HINT = 'PIN satpam harus terdiri dari tepat 6 angka.';
  END IF;
  IF app.is_weak_pin(v_pin) THEN
    RAISE EXCEPTION 'WEAK_PIN'
      USING HINT = 'PIN terlalu mudah ditebak (contoh: 123456, 121212 atau angka kembar). Pilih 6 angka lain.';
  END IF;
  RETURN v_pin;
END;
$$;

-- True when another active guard in the complex already uses this PIN.
CREATE OR REPLACE FUNCTION app.guard_pin_in_use(
  p_complex_id UUID,
  p_pin TEXT,
  p_exclude_guard_id UUID DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
  SELECT EXISTS (
    SELECT 1 FROM guards g
    WHERE g.complex_id = p_complex_id
      AND g.is_active = TRUE
      AND g.pin_hash IS NOT NULL
      AND (p_exclude_guard_id IS NULL OR g.id <> p_exclude_guard_id)
      AND crypt(p_pin, g.pin_hash) = g.pin_hash
  );
$$;

-- Pick a PIN for a guard: the custom one after all checks, or a fresh random
-- one that no other active guard in the complex uses.
CREATE OR REPLACE FUNCTION app.choose_guard_pin(
  p_complex_id UUID,
  p_custom_pin TEXT,
  p_phone TEXT,
  p_exclude_guard_id UUID DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_custom TEXT := nullif(trim(coalesce(p_custom_pin, '')), '');
  v_pin TEXT;
  v_try INTEGER := 0;
BEGIN
  IF v_custom IS NOT NULL THEN
    v_pin := app.validate_guard_pin(v_custom);
    IF app.is_weak_pin(v_pin, p_phone) THEN
      RAISE EXCEPTION 'WEAK_PIN'
        USING HINT = 'PIN tidak boleh sama dengan 6 angka terakhir nomor HP satpam.';
    END IF;
    IF app.guard_pin_in_use(p_complex_id, v_pin, p_exclude_guard_id) THEN
      RAISE EXCEPTION 'PIN_IN_USE'
        USING HINT = 'PIN ini sudah dipakai satpam lain di komplek ini. Pilih 6 angka lain.';
    END IF;
    RETURN v_pin;
  END IF;
  LOOP
    v_try := v_try + 1;
    v_pin := app.generate_safe_pin();
    EXIT WHEN NOT app.is_weak_pin(v_pin, p_phone)
          AND NOT app.guard_pin_in_use(p_complex_id, v_pin, p_exclude_guard_id);
    IF v_try >= 20 THEN
      RAISE EXCEPTION 'PIN_GENERATION_FAILED';
    END IF;
  END LOOP;
  RETURN v_pin;
END;
$$;

REVOKE ALL ON FUNCTION app.is_weak_pin(TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app.guard_pin_in_use(UUID, TEXT, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app.choose_guard_pin(UUID, TEXT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.is_weak_pin(TEXT, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.guard_pin_in_use(UUID, TEXT, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION app.choose_guard_pin(UUID, TEXT, TEXT, UUID) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. add_guard_quick: PIN awal lewat app.choose_guard_pin
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.add_guard_quick(
  p_full_name TEXT,
  p_phone TEXT DEFAULT '',
  p_phone_mode TEXT DEFAULT 'post_shared',
  p_guard_type TEXT DEFAULT 'permanent',
  p_initial_pin TEXT DEFAULT NULL
)
RETURNS TABLE (guard_id UUID, initial_pin TEXT, invite_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
#variable_conflict use_column
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := gen_random_uuid();
  v_guard_id UUID := gen_random_uuid();
  v_pin TEXT;
  v_code TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang dapat menambah satpam.';
  END IF;
  IF length(trim(coalesce(p_full_name, ''))) < 3 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;

  v_pin := app.choose_guard_pin(v_complex_id, p_initial_pin, p_phone, NULL);

  INSERT INTO users (id, complex_id, full_name, phone, primary_role, is_approved)
  VALUES (v_user_id, v_complex_id, trim(p_full_name), coalesce(p_phone, ''), 'satpam', TRUE);

  INSERT INTO guards (id, complex_id, user_id, guard_type, phone_mode, pin_hash, join_date)
  VALUES (v_guard_id, v_complex_id, v_user_id, p_guard_type, p_phone_mode,
          crypt(v_pin, gen_salt('bf')), (NOW() AT TIME ZONE 'Asia/Jakarta')::date);

  IF p_phone_mode = 'personal' THEN
    LOOP
      v_code := generate_join_code(8);
      EXIT WHEN NOT EXISTS (SELECT 1 FROM complex_invites WHERE code = v_code);
    END LOOP;
    INSERT INTO complex_invites (complex_id, code, kind, guard_id, created_by)
    VALUES (v_complex_id, v_code, 'satpam', v_guard_id, current_app_user_id());
    RETURN QUERY SELECT v_guard_id, NULL::TEXT, v_code;
  ELSE
    RETURN QUERY SELECT v_guard_id, v_pin, NULL::TEXT;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. reset_guard_pin: batas per jam, PIN unik di komplek, cek nomor HP
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reset_guard_pin(
  p_guard_id UUID,
  p_new_pin TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, extensions
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_actor UUID := current_app_user_id();
  v_custom_pin TEXT := nullif(trim(coalesce(p_new_pin, '')), '');
  v_phone TEXT;
  v_new_pin TEXT;
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengatur atau mereset PIN satpam.';
  END IF;

  SELECT u.phone INTO v_phone
  FROM guards g
  LEFT JOIN users u ON u.id = g.user_id
  WHERE g.id = p_guard_id AND g.complex_id = v_complex_id
  FOR UPDATE OF g;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'GUARD_NOT_FOUND';
  END IF;

  PERFORM app.check_rate_limit('reset_guard_pin:' || coalesce(v_actor::text, 'x'), 10, INTERVAL '1 hour');

  v_new_pin := app.choose_guard_pin(v_complex_id, v_custom_pin, v_phone, p_guard_id);

  UPDATE guards
  SET pin_hash = crypt(v_new_pin, gen_salt('bf')),
      failed_pin_attempts = 0,
      pin_locked_at = NULL,
      pin_locked_until = NULL,
      pin_updated_at = NOW()
  WHERE id = p_guard_id AND complex_id = v_complex_id;

  -- Tanpa PIN di log.
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id)
  VALUES (
    v_complex_id,
    v_actor,
    COALESCE((SELECT full_name FROM users WHERE id = v_actor), 'Pengurus'),
    'satpam',
    CASE WHEN v_custom_pin IS NOT NULL THEN 'Atur PIN satpam' ELSE 'Reset PIN satpam' END,
    'guards',
    p_guard_id
  );

  RETURN v_new_pin;
END;
$$;
