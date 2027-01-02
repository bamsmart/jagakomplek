# Jaga Komplek — Project Agent Instructions

This repository (`jaga_komplek`) is a **Flutter & Dart** application (`sdk: ^3.10.7`) targeting Android and Web/PWA ("Patroli satpam terpantau, iuran tercatat, warga tenang").

## Mandatory Skill Activation

**ALWAYS load and follow the `flutter-apps` skill** before planning, writing, refactoring, debugging, building, or testing code in this repository:
- Primary skill: `flutter-apps` (`~/.gemini/config/skills/flutter-apps/SKILL.md` or `~/.android-studio/skills/flutter-apps/SKILL.md`)
- Localization skill (for any UI copy / `.arb` changes across `id`, `en`, `jv`, `su`, `bew`): `flutter-localization` (`.agents/skills/flutter-localization/SKILL.md`)
- Load the relevant playbook under `flutter-apps/references/` on demand:
  - `flutter-cli.md` — Flutter CLI commands, build targets (`apk`, `appbundle`, `web --wasm`), & `dart mcp-server`
  - `architecture-best-practices.md` — Layered MVVM (`UI`, `Domain`, `Data`) & Repository pattern
  - `beautiful-ui-craft.md` — Anti-AI-slop visual craft, tabular numerals, multi-layer tinted shadows, & haptic micro-interactions
  - `responsive-layout.md` — `LayoutBuilder`, `MediaQuery.sizeOf`, mobile/tablet/web/foldable responsiveness
  - `fix-layout-issues.md` — Fixing `RenderFlex` overflow and unbounded constraint errors
  - `declarative-routing.md` — `go_router`, `StatefulShellRoute`, path URL strategy, & deep links
  - `localization.md` — `flutter_localizations`, `intl`, `l10n.yaml`, & `.arb` files
  - `json-serialization.md` — Type-safe `fromJson`/`toJson` with Dart 3 pattern matching & `compute()`
  - `http-networking.md` — REST networking, status validation, & error handling
  - `widget-preview.md` — Interactive `@Preview` via `package:flutter/widget_previews.dart`
  - `widget-testing.md` — `WidgetTester` component tests
  - `integration-testing.md` — `integration_test` & `flutter drive` E2E tests
  - `hot-reload-rule.md` — Proactive hot reload vs. hot restart rules for `lib/**`

Do **not** default to native Android Jetpack Compose / Kotlin patterns unless explicitly editing platform channel or Gradle files under `android/`.

## Project Context & Documentation
- Product specifications and design assets live in `docs/`:
  - `docs/README.md` — Asset index
  - `docs/rancangan/Rancangan-Aplikasi-Komplek.md` — Feature specs, business rules, roles (`warga`, `satpam`, `pengurus`)
  - `docs/tasklist.md` — Active engineering tasklist, edge cases, and use-case coverage matrix
  - `docs/status-sinkron-server.md` — Cloud vs. local-only action inventory
  - `docs/tasklist-security-abuse.md` — Abuse/security findings AB-01..AB-31 with fix status per PR
  - `docs/panduan-penerapan-keamanan.md` — Rollout steps for the security fixes (migration order, Edge Functions, pg_cron, console settings)
  - `docs/usecase/Onboarding.md` — Single reference for every onboarding flow (new complex, committee invite and approval, residents, guards, POS, account deletion). Update it in the same PR when an onboarding flow changes.
  - `docs/usecase/Pergantian_pengurus.md` — Committee handover use case and build status
  - `docs/usecase/Absen_satpam.md` — Guard attendance (check-in, check-in location points, one-time permits, check-out). Update it in the same PR when the attendance flow changes.
  - `docs/panduan-rilis-otomatis.md` — Android release via Git tags (Firebase App Distribution, Play internal)
  - `docs/panduan-versi-wajib-dan-error.md` — Minimum Android version gate and daily client error digest

## Required Flutter CLI Workflow
Always use Flutter CLI commands (instead of raw `dart` equivalents) for this project:
- Install/update packages: `flutter pub get` / `flutter pub add <package>`
- Static analysis: `flutter analyze`
- Run tests: `flutter test`
- Format check: `dart format --output=none --set-exit-if-changed .`
- Build targets: `flutter build apk`, `flutter build appbundle`, `flutter build web`

Before finishing any code change, verify that `flutter analyze` and `flutter test` pass cleanly.
