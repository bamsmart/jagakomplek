import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// D-05: keeps the "Buat komplek" answers on this phone, one draft per
/// account, so closing the app halfway does not start everything over and a
/// second account on the same phone never sees someone else's answers.
///
/// The draft also keeps the creation operation id, so a resend after a lost
/// response returns the same complex instead of making a second one.
class CreateComplexDraftStore {
  CreateComplexDraftStore({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefs;

  static const String _prefix = 'create_complex_draft_v1_';

  /// Drafts older than this are dropped instead of restored.
  static const Duration maxAge = Duration(days: 14);

  static String keyFor(String accountKey) =>
      '$_prefix${accountKey.isEmpty ? 'local' : accountKey}';

  Future<Map<String, Object?>?> load(String accountKey, {DateTime? now}) async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(keyFor(accountKey));
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return null;
      final savedAt = DateTime.tryParse(data['savedAt'] as String? ?? '');
      final clock = (now ?? DateTime.now()).toUtc();
      if (savedAt == null || clock.difference(savedAt) > maxAge) {
        await prefs.remove(keyFor(accountKey));
        return null;
      }
      return data;
    } on Object {
      return null;
    }
  }

  Future<void> save(
    String accountKey,
    Map<String, Object?> fields, {
    DateTime? now,
  }) async {
    try {
      final prefs = await _prefs();
      await prefs.setString(
        keyFor(accountKey),
        jsonEncode(<String, Object?>{
          ...fields,
          'savedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
        }),
      );
    } on Object {
      // A draft is a convenience; never block the wizard on storage.
    }
  }

  Future<void> clear(String accountKey) async {
    try {
      final prefs = await _prefs();
      await prefs.remove(keyFor(accountKey));
    } on Object {
      // Ignore.
    }
  }
}
