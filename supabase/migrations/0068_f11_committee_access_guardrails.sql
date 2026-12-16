-- Migration 0068: F-11 — semua pengurus bisa mengatur semua fitur pengurus,
-- dengan pagar pengaman.
--
-- Sejak 0058, ketua, bendahara, koordinator keamanan, dan sekretaris sudah
-- setara lewat app.is_executive_committee(). Migrasi ini melengkapinya:
--   1. Satu sumber daftar jabatan pengelola: app.executive_role_codes().
--      Pemeriksa kas ikut mengatur hanya kalau pengurus menyalakan
--      configurations.auditor_can_manage (bawaan: mati, supaya fungsi
--      pengawasan kas tetap terpisah).
--   2. Sisa fungsi yang masih menulis daftar jabatan sendiri (termasuk
--      register_post_device yang hanya untuk ketua/koordinator) memakai
--      helper pusat.
--   3. Pagar pengaman:
--      - memberhentikan pengurus lain butuh persetujuan pengurus kedua
--        (bukan pengusul, bukan yang diberhentikan), berlaku 7 hari;
--      - mundur dari pengurus ditolak kalau tidak ada pengurus pengelola lain;
--      - serah terima jabatan tidak bisa dikonfirmasi oleh pengurus yang
--        menyerahkan;
--      - kunci auditor_can_manage hanya bisa diubah lewat RPC khusus.
--   4. list_committee_members menandai siapa diri sendiri dan siapa yang
--      bisa mengatur.

-- =============================================================================
-- 1. Helper pusat
-- =============================================================================

CREATE OR REPLACE FUNCTION app.auditor_can_manage(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT COALESCE((
    SELECT c.config_value = 'true'::jsonb
    FROM public.configurations c
    WHERE c.complex_id = p_complex_id
      AND c.config_key = 'auditor_can_manage'
  ), FALSE);
$$;

CREATE OR REPLACE FUNCTION app.executive_role_codes(p_complex_id UUID)
RETURNS TEXT[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT CASE
    WHEN app.auditor_can_manage(p_complex_id)
      THEN ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']
    ELSE ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris']
  END;
$$;

CREATE OR REPLACE FUNCTION app.is_executive_committee(p_complex_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT public.has_committee_role(p_complex_id, app.executive_role_codes(p_complex_id));
$$;

-- Apakah p_user_id pengurus pengelola aktif di komplek ini (tanpa melihat sesi).
CREATE OR REPLACE FUNCTION app.is_executive_member(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id = p_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code = ANY(app.executive_role_codes(p_complex_id))
  );
$$;

CREATE OR REPLACE FUNCTION app.has_other_executive_committee(p_complex_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id <> p_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND cr.code = ANY(app.executive_role_codes(p_complex_id))
  );
$$;

-- Kirim notifikasi ke pengurus aktif komplek, kecuali yang disebut.
CREATE OR REPLACE FUNCTION app.notify_committee(
  p_complex_id UUID,
  p_exclude UUID[],
  p_title TEXT,
  p_body TEXT,
  p_payload JSONB
)
RETURNS VOID
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  SELECT DISTINCT p_complex_id, ct.user_id, 'umum', p_title, p_body, p_payload
  FROM public.committee_terms ct
  JOIN public.users u ON u.id = ct.user_id AND u.is_active = TRUE
  WHERE ct.complex_id = p_complex_id
    AND ct.is_active = TRUE
    AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    AND NOT (ct.user_id = ANY(COALESCE(p_exclude, ARRAY[]::UUID[])));
$$;

REVOKE ALL ON FUNCTION app.auditor_can_manage(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.executive_role_codes(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION app.is_executive_member(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app.notify_committee(UUID, UUID[], TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;
-- Dipakai policy RLS lewat is_executive_committee, jadi peran login boleh memanggil.
GRANT EXECUTE ON FUNCTION app.auditor_can_manage(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.executive_role_codes(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION app.is_executive_member(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION app.notify_committee(UUID, UUID[], TEXT, TEXT, JSONB) TO service_role;

-- =============================================================================
-- 2. Fungsi yang masih menulis daftar jabatan sendiri
-- =============================================================================

-- public.delete_complex_link: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION delete_complex_link(p_link_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  DELETE FROM links WHERE id = p_link_id AND complex_id = v_complex_id;
END;
$$;

-- public.mark_resident_link_shared: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION mark_resident_link_shared()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  UPDATE complexes SET resident_link_shared_at = coalesce(resident_link_shared_at, NOW())
  WHERE id = v_complex_id;
END;
$$;

-- public.publish_announcement: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION publish_announcement(
  p_title TEXT,
  p_body TEXT,
  p_is_important BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_title TEXT := trim(COALESCE(p_title, ''));
  v_body TEXT := trim(COALESCE(p_body, ''));
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN'
      USING HINT = 'Hanya pengurus aktif yang dapat menerbitkan pengumuman.';
  END IF;
  IF length(v_title) = 0 OR length(v_body) = 0 THEN
    RAISE EXCEPTION 'EMPTY_ANNOUNCEMENT';
  END IF;

  INSERT INTO announcements (
    complex_id, title, body, is_important, published_by
  ) VALUES (
    v_complex_id, left(v_title, 160), left(v_body, 2000), COALESCE(p_is_important, FALSE), v_user_id
  )
  RETURNING id INTO v_id;

  INSERT INTO audit_logs (
    complex_id, actor_user_id, actor_label, module, target_table, target_id, action, new_value
  ) VALUES (
    v_complex_id, v_user_id, COALESCE((SELECT full_name FROM users WHERE id = v_user_id), 'Pengurus'),
    'announcements', 'announcements', v_id, 'Terbitkan pengumuman', jsonb_build_object('title', left(v_title, 160))
  );

  RETURN jsonb_build_object('announcement_id', v_id);
END;
$$;

-- public.register_post_device: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION register_post_device(p_device_fingerprint TEXT, p_label TEXT DEFAULT 'HP pos')
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_device_id UUID;
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  INSERT INTO devices (complex_id, device_label, device_fingerprint, is_post_shared, approved_by)
  VALUES (v_complex_id, p_label, p_device_fingerprint, TRUE, current_app_user_id())
  ON CONFLICT (complex_id, device_fingerprint)
  DO UPDATE SET is_post_shared = TRUE, user_id = NULL, is_active = TRUE, approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_device_id;
  RETURN v_device_id;
END;
$$;

-- public.set_setup_item_dismissed: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION set_setup_item_dismissed(p_item TEXT, p_dismissed BOOLEAN DEFAULT TRUE)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  -- Hanya item opsional yang boleh dilewati; item wajib selesai dari datanya.
  IF p_item NOT IN ('tunggakan_lama', 'info_komplek', 'aturan_poin', 'impor_excel') THEN
    RAISE EXCEPTION 'INVALID_SETUP_ITEM' USING HINT = 'Item ini wajib dan tidak bisa dilewati.';
  END IF;
  UPDATE complexes
  SET setup_dismissed = CASE
        WHEN coalesce(p_dismissed, TRUE) THEN
          (SELECT array_agg(DISTINCT x) FROM unnest(array_append(setup_dismissed, p_item)) x)
        ELSE array_remove(setup_dismissed, p_item)
      END
  WHERE id = v_complex_id;
END;
$$;

-- public.submit_complaint: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION public.submit_complaint(
  p_house_id UUID,
  p_category TEXT,
  p_description TEXT,
  p_is_anonymous BOOLEAN DEFAULT FALSE,
  p_location_label TEXT DEFAULT NULL,
  p_before_photo_url TEXT DEFAULT NULL,
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_desc TEXT := trim(COALESCE(p_description, ''));
  v_cat TEXT := trim(COALESCE(p_category, 'umum'));
  v_anon_count INTEGER;
  v_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;
  IF length(v_desc) < 10 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
    OR app.is_executive_committee(v_complex_id)
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'submit_complaint'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  IF COALESCE(p_is_anonymous, FALSE) THEN
    SELECT COUNT(*) INTO v_anon_count
    FROM complaints
    WHERE complex_id = v_complex_id
      AND reporter_user_id = v_user_id
      AND is_anonymous = TRUE
      AND date_trunc('month', created_at AT TIME ZONE 'Asia/Jakarta') =
          date_trunc('month', NOW() AT TIME ZONE 'Asia/Jakarta');

    IF v_anon_count >= 2 THEN
      RAISE EXCEPTION 'ANON_LIMIT_REACHED'
        USING HINT = 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.';
    END IF;
  END IF;

  INSERT INTO complaints (
    complex_id, house_id, reporter_user_id, is_anonymous, category,
    description, location_label, before_photo_url, status
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, COALESCE(p_is_anonymous, FALSE),
    left(v_cat, 60), left(v_desc, 2000),
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE NULLIF(trim(COALESCE(p_location_label, '')), '') END,
    NULLIF(trim(COALESCE(p_before_photo_url, '')), ''),
    'received'
  )
  RETURNING id INTO v_id;

  INSERT INTO complaint_history (
    complex_id, complaint_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_complex_id, v_id, NULL, 'received', 'Laporan diterima',
    CASE WHEN COALESCE(p_is_anonymous, FALSE) THEN NULL ELSE v_user_id END
  );

  v_result := jsonb_build_object('complaint_id', v_id, 'status', 'received');

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'submit_complaint', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

-- public.trigger_emergency_alert: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION public.trigger_emergency_alert(
  p_house_id UUID,
  p_incident_type TEXT DEFAULT 'medis',
  p_client_operation_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_op_id UUID := COALESCE(p_client_operation_id, gen_random_uuid());
  v_existing JSONB;
  v_type TEXT := lower(COALESCE(NULLIF(trim(p_incident_type), ''), 'medis'));
  v_active_guard_id UUID;
  v_alert_id UUID;
  v_result JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'NOT_SIGNED_IN';
  END IF;

  IF v_type NOT IN ('maling', 'kebakaran', 'medis', 'lainnya') THEN
    v_type := 'lainnya';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM houses h
    WHERE h.id = p_house_id AND h.complex_id = v_complex_id
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  IF NOT (
    app.is_executive_committee(v_complex_id)
    OR EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.complex_id = v_complex_id
        AND hm.house_id = p_house_id
        AND hm.user_id = v_user_id
        AND hm.is_active = TRUE
    )
  ) THEN
    RAISE EXCEPTION 'HOUSE_ACCESS_DENIED';
  END IF;

  SELECT result_payload INTO v_existing
  FROM public.sync_queue_receipts
  WHERE complex_id = v_complex_id
    AND operation_type = 'emergency_alert'
    AND user_id = v_user_id
    AND client_operation_id = v_op_id;
  IF FOUND THEN
    RETURN v_existing;
  END IF;

  SELECT a.guard_id INTO v_active_guard_id
  FROM attendance a
  WHERE a.complex_id = v_complex_id
    AND a.logout_at IS NULL
  ORDER BY a.login_at DESC
  LIMIT 1;

  INSERT INTO emergency_alerts (
    complex_id, house_id, triggered_by, incident_type, status,
    responding_guard_id, responded_at
  ) VALUES (
    v_complex_id, p_house_id, v_user_id, v_type,
    CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END,
    v_active_guard_id,
    CASE WHEN v_active_guard_id IS NOT NULL THEN NOW() ELSE NULL END
  )
  RETURNING id INTO v_alert_id;

  v_result := jsonb_build_object(
    'alert_id', v_alert_id,
    'status', CASE WHEN v_active_guard_id IS NOT NULL THEN 'guard_responding' ELSE 'sent' END
  );

  INSERT INTO public.sync_queue_receipts (
    client_operation_id, complex_id, user_id, operation_type, result_payload
  )
  VALUES (
    v_op_id, v_complex_id, v_user_id, 'emergency_alert', v_result
  )
  ON CONFLICT DO NOTHING;

  RETURN v_result;
END;
$$;

-- public.upsert_complex_link: pakai app.is_executive_committee
CREATE OR REPLACE FUNCTION upsert_complex_link(
  p_link_id UUID,
  p_category TEXT,
  p_title TEXT,
  p_target_value TEXT,
  p_subtitle TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_target TEXT := trim(coalesce(p_target_value, ''));
  v_id UUID;
BEGIN
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_category NOT IN ('cctv', 'whatsapp', 'sosmed', 'emergency_number') THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Pilih jenis info: CCTV, grup WhatsApp, sosmed, atau nomor penting.';
  END IF;
  IF length(trim(coalesce(p_title, ''))) < 2 OR length(trim(p_title)) > 60 THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Isi judul, misalnya Grup WA Warga.';
  END IF;
  IF p_category = 'emergency_number' THEN
    IF length(regexp_replace(v_target, '[^0-9]', '', 'g')) < 3 THEN
      RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Isi nomor telepon yang benar.';
    END IF;
  ELSIF v_target !~* '^https://' THEN
    RAISE EXCEPTION 'INVALID_LINK' USING HINT = 'Link harus diawali https://';
  END IF;

  IF p_link_id IS NULL THEN
    INSERT INTO links (complex_id, category, title, subtitle, target_value, sort_order)
    VALUES (v_complex_id, p_category, trim(p_title), nullif(trim(coalesce(p_subtitle, '')), ''), v_target,
            coalesce((SELECT max(sort_order) + 1 FROM links WHERE complex_id = v_complex_id), 0))
    RETURNING id INTO v_id;
  ELSE
    UPDATE links
    SET category = p_category, title = trim(p_title),
        subtitle = nullif(trim(coalesce(p_subtitle, '')), ''), target_value = v_target
    WHERE id = p_link_id AND complex_id = v_complex_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND';
    END IF;
  END IF;
  RETURN v_id;
END;
$$;

-- public.update_complex_config: helper pusat + kunci yang dilindungi
CREATE OR REPLACE FUNCTION public.update_complex_config(p_entries JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_complex_id UUID := current_user_complex_id();
  v_user_id UUID := current_app_user_id();
  v_key TEXT;
  v_val JSONB;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat mengubah pengaturan komplek.';
  END IF;

  -- F-11: kunci hak akses hanya bisa diubah lewat RPC khususnya (ada jejak audit & notifikasi).
  IF COALESCE(p_entries, '{}'::jsonb) ?| ARRAY['auditor_can_manage'] THEN
    RAISE EXCEPTION 'RESERVED_CONFIG_KEY'
      USING HINT = 'Pengaturan hak akses pemeriksa kas diubah dari menu Pengurus & hak akses.';
  END IF;

  FOR v_key, v_val IN SELECT key, value FROM jsonb_each(COALESCE(p_entries, '{}'::jsonb))
  LOOP
    INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
    VALUES (v_complex_id, v_key, v_val, v_user_id)
    ON CONFLICT (complex_id, config_key)
    DO UPDATE SET config_value = EXCLUDED.config_value, updated_by = v_user_id, updated_at = NOW();
  END LOOP;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, new_value
  )
  VALUES (
    v_complex_id, v_user_id, 'Pengurus', 'config',
    'Perbarui pengaturan komplek', 'configurations', p_entries
  );
END;
$$;

-- app.verify_payment_atomic_impl: daftar jabatan pengelola dari helper pusat
CREATE OR REPLACE FUNCTION app.verify_payment_atomic_impl(
  p_payment_id UUID,
  p_verifier_user_id UUID,
  p_approve BOOLEAN,
  p_rejection_reason TEXT DEFAULT NULL
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_pay RECORD;
  v_caller_uid UUID := public.current_app_user_id();
  v_is_exec_verifier BOOLEAN := FALSE;
  v_is_own_house BOOLEAN := FALSE;
  v_receipt TEXT;
  v_expected_total BIGINT := 0;
  v_dues_paid BIGINT := 0;
  v_remaining BIGINT := 0;
  v_surplus BIGINT := 0;
  v_bill RECORD;
  v_alloc BIGINT := 0;
BEGIN
  IF p_verifier_user_id IS NULL THEN
    RETURN QUERY SELECT FALSE, 'ID verifikator tidak valid';
    RETURN;
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran tidak ditemukan';
    RETURN;
  END IF;

  IF v_caller_uid IS NOT NULL AND p_verifier_user_id <> v_caller_uid THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi atas nama akun lain';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id
    WHERE ct.complex_id = v_pay.complex_id
      AND ct.user_id = p_verifier_user_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND u.complex_id = v_pay.complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND cr.code = ANY(app.executive_role_codes(v_pay.complex_id))
  ) INTO v_is_exec_verifier;

  IF NOT v_is_exec_verifier THEN
    RETURN QUERY SELECT FALSE, 'Hanya pengurus komplek yang berwenang memverifikasi pembayaran';
    RETURN;
  END IF;

  IF v_pay.status <> 'pending' THEN
    RETURN QUERY SELECT FALSE, 'Pembayaran sudah diproses sebelumnya';
    RETURN;
  END IF;

  IF v_pay.submitted_by = p_verifier_user_id THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran yang dikirim sendiri';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.house_members hm
    WHERE hm.house_id = v_pay.house_id
      AND hm.user_id = p_verifier_user_id
      AND hm.is_active = TRUE
  ) INTO v_is_own_house;

  IF v_is_own_house THEN
    RETURN QUERY SELECT FALSE, 'Pengurus tidak dapat memverifikasi pembayaran rumahnya sendiri';
    RETURN;
  END IF;

  IF p_approve THEN
    v_receipt := 'KWT-' || to_char((NOW() AT TIME ZONE 'Asia/Jakarta'), 'YYYYMM') || '-' || upper(substring(p_payment_id::text, 1, 6));

    -- Lock matching pending_verification bills so concurrent actions cannot double-settle.
    PERFORM 1
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at
    FOR UPDATE;

    SELECT COALESCE(SUM(GREATEST(b.amount_idr - b.paid_amount_idr, 0)), 0)
    INTO v_expected_total
    FROM public.bills b
    WHERE b.complex_id = v_pay.complex_id
      AND b.house_id = v_pay.house_id
      AND b.billing_month = ANY(v_pay.billing_months)
      AND b.status = 'pending_verification'
      AND b.created_at <= v_pay.created_at;

    v_dues_paid := GREATEST(v_pay.total_transfer_idr - COALESCE(v_pay.unique_code_idr, 0), 0);

    -- Case 1: Zero expected total (bills already paid/exempted/missing).
    -- Never record phantom income or double-settle; require explicit decision.
    IF v_expected_total <= 0 THEN
      RETURN QUERY SELECT FALSE, 'NOTHING_TO_PAY: Semua tagihan pada bulan tersebut sudah lunas atau dibatalkan. Tolak bukti ini atau simpan sebagai saldo kredit rumah.';
      RETURN;
    END IF;

    -- Case 2: Underpaid -> allocate oldest-first; partially paid bills remain 'unpaid'.
    IF v_dues_paid < v_expected_total THEN
      UPDATE public.payments
      SET status = 'underpaid',
          verified_by = p_verifier_user_id,
          verified_at = NOW(),
          receipt_number = v_receipt
      WHERE id = p_payment_id;

      v_remaining := v_dues_paid;
      FOR v_bill IN
        SELECT b.id, b.amount_idr, b.paid_amount_idr
        FROM public.bills b
        WHERE b.complex_id = v_pay.complex_id
          AND b.house_id = v_pay.house_id
          AND b.billing_month = ANY(v_pay.billing_months)
          AND b.status = 'pending_verification'
          AND b.created_at <= v_pay.created_at
        ORDER BY b.billing_month ASC, b.id ASC
        FOR UPDATE
      LOOP
        v_alloc := LEAST(GREATEST(v_bill.amount_idr - v_bill.paid_amount_idr, 0), v_remaining);
        UPDATE public.bills
        SET paid_amount_idr = v_bill.paid_amount_idr + v_alloc,
            status = CASE
              WHEN v_bill.paid_amount_idr + v_alloc >= v_bill.amount_idr THEN 'paid'
              ELSE 'unpaid'
            END
        WHERE id = v_bill.id;
        v_remaining := v_remaining - v_alloc;
      END LOOP;

      INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
      VALUES (
        v_pay.complex_id,
        v_pay.bank_account_id,
        'income',
        'Iuran warga',
        v_pay.total_transfer_idr,
        (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
        'Pembayaran kurang bayar · kuitansi ' || v_receipt,
        p_verifier_user_id
      );

      RETURN QUERY SELECT TRUE, 'Pembayaran dicatat sebagai kurang bayar';
      RETURN;
    END IF;

    -- Case 3 & 4: Exact payment or overpayment.
    v_surplus := GREATEST(v_dues_paid - v_expected_total, 0);

    UPDATE public.payments
    SET status = 'approved',
        verified_by = p_verifier_user_id,
        verified_at = NOW(),
        receipt_number = v_receipt
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'paid',
        paid_amount_idr = amount_idr
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND created_at <= v_pay.created_at;

    IF v_surplus > 0 THEN
      INSERT INTO public.house_credits (
        complex_id, house_id, amount_idr, remaining_idr, source_payment_id, note, created_by
      ) VALUES (
        v_pay.complex_id,
        v_pay.house_id,
        v_surplus,
        v_surplus,
        p_payment_id,
        'Kelebihan bayar dari kuitansi ' || v_receipt,
        p_verifier_user_id
      )
      ON CONFLICT (source_payment_id) DO NOTHING;
    END IF;

    INSERT INTO public.transactions (complex_id, bank_account_id, tx_type, category, amount_idr, tx_date, description, input_by)
    VALUES (
      v_pay.complex_id,
      v_pay.bank_account_id,
      'income',
      'Iuran warga',
      v_pay.total_transfer_idr,
      (NOW() AT TIME ZONE 'Asia/Jakarta')::date,
      CASE
        WHEN v_surplus > 0 THEN
          format('Pembayaran iuran rumah · kuitansi %s (kelebihan Rp%s menjadi saldo kredit rumah)', v_receipt, v_surplus)
        ELSE
          'Pembayaran iuran rumah · kuitansi ' || v_receipt
      END,
      p_verifier_user_id
    );

    RETURN QUERY SELECT TRUE, CASE
      WHEN v_surplus > 0 THEN format('Pembayaran diterima; kelebihan Rp%s disimpan ke saldo rumah', v_surplus)
      ELSE 'Pembayaran diterima'
    END;
  ELSE
    UPDATE public.payments
    SET status = 'rejected',
        rejection_reason = COALESCE(p_rejection_reason, 'Bukti tidak sesuai mutasi'),
        verified_by = p_verifier_user_id,
        verified_at = NOW()
    WHERE id = p_payment_id;

    UPDATE public.bills
    SET status = 'unpaid'
    WHERE complex_id = v_pay.complex_id
      AND house_id = v_pay.house_id
      AND billing_month = ANY(v_pay.billing_months)
      AND status = 'pending_verification'
      AND NOT EXISTS (
        SELECT 1 FROM public.payments p2
        WHERE p2.id <> v_pay.id
          AND p2.house_id = v_pay.house_id
          AND p2.status = 'pending'
          AND billing_month = ANY(p2.billing_months)
      );

    RETURN QUERY SELECT TRUE, 'Pembayaran ditolak';
  END IF;
END;
$$;

-- app.execute_atomic_shift_swap_impl: daftar jabatan pengelola dari helper pusat
CREATE OR REPLACE FUNCTION app.execute_atomic_shift_swap_impl(
  p_swap_id UUID,
  p_approver_id UUID
)
RETURNS TABLE(success BOOLEAN, message TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app, pg_temp
AS $$
DECLARE
  v_swap RECORD;
  v_req_guard UUID;
  v_tgt_guard UUID;
  v_is_exec BOOLEAN := FALSE;
BEGIN
  IF p_approver_id IS NULL THEN
    RETURN QUERY SELECT FALSE, 'ID penyetuju tidak valid';
    RETURN;
  END IF;

  SELECT * INTO v_swap FROM public.shift_swaps WHERE id = p_swap_id FOR UPDATE;
  IF NOT FOUND OR v_swap.status <> 'pending_coordinator' THEN
    RETURN QUERY SELECT FALSE, 'Pengajuan tukar shift tidak dalam status menunggu';
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.committee_terms ct
    JOIN public.committee_roles cr ON cr.id = ct.role_id
    JOIN public.users u ON u.id = ct.user_id
    WHERE ct.complex_id = v_swap.complex_id
      AND ct.user_id = p_approver_id
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      AND u.complex_id = v_swap.complex_id
      AND u.is_active = TRUE
      AND u.is_approved = TRUE
      AND cr.code = ANY(app.executive_role_codes(v_swap.complex_id))
  ) INTO v_is_exec;

  IF NOT v_is_exec THEN
    RETURN QUERY SELECT FALSE, 'Hanya pengurus komplek yang dapat menyetujui tukar shift';
    RETURN;
  END IF;

  SELECT guard_id INTO v_req_guard FROM public.shift_assignments WHERE id = v_swap.requester_assignment_id FOR UPDATE;
  IF v_req_guard <> v_swap.requester_guard_id THEN
    RETURN QUERY SELECT FALSE, 'Jadwal pengaju sudah berubah';
    RETURN;
  END IF;

  IF v_swap.is_cross_swap AND v_swap.target_assignment_id IS NOT NULL THEN
    SELECT guard_id INTO v_tgt_guard FROM public.shift_assignments WHERE id = v_swap.target_assignment_id FOR UPDATE;
    IF v_tgt_guard <> v_swap.target_guard_id THEN
      RETURN QUERY SELECT FALSE, 'Jadwal pengganti sudah berubah';
      RETURN;
    END IF;

    UPDATE public.shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;

    UPDATE public.shift_assignments SET guard_id = v_swap.requester_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.target_assignment_id;
  ELSE
    UPDATE public.shift_assignments SET guard_id = v_swap.target_guard_id, updated_by = p_approver_id, updated_at = NOW()
    WHERE id = v_swap.requester_assignment_id;
  END IF;

  UPDATE public.shift_swaps SET status = 'approved', approved_by = p_approver_id, approved_at = NOW()
  WHERE id = p_swap_id;

  RETURN QUERY SELECT TRUE, 'Tukar shift disetujui';
END;
$$;

-- =============================================================================
-- 3. Pemeriksa kas ikut mengatur (bawaan mati)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.set_auditor_can_manage(p_enabled BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_old BOOLEAN;
  v_new BOOLEAN := COALESCE(p_enabled, FALSE);
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa mengubah hak akses pemeriksa kas.';
  END IF;

  v_old := app.auditor_can_manage(v_complex_id);
  IF v_old = v_new THEN
    RETURN v_new;
  END IF;

  INSERT INTO public.configurations (complex_id, config_key, config_value, updated_by)
  VALUES (v_complex_id, 'auditor_can_manage', to_jsonb(v_new), v_user_id)
  ON CONFLICT (complex_id, config_key)
  DO UPDATE SET config_value = EXCLUDED.config_value, updated_by = v_user_id, updated_at = NOW();

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, old_value, new_value
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus',
    CASE WHEN v_new THEN 'Pemeriksa kas ikut mengatur' ELSE 'Pemeriksa kas kembali baca saja' END,
    'configurations',
    jsonb_build_object('auditor_can_manage', v_old),
    jsonb_build_object('auditor_can_manage', v_new)
  );

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Hak akses pemeriksa kas berubah',
    CASE WHEN v_new
      THEN 'Pemeriksa kas sekarang bisa mengatur semua fitur pengurus.'
      ELSE 'Pemeriksa kas kembali hanya bisa melihat dan menandatangani audit.'
    END,
    jsonb_build_object('type', 'committee_access_changed', 'auditor_can_manage', v_new)
  );
  RETURN v_new;
END;
$$;

-- =============================================================================
-- 4. Memberhentikan pengurus: usulan + persetujuan pengurus kedua
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.committee_removal_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES public.complexes(id) ON DELETE CASCADE,
  target_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  requested_by UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 5 AND 300),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'cancelled', 'expired')),
  decided_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
  decided_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT NOW() + INTERVAL '7 days',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS committee_removal_one_pending_idx
  ON public.committee_removal_requests (complex_id, target_user_id)
  WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS committee_removal_complex_status_idx
  ON public.committee_removal_requests (complex_id, status);

ALTER TABLE public.committee_removal_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS committee_removal_requests_select ON public.committee_removal_requests;
CREATE POLICY committee_removal_requests_select ON public.committee_removal_requests
  FOR SELECT TO authenticated
  USING (
    complex_id = (SELECT public.current_user_complex_id())
    AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  );
REVOKE ALL ON public.committee_removal_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.committee_removal_requests TO authenticated;
GRANT ALL ON public.committee_removal_requests TO service_role;

-- Akhiri semua masa jabatan aktif seseorang di komplek ini.
CREATE OR REPLACE FUNCTION app.end_committee_terms(p_complex_id UUID, p_user_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  UPDATE public.committee_terms
  SET is_active = FALSE,
      end_date = (NOW() AT TIME ZONE 'Asia/Jakarta')::date
  WHERE complex_id = p_complex_id
    AND user_id = p_user_id
    AND is_active = TRUE;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION app.end_committee_terms(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.end_committee_terms(UUID, UUID) TO service_role;

CREATE OR REPLACE FUNCTION app.expire_committee_removals(p_complex_id UUID)
RETURNS VOID
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = public, app
AS $$
  UPDATE public.committee_removal_requests
  SET status = 'expired', updated_at = NOW()
  WHERE complex_id = p_complex_id
    AND status = 'pending'
    AND expires_at < NOW();
$$;
REVOKE ALL ON FUNCTION app.expire_committee_removals(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app.expire_committee_removals(UUID) TO service_role;

CREATE OR REPLACE FUNCTION public.request_committee_removal(p_target_user_id UUID, p_reason TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_reason TEXT := btrim(COALESCE(p_reason, ''));
  v_target_name TEXT;
  v_id UUID;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa mengusulkan pemberhentian pengurus.';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_user_id THEN
    RAISE EXCEPTION 'USE_RESIGN' USING HINT = 'Untuk berhenti sendiri, pilih "Mundur dari pengurus".';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 300 THEN
    RAISE EXCEPTION 'INVALID_REASON' USING HINT = 'Tulis alasan 5 sampai 300 huruf.';
  END IF;

  SELECT u.full_name INTO v_target_name
  FROM public.users u
  WHERE u.id = p_target_user_id
    AND EXISTS (
      SELECT 1 FROM public.committee_terms ct
      WHERE ct.complex_id = v_complex_id
        AND ct.user_id = u.id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
    );
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_COMMITTEE' USING HINT = 'Orang ini bukan pengurus aktif di komplek ini.';
  END IF;

  PERFORM app.expire_committee_removals(v_complex_id);

  IF EXISTS (
    SELECT 1 FROM public.committee_removal_requests
    WHERE complex_id = v_complex_id AND target_user_id = p_target_user_id AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'REMOVAL_PENDING' USING HINT = 'Sudah ada usulan pemberhentian untuk pengurus ini.';
  END IF;

  INSERT INTO public.committee_removal_requests (complex_id, target_user_id, requested_by, reason)
  VALUES (v_complex_id, p_target_user_id, v_user_id, v_reason)
  RETURNING id INTO v_id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus', 'Usul berhentikan ' || v_target_name, 'committee_removal_requests', v_id, v_reason
  );

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id, p_target_user_id],
    'Usulan memberhentikan pengurus',
    'Ada usulan memberhentikan ' || v_target_name || '. Butuh persetujuan satu pengurus lain dalam 7 hari.',
    jsonb_build_object('type', 'committee_removal_requested', 'request_id', v_id)
  );
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_committee_removal(p_request_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req public.committee_removal_requests%ROWTYPE;
  v_target_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa menyetujui pemberhentian.';
  END IF;

  SELECT * INTO v_req
  FROM public.committee_removal_requests
  WHERE id = p_request_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Usulan tidak ditemukan.';
  END IF;
  IF v_req.status = 'pending' AND v_req.expires_at < NOW() THEN
    UPDATE public.committee_removal_requests
    SET status = 'expired', updated_at = NOW()
    WHERE id = v_req.id;
    RAISE EXCEPTION 'REQUEST_EXPIRED' USING HINT = 'Usulan sudah lewat 7 hari. Buat usulan baru kalau masih perlu.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Usulan ini sudah diputuskan.';
  END IF;
  IF v_req.requested_by = v_user_id THEN
    RAISE EXCEPTION 'SAME_OFFICER' USING HINT = 'Persetujuan harus dari pengurus lain, bukan yang mengusulkan.';
  END IF;
  IF v_req.target_user_id = v_user_id THEN
    RAISE EXCEPTION 'TARGET_CANNOT_DECIDE' USING HINT = 'Pengurus yang diusulkan tidak bisa menyetujui usulannya sendiri.';
  END IF;

  SELECT full_name INTO v_target_name FROM public.users WHERE id = v_req.target_user_id;

  PERFORM app.end_committee_terms(v_complex_id, v_req.target_user_id);

  UPDATE public.committee_removal_requests
  SET status = 'approved', decided_by = v_user_id, decided_at = NOW(), updated_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus', 'Setujui berhentikan ' || COALESCE(v_target_name, 'pengurus'),
    'committee_removal_requests', v_req.id, v_req.reason
  );

  INSERT INTO public.notification_outbox (complex_id, recipient_user_id, channel, title, body, payload)
  VALUES (
    v_complex_id, v_req.target_user_id, 'umum',
    'Anda tidak lagi menjadi pengurus',
    'Pengurus komplek menyetujui pemberhentian Anda. Akun Anda tetap bisa dipakai sebagai warga.',
    jsonb_build_object('type', 'committee_removed', 'request_id', v_req.id)
  );
  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Pengurus diberhentikan',
    COALESCE(v_target_name, 'Seorang pengurus') || ' tidak lagi menjadi pengurus.',
    jsonb_build_object('type', 'committee_removal_approved', 'request_id', v_req.id)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_committee_removal(p_request_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_req public.committee_removal_requests%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING HINT = 'Hanya pengurus yang bisa membatalkan usulan.';
  END IF;
  SELECT * INTO v_req
  FROM public.committee_removal_requests
  WHERE id = p_request_id AND complex_id = v_complex_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND' USING HINT = 'Usulan tidak ditemukan.';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'ALREADY_DECIDED' USING HINT = 'Usulan ini sudah diputuskan.';
  END IF;
  -- Yang diusulkan tidak boleh menolak usulannya sendiri; pengusul atau pengurus lain boleh.
  IF v_req.target_user_id = v_user_id THEN
    RAISE EXCEPTION 'TARGET_CANNOT_DECIDE' USING HINT = 'Usulan ini harus diputuskan pengurus lain.';
  END IF;

  UPDATE public.committee_removal_requests
  SET status = 'cancelled', decided_by = v_user_id, decided_at = NOW(), updated_at = NOW()
  WHERE id = v_req.id;

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id
  ) VALUES (
    v_complex_id, v_user_id,
    COALESCE((SELECT full_name FROM public.users WHERE id = v_user_id), 'Pengurus'),
    'pengurus', 'Batalkan usulan pemberhentian', 'committee_removal_requests', v_req.id
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.resign_from_committee(p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_name TEXT;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING HINT = 'Sesi tidak ditemukan.';
  END IF;
  IF NOT public.has_committee_role(
    v_complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas']
  ) THEN
    RAISE EXCEPTION 'NOT_COMMITTEE' USING HINT = 'Anda bukan pengurus aktif di komplek ini.';
  END IF;
  IF app.is_executive_member(v_complex_id, v_user_id)
     AND NOT app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    RAISE EXCEPTION 'LAST_COMMITTEE'
      USING HINT = 'Anda pengurus terakhir yang bisa mengatur komplek. Ajak pengurus lain dulu sebelum mundur.';
  END IF;

  SELECT full_name INTO v_name FROM public.users WHERE id = v_user_id;

  PERFORM app.end_committee_terms(v_complex_id, v_user_id);

  UPDATE public.committee_removal_requests
  SET status = 'cancelled', decided_by = v_user_id, decided_at = NOW(), updated_at = NOW()
  WHERE complex_id = v_complex_id AND target_user_id = v_user_id AND status = 'pending';

  INSERT INTO public.audit_logs (
    complex_id, actor_user_id, actor_label, module, action, target_table, target_id, reason
  ) VALUES (
    v_complex_id, v_user_id, COALESCE(v_name, 'Pengurus'),
    'pengurus', 'Mundur dari pengurus', 'committee_terms', v_user_id,
    NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '')
  );

  PERFORM app.notify_committee(
    v_complex_id, ARRAY[v_user_id],
    'Pengurus mundur',
    COALESCE(v_name, 'Seorang pengurus') || ' mundur dari pengurus.',
    jsonb_build_object('type', 'committee_resigned', 'user_id', v_user_id)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_committee_removal_requests()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
BEGIN
  IF v_complex_id IS NULL OR NOT app.is_any_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  PERFORM app.expire_committee_removals(v_complex_id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', r.id,
      'target_user_id', r.target_user_id,
      'target_name', tu.full_name,
      'requested_by', r.requested_by,
      'requested_by_name', ru.full_name,
      'reason', r.reason,
      'created_at', r.created_at,
      'expires_at', r.expires_at
    ) ORDER BY r.created_at)
    FROM public.committee_removal_requests r
    JOIN public.users tu ON tu.id = r.target_user_id
    JOIN public.users ru ON ru.id = r.requested_by
    WHERE r.complex_id = v_complex_id AND r.status = 'pending'
  ), '[]'::jsonb);
END;
$$;

-- =============================================================================
-- 5. Serah terima: yang menyerahkan tidak bisa mengonfirmasi sendiri
-- =============================================================================

CREATE OR REPLACE FUNCTION public.complete_committee_handover(p_handover_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_user_id UUID := public.current_app_user_id();
  v_h public.committee_handovers%ROWTYPE;
BEGIN
  IF v_complex_id IS NULL OR v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Sesi tidak ditemukan.';
  END IF;
  IF NOT app.is_executive_committee(v_complex_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Hanya pengurus yang dapat menyelesaikan serah terima.';
  END IF;
  SELECT * INTO v_h
  FROM public.committee_handovers
  WHERE id = p_handover_id AND complex_id = v_complex_id AND completed_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  -- Kalau masih ada pengurus pengelola lain, yang menyerahkan tidak boleh
  -- mengonfirmasi sendiri. Komplek dengan satu pengurus tetap bisa serah terima.
  IF v_h.from_user_id = v_user_id
     AND app.has_other_executive_committee(v_complex_id, v_user_id) THEN
    RAISE EXCEPTION 'SAME_OFFICER'
      USING HINT = 'Serah terima dikonfirmasi oleh penerima atau pengurus lain, bukan yang menyerahkan.';
  END IF;
  UPDATE public.committee_handovers
  SET incoming_confirmed = TRUE, completed_at = NOW()
  WHERE id = v_h.id;
END;
$$;

-- =============================================================================
-- 6. Daftar pengurus: tandai diri sendiri dan yang bisa mengatur
-- =============================================================================

CREATE OR REPLACE FUNCTION public.list_committee_members()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, app
AS $$
DECLARE
  v_complex_id UUID := public.current_user_complex_id();
  v_me UUID := public.current_app_user_id();
  v_exec TEXT[];
BEGIN
  IF v_complex_id IS NULL OR v_me IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_exec := app.executive_role_codes(v_complex_id);
  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.start_date, x.full_name)
    FROM (
      SELECT u.id AS user_id, u.full_name, u.phone,
             array_agg(DISTINCT cr.code) AS role_codes,
             min(ct.start_date) AS start_date,
             (u.id = v_me) AS is_me,
             bool_or(cr.code = ANY(v_exec)) AS can_manage,
             EXISTS (
               SELECT 1 FROM house_members hm
               WHERE hm.user_id = u.id AND hm.complex_id = v_complex_id AND hm.is_active = TRUE
             ) AS has_house,
             EXISTS (
               SELECT 1 FROM registration_requests rr
               WHERE rr.user_id = u.id AND rr.complex_id = v_complex_id AND rr.status = 'pending'
             ) AS house_pending
      FROM committee_terms ct
      JOIN committee_roles cr ON cr.id = ct.role_id
      JOIN users u ON u.id = ct.user_id AND u.is_active = TRUE
      WHERE ct.complex_id = v_complex_id
        AND ct.is_active = TRUE
        AND (ct.end_date IS NULL OR ct.end_date >= (NOW() AT TIME ZONE 'Asia/Jakarta')::date)
      GROUP BY u.id, u.full_name, u.phone
    ) x
  ), '[]'::jsonb);
END;
$$;

-- =============================================================================
-- 7. Hak eksekusi RPC baru
-- =============================================================================

REVOKE ALL ON FUNCTION public.set_auditor_can_manage(BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.request_committee_removal(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_committee_removal(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_committee_removal(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.resign_from_committee(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_committee_removal_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_auditor_can_manage(BOOLEAN) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.request_committee_removal(UUID, TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.approve_committee_removal(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cancel_committee_removal(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.resign_from_committee(TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_committee_removal_requests() TO authenticated, service_role;
