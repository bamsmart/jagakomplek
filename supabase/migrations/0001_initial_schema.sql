-- 0001_initial_schema.sql
-- Jaga Komplek — Versioned Multi-Complex Postgres Schema
-- Principles:
--   1. Multi-complex ready from day 1 (`complex_id` on every domain table).
--   2. Integer Rupiah (BIGINT) for all money fields — never floating point.
--   3. Versioned schema tracking & server-driven configuration.
--   4. All timestamps stored in TIMESTAMPTZ, business logic evaluated in Asia/Jakarta (WIB).

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS schema_migrations (
  version TEXT PRIMARY KEY,
  applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  description TEXT NOT NULL
);

CREATE TABLE complexes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  address TEXT NOT NULL DEFAULT '',
  primary_color_hex TEXT NOT NULL DEFAULT '#1B5E47',
  logo_url TEXT,
  is_setup_locked BOOLEAN NOT NULL DEFAULT FALSE,
  setup_locked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE houses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  block TEXT NOT NULL,
  number TEXT NOT NULL,
  gang TEXT NOT NULL,
  unique_code INTEGER NOT NULL CHECK (unique_code BETWEEN 1 AND 999),
  status TEXT NOT NULL DEFAULT 'occupied' CHECK (status IN ('occupied', 'rented', 'vacant')),
  heir_process BOOLEAN NOT NULL DEFAULT FALSE,
  merged_into_house_id UUID REFERENCES houses(id),
  agreement_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, block, number),
  UNIQUE (complex_id, unique_code)
);

CREATE TABLE users (
  id UUID PRIMARY KEY,
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  auth_uid UUID UNIQUE,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT,
  primary_role TEXT NOT NULL CHECK (primary_role IN ('warga', 'satpam', 'admin_sistem')),
  is_approved BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  whatsapp_reminder_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  last_active_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE house_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  member_type TEXT NOT NULL CHECK (member_type IN ('owner', 'tenant', 'family', 'heir_representative')),
  lease_start DATE,
  lease_end DATE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (house_id, user_id)
);

CREATE TABLE committee_roles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  code TEXT NOT NULL CHECK (code IN ('ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas')),
  display_name TEXT NOT NULL,
  permissions JSONB NOT NULL DEFAULT '{}'::jsonb,
  UNIQUE (complex_id, code)
);

CREATE TABLE committee_terms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role_id UUID NOT NULL REFERENCES committee_roles(id),
  start_date DATE NOT NULL,
  end_date DATE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID REFERENCES users(id),
  device_label TEXT NOT NULL,
  device_fingerprint TEXT NOT NULL,
  is_post_shared BOOLEAN NOT NULL DEFAULT FALSE,
  is_temporary BOOLEAN NOT NULL DEFAULT FALSE,
  approved_by UUID REFERENCES users(id),
  expires_at TIMESTAMPTZ,
  last_heartbeat_at TIMESTAMPTZ,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, device_fingerprint)
);

CREATE TABLE sync_queue_receipts (
  client_operation_id UUID PRIMARY KEY,
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID REFERENCES users(id),
  operation_type TEXT NOT NULL,
  client_recorded_at TIMESTAMPTZ,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  result_payload JSONB NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE configurations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  config_key TEXT NOT NULL,
  config_value JSONB NOT NULL,
  is_internal_only BOOLEAN NOT NULL DEFAULT FALSE,
  updated_by UUID REFERENCES users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, config_key)
);

CREATE TABLE bank_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  holder_user_id UUID NOT NULL REFERENCES users(id),
  bank_name TEXT NOT NULL,
  account_number_masked TEXT NOT NULL,
  holder_name TEXT NOT NULL,
  holder_role_label TEXT NOT NULL,
  is_cash_register BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE fee_components (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  is_routine BOOLEAN NOT NULL DEFAULT TRUE,
  billable_statuses TEXT[] NOT NULL DEFAULT ARRAY['occupied', 'rented'],
  start_month DATE,
  installment_months INTEGER CHECK (installment_months IS NULL OR installment_months > 0),
  linked_purpose TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE fee_rates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  component_id UUID NOT NULL REFERENCES fee_components(id) ON DELETE CASCADE,
  amount_idr BIGINT NOT NULL CHECK (amount_idr >= 0),
  effective_month DATE NOT NULL,
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (component_id, effective_month)
);

CREATE TABLE house_fee_rules (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id) ON DELETE CASCADE,
  vacant_mode TEXT NOT NULL DEFAULT 'security_only' CHECK (vacant_mode IN ('security_only', 'exempt', 'full')),
  custom_note TEXT,
  updated_by UUID REFERENCES users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (house_id)
);

CREATE TABLE bills (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id) ON DELETE CASCADE,
  billing_month DATE NOT NULL,
  component_id UUID REFERENCES fee_components(id),
  item_label TEXT NOT NULL,
  is_rate_hike_diff BOOLEAN NOT NULL DEFAULT FALSE,
  amount_idr BIGINT NOT NULL CHECK (amount_idr >= 0),
  paid_amount_idr BIGINT NOT NULL DEFAULT 0 CHECK (paid_amount_idr >= 0),
  status TEXT NOT NULL DEFAULT 'unpaid' CHECK (status IN ('unpaid', 'pending_verification', 'paid', 'exempt')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (house_id, billing_month, item_label, is_rate_hike_diff)
);

CREATE TABLE payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id) ON DELETE CASCADE,
  submitted_by UUID NOT NULL REFERENCES users(id),
  bank_account_id UUID NOT NULL REFERENCES bank_accounts(id),
  billing_months DATE[] NOT NULL,
  base_amount_idr BIGINT NOT NULL CHECK (base_amount_idr >= 0),
  unique_code_idr INTEGER NOT NULL DEFAULT 0 CHECK (unique_code_idr >= 0),
  total_transfer_idr BIGINT NOT NULL CHECK (total_transfer_idr > 0),
  proof_url TEXT,
  proof_sha256 TEXT,
  proof_dhash TEXT,
  bank_reference TEXT,
  ocr_amount_idr BIGINT,
  ocr_date DATE,
  ocr_status_keyword TEXT,
  is_flagged_suspicious BOOLEAN NOT NULL DEFAULT FALSE,
  suspicious_reason TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'underpaid', 'reversed')),
  rejection_reason TEXT,
  verified_by UUID REFERENCES users(id),
  verified_at TIMESTAMPTZ,
  receipt_number TEXT UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE opening_balances (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  bank_account_id UUID NOT NULL REFERENCES bank_accounts(id),
  balance_date DATE NOT NULL,
  amount_idr BIGINT NOT NULL,
  proof_url TEXT,
  is_estimated BOOLEAN NOT NULL DEFAULT FALSE,
  confirmed_by UUID REFERENCES users(id),
  confirmed_at TIMESTAMPTZ,
  is_locked BOOLEAN NOT NULL DEFAULT FALSE,
  UNIQUE (bank_account_id)
);

CREATE TABLE account_transfers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  from_account_id UUID NOT NULL REFERENCES bank_accounts(id),
  to_account_id UUID NOT NULL REFERENCES bank_accounts(id),
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  transfer_date DATE NOT NULL,
  proof_url TEXT NOT NULL,
  notes TEXT,
  created_by UUID NOT NULL REFERENCES users(id),
  confirmed_by UUID REFERENCES users(id),
  confirmed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE handovers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  outgoing_user_id UUID NOT NULL REFERENCES users(id),
  incoming_user_id UUID NOT NULL REFERENCES users(id),
  expected_balance_idr BIGINT NOT NULL,
  received_balance_idr BIGINT NOT NULL,
  discrepancy_idr BIGINT NOT NULL,
  discrepancy_explanation TEXT,
  outgoing_confirmed_at TIMESTAMPTZ,
  incoming_confirmed_at TIMESTAMPTZ,
  is_forced_by_ketua BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE guards (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  guard_type TEXT NOT NULL CHECK (guard_type IN ('permanent', 'reserve')),
  phone_mode TEXT NOT NULL CHECK (phone_mode IN ('post_shared', 'personal')),
  pin_hash TEXT NOT NULL,
  failed_pin_attempts INTEGER NOT NULL DEFAULT 0,
  pin_locked_until TIMESTAMPTZ,
  join_date DATE NOT NULL,
  end_date DATE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  UNIQUE (complex_id, user_id)
);

CREATE TABLE guard_rates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id) ON DELETE CASCADE,
  base_salary_idr BIGINT NOT NULL CHECK (base_salary_idr >= 0),
  reserve_shift_rate_idr BIGINT NOT NULL DEFAULT 100000 CHECK (reserve_shift_rate_idr >= 0),
  effective_month DATE NOT NULL,
  proposed_by UUID NOT NULL REFERENCES users(id),
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  UNIQUE (guard_id, effective_month)
);

CREATE TABLE shifts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  code TEXT NOT NULL CHECK (code IN ('pagi', 'siang', 'malam')),
  label TEXT NOT NULL,
  start_hour SMALLINT NOT NULL CHECK (start_hour BETWEEN 0 AND 23),
  end_hour SMALLINT NOT NULL CHECK (end_hour BETWEEN 0 AND 23),
  UNIQUE (complex_id, code)
);

CREATE TABLE shift_assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  shift_date DATE NOT NULL,
  shift_id UUID NOT NULL REFERENCES shifts(id),
  guard_id UUID REFERENCES guards(id),
  is_weekly_off_slot BOOLEAN NOT NULL DEFAULT FALSE,
  is_published BOOLEAN NOT NULL DEFAULT FALSE,
  acknowledged_at TIMESTAMPTZ,
  updated_by UUID REFERENCES users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (complex_id, shift_date, shift_id)
);

CREATE TABLE shift_offers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  assignment_id UUID NOT NULL REFERENCES shift_assignments(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'claimed', 'approved', 'cancelled')),
  claimed_by_guard_id UUID REFERENCES guards(id),
  claimed_at TIMESTAMPTZ,
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE shift_swaps (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  requester_guard_id UUID NOT NULL REFERENCES guards(id),
  requester_assignment_id UUID NOT NULL REFERENCES shift_assignments(id),
  target_guard_id UUID NOT NULL REFERENCES guards(id),
  target_assignment_id UUID REFERENCES shift_assignments(id),
  is_cross_swap BOOLEAN NOT NULL DEFAULT FALSE,
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending_guard' CHECK (status IN ('pending_guard', 'pending_coordinator', 'approved', 'rejected', 'cancelled')),
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE attendance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  assignment_id UUID NOT NULL REFERENCES shift_assignments(id),
  guard_id UUID NOT NULL REFERENCES guards(id),
  device_id UUID REFERENCES devices(id),
  login_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  logout_at TIMESTAMPTZ,
  selfie_url TEXT NOT NULL,
  is_substitute BOOLEAN NOT NULL DEFAULT FALSE,
  is_emergency_web BOOLEAN NOT NULL DEFAULT FALSE,
  shift_fraction NUMERIC(3,1) NOT NULL DEFAULT 1.0,
  hijack_reported_at TIMESTAMPTZ
);

CREATE TABLE leave_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id),
  assignment_id UUID NOT NULL REFERENCES shift_assignments(id),
  leave_type TEXT NOT NULL CHECK (leave_type IN ('izin', 'sakit', 'darurat_hp')),
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  approved_by UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE checkpoints (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  radius_meters INTEGER NOT NULL DEFAULT 30,
  qr_secret TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE patrol_rounds (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  assignment_id UUID NOT NULL REFERENCES shift_assignments(id),
  guard_id UUID NOT NULL REFERENCES guards(id),
  round_number INTEGER NOT NULL CHECK (round_number >= 1),
  window_start TIMESTAMPTZ NOT NULL,
  window_end TIMESTAMPTZ NOT NULL,
  tolerance_end TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'valid', 'missed', 'excused_incident', 'excused_weather', 'flagged', 'disputed')),
  is_manual_coordinator_entry BOOLEAN NOT NULL DEFAULT FALSE,
  manual_reason TEXT,
  reviewed_by UUID REFERENCES users(id),
  reviewed_at TIMESTAMPTZ,
  UNIQUE (assignment_id, round_number)
);

CREATE TABLE patrol_photos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  round_id UUID NOT NULL REFERENCES patrol_rounds(id) ON DELETE CASCADE,
  checkpoint_id UUID NOT NULL REFERENCES checkpoints(id),
  guard_id UUID NOT NULL REFERENCES guards(id),
  client_operation_id UUID NOT NULL UNIQUE,
  photo_url TEXT NOT NULL,
  photo_sha256 TEXT NOT NULL,
  photo_dhash TEXT NOT NULL,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  gps_accuracy_meters DOUBLE PRECISION NOT NULL,
  is_mock_location BOOLEAN NOT NULL DEFAULT FALSE,
  device_uptime_ms BIGINT,
  client_captured_at TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  is_offline_queued BOOLEAN NOT NULL DEFAULT FALSE,
  is_flagged BOOLEAN NOT NULL DEFAULT FALSE,
  flag_reason TEXT
);

CREATE TABLE extra_activities (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id),
  activity_type TEXT NOT NULL,
  before_photo_url TEXT NOT NULL,
  after_photo_url TEXT NOT NULL,
  points_awarded INTEGER NOT NULL DEFAULT 5,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  activity_date DATE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE point_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id),
  period_month DATE NOT NULL,
  entry_type TEXT NOT NULL CHECK (entry_type IN ('patrol_complete', 'extra_activity', 'missed_round', 'adjustment')),
  points_delta INTEGER NOT NULL DEFAULT 0,
  deduction_idr BIGINT NOT NULL DEFAULT 0,
  reference_id UUID,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE payslips (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id),
  period_month DATE NOT NULL,
  base_salary_idr BIGINT NOT NULL,
  scheduled_shifts NUMERIC(5,1) NOT NULL,
  attended_shifts NUMERIC(5,1) NOT NULL,
  prorated_base_idr BIGINT NOT NULL,
  extra_shifts_idr BIGINT NOT NULL DEFAULT 0,
  raw_points INTEGER NOT NULL DEFAULT 0,
  rating_multiplier NUMERIC(3,2) NOT NULL DEFAULT 1.00,
  bonus_idr BIGINT NOT NULL DEFAULT 0,
  patrol_deduction_idr BIGINT NOT NULL DEFAULT 0,
  cash_advance_deduction_idr BIGINT NOT NULL DEFAULT 0,
  carry_over_adjustment_idr BIGINT NOT NULL DEFAULT 0,
  net_pay_idr BIGINT NOT NULL,
  is_locked BOOLEAN NOT NULL DEFAULT FALSE,
  paid_transaction_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (guard_id, period_month)
);

CREATE TABLE cash_advances (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guard_id UUID NOT NULL REFERENCES guards(id),
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  remaining_idr BIGINT NOT NULL CHECK (remaining_idr >= 0),
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'active', 'settled', 'rejected')),
  approved_by UUID REFERENCES users(id),
  second_approved_by UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE ratings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  period_month DATE NOT NULL,
  guard_id UUID NOT NULL REFERENCES guards(id),
  house_id UUID REFERENCES houses(id),
  rater_user_id UUID NOT NULL REFERENCES users(id),
  is_coordinator_rating BOOLEAN NOT NULL DEFAULT FALSE,
  stars SMALLINT NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (period_month, guard_id, house_id)
);

CREATE TABLE transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  bank_account_id UUID NOT NULL REFERENCES bank_accounts(id),
  tx_type TEXT NOT NULL CHECK (tx_type IN ('income', 'expense', 'adjustment')),
  category TEXT NOT NULL,
  amount_idr BIGINT NOT NULL CHECK (amount_idr > 0),
  tx_date DATE NOT NULL,
  description TEXT NOT NULL,
  proof_url TEXT,
  linked_component_id UUID REFERENCES fee_components(id),
  requires_second_approval BOOLEAN NOT NULL DEFAULT FALSE,
  input_by UUID NOT NULL REFERENCES users(id),
  second_approved_by UUID REFERENCES users(id),
  second_approved_at TIMESTAMPTZ,
  reverses_transaction_id UUID REFERENCES transactions(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE complaints (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID REFERENCES houses(id),
  reporter_user_id UUID NOT NULL REFERENCES users(id),
  is_anonymous BOOLEAN NOT NULL DEFAULT FALSE,
  category TEXT NOT NULL,
  description TEXT NOT NULL,
  location_label TEXT,
  before_photo_url TEXT,
  after_photo_url TEXT,
  status TEXT NOT NULL DEFAULT 'received' CHECK (status IN ('received', 'in_progress', 'resolved', 'rejected')),
  merged_into_id UUID REFERENCES complaints(id),
  assigned_to UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE complaint_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  complaint_id UUID NOT NULL REFERENCES complaints(id) ON DELETE CASCADE,
  old_status TEXT,
  new_status TEXT NOT NULL,
  note TEXT,
  changed_by UUID NOT NULL REFERENCES users(id),
  changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE emergency_alerts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id),
  triggered_by UUID NOT NULL REFERENCES users(id),
  incident_type TEXT CHECK (incident_type IN ('maling', 'kebakaran', 'medis', 'lainnya')),
  status TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('sent', 'guard_responding', 'resolved', 'false_alarm_cancelled')),
  responding_guard_id UUID REFERENCES guards(id),
  responded_at TIMESTAMPTZ,
  resolved_at TIMESTAMPTZ,
  resolution_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE links (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  category TEXT NOT NULL CHECK (category IN ('cctv', 'whatsapp', 'sosmed', 'emergency_number')),
  title TEXT NOT NULL,
  subtitle TEXT,
  target_value TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE announcements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  is_important BOOLEAN NOT NULL DEFAULT FALSE,
  version INTEGER NOT NULL DEFAULT 1,
  published_by UUID NOT NULL REFERENCES users(id),
  published_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE announcement_reads (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  announcement_id UUID NOT NULL REFERENCES announcements(id) ON DELETE CASCADE,
  announcement_version INTEGER NOT NULL,
  house_id UUID NOT NULL REFERENCES houses(id),
  read_by UUID NOT NULL REFERENCES users(id),
  read_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (announcement_id, announcement_version, house_id)
);

CREATE TABLE guests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  full_name TEXT NOT NULL,
  plate_normalized TEXT,
  is_regular BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE guest_visits (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  guest_id UUID REFERENCES guests(id),
  guest_name TEXT NOT NULL,
  target_house_id UUID NOT NULL REFERENCES houses(id),
  purpose TEXT NOT NULL DEFAULT 'Bertamu',
  visitor_count INTEGER NOT NULL DEFAULT 1,
  plate_normalized TEXT,
  qr_token TEXT UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending_guard' CHECK (status IN ('pending_guard', 'pending_resident', 'allowed', 'rejected', 'checked_out', 'expired')),
  is_overnight BOOLEAN NOT NULL DEFAULT FALSE,
  is_retained BOOLEAN NOT NULL DEFAULT FALSE,
  checked_in_at TIMESTAMPTZ,
  checked_out_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE vehicles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id) ON DELETE CASCADE,
  plate_normalized TEXT NOT NULL,
  vehicle_type TEXT NOT NULL,
  color TEXT,
  is_temporary BOOLEAN NOT NULL DEFAULT FALSE,
  valid_until DATE
);

CREATE TABLE guard_logbook (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  assignment_id UUID NOT NULL REFERENCES shift_assignments(id),
  guard_id UUID NOT NULL REFERENCES guards(id),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('handover', 'incident', 'confidential')),
  notes TEXT NOT NULL,
  inventory_snapshot JSONB NOT NULL DEFAULT '{}'::jsonb,
  confirmed_by_guard_id UUID REFERENCES guards(id),
  confirmed_at TIMESTAMPTZ,
  incident_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE packages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID REFERENCES houses(id),
  recipient_name TEXT NOT NULL,
  pickup_code CHAR(4) NOT NULL,
  status TEXT NOT NULL DEFAULT 'at_post' CHECK (status IN ('at_post', 'unclear_target', 'picked_up', 'returned')),
  is_perishable BOOLEAN NOT NULL DEFAULT FALSE,
  is_damaged BOOLEAN NOT NULL DEFAULT FALSE,
  arrival_photo_url TEXT NOT NULL,
  handover_photo_url TEXT,
  received_by_guard_id UUID NOT NULL REFERENCES guards(id),
  picked_up_by_name TEXT,
  picked_up_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE reminder_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  house_id UUID NOT NULL REFERENCES houses(id),
  channel TEXT NOT NULL CHECK (channel IN ('fcm', 'whatsapp')),
  sent_by UUID REFERENCES users(id),
  sent_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE data_exports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  requested_by UUID NOT NULL REFERENCES users(id),
  export_type TEXT NOT NULL CHECK (export_type IN ('full_zip', 'monthly_backup', 'audit_csv')),
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  complex_id UUID NOT NULL REFERENCES complexes(id) ON DELETE CASCADE,
  actor_user_id UUID REFERENCES users(id),
  actor_label TEXT NOT NULL,
  module TEXT NOT NULL,
  action TEXT NOT NULL,
  target_table TEXT NOT NULL,
  target_id UUID,
  old_value JSONB,
  new_value JSONB,
  reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indexes for high-traffic queries
CREATE INDEX idx_houses_complex ON houses(complex_id, gang, block, number);
CREATE INDEX idx_bills_complex_month ON bills(complex_id, billing_month, status);
CREATE INDEX idx_bills_house_month ON bills(house_id, billing_month);
CREATE INDEX idx_payments_complex_status ON payments(complex_id, status, bank_account_id);
CREATE INDEX idx_payments_proof_hash ON payments(complex_id, proof_sha256);
CREATE INDEX idx_shift_assignments_date ON shift_assignments(complex_id, shift_date);
CREATE INDEX idx_patrol_rounds_assignment ON patrol_rounds(assignment_id, round_number);
CREATE INDEX idx_patrol_photos_hash ON patrol_photos(complex_id, photo_sha256);
CREATE INDEX idx_transactions_complex_date ON transactions(complex_id, tx_date DESC);
CREATE INDEX idx_audit_logs_complex_created ON audit_logs(complex_id, created_at DESC);

INSERT INTO schema_migrations (version, description)
VALUES ('0001', 'Initial multi-complex schema for Jaga Komplek')
ON CONFLICT (version) DO NOTHING;
