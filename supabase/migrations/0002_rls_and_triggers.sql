-- 0002_rls_and_triggers.sql
-- Strict Row Level Security (multi-complex isolation + role separation) & immutable audit triggers.

-- Prevent UPDATE or DELETE on audit_logs by anyone (even table owners via trigger).
CREATE OR REPLACE FUNCTION prevent_audit_log_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'audit_logs is append-only and cannot be modified or deleted';
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_logs_immutable ON audit_logs;
CREATE TRIGGER trg_audit_logs_immutable
BEFORE UPDATE OR DELETE ON audit_logs
FOR EACH ROW EXECUTE FUNCTION prevent_audit_log_mutation();

-- Prevent deleting financial transactions (must use reversal transaction).
CREATE OR REPLACE FUNCTION prevent_transaction_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'transactions cannot be deleted; insert a reversal transaction instead';
END;
$$;

DROP TRIGGER IF EXISTS trg_transactions_no_delete ON transactions;
CREATE TRIGGER trg_transactions_no_delete
BEFORE DELETE ON transactions
FOR EACH ROW EXECUTE FUNCTION prevent_transaction_delete();

-- Helper lookup functions (SECURITY DEFINER to safely inspect memberships)
CREATE OR REPLACE FUNCTION current_app_user_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  SELECT id FROM users WHERE auth_uid = auth.uid() AND is_active = TRUE LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION current_user_complex_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  SELECT complex_id FROM users WHERE auth_uid = auth.uid() AND is_active = TRUE LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION has_committee_role(p_complex_id UUID, p_role_codes TEXT[])
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM committee_terms ct
    JOIN committee_roles cr ON cr.id = ct.role_id
    WHERE ct.complex_id = p_complex_id
      AND ct.user_id = current_app_user_id()
      AND ct.is_active = TRUE
      AND (ct.end_date IS NULL OR ct.end_date >= CURRENT_DATE)
      AND cr.code = ANY(p_role_codes)
  );
$$;

-- Enable RLS across all tables
ALTER TABLE complexes ENABLE ROW LEVEL SECURITY;
ALTER TABLE houses ENABLE ROW LEVEL SECURITY;
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE house_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE configurations ENABLE ROW LEVEL SECURITY;
ALTER TABLE bank_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE fee_components ENABLE ROW LEVEL SECURITY;
ALTER TABLE fee_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE house_fee_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE bills ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE guards ENABLE ROW LEVEL SECURITY;
ALTER TABLE guard_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE shift_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE shift_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE shift_swaps ENABLE ROW LEVEL SECURITY;
ALTER TABLE attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE patrol_rounds ENABLE ROW LEVEL SECURITY;
ALTER TABLE patrol_photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE payslips ENABLE ROW LEVEL SECURITY;
ALTER TABLE cash_advances ENABLE ROW LEVEL SECURITY;
ALTER TABLE ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE complaints ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;

-- Complex isolation baseline policies
CREATE POLICY rls_houses_read ON houses
FOR SELECT USING (complex_id = current_user_complex_id());

CREATE POLICY rls_houses_manage ON houses
FOR ALL USING (has_committee_role(complex_id, ARRAY['ketua', 'bendahara']));

-- Configurations: guards CANNOT read internal-only rules (such as 20% deduction cap).
CREATE POLICY rls_configurations_read ON configurations
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    is_internal_only = FALSE
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

-- Bills: transparent across the complex (amounts are controlled in views/UI for neighbors).
CREATE POLICY rls_bills_read ON bills
FOR SELECT USING (complex_id = current_user_complex_id());

-- Payments: house members see their own; committee & cash auditors see all in complex.
-- Committee member CANNOT approve/verify their own house's payment.
CREATE POLICY rls_payments_read ON payments
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (
      SELECT 1 FROM house_members hm
      WHERE hm.house_id = payments.house_id
        AND hm.user_id = current_app_user_id()
        AND hm.is_active = TRUE
    )
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

CREATE POLICY rls_payments_verify_guardrail ON payments
FOR UPDATE USING (
  has_committee_role(complex_id, ARRAY['ketua', 'bendahara'])
  AND NOT EXISTS (
    SELECT 1 FROM house_members hm
    WHERE hm.house_id = payments.house_id
      AND hm.user_id = current_app_user_id()
      AND hm.is_active = TRUE
  )
);

-- Payslips: guards ONLY see their own payslips; coordinator/treasurer/ketua/auditor can read complex slips.
CREATE POLICY rls_payslips_read ON payslips
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    EXISTS (
      SELECT 1 FROM guards g
      WHERE g.id = payslips.guard_id AND g.user_id = current_app_user_id()
    )
    OR has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'pemeriksa_kas'])
  )
);

-- Transactions: visible to all approved complex members for financial transparency; write only by bendahara/ketua.
CREATE POLICY rls_transactions_read ON transactions
FOR SELECT USING (complex_id = current_user_complex_id());

CREATE POLICY rls_transactions_write ON transactions
FOR INSERT WITH CHECK (has_committee_role(complex_id, ARRAY['ketua', 'bendahara']));

-- Anonymous complaints: reporter_user_id is hidden at view/RPC level; only system admin via audit logs may inspect.
CREATE POLICY rls_complaints_read ON complaints
FOR SELECT USING (
  complex_id = current_user_complex_id()
  AND (
    reporter_user_id = current_app_user_id()
    OR is_anonymous = FALSE
    OR has_committee_role(complex_id, ARRAY['ketua', 'koordinator_keamanan'])
  )
);

-- Audit logs: readable by committee & pemeriksa_kas; append-only.
CREATE POLICY rls_audit_logs_read ON audit_logs
FOR SELECT USING (
  has_committee_role(complex_id, ARRAY['ketua', 'bendahara', 'koordinator_keamanan', 'sekretaris', 'pemeriksa_kas'])
);

-- Generic audit helper trigger for key financial/status changes
CREATE OR REPLACE FUNCTION log_audit_event()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  INSERT INTO audit_logs (
    complex_id,
    actor_user_id,
    actor_label,
    module,
    action,
    target_table,
    target_id,
    old_value,
    new_value
  ) VALUES (
    COALESCE(NEW.complex_id, OLD.complex_id),
    current_app_user_id(),
    COALESCE((SELECT full_name FROM users WHERE id = current_app_user_id()), 'Sistem'),
    TG_TABLE_NAME,
    TG_OP,
    TG_TABLE_NAME,
    COALESCE(NEW.id, OLD.id),
    CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) ELSE NULL END,
    CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) ELSE NULL END
  );
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_houses ON houses;
CREATE TRIGGER trg_audit_houses
AFTER UPDATE ON houses
FOR EACH ROW EXECUTE FUNCTION log_audit_event();

DROP TRIGGER IF EXISTS trg_audit_payments ON payments;
CREATE TRIGGER trg_audit_payments
AFTER UPDATE ON payments
FOR EACH ROW EXECUTE FUNCTION log_audit_event();

DROP TRIGGER IF EXISTS trg_audit_transactions ON transactions;
CREATE TRIGGER trg_audit_transactions
AFTER INSERT OR UPDATE ON transactions
FOR EACH ROW EXECUTE FUNCTION log_audit_event();

INSERT INTO schema_migrations (version, description)
VALUES ('0002', 'RLS policies, non-self approval guardrails, and immutable audit triggers')
ON CONFLICT (version) DO NOTHING;
