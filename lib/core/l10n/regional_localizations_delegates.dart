import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:jaga_komplek/core/l10n/app_locale_controller.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';

/// Regional Indonesian locales supported by `AppLocalizations` (`.arb`) that
/// are not yet shipped inside Flutter's built-in `GlobalMaterialLocalizations`
/// or `GlobalCupertinoLocalizations` (Javanese `jv`, Sundanese `su`, Betawi `bew`).
const Set<String> kRegionalIndonesianLocaleCodes = <String>{'jv', 'su', 'bew'};

/// Fallback Material delegate for Javanese (`jv`) and Sundanese (`su`).
///
/// Without this delegate, setting `MaterialApp(locale: Locale('jv'))` throws
/// `No MaterialLocalizations found` in `DatePicker`, `TextField`, and `AppBar`.
class RegionalMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const RegionalMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      kRegionalIndonesianLocaleCodes.contains(locale.languageCode);

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      GlobalMaterialLocalizations.delegate.load(const Locale('id'));

  @override
  bool shouldReload(RegionalMaterialLocalizationsDelegate old) => false;
}

/// Fallback Cupertino delegate for Javanese (`jv`) and Sundanese (`su`).
class RegionalCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const RegionalCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      kRegionalIndonesianLocaleCodes.contains(locale.languageCode);

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      GlobalCupertinoLocalizations.delegate.load(const Locale('id'));

  @override
  bool shouldReload(RegionalCupertinoLocalizationsDelegate old) => false;
}

/// Full list of localization delegates for `MaterialApp` / `MaterialApp.router`.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates =
    <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      RegionalMaterialLocalizationsDelegate(),
      RegionalCupertinoLocalizationsDelegate(),
      ...GlobalMaterialLocalizations.delegates,
    ];

/// Resolves device locale to one of our supported locales (`id`, `en`, `jv`, `su`, `bew`),
/// mapping legacy Android Javanese code `jw` -> `jv`, alias `btw` -> `bew`, and defaulting to `id`.
Locale appLocaleResolutionCallback(
  Locale? deviceLocale,
  Iterable<Locale> supportedLocales,
) {
  final code = deviceLocale?.languageCode.toLowerCase();
  if (code == 'jw') {
    return const Locale('jv');
  }
  if (code == 'btw') {
    return const Locale('bew');
  }
  for (final supported in supportedLocales) {
    if (supported.languageCode == code) {
      return supported;
    }
  }
  return const Locale('id');
}

/// Returns a locale code guaranteed to exist in `package:intl` CLDR tables,
/// falling back to `'id'` for `jv`/`su` so `DateFormat` & `NumberFormat` never throw.
String safeIntlLocale(Locale locale) {
  final code = locale.languageCode.toLowerCase();
  if (DateFormat.localeExists(code) && NumberFormat.localeExists(code)) {
    return code;
  }
  return 'id';
}

/// Ergonomic `context.l10n` accessor.
///
/// Falls back cleanly to `lookupAppLocalizations(AppLocaleController.instance.locale)`
/// in isolated widget tests that omit `localizationsDelegates` on `MaterialApp`.
extension BuildContextL10n on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      lookupAppLocalizations(AppLocaleController.instance.locale);
}
