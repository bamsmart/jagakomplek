import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraksi penyimpanan lokal untuk hitungan percobaan PIN & salt perangkat.
abstract class PinAuthPersistence {
  Future<String?> load();
  Future<void> save(String jsonPayload);
}

/// Implementasi [PinAuthPersistence] memakai `SharedPreferences`.
class SharedPrefsPinAuthPersistence implements PinAuthPersistence {
  const SharedPrefsPinAuthPersistence({
    this.storageKey = 'jaga_komplek.pin_auth_state.v1',
  });

  final String storageKey;

  @override
  Future<String?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(storageKey);
    } on MissingPluginException {
      return null;
    } on FlutterError {
      return null;
    }
  }

  @override
  Future<void> save(String jsonPayload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonPayload);
    } on MissingPluginException {
      // Abaikan di lingkungan tanpa plugin (mis. unit test murni).
    } on FlutterError {
      // Abaikan bila binding belum diinisialisasi.
    }
  }
}

@immutable
class GuardPinRecord {
  const GuardPinRecord({
    required this.guardId,
    required this.pinSha256,
    this.failedAttempts = 0,
    this.isLocked = false,
    this.lockedUntilUtc,
  });

  final String guardId;
  final String pinSha256;
  final int failedAttempts;
  final bool isLocked;
  final DateTime? lockedUntilUtc;

  bool get isCurrentlyLocked {
    if (isLocked) return true;
    final until = lockedUntilUtc;
    return until != null && DateTime.now().toUtc().isBefore(until);
  }

  GuardPinRecord copyWith({
    String? pinSha256,
    int? failedAttempts,
    bool? isLocked,
    DateTime? lockedUntilUtc,
    bool clearLockedUntil = false,
  }) {
    return GuardPinRecord(
      guardId: guardId,
      pinSha256: pinSha256 ?? this.pinSha256,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      isLocked: isLocked ?? this.isLocked,
      lockedUntilUtc: clearLockedUntil
          ? null
          : (lockedUntilUtc ?? this.lockedUntilUtc),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'guardId': guardId,
    'pinSha256': pinSha256,
    'failedAttempts': failedAttempts,
    'isLocked': isLocked,
    if (lockedUntilUtc != null)
      'lockedUntilUtc': lockedUntilUtc!.toUtc().toIso8601String(),
  };

  static GuardPinRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final guardId = raw['guardId'];
    final pinSha256 = raw['pinSha256'];
    if (guardId is! String || pinSha256 is! String) return null;
    final attempts = (raw['failedAttempts'] as num?)?.toInt() ?? 0;
    final locked = raw['isLocked'] == true;
    final lockedUntilRaw = raw['lockedUntilUtc'];
    final lockedUntil = lockedUntilRaw is String
        ? DateTime.tryParse(lockedUntilRaw)?.toUtc()
        : null;
    return GuardPinRecord(
      guardId: guardId,
      pinSha256: pinSha256,
      failedAttempts: attempts,
      isLocked: locked,
      lockedUntilUtc: lockedUntil,
    );
  }
}

/// Manages 6-digit guard PIN authentication, 5-attempt lockout, coordinator
/// reset, and self-service PIN change (Tasks 1.7–1.8).
class PinAuthService {
  PinAuthService({this.persistence});

  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(hours: 24);

  final PinAuthPersistence? persistence;
  final Map<String, GuardPinRecord> _records = <String, GuardPinRecord>{};
  String? _deviceSalt;

  String _ensureSalt() {
    final existing = _deviceSalt;
    if (existing != null && existing.isNotEmpty) return existing;
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final generated = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    _deviceSalt = generated;
    return generated;
  }

  static String hashPin(
    String guardId,
    String sixDigitPin, {
    String salt = '',
  }) {
    final prefix = salt.isEmpty ? '' : '$salt:';
    final bytes = Uint8List.fromList(
      utf8.encode('$prefix$guardId:$sixDigitPin'),
    );
    return ImageHasher.sha256Hex(bytes);
  }

  String _hashForDevice(String guardId, String sixDigitPin) =>
      hashPin(guardId, sixDigitPin, salt: _ensureSalt());

  /// Muat ulang state lockout & salt perangkat dari penyimpanan lokal.
  Future<void> restore() async {
    final store = persistence;
    if (store == null) return;
    final raw = await store.load();
    if (raw == null || raw.isEmpty) {
      _ensureSalt();
      await _persistAsync();
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final salt = decoded['salt'];
      if (salt is String && salt.isNotEmpty) {
        _deviceSalt = salt;
      }
      final records = decoded['records'];
      if (records is List) {
        for (final entry in records) {
          final parsed = GuardPinRecord.fromJson(entry);
          if (parsed == null) continue;
          final existing = _records[parsed.guardId];
          if (existing == null) {
            _records[parsed.guardId] = parsed;
          } else {
            final stricterAttempts =
                existing.failedAttempts > parsed.failedAttempts
                ? existing.failedAttempts
                : parsed.failedAttempts;
            final stricterLocked =
                existing.isCurrentlyLocked || parsed.isCurrentlyLocked;
            final laterLockUntil = _laterUtc(
              existing.lockedUntilUtc,
              parsed.lockedUntilUtc,
            );
            _records[parsed.guardId] = existing.copyWith(
              pinSha256: existing.pinSha256.isNotEmpty
                  ? existing.pinSha256
                  : parsed.pinSha256,
              failedAttempts: stricterAttempts,
              isLocked: stricterLocked,
              lockedUntilUtc: laterLockUntil,
            );
          }
        }
      }
    } on FormatException {
      // Abaikan payload korup.
    }
  }

  static DateTime? _laterUtc(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  void _persist() {
    if (persistence == null) return;
    unawaited(_persistAsync());
  }

  Future<void> _persistAsync() async {
    final store = persistence;
    if (store == null) return;
    final payload = jsonEncode(<String, dynamic>{
      'salt': _ensureSalt(),
      'records': _records.values.map((r) => r.toJson()).toList(),
    });
    await store.save(payload);
  }

  void registerGuardPin({required String guardId, required String initialPin}) {
    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: _hashForDevice(guardId, initialPin),
    );
    _persist();
  }

  GuardPinRecord? recordFor(String guardId) => _records[guardId];

  AppResult<void> verifyPin({
    required String guardId,
    required String enteredPin,
  }) {
    if (!RegExp(r'^\d{6}$').hasMatch(enteredPin)) {
      return const AppFailure(
        AppException(
          code: 'INVALID_PIN_FORMAT',
          message: 'PIN harus 6 digit angka.',
        ),
      );
    }

    final record = _records[guardId];
    if (record == null) {
      return const AppFailure(
        AppException(
          code: 'GUARD_NOT_REGISTERED',
          message: 'Akun satpam belum terdaftar di perangkat ini.',
        ),
      );
    }

    if (record.isCurrentlyLocked) {
      return const AppFailure(
        AppException(
          code: 'PIN_LOCKED',
          message:
              'PIN terkunci karena 5 kali salah. Hubungi koordinator keamanan untuk reset.',
        ),
      );
    }

    final candidateHash = _hashForDevice(guardId, enteredPin);
    if (candidateHash == record.pinSha256) {
      _records[guardId] = record.copyWith(
        failedAttempts: 0,
        isLocked: false,
        clearLockedUntil: true,
      );
      _persist();
      return const AppSuccess<void>(null);
    }

    final nextAttempts = record.failedAttempts + 1;
    final locked = nextAttempts >= maxFailedAttempts;
    _records[guardId] = record.copyWith(
      failedAttempts: nextAttempts,
      isLocked: locked,
      lockedUntilUtc: locked
          ? DateTime.now().toUtc().add(lockoutDuration)
          : null,
    );
    _persist();

    if (locked) {
      return const AppFailure(
        AppException(
          code: 'PIN_LOCKED',
          message:
              'PIN terkunci setelah 5 kali salah. Minta koordinator keamanan membuka kunci.',
        ),
      );
    }

    final remaining = maxFailedAttempts - nextAttempts;
    return AppFailure(
      AppException(
        code: 'WRONG_PIN',
        message: 'PIN salah. Sisa percobaan: $remaining kali.',
      ),
    );
  }

  /// Self-service PIN change by verifying old PIN first.
  AppResult<void> changeOwnPin({
    required String guardId,
    required String oldPin,
    required String newPin,
  }) {
    final verifyOld = verifyPin(guardId: guardId, enteredPin: oldPin);
    if (verifyOld.isFailure) return verifyOld;

    if (!RegExp(r'^\d{6}$').hasMatch(newPin)) {
      return const AppFailure(
        AppException(
          code: 'INVALID_PIN_FORMAT',
          message: 'PIN baru harus 6 digit angka.',
        ),
      );
    }
    if (newPin == oldPin) {
      return const AppFailure(
        AppException(
          code: 'SAME_PIN',
          message: 'PIN baru harus berbeda dari PIN lama.',
        ),
      );
    }

    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: _hashForDevice(guardId, newPin),
    );
    _persist();
    return const AppSuccess<void>(null);
  }

  /// Coordinator resets & unlocks PIN immediately.
  /// F-09: true when another guard on this device already uses [pin]. Used
  /// so two guards never share a PIN on the shared post phone.
  bool isPinUsedByOtherGuard(
    String pin, {
    String? excludeGuardId,
    Iterable<String>? activeGuardIds,
  }) {
    final allowed = activeGuardIds?.toSet();
    for (final record in _records.values) {
      if (record.guardId == excludeGuardId) continue;
      if (allowed != null && !allowed.contains(record.guardId)) continue;
      if (record.pinSha256 == _hashForDevice(record.guardId, pin)) return true;
    }
    return false;
  }

  void resetPinByCoordinator({
    required String guardId,
    required String newPin,
  }) {
    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: _hashForDevice(guardId, newPin),
    );
    _persist();
  }

  /// Immediately locks a guard's PIN (e.g. when the guard taps "Bukan saya" on
  /// an unauthorized shift check-in notification — F3.7).
  void lockGuardPin(String guardId) {
    final existing = _records[guardId];
    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: existing?.pinSha256 ?? '',
      failedAttempts: maxFailedAttempts,
      isLocked: true,
      lockedUntilUtc: DateTime.now().toUtc().add(lockoutDuration),
    );
    _persist();
  }

  /// Restores a previously captured PIN record (used when rolling back an
  /// optimistic local lock after a cloud RPC rejection).
  void restoreRecord(String guardId, GuardPinRecord? previous) {
    if (previous == null) {
      _records.remove(guardId);
    } else {
      _records[guardId] = previous;
    }
    _persist();
  }
}
