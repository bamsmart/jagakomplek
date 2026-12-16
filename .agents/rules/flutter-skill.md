---
trigger: always_on
---

# Always Refer to `flutter-apps` Skill

This project (`jaga_komplek`) is a Flutter application (Android + Web/PWA).

1. **Always activate and follow the `flutter-apps` skill** (`SKILL.md` and its `references/` playbooks) for every architecture, UI, routing, networking, localization, CLI, preview, debugging, or testing task in this workspace.
2. **Use Flutter CLI commands** (`flutter pub`, `flutter analyze`, `flutter test`, `flutter run`, `flutter build`, `flutter widget-preview`, `flutter gen-l10n`) rather than raw `dart` or Android-only commands, except when explicitly modifying Gradle/native files under `android/`.
3. **Never apply native Android Jetpack Compose / XML patterns** to Flutter code under `lib/` or `test/`.
4. **Follow project specifications** in `AGENTS.md`, `docs/rancangan/Rancangan-Aplikasi-Komplek.md`, `docs/tasklist.md`, and `docs/status-sinkron-server.md`.
