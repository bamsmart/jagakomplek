-- Migration 0065 (TA-01):
--   1. Ensure all RLS helper functions are explicitly STABLE.
--   2. Rewrite active RLS policies to wrap helper function calls in `(SELECT ...)`
--      so PostgreSQL evaluates them once per statement via InitPlan rather than
--      per scanned row.
--   3. Add missing composite/partial indexes for committee_terms, house_members,
--      bills, payments, transactions, attendance, patrol_rounds/photos,
--      complaints, notification_outbox, house_watch_checks, and operational tables.

-- =============================================================================
-- 1. Guarantee STABLE volatility on all RLS/session helper functions
-- =============================================================================

ALTER FUNCTION app.current_sub() STABLE;
ALTER FUNCTION app.current_email() STABLE;
ALTER FUNCTION app.jwt_kind() STABLE;
ALTER FUNCTION app.is_pos_device(UUID) STABLE;
ALTER FUNCTION app.is_guard_session(UUID) STABLE;
ALTER FUNCTION app.is_approved_resident(UUID) STABLE;
ALTER FUNCTION app.is_revoked_pos_device() STABLE;
ALTER FUNCTION app.current_guard_id(UUID) STABLE;
ALTER FUNCTION app.is_executive_committee(UUID) STABLE;
ALTER FUNCTION app.is_any_committee(UUID) STABLE;
ALTER FUNCTION app.has_other_executive_committee(UUID, UUID) STABLE;
ALTER FUNCTION app.current_registration_complex_id() STABLE;
ALTER FUNCTION app.current_identity_user_id(UUID) STABLE;
ALTER FUNCTION public.current_user_complex_id() STABLE;
ALTER FUNCTION public.current_app_user_id() STABLE;
ALTER FUNCTION public.current_pending_user_id() STABLE;
ALTER FUNCTION public.has_committee_role(UUID, TEXT[]) STABLE;

-- =============================================================================
-- 2. Missing Indexes for RLS & Hot Queries
-- =============================================================================

CREATE INDEX IF NOT EXISTS committee_terms_user_complex_active_idx
  ON public.committee_terms (user_id, complex_id)
  WHERE is_active = TRUE;

CREATE INDEX IF NOT EXISTS house_members_user_idx
  ON public.house_members (user_id);

CREATE INDEX IF NOT EXISTS house_members_user_house_active_idx
  ON public.house_members (user_id, house_id)
  WHERE is_active = TRUE;

CREATE INDEX IF NOT EXISTS idx_bills_complex_status_month
  ON public.bills (complex_id, status, billing_month);

CREATE INDEX IF NOT EXISTS idx_payments_complex_created
  ON public.payments (complex_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_transactions_complex_type_date
  ON public.transactions (complex_id, tx_type, tx_date DESC);

CREATE INDEX IF NOT EXISTS idx_attendance_complex_login
  ON public.attendance (complex_id, login_at DESC);

CREATE INDEX IF NOT EXISTS idx_patrol_rounds_complex_window
  ON public.patrol_rounds (complex_id, window_start DESC);

CREATE INDEX IF NOT EXISTS idx_patrol_photos_complex_received
  ON public.patrol_photos (complex_id, server_received_at DESC);

CREATE INDEX IF NOT EXISTS idx_complaints_complex_status_created
  ON public.complaints (complex_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notification_outbox_complex_created
  ON public.notification_outbox (complex_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_house_watch_checks_complex_checked
  ON public.house_watch_checks (complex_id, checked_at DESC);

CREATE INDEX IF NOT EXISTS idx_emergency_alerts_complex_created
  ON public.emergency_alerts (complex_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_announcements_complex_published
  ON public.announcements (complex_id, published_at DESC);

CREATE INDEX IF NOT EXISTS idx_guest_visits_complex_created
  ON public.guest_visits (complex_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_packages_complex_status_created
  ON public.packages (complex_id, status, created_at DESC);

-- =============================================================================
-- 3. Rewrite RLS Policies Using InitPlan `(SELECT ...)` Pattern
-- =============================================================================

-- Complexes & users
DROP POLICY IF EXISTS rls_complexes_read ON public.complexes;
CREATE POLICY rls_complexes_read ON public.complexes
FOR SELECT USING (id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_users_read ON public.users;
CREATE POLICY rls_users_read ON public.users
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_user_active_complex_self ON public.user_active_complex;
CREATE POLICY rls_user_active_complex_self ON public.user_active_complex
FOR SELECT USING (auth_uid = (SELECT app.current_sub()));

-- Houses & membership
DROP POLICY IF EXISTS rls_houses_read ON public.houses;
CREATE POLICY rls_houses_read ON public.houses
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_house_members_read ON public.house_members;
CREATE POLICY rls_house_members_read ON public.house_members
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_pos_device((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_committee_roles_read ON public.committee_roles;
CREATE POLICY rls_committee_roles_read ON public.committee_roles
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_committee_terms_read ON public.committee_terms;
CREATE POLICY rls_committee_terms_read ON public.committee_terms
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_complex_invites_committee ON public.complex_invites;
CREATE POLICY rls_complex_invites_committee ON public.complex_invites
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_registration_requests_read ON public.registration_requests;
CREATE POLICY rls_registration_requests_read ON public.registration_requests
FOR SELECT USING (
  user_id = (SELECT public.current_pending_user_id())
  OR (
    complex_id = (SELECT public.current_user_complex_id())
    AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

-- Configurations & dues
DROP POLICY IF EXISTS rls_configurations_read ON public.configurations;
CREATE POLICY rls_configurations_read ON public.configurations
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    is_internal_only = FALSE
    OR (
      NOT (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
      AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    )
  )
);

DROP POLICY IF EXISTS rls_bank_accounts_read ON public.bank_accounts;
CREATE POLICY rls_bank_accounts_read ON public.bank_accounts
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_approved_resident((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_fee_components_read ON public.fee_components;
CREATE POLICY rls_fee_components_read ON public.fee_components
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_pos_device((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_fee_rates_read ON public.fee_rates;
CREATE POLICY rls_fee_rates_read ON public.fee_rates
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_pos_device((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_house_fee_rules_read ON public.house_fee_rules;
CREATE POLICY rls_house_fee_rules_read ON public.house_fee_rules
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_approved_resident((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_bills_read ON public.bills;
CREATE POLICY rls_bills_read ON public.bills
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_payments_read ON public.payments;
CREATE POLICY rls_payments_read ON public.payments
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = payments.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_credits_read ON public.house_credits;
CREATE POLICY rls_house_credits_read ON public.house_credits
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_credits.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_credit_usages_read ON public.house_credit_usages;
CREATE POLICY rls_house_credit_usages_read ON public.house_credit_usages
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_credit_usages.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_cash_payment_allocations_read ON public.cash_payment_allocations;
CREATE POLICY rls_cash_payment_allocations_read ON public.cash_payment_allocations
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_transactions_read ON public.transactions;
CREATE POLICY rls_transactions_read ON public.transactions
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_opening_balances_read ON public.opening_balances;
CREATE POLICY rls_opening_balances_read ON public.opening_balances
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_account_transfers_read ON public.account_transfers;
CREATE POLICY rls_account_transfers_read ON public.account_transfers
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND NOT (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_handovers_read ON public.handovers;
CREATE POLICY rls_handovers_read ON public.handovers
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

-- Guards & Patrol
DROP POLICY IF EXISTS rls_guards_read ON public.guards;
CREATE POLICY rls_guards_read ON public.guards
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_guard_rates_read ON public.guard_rates;
CREATE POLICY rls_guard_rates_read ON public.guard_rates
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_shifts_read ON public.shifts;
CREATE POLICY rls_shifts_read ON public.shifts
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_shift_assignments_read ON public.shift_assignments;
CREATE POLICY rls_shift_assignments_read ON public.shift_assignments
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_shift_offers_read ON public.shift_offers;
CREATE POLICY rls_shift_offers_read ON public.shift_offers
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_shift_swaps_read ON public.shift_swaps;
CREATE POLICY rls_shift_swaps_read ON public.shift_swaps
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_attendance_read ON public.attendance;
CREATE POLICY rls_attendance_read ON public.attendance
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_leave_requests_read ON public.leave_requests;
CREATE POLICY rls_leave_requests_read ON public.leave_requests
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_checkpoints_read ON public.checkpoints;
CREATE POLICY rls_checkpoints_read ON public.checkpoints
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_patrol_rounds_read ON public.patrol_rounds;
CREATE POLICY rls_patrol_rounds_read ON public.patrol_rounds
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_patrol_photos_read ON public.patrol_photos;
CREATE POLICY rls_patrol_photos_read ON public.patrol_photos
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_extra_activities_read ON public.extra_activities;
CREATE POLICY rls_extra_activities_read ON public.extra_activities
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_point_ledger_read ON public.point_ledger;
CREATE POLICY rls_point_ledger_read ON public.point_ledger
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR guard_id = (SELECT app.current_guard_id((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_cash_advances_read ON public.cash_advances;
CREATE POLICY rls_cash_advances_read ON public.cash_advances
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR guard_id = (SELECT app.current_guard_id((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_payslips_read ON public.payslips;
CREATE POLICY rls_payslips_read ON public.payslips
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR guard_id = (SELECT app.current_guard_id((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_ratings_read ON public.ratings;
CREATE POLICY rls_ratings_read ON public.ratings
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    rater_user_id = (SELECT public.current_app_user_id())
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

-- Operational & Community
DROP POLICY IF EXISTS rls_complaints_read ON public.complaints;
CREATE POLICY rls_complaints_read ON public.complaints
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    reporter_user_id = (SELECT public.current_app_user_id())
    OR is_anonymous = FALSE
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_complaint_history_read ON public.complaint_history;
CREATE POLICY rls_complaint_history_read ON public.complaint_history
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND EXISTS (
    SELECT 1 FROM public.complaints c
    WHERE c.id = complaint_history.complaint_id
      AND c.complex_id = (SELECT public.current_user_complex_id())
  )
);

DROP POLICY IF EXISTS rls_emergency_alerts_read ON public.emergency_alerts;
CREATE POLICY rls_emergency_alerts_read ON public.emergency_alerts
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_links_read ON public.links;
CREATE POLICY rls_links_read ON public.links
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_announcements_read ON public.announcements;
CREATE POLICY rls_announcements_read ON public.announcements
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_announcement_reads_read ON public.announcement_reads;
CREATE POLICY rls_announcement_reads_read ON public.announcement_reads
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_guests_read ON public.guests;
CREATE POLICY rls_guests_read ON public.guests
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_guest_visits_read ON public.guest_visits;
CREATE POLICY rls_guest_visits_read ON public.guest_visits
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = guest_visits.target_house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_vehicles_read ON public.vehicles;
CREATE POLICY rls_vehicles_read ON public.vehicles
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = vehicles.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_guard_logbook_read ON public.guard_logbook;
CREATE POLICY rls_guard_logbook_read ON public.guard_logbook
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR (
      (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
      AND entry_type <> 'confidential'
    )
  )
);

DROP POLICY IF EXISTS rls_packages_read ON public.packages;
CREATE POLICY rls_packages_read ON public.packages
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = packages.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_reminder_logs_read ON public.reminder_logs;
CREATE POLICY rls_reminder_logs_read ON public.reminder_logs
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_data_exports_read ON public.data_exports;
CREATE POLICY rls_data_exports_read ON public.data_exports
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_audit_logs_read ON public.audit_logs;
CREATE POLICY rls_audit_logs_read ON public.audit_logs
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_devices_read ON public.devices;
CREATE POLICY rls_devices_read ON public.devices
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    user_id = (SELECT public.current_app_user_id())
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_sync_queue_receipts_read ON public.sync_queue_receipts;
CREATE POLICY rls_sync_queue_receipts_read ON public.sync_queue_receipts
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    user_id = (SELECT public.current_app_user_id())
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_push_tokens_self ON public.push_tokens;
CREATE POLICY rls_push_tokens_self ON public.push_tokens
FOR ALL USING (auth_sub = (SELECT app.current_sub()))
WITH CHECK (
  auth_sub = (SELECT app.current_sub())
  AND complex_id = (SELECT public.current_user_complex_id())
);

DROP POLICY IF EXISTS rls_notification_outbox_committee ON public.notification_outbox;
CREATE POLICY rls_notification_outbox_committee ON public.notification_outbox
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_pos_devices_read ON public.pos_devices;
CREATE POLICY rls_pos_devices_read ON public.pos_devices
FOR SELECT USING (
  firebase_anon_sub = (SELECT app.current_sub())
  OR (
    complex_id = (SELECT public.current_user_complex_id())
    AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_device_pairing_codes_read ON public.device_pairing_codes;
CREATE POLICY rls_device_pairing_codes_read ON public.device_pairing_codes
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_client_errors_read ON public.client_errors;
CREATE POLICY rls_client_errors_read ON public.client_errors
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_job_runs_read ON public.job_runs;
CREATE POLICY rls_job_runs_read ON public.job_runs
FOR SELECT USING ((SELECT app.is_any_committee((SELECT public.current_user_complex_id()))));

DROP POLICY IF EXISTS rls_payment_disputes_read ON public.payment_disputes;
CREATE POLICY rls_payment_disputes_read ON public.payment_disputes
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    user_id = (SELECT public.current_app_user_id())
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_patrol_disputes_read ON public.patrol_disputes;
CREATE POLICY rls_patrol_disputes_read ON public.patrol_disputes
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR guard_id = (SELECT app.current_guard_id((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_reconciliations_read ON public.reconciliations;
CREATE POLICY rls_reconciliations_read ON public.reconciliations
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_published_reports_read ON public.published_reports;
CREATE POLICY rls_published_reports_read ON public.published_reports
FOR SELECT USING (complex_id = (SELECT public.current_user_complex_id()));

DROP POLICY IF EXISTS rls_committee_handovers_read ON public.committee_handovers;
CREATE POLICY rls_committee_handovers_read ON public.committee_handovers
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
);

DROP POLICY IF EXISTS rls_app_feedback_read ON public.app_feedback;
CREATE POLICY rls_app_feedback_read ON public.app_feedback
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    user_id = (SELECT public.current_app_user_id())
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
  )
);

DROP POLICY IF EXISTS rls_house_watches_read ON public.house_watches;
CREATE POLICY rls_house_watches_read ON public.house_watches
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watches.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

DROP POLICY IF EXISTS rls_house_watch_checks_read ON public.house_watch_checks;
CREATE POLICY rls_house_watch_checks_read ON public.house_watch_checks
FOR SELECT USING (
  complex_id = (SELECT public.current_user_complex_id())
  AND (
    (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
    OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
    OR EXISTS (
      SELECT 1 FROM public.house_members hm
      WHERE hm.house_id = house_watch_checks.house_id
        AND hm.user_id = (SELECT public.current_app_user_id())
        AND hm.is_active = TRUE
    )
  )
);

-- Storage objects: wrap helper calls in (SELECT ...) while preserving write-once evidence buckets.
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_insert ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_insert ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND position('..' in name) = 0
        AND (
          (bucket_id IN ('patrol-photos', 'selfies') AND (
            (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_executive_committee((SELECT public.current_user_complex_id())))
          ))
          OR (bucket_id = 'payment-proofs' AND (
            split_part(name, '/', 2) = (SELECT public.current_app_user_id())::text
            OR EXISTS (
              SELECT 1 FROM public.house_members hm
              WHERE hm.complex_id = (SELECT public.current_user_complex_id())
                AND hm.user_id = (SELECT public.current_app_user_id())
                AND hm.is_active = TRUE
                AND split_part(name, '/', 2) = hm.house_id::text
            )
          ))
          OR (bucket_id = 'expense-receipts' AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id()))))
          OR (bucket_id IN ('complaints', 'avatars') AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
    $pol$;

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_update ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_update ON storage.objects
      FOR UPDATE TO authenticated
      USING (
        bucket_id IN ('expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND (
          (bucket_id = 'expense-receipts' AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id()))))
          OR (bucket_id IN ('complaints', 'avatars') AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
      WITH CHECK (
        bucket_id IN ('expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND (
          (bucket_id = 'expense-receipts' AND (SELECT app.is_executive_committee((SELECT public.current_user_complex_id()))))
          OR (bucket_id IN ('complaints', 'avatars') AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
    $pol$;

    EXECUTE 'DROP POLICY IF EXISTS rls_storage_complex_read ON storage.objects';
    EXECUTE $pol$
      CREATE POLICY rls_storage_complex_read ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id IN ('patrol-photos', 'selfies', 'payment-proofs', 'expense-receipts', 'complaints', 'avatars')
        AND split_part(name, '/', 1) = (SELECT public.current_user_complex_id())::text
        AND (
          (bucket_id IN ('patrol-photos', 'selfies') AND (
            (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
            OR (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
          ))
          OR (bucket_id = 'payment-proofs' AND (
            (SELECT app.is_any_committee((SELECT public.current_user_complex_id())))
            OR ((SELECT public.current_app_user_id()) IS NOT NULL AND (
              split_part(name, '/', 2) = (SELECT public.current_app_user_id())::text
              OR EXISTS (
                SELECT 1 FROM public.house_members hm
                WHERE hm.complex_id = (SELECT public.current_user_complex_id())
                  AND hm.user_id = (SELECT public.current_app_user_id())
                  AND hm.is_active = TRUE
                  AND split_part(name, '/', 2) = hm.house_id::text
              )
            ))
          ))
          OR (bucket_id IN ('expense-receipts', 'complaints', 'avatars') AND (
            (SELECT public.current_app_user_id()) IS NOT NULL
            OR (SELECT app.is_guard_session((SELECT public.current_user_complex_id())))
          ))
        )
      )
    $pol$;
  END IF;
END $$;

INSERT INTO public.schema_migrations (version, description)
VALUES ('0065', 'TA-01: Rewrite active RLS policies with InitPlan (SELECT ...) wrappers, guarantee STABLE helpers, and add composite/partial indexes')
ON CONFLICT (version) DO NOTHING;
