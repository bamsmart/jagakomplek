import 'package:flutter/widgets.dart';
import 'package:jaga_komplek/core/l10n/app_language.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the user's chosen language (`ID`, `EN`, `JV`, `SU`) and persists it
/// locally on this device.
///
/// Mirrors [AppThemeController]: drives `MaterialApp(locale: ...)` for
/// `AppLocalizations` (`flutter gen-l10n` ARB) as well as static [AppStrings]
/// helpers, preserving navigation and form state on live language switches.
class AppLocaleController extends ChangeNotifier {
  AppLocaleController._();

  static final AppLocaleController instance = AppLocaleController._();

  static const String prefsKey = 'app_language_code_v1';

  AppLanguage _language = AppLanguage.id;
  int _mutationVersion = 0;

  AppLanguage get language => _language;
  Locale get locale => _language.locale;

  /// Restores the saved language from SharedPreferences. Safe before `runApp`.
  Future<void> restore() async {
    final versionAtStart = _mutationVersion;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_mutationVersion != versionAtStart) return;
      final saved = AppLanguage.fromCode(prefs.getString(prefsKey));
      if (saved != _language) {
        _language = saved;
        notifyListeners();
      }
    } on Object {
      // Storage unavailable (tests / private browsing): keep default ID.
    }
  }

  Future<void> select(AppLanguage language) async {
    if (language == _language) return;
    _mutationVersion++;
    _language = language;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, language.code);
    } on Object {
      // Session still uses the newly chosen language even if persistence fails.
    }
  }

  /// Cycles to the next language (`ID -> EN -> JV -> SU -> ID`).
  Future<void> cycleNext() => select(_language.next);

  /// Test hook: switch language synchronously without touching storage.
  @visibleForTesting
  void debugSet(AppLanguage language) {
    _mutationVersion++;
    _language = language;
    notifyListeners();
  }
}
