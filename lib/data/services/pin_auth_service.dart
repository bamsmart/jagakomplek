import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';

@immutable
class GuardPinRecord {
  const GuardPinRecord({
    required this.guardId,
    required this.pinSha256,
    this.failedAttempts = 0,
    this.isLocked = false,
  });

  final String guardId;
  final String pinSha256;
  final int failedAttempts;
  final bool isLocked;

  GuardPinRecord copyWith({
    String? pinSha256,
    int? failedAttempts,
    bool? isLocked,
  }) {
    return GuardPinRecord(
      guardId: guardId,
      pinSha256: pinSha256 ?? this.pinSha256,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      isLocked: isLocked ?? this.isLocked,
    );
  }
}

/// Manages 6-digit guard PIN authentication, 5-attempt lockout, coordinator
/// reset, and self-service PIN change (Tasks 1.7–1.8).
class PinAuthService {
  static const int maxFailedAttempts = 5;

  final Map<String, GuardPinRecord> _records = <String, GuardPinRecord>{};

  static String hashPin(String guardId, String sixDigitPin) {
    final bytes = Uint8List.fromList(utf8.encode('$guardId:$sixDigitPin'));
    return ImageHasher.sha256Hex(bytes);
  }

  void registerGuardPin({required String guardId, required String initialPin}) {
    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: hashPin(guardId, initialPin),
    );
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

    if (record.isLocked) {
      return const AppFailure(
        AppException(
          code: 'PIN_LOCKED',
          message:
              'PIN terkunci karena 5 kali salah. Hubungi koordinator keamanan untuk reset.',
        ),
      );
    }

    final candidateHash = hashPin(guardId, enteredPin);
    if (candidateHash == record.pinSha256) {
      _records[guardId] = record.copyWith(failedAttempts: 0, isLocked: false);
      return const AppSuccess<void>(null);
    }

    final nextAttempts = record.failedAttempts + 1;
    final locked = nextAttempts >= maxFailedAttempts;
    _records[guardId] = record.copyWith(
      failedAttempts: nextAttempts,
      isLocked: locked,
    );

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
      pinSha256: hashPin(guardId, newPin),
    );
    return const AppSuccess<void>(null);
  }

  /// Coordinator resets & unlocks PIN immediately.
  void resetPinByCoordinator({
    required String guardId,
    required String newPin,
  }) {
    _records[guardId] = GuardPinRecord(
      guardId: guardId,
      pinSha256: hashPin(guardId, newPin),
    );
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
    );
  }

  /// Restores a previously captured PIN record (used when rolling back an
  /// optimistic local lock after a cloud RPC rejection).
  void restoreRecord(String guardId, GuardPinRecord? previous) {
    if (previous == null) {
      _records.remove(guardId);
    } else {
      _records[guardId] = previous;
    }
  }
}
