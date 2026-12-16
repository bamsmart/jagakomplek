---
name: flutter-localization
description: Official Flutter localization workflow (`flutter_localizations`, `intl`, `l10n.yaml`, `.arb`, `flutter gen-l10n`) for Flutter 3.32+ including custom Indonesian regional locales (`jv` Javanese, `su` Sundanese, and `bew` Betawi Jakarte) with safe Material/Cupertino fallback delegates.
---

# Flutter Multi-Language & Regional Locale Skill (Flutter 3.32+ / Dart 3.10+)

Use this skill whenever adding, auditing, or updating translations in `jaga_komplek` (`id`, `en`, `jv`, `su`, `bew`).

## 1. Official Setup (`pubspec.yaml` & `l10n.yaml`)

In `pubspec.yaml`:
```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter
  intl: any

flutter:
  generate: true
```

In `l10n.yaml` (project root):
```yaml
arb-dir: lib/l10n
template-arb-file: app_id.arb
output-localization-file: app_localizations.dart
output-class: AppLocalizations
nullable-getter: false
untranslated-messages-file: l10n_untranslated.json
```

**CRITICAL (Flutter 3.32+ / 3.38):**
- **NEVER** set `synthetic-package: true` or import `package:flutter_gen/gen_l10n/...` — that feature was removed and fails builds.
- Import directly from `package:jaga_komplek/l10n/app_localizations.dart`.
- Regenerate after editing any `.arb` file:
  ```bash
  flutter gen-l10n
  ```
- Verify `l10n_untranslated.json` reports zero missing keys before finishing.

## 2. ARB Authoring Rules

- Template file is `lib/l10n/app_id.arb` (Bahasa Indonesia, default locale).
- Translated files: `lib/l10n/app_en.arb` (English), `lib/l10n/app_jv.arb` (Basa Jawa — *krama alus* & ramah warga), `lib/l10n/app_su.arb` (Basa Sunda — *basa lemes* & *someah*), `lib/l10n/app_bew.arb` (Bahase Betawi Jakarte — santai, ramah, & akrab warga; ISO 639-3 code `bew`).
- Put `@description` and `placeholders` metadata in `app_id.arb`.
- Never concatenate translated sentences with `+` or string interpolation outside ARB — always use `{placeholder}` parameters or ICU `plural`/`select`.
- Avoid ARB auto-formatted `DateTime`/`num` placeholders for `jv`/`su`/`bew` because `package:intl` CLDR tables do not include them (use `String` placeholders pre-formatted via `RupiahFormatter` / `WibDateTime` / `safeIntlLocale`).

## 3. Supporting Javanese (`jv`), Sundanese (`su`), & Betawi (`bew`) Without Crashes

Flutter's `GlobalMaterialLocalizations` and `GlobalCupertinoLocalizations` do **not** ship `jv`, `su`, or `bew`. Setting `MaterialApp(locale: Locale('bew'))` without custom delegates throws `No MaterialLocalizations found` in `DatePicker`, `TextField`, and `AppBar`.

Always wire `MaterialApp` with:
- `AppLocalizations.delegate`
- `RegionalMaterialLocalizationsDelegate()` (delegates `jv`, `su`, & `bew` to `Locale('id')`)
- `RegionalCupertinoLocalizationsDelegate()` (delegates `jv`, `su`, & `bew` to `Locale('id')`)
- `...GlobalMaterialLocalizations.delegates`
- `localeResolutionCallback` mapping legacy Android Javanese code `'jw'` -> `'jv'` and alias `'btw'` -> `'bew'`.

## 4. Access Pattern in Code

- Inside widgets under `MaterialApp`: `context.l10n` (returns `AppLocalizations`, with safe fallback to `lookupAppLocalizations(AppLocaleController.instance.locale)` for isolated widget tests).
- Static / helper access (no `BuildContext`): `AppStrings.current` (backed directly by generated `AppLocalizations` via `lookupAppLocalizations`).
- Never hardcode user-visible strings in `lib/ui/**`.
