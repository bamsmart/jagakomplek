import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/theme/app_palettes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the household's chosen visual theme and persists it on the device.
///
/// Tokens in `AppColors`, `AppSpacing`, `AppShadows` and `AppTypography` read
/// from [instance], and the app root rebuilds the whole tree when it changes.
class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();

  static const String _prefsKey = 'app_theme_variant';

  AppThemeVariant _variant = AppThemeVariant.fallback;
  int _mutationVersion = 0;

  AppThemeVariant get variant => _variant;

  AppPalette get palette => paletteOf(_variant);

  AppShape get shape => shapeOf(_variant);

  static AppPalette paletteOf(AppThemeVariant v) => switch (v) {
    AppThemeVariant.kawung => AppPalette.kawung,
    AppThemeVariant.hijau => AppPalette.hijau,
    AppThemeVariant.bukuKas => AppPalette.bukuKas,
    AppThemeVariant.papanPos => AppPalette.papanPos,
    AppThemeVariant.ceria => AppPalette.ceria,
  };

  static AppShape shapeOf(AppThemeVariant v) => switch (v) {
    AppThemeVariant.kawung => AppShape.kawung,
    AppThemeVariant.hijau => AppShape.hijau,
    AppThemeVariant.bukuKas => AppShape.bukuKas,
    AppThemeVariant.papanPos => AppShape.papanPos,
    AppThemeVariant.ceria => AppShape.ceria,
  };

  /// Restores the saved choice. Safe to call before `runApp`.
  Future<void> restore() async {
    final versionAtStart = _mutationVersion;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Do not overwrite a theme the user explicitly picked while storage loaded.
      if (_mutationVersion != versionAtStart) return;
      final saved = AppThemeVariant.fromId(prefs.getString(_prefsKey));
      if (saved != _variant) {
        _variant = saved;
        notifyListeners();
      }
    } on Object {
      // Storage unavailable (tests, private browsing): keep the default.
    }
  }

  Future<void> select(AppThemeVariant variant) async {
    if (variant == _variant) return;
    _mutationVersion++;
    _variant = variant;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, variant.id);
    } on Object {
      // Not persisted, but the session still uses the new theme.
    }
  }

  /// Test hook: switch without touching storage.
  @visibleForTesting
  void debugSet(AppThemeVariant variant) {
    _mutationVersion++;
    _variant = variant;
    notifyListeners();
  }
}
