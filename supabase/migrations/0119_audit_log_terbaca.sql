-- 0119: Riwayat perubahan pengurus (audit log) yang terbaca.
--
-- Masalah yang dilihat pengurus di layar Committee Audit Log:
--   1. Satu perubahan rumah tercatat dua kali: sekali sebagai "UPDATE" mentah dari
--      pemicu umum log_audit_event (0002), sekali sebagai catatan RPC yang terbaca.
--   2. Catatan "UPDATE" berisi seluruh baris (id, complex_id, created_at, unique_code, ...).
--   3. Judul "Ubah data rumah G-1" tidak menyebut alamat barunya.
--   4. Pelaku tertulis "Pengurus" saja, bukan nama orangnya.
--   5. Nomor HP calon pengurus tercatat utuh.
--
-- Perbaikan di sini:
--   a. log_audit_event hanya menyimpan kolom yang berubah (tanpa id, complex_id,
--      created_at, updated_at), menulis judul berbahasa Indonesia, dan tidak menulis
--      apa pun bila yang berubah hanya kolom pembukuan.
--   b. Untuk rumah dan pembayaran, pemicunya ditunda sampai akhir transaksi. Bila RPC
--      sudah menulis catatan terbaca untuk data yang sama di transaksi itu, catatan
--      mentah tidak ditulis lagi.
--   c. Sebelum catatan masuk, label pelaku umum ("Pengurus", "Ketua", dst.) diganti
--      nama pelakunya, dan nilai berkunci "phone" disamarkan jadi 4 digit terakhir.
--   d. update_house_details menulis "Ubah data rumah G-1 → G-3".
--
-- Catatan lama tidak diubah (audit_logs hanya boleh ditambah). Aplikasi menampilkan
-- catatan lama dengan rapi: lihat lib/ui/features/pengurus/audit_log_format.dart.

-- ---------------------------------------------------------------------------
-- 1. Penyamar nomor HP di nilai JSON audit.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.audit_mask_phones(p_value JSONB)
RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, app
AS $$
DECLARE
  v_out JSONB;
  v_key TEXT;
  v_val JSONB;
  v_digits TEXT;
BEGIN
  IF p_value IS NULL THEN
    RETURN NULL;
  END IF;
  IF jsonb_typeof(p_value) = 'array' THEN
    SELECT coalesce(jsonb_agg(app.audit_mask_phones(e.value) ORDER BY e.ord), '[]'::jsonb)
    INTO v_out
    FROM jsonb_array_elements(p_value) WITH ORDINALITY AS e(value, ord);
    RETURN v_out;
  END IF;
  IF jsonb_typeof(p_value) <> 'object' THEN
    RETURN p_value;
  END IF;
  v_out := '{}'::jsonb;
  FOR v_key, v_val IN SELECT j.key, j.value FROM jsonb_each(p_value) j LOOP
    IF lower(v_key) LIKE '%phone%' AND jsonb_typeof(v_val) = 'string' THEN
      v_digits := regexp_replace(v_val #>> '{}', '[^0-9]', '', 'g');
      IF length(v_digits) >= 6 THEN
        v_val := to_jsonb('••••' || right(v_digits, 4));
      END IF;
    ELSE
      v_val := app.audit_mask_phones(v_val);
    END IF;
    v_out := v_out || jsonb_build_object(v_key, v_val);
  END LOOP;
  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION app.audit_mask_phones(JSONB) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Rapikan setiap catatan sebelum masuk.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.tidy_audit_log_before_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_name TEXT;
BEGIN
  IF NEW.actor_user_id IS NOT NULL
     AND NEW.actor_label IN ('Pengurus', 'Ketua', 'Satpam/Pengurus',
                             'Warga/Pengurus', 'Pemilik/Pengurus') THEN
    SELECT nullif(trim(u.full_name), '') INTO v_name
    FROM users u WHERE u.id = NEW.actor_user_id;
    NEW.actor_label := coalesce(v_name, NEW.actor_label);
  END IF;

  NEW.old_value := app.audit_mask_phones(NEW.old_value);
  NEW.new_value := app.audit_mask_phones(NEW.new_value);

  -- Catatan dari RPC (bukan dari log_audit_event) menandai datanya sudah tercatat
  -- terbaca di transaksi ini, supaya pemicu tertunda tidak menulis versi mentahnya.
  IF coalesce(current_setting('app.audit_auto', TRUE), '') <> '1'
     AND NEW.target_id IS NOT NULL THEN
    PERFORM set_config(
      'app.audited_targets',
      coalesce(current_setting('app.audited_targets', TRUE), '') || NEW.target_id::text || ',',
      TRUE
    );
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION app.tidy_audit_log_before_insert() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_audit_logs_tidy ON public.audit_logs;
CREATE TRIGGER trg_audit_logs_tidy
BEFORE INSERT ON public.audit_logs
FOR EACH ROW EXECUTE FUNCTION app.tidy_audit_log_before_insert();

-- ---------------------------------------------------------------------------
-- 3. Pemicu umum: hanya kolom yang berubah, judul terbaca, tanpa ganda.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.log_audit_event()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_skip CONSTANT TEXT[] := ARRAY['id', 'complex_id', 'created_at', 'updated_at'];
  v_old JSONB := CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END;
  v_new JSONB := CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END;
  v_row JSONB := coalesce(v_new, v_old);
  v_old_diff JSONB;
  v_new_diff JSONB;
  v_key TEXT;
  v_id UUID := (v_row ->> 'id')::uuid;
  v_action TEXT;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    v_old_diff := '{}'::jsonb;
    v_new_diff := '{}'::jsonb;
    FOR v_key IN SELECT jsonb_object_keys(v_new) LOOP
      CONTINUE WHEN v_key = ANY (v_skip);
      IF (v_old -> v_key) IS DISTINCT FROM (v_new -> v_key) THEN
        v_old_diff := v_old_diff || jsonb_build_object(v_key, v_old -> v_key);
        v_new_diff := v_new_diff || jsonb_build_object(v_key, v_new -> v_key);
      END IF;
    END LOOP;
    IF v_new_diff = '{}'::jsonb THEN
      RETURN NULL;
    END IF;
  ELSIF TG_OP = 'INSERT' THEN
    v_new_diff := v_new - v_skip;
  ELSE
    v_old_diff := v_old - v_skip;
  END IF;

  -- RPC sudah menulis catatan terbaca untuk data ini di transaksi yang sama.
  IF v_id IS NOT NULL AND position(
       v_id::text || ',' IN coalesce(current_setting('app.audited_targets', TRUE), '')
     ) > 0 THEN
    RETURN NULL;
  END IF;

  v_action := CASE TG_TABLE_NAME
    WHEN 'houses' THEN
      'Ubah data rumah ' || coalesce(v_row ->> 'block', '') || '-' || coalesce(v_row ->> 'number', '')
    WHEN 'payments' THEN 'Ubah data pembayaran'
    WHEN 'transactions' THEN
      CASE TG_OP WHEN 'INSERT' THEN 'Catat transaksi kas' ELSE 'Ubah transaksi kas' END
    ELSE
      CASE TG_OP WHEN 'INSERT' THEN 'Tambah data ' WHEN 'UPDATE' THEN 'Ubah data ' ELSE 'Hapus data ' END
        || TG_TABLE_NAME
  END;
  IF TG_TABLE_NAME = 'houses' AND TG_OP = 'UPDATE'
     AND (v_old ->> 'block', v_old ->> 'number') IS DISTINCT FROM (v_new ->> 'block', v_new ->> 'number') THEN
    v_action := 'Ubah data rumah ' || coalesce(v_old ->> 'block', '') || '-' || coalesce(v_old ->> 'number', '')
      || ' → ' || coalesce(v_new ->> 'block', '') || '-' || coalesce(v_new ->> 'number', '');
  END IF;

  PERFORM set_config('app.audit_auto', '1', TRUE);
  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, action,
    target_table, target_id, old_value, new_value
  ) VALUES (
    (v_row ->> 'complex_id')::uuid,
    current_app_user_id(),
    coalesce((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Sistem'),
    TG_TABLE_NAME,
    v_action,
    TG_TABLE_NAME,
    v_id,
    v_old_diff,
    v_new_diff
  );
  PERFORM set_config('app.audit_auto', '', TRUE);
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.log_audit_event() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.log_audit_event() TO service_role;

-- Rumah dan pembayaran: tunda sampai akhir transaksi, karena RPC biasanya menulis
-- catatan terbacanya sesudah UPDATE. Transaksi kas tetap langsung.
DROP TRIGGER IF EXISTS trg_audit_houses ON public.houses;
CREATE CONSTRAINT TRIGGER trg_audit_houses
AFTER UPDATE ON public.houses
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION public.log_audit_event();

DROP TRIGGER IF EXISTS trg_audit_payments ON public.payments;
CREATE CONSTRAINT TRIGGER trg_audit_payments
AFTER UPDATE ON public.payments
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION public.log_audit_event();

-- ---------------------------------------------------------------------------
-- 4. update_house_details: judul menyebut alamat lama dan baru.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.update_house_details(
  p_house_id UUID,
  p_block TEXT,
  p_number TEXT,
  p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_house houses%ROWTYPE;
  v_block TEXT := upper(regexp_replace(trim(coalesce(p_block, '')), '\s+', ' ', 'g'));
  v_number TEXT := upper(regexp_replace(trim(coalesce(p_number, '')), '\s+', '', 'g'));
  v_status TEXT := nullif(trim(coalesce(p_status, '')), '');
  v_old_addr TEXT;
  v_new_addr TEXT;
BEGIN
  SELECT * INTO v_house FROM houses WHERE id = p_house_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Rumah tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_house.complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus komplek yang bisa mengubah data rumah.';
  END IF;
  v_number := coalesce(nullif(regexp_replace(v_number, '^0+(?=[0-9])', ''), ''), v_number);
  IF v_block = '' OR v_number = '' OR length(v_block) > 20 OR length(v_number) > 10 THEN
    RAISE EXCEPTION 'INVALID_ADDRESS' USING HINT = 'Isi blok dan nomor rumah.';
  END IF;
  IF v_status IS NOT NULL AND v_status NOT IN ('occupied', 'rented', 'vacant') THEN
    RAISE EXCEPTION 'INVALID_HOUSE_STATUS' USING HINT = 'Pilih status rumah: dihuni, disewa, atau kosong.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM houses
    WHERE complex_id = v_house.complex_id AND id <> v_house.id
      AND upper(block) = v_block AND upper(number) = v_number
  ) THEN
    RAISE EXCEPTION 'HOUSE_EXISTS' USING HINT = 'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.';
  END IF;
  UPDATE houses SET
    block = v_block,
    number = v_number,
    gang = CASE WHEN gang = v_house.block THEN v_block ELSE gang END,
    status = coalesce(v_status, status)
  WHERE id = v_house.id;

  v_old_addr := v_house.block || '-' || v_house.number;
  v_new_addr := v_block || '-' || v_number;
  INSERT INTO audit_logs (complex_id, actor_user_id, actor_label, module, action, target_table, target_id, old_value, new_value)
  VALUES (v_house.complex_id, current_app_user_id(),
          coalesce((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Pengurus'),
          'houses',
          'Ubah data rumah ' || v_old_addr
            || CASE WHEN v_old_addr IS DISTINCT FROM v_new_addr THEN ' → ' || v_new_addr ELSE '' END,
          'houses', v_house.id,
          jsonb_build_object('block', v_house.block, 'number', v_house.number, 'status', v_house.status),
          jsonb_build_object('block', v_block, 'number', v_number, 'status', coalesce(v_status, v_house.status)));
  RETURN jsonb_build_object('house_id', v_house.id, 'block', v_block, 'number', v_number,
                            'status', coalesce(v_status, v_house.status));
END;
$$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0119', 'Audit log terbaca: tanpa catatan ganda, hanya kolom yang berubah, nama pelaku, HP disamarkan')
ON CONFLICT (version) DO NOTHING;
