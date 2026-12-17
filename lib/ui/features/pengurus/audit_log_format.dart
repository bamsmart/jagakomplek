import 'dart:convert';

import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';

/// Riwayat perubahan pengurus yang terbaca (0119).
///
/// Catatan lama dari pemicu umum berjudul "UPDATE" dan berisi seluruh baris.
/// Fungsi di sini menyembunyikan catatan mentah yang sudah punya catatan terbaca,
/// menampilkan hanya kolom yang berubah dengan label yang dipahami pengurus, dan
/// menyamarkan nomor HP. Lihat docs/usecase/Onboarding.md bagian audit log.
class AuditLogFormat {
  const AuditLogFormat._();

  static const Set<String> rawActions = <String>{'INSERT', 'UPDATE', 'DELETE'};

  /// Kolom pembukuan yang tidak berarti bagi pengurus.
  static const Set<String> hiddenFields = <String>{
    'id',
    'complex_id',
    'created_at',
    'updated_at',
    'unique_code',
  };

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isRaw(AuditLogEntry entry) => rawActions.contains(entry.action);

  /// Buang catatan mentah bila ada catatan terbaca untuk data yang sama dalam
  /// 10 detik (catatan lama sebelum 0119 tercatat dua kali).
  static List<AuditLogEntry> visible(List<AuditLogEntry> logs) {
    return <AuditLogEntry>[
      for (final entry in logs)
        if (!_hasReadableTwin(entry, logs)) entry,
    ];
  }

  static bool _hasReadableTwin(AuditLogEntry entry, List<AuditLogEntry> logs) {
    if (!isRaw(entry) || entry.targetId == null) return false;
    for (final other in logs) {
      if (identical(other, entry) || isRaw(other)) continue;
      if (other.targetId != entry.targetId) continue;
      final gap = other.occurredAtWib.difference(entry.occurredAtWib).abs();
      if (gap <= const Duration(seconds: 10)) return true;
    }
    return false;
  }

  static String moduleLabel(AppLocalizations l10n, String module) =>
      l10n.auditModule(module);

  /// Judul catatan. Catatan mentah diberi judul terbaca; perubahan alamat rumah
  /// menyebut alamat lama dan baru.
  static String title(AppLocalizations l10n, AuditLogEntry entry) {
    final oldAddress = _address(entry.oldData);
    final newAddress = _address(entry.newData);
    final moved =
        oldAddress != null && newAddress != null && oldAddress != newAddress;
    if (isRaw(entry)) {
      if (entry.module == 'houses' && (oldAddress ?? newAddress) != null) {
        return moved
            ? l10n.auditHouseMoved(oldAddress, newAddress)
            : l10n.auditHouseEdited((oldAddress ?? newAddress)!);
      }
      return '${l10n.auditRawAction(entry.action)} · '
          '${l10n.auditModule(entry.module)}';
    }
    if (moved &&
        entry.action.startsWith('Ubah data rumah') &&
        !entry.action.contains('→')) {
      return '${entry.action} → $newAddress';
    }
    return entry.action;
  }

  /// Baris "Label: lama → baru" untuk kolom yang berubah. Catatan tanpa data
  /// terstruktur (catatan lokal/demo) memakai teks lama/barunya.
  static List<String> changeLines(AppLocalizations l10n, AuditLogEntry entry) {
    final oldData = entry.oldData;
    final newData = entry.newData;
    if (oldData == null && newData == null) {
      final oldText = entry.oldValue.trim();
      final newText = entry.newValue.trim();
      if (_isEmptyText(oldText) && _isEmptyText(newText)) return const [];
      if (_isEmptyText(oldText)) return <String>[newText];
      return <String>['$oldText → $newText'];
    }
    final keys = <String>[
      ...?newData?.keys,
      for (final key in oldData?.keys ?? const <String>[])
        if (newData == null || !newData.containsKey(key)) key,
    ];
    final lines = <String>[];
    for (final key in keys) {
      if (hiddenFields.contains(key) || key.endsWith('_id')) continue;
      final before = oldData?[key];
      final after = newData?[key];
      if (_isHiddenValue(before) && _isHiddenValue(after)) continue;
      final label = fieldLabel(l10n, key);
      if (oldData != null && newData != null) {
        if (jsonEncode(before) == jsonEncode(after)) continue;
        lines.add(
          '$label: ${value(l10n, key, before)} → ${value(l10n, key, after)}',
        );
      } else {
        lines.add(
          '$label: ${value(l10n, key, newData != null ? after : before)}',
        );
      }
    }
    return lines;
  }

  static String fieldLabel(AppLocalizations l10n, String field) {
    final label = l10n.auditField(field);
    if (label != '-') return label;
    final words = field.replaceAll('_', ' ').trim();
    if (words.isEmpty) return field;
    return words[0].toUpperCase() + words.substring(1);
  }

  static String value(AppLocalizations l10n, String field, Object? raw) {
    if (raw == null) return '-';
    if (raw is bool) return raw ? l10n.auditYes : l10n.auditNo;
    if (raw is String) {
      if (field.toLowerCase().contains('phone')) return maskPhone(raw);
      final label = l10n.auditValue(raw);
      if (label != '-') return label;
      return raw.isEmpty ? '-' : raw;
    }
    if (raw is num) return raw.toString();
    return jsonEncode(_maskNested(raw));
  }

  /// Hanya 4 digit terakhir yang terlihat, sama seperti server (0119).
  static String maskPhone(String raw) {
    if (raw.startsWith('••••')) return raw;
    final digits = raw.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length < 6) return raw;
    return '••••${digits.substring(digits.length - 4)}';
  }

  static Object? _maskNested(Object? raw) {
    if (raw is Map) {
      return <String, Object?>{
        for (final entry in raw.entries)
          entry.key.toString():
              entry.key.toString().toLowerCase().contains('phone') &&
                  entry.value is String
              ? maskPhone(entry.value as String)
              : _maskNested(entry.value),
      };
    }
    if (raw is List) {
      return <Object?>[for (final item in raw) _maskNested(item)];
    }
    return raw;
  }

  static bool _isHiddenValue(Object? raw) =>
      raw is String && _uuid.hasMatch(raw.trim());

  static bool _isEmptyText(String text) =>
      text.isEmpty || text == '-' || text == '—';

  static String? _address(Map<String, Object?>? data) {
    final block = data?['block'];
    final number = data?['number'];
    if (block is! String || number is! String) return null;
    return '$block-$number';
  }
}
