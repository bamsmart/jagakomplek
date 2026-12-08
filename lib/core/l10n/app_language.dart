import 'package:flutter/widgets.dart';

/// Supported display languages in Jaga Komplek.
///
/// Default is [AppLanguage.id] (Bahasa Indonesia).
enum AppLanguage {
  id(
    code: 'id',
    shortBadge: 'ID',
    nativeName: 'Bahasa Indonesia',
    flavorSubtitle: 'Bahasa utama komplek (bawaan)',
    sampleGreeting: 'Selamat pagi, warga!',
  ),
  en(
    code: 'en',
    shortBadge: 'EN',
    nativeName: 'English',
    flavorSubtitle: 'International residential English',
    sampleGreeting: 'Good morning, neighbor!',
  ),
  jv(
    code: 'jv',
    shortBadge: 'JV',
    nativeName: 'Basa Jawa',
    flavorSubtitle: 'Krama alus & ramah warga komplek',
    sampleGreeting: 'Sugeng enjang, sedulur!',
  ),
  su(
    code: 'su',
    shortBadge: 'SU',
    nativeName: 'Basa Sunda',
    flavorSubtitle: 'Basa Sunda lemes & someah',
    sampleGreeting: 'Wilujeng enjing, wargi!',
  ),
  bew(
    code: 'bew',
    shortBadge: 'BTW',
    nativeName: 'Bahase Betawi',
    flavorSubtitle: 'Betawi Jakarte santai & akrab',
    sampleGreeting: 'Met pagi, Bang/Mpok!',
  );

  const AppLanguage({
    required this.code,
    required this.shortBadge,
    required this.nativeName,
    required this.flavorSubtitle,
    required this.sampleGreeting,
  });

  final String code;
  final String shortBadge;
  final String nativeName;
  final String flavorSubtitle;
  final String sampleGreeting;

  Locale get locale => Locale(code);

  /// Cycles ID -> EN -> JV -> SU -> BTW -> ID (handy for 1-tap demo switching).
  AppLanguage get next {
    final idx = AppLanguage.values.indexOf(this);
    return AppLanguage.values[(idx + 1) % AppLanguage.values.length];
  }

  static AppLanguage fromCode(String? code) {
    if (code == null || code.isEmpty) return AppLanguage.id;
    final normalized = code.trim().toLowerCase();
    // Legacy Android ISO-639 code for Javanese is 'jw'.
    if (normalized == 'jw') return AppLanguage.jv;
    if (normalized == 'btw' || normalized == 'betawi') return AppLanguage.bew;
    for (final lang in AppLanguage.values) {
      if (lang.code == normalized) return lang;
    }
    return AppLanguage.id;
  }
}
