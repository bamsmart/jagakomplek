-- 0004_seed_pilot_complex.sql
-- F1.8: Pilot demo seed data has been moved to `supabase/seed.sql` so production
-- `supabase db push` does NOT insert dummy complex data into the shared server.
-- Local & staging environments load `supabase/seed.sql` via `supabase db reset`.

INSERT INTO schema_migrations (version, description)
VALUES ('0004', 'Seed moved to supabase/seed.sql (local/staging only; production-safe no-op)')
ON CONFLICT (version) DO NOTHING;
