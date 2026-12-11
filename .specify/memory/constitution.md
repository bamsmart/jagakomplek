# Jaga Komplek Constitution

## Core Principles

### I. Layered Architecture & Explicit Outcomes
All application code under `lib/` MUST strictly preserve the four-layer boundary:
- `lib/core/`: Cross-cutting config (`ComplexConfig`), localization (`app_l10n`), theming (`app_palettes`, `app_theme`), platform utilities (`system_bars`), explicit result types (`AppResult<T>`, `AppException`), and pure utilities (`wib_date_time`, `rupiah_formatter`, `geo_math`, `clock_integrity`, `idempotency_key`, `image_hasher`, `input_validators`).
- `lib/domain/`: Immutable data models (`models/`) and pure, deterministic business logic engines (`engines/`) with zero Flutter widget or I/O dependencies.
- `lib/data/`: Single-source-of-truth reactive state (`KomplekRepository extends ChangeNotifier` plus modular facades in `modules/`) and platform-abstracted services (`services/`) using `_io`/`_web`/`_stub` conditional imports where platform capabilities differ.
- `lib/ui/`: Declarative path-based routing (`ui/routing/`), reusable widgets (`ui/core/widgets/`), input formatters (`ui/core/formatters/`), and role-scoped feature views (`ui/features/{auth,onboarding,warga,satpam,pengurus}/`).

Operational methods in repositories, engines, and services MUST return explicit `AppResult<T>` (`AppSuccess` / `AppFailure` with `AppException`) instead of silently returning `null` or swallowing exceptions. Native Android Jetpack Compose or XML patterns MUST NOT be applied to Flutter code under `lib/` or `test/`.

**Rationale**: Clear layer boundaries keep domain calculations independently testable, prevent UI widgets from accumulating business logic, and ensure every failure path is surfaced explicitly.

### II. Multi-Tenant Isolation & Firebase-Supabase Identity (NON-NEGOTIABLE)
Every complex-scoped database table, query, storage path, and RPC MUST be isolated by `complex_id` and protected by PostgreSQL Row Level Security (RLS).
- Supabase SQL migrations numbered `0006` and above MUST NOT use UUID-only `auth.uid()`; they MUST use `app.current_sub()` to match Firebase Auth string UIDs.
- Pilot seed data (`Komplek Melati Asri`) MUST reside exclusively in `supabase/seed.sql` and MUST NEVER appear inside `supabase/migrations/`.
- Secrets, private keys, JWTs, and native secret configs (`android/app/google-services.json`, `.env`) MUST NOT be committed to Git.

**Rationale**: All residential complexes share one Supabase backend. A single missing RLS check, incompatible `auth.uid()` cast, or leaked credential would cause cross-tenant data exposure or auth breakage.

### III. Offline-First Resilience & Production-Demo Separation (NON-NEGOTIABLE)
Field operations (especially guard patrol photos and resident payment proof uploads) MUST work offline via persistent queues (`OfflineSyncQueue`, `OfflinePhotoStore`, `LocalSnapshotCache`) and reconcile safely using idempotency keys (`idempotency_key.dart`) once connectivity returns.
- Production builds (`DEMO_MODE=false`, flavor `prod`) MUST NEVER fall back to pilot demo data (`Komplek Melati Asri`), even if Firebase/Supabase initialization fails offline.
- Production sessions MUST NEVER paint a role home screen before session restoration resolves (`AppRoute.login` or `AppRoute.loading`).
- Demo mode MUST remain isolated behind `--flavor demo -t lib/main_demo.dart` or explicit `DEMO_MODE=true`.

**Rationale**: Guard posts and residential areas frequently experience intermittent connectivity, while leaking demo data into production erodes resident trust and corrupts financial records.

### IV. Anti-Fraud, Governance Integrity & Zero-Cost Constraints
Financial, patrol, and governance workflows MUST enforce server-verifiable integrity and zero-cost operational sustainability:
- Time-sensitive records MUST use WIB (`WibDateTime`) with server-side timestamps and clock integrity checks (`clock_integrity.dart`).
- Payment proofs and patrol photos MUST support live capture, duplicate/hash verification (`image_hasher.dart` in isolates), and receipt checks (`payment_proof_checks.dart`, `receipt_likeness_checker.dart`).
- Pengurus governance MUST enforce separation of duties: an administrator MUST NOT self-approve their own household payments, self-submitted expenses, family payroll/cash advances, or complaints from their own house; every approval MUST record actor and timestamp in audit logs.
- Architecture and asset choices MUST stay within free-tier quotas (Supabase Free, Firebase Spark/FCM, Cloudflare Workers static PWA) and keep decoded image caches bounded (`kIsWeb ? 50 / 20MB : 80 / 32MB`) for 2–3 GB RAM Android devices.

**Rationale**: Residential communities operate on tight budgets and high trust; preventing self-approval and fraud while keeping infrastructure cost at zero is essential for adoption.

### V. Strict Typing, Static Analysis & Flutter CLI Discipline
All Dart/Flutter code MUST satisfy the strict analyzer and lint rules configured in `analysis_options.yaml`:
- `strict-casts: true`, `strict-inference: true`, `strict-raw-types: true`.
- `missing_required_param`, `missing_return`, and `must_be_immutable` are treated as errors.
- Mandatory lints include `avoid_dynamic_calls`, `avoid_print`, `directives_ordering`, `prefer_const_constructors`, `prefer_const_declarations`, `prefer_final_fields`, `prefer_final_locals`, `prefer_single_quotes`, `require_trailing_commas`, `sort_child_properties_last`, `unawaited_futures`, `use_key_in_widget_constructors`, and `use_super_parameters`.
- Developers and agents MUST use Flutter CLI commands (`flutter pub`, `flutter analyze`, `flutter test`, `flutter gen-l10n`, `flutter build`) instead of raw `dart` commands for Flutter workflows, except `dart format` for formatting checks.

**Rationale**: Strict static typing and uniform lints eliminate whole classes of runtime type errors, memory leaks from unawaited futures, and noisy diffs across a large single-repo codebase.

### VI. Localization, Accessibility & Visual Craft Standards
All user-facing copy MUST be localized via `flutter_localizations` + `l10n.yaml` (`lib/l10n/app_id.arb` as the non-nullable template, plus `en`, `jv`, `su`, and `bew` with regional fallback delegates in `regional_localizations_delegates.dart`).
- Hardcoded UI strings MUST be avoided and audited with `tool/audit_hardcoded_l10n.dart`; `l10n_untranslated.json` MUST remain clean for supported locales.
- Bundled SIL OFL fonts (`assets/fonts/`) MUST be used instead of runtime font downloads, and Web PWA builds MUST pass `--no-web-resources-cdn`.
- UI changes MUST preserve edge-to-edge system bar handling (`AppSystemBars`), minimum readable font sizes, WCAG-compliant contrast across all switchable palettes (`AppPalettes`), and lifecycle-safe disposal (`DisposeOnUnmount`, `VisibleRouteListenableBuilder`).

**Rationale**: Residents include older adults on low-end phones and regional-language speakers; offline-bundled typography, strong contrast, and complete localization ensure universal usability.

### VII. Comprehensive Testing & Release Verification Gates
Every feature or bug fix MUST include automated verification matching its layer:
- Domain engines (`test/domain/`): Pure unit tests covering billing, payroll, scheduling, patrol, and analytics edge cases.
- Data & services (`test/data/`, `test/onboarding/`): Repository state, offline queue persistence, multi-tenant guards, and `release_mode_guard_test.dart` with `--dart-define=DEMO_MODE=false`.
- UI (`test/ui/`): Widget tests including contrast, min font size, font consistency, theme switching, edge-to-edge, dialog controller disposal, and visible-route rebuild guards.
- Backend (`supabase/tests/`, `tool/sql_test/run.sh`, `tool/sql_check/run.sh`): pgTAP RLS/identity/tenant tests on PostgreSQL 16 and `deno check` on all Supabase Edge Functions.

**Rationale**: Automated cross-layer verification catches regressions across mobile, web PWA, and PostgreSQL RLS before they reach live communities.

## Technology Stack & Architecture Constraints

- **Client Runtime**: Flutter (stable `3.38.x`, Dart SDK `^3.10.7`), targeting Android (flavors `prod` and `demo`, Java 17 toolchain, `targetSdkVersion >= 36`) and Web/PWA (path URL strategy via `usePathUrlStrategy()`, deployed as Cloudflare Workers static assets via `wrangler.jsonc`).
- **Unified Multi-Role App**: Single Flutter codebase serving `warga`, `satpam`, and `pengurus` with clean path routes (`/masuk`, `/memuat`, `/awal`, `/mulai`, `/gabung`, `/warga/...`, `/satpam/...`, `/pengurus/...`).
- **Core Packages (`pubspec.yaml`)**:
  - State & l10n: `flutter_localizations`, `intl`, `ChangeNotifier`-based `KomplekRepository`.
  - Backend & Auth: `firebase_core`, `firebase_auth`, `google_sign_in`, `supabase_flutter`.
  - Notifications & Device: `firebase_messaging`, `flutter_local_notifications`, `geolocator`, `local_auth`, `flutter_secure_storage`, `shared_preferences`.
  - Domain Utilities: `qr_flutter`, `excel` (house import & analytics export).
- **Backend & Infrastructure**:
  - Supabase PostgreSQL (37+ versioned SQL migrations in `supabase/migrations/`, RLS, Realtime, Storage, RPCs).
  - Supabase Edge Functions (Deno 2.x): `firebase-set-claims`, `send-push`, `quota-check`, `archive-photos`, `_shared/firebase_admin.ts`.
  - CI/CD: GitHub Actions (`.github/workflows/ci.yml`, `deploy.yml`, `backup-and-keepalive.yml`) with `gitleaks`, pgTAP, Deno type-check, Flutter test/build, and Play Store `targetSdkVersion >= 36` APK badging check.
- **Documentation & Design Source of Truth**:
  - `README.md` is the product single source of truth (`docs/rancangan/Rancangan-Aplikasi-Komplek.md`, `docs/tasklist.txt`, and `docs/desain/screens/` provide specs, roadmap, and 98 reference screens).
  - `AGENTS.md` and `.agents/rules/flutter-skill.md` mandate activating the `flutter-apps` skill for all Flutter/Dart engineering work.

## Development Workflow & Quality Gates

Before merging or completing any change, the following verification gates MUST pass cleanly:

1. **Formatting**: `dart format --output=none --set-exit-if-changed .`
2. **Static Analysis**: `flutter analyze` (zero errors and zero lint violations).
3. **Flutter Tests**: `flutter test` (plus `flutter test --dart-define=DEMO_MODE=false test/onboarding/release_mode_guard_test.dart` for onboarding/session/config changes).
4. **SQL & Edge Function Gates** (when touching `supabase/`):
   - Zero `auth.uid()` in migrations `>= 0006` and zero pilot seed data in `supabase/migrations/`.
   - `tool/sql_test/run.sh` (pgTAP suite on PostgreSQL 16).
   - `deno check` on modified Edge Functions under `supabase/functions/`.
5. **Release Build Verification** (for release/platform changes):
   - Web PWA: `flutter build web --release --no-web-resources-cdn`
   - Android Prod: `flutter build apk --release --flavor prod` (verified `targetSdkVersion >= 36`)
   - Android Demo: `flutter build apk --release --flavor demo -t lib/main_demo.dart`
6. **Secret Hygiene**: `gitleaks` and tracked-secret guard MUST pass with zero findings.

## Governance

- This constitution supersedes ad-hoc conventions and serves as the authoritative governance baseline for Spec Kit planning, specification, and implementation workflows in `jaga_komplek`.
- All pull requests, architectural plans, and Spec Kit specifications MUST verify compliance with Core Principles I–VII; any intentional deviation or added complexity MUST be explicitly documented and justified in the plan or PR description.
- Amendments to this constitution MUST follow semantic versioning (`MAJOR` for backward-incompatible principle removals or redefinitions, `MINOR` for new principles or materially expanded rules, `PATCH` for clarifications and wording refinements) and update the `Last Amended` date.
- Runtime agent and developer guidance is maintained in `AGENTS.md`, `README.md`, and `.agents/rules/flutter-skill.md`, which MUST remain consistent with this constitution.

**Version**: 1.0.0 | **Ratified**: 2026-12-13 | **Last Amended**: 2026-12-13
