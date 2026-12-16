import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Tasklist 1.9 / P3.2: satpam di HP pribadi boleh membuka PIN masuk shift
/// dengan sidik jari / wajah.
///
/// Biometrik hanya menggantikan **mengetik PIN**. PIN tetap dikirim ke server
/// (`guard_check_in`) dan selfie + GPS di pos tetap wajib, jadi aturan anti
/// titip-absen tidak berubah. PIN disimpan di Android Keystore lewat
/// flutter_secure_storage dan hanya dibaca setelah biometrik berhasil.
///
/// Tidak pernah dipakai di HP pos bersama (banyak satpam satu HP) dan tidak
/// tersedia di web/PWA.
abstract class BiometricUnlockService {
  const BiometricUnlockService();

  /// Instance yang dipakai layar; tes bisa menggantinya dengan fake.
  static BiometricUnlockService instance = const DeviceBiometricUnlockService();

  /// HP mendukung biometrik dan pemiliknya sudah mendaftarkan sidik jari/wajah.
  Future<bool> isAvailable();

  /// PIN satpam ini sudah tersimpan untuk dibuka dengan biometrik.
  Future<bool> hasSavedPin(String guardId);

  /// Simpan PIN yang barusan terbukti benar (setelah masuk shift berhasil).
  Future<void> savePin({required String guardId, required String pin});

  /// Minta sidik jari/wajah lalu kembalikan PIN; null bila batal/gagal.
  Future<String?> unlockPin(String guardId);

  /// Hapus PIN tersimpan (PIN diganti/direset koordinator, atau dimatikan).
  Future<void> clear(String guardId);

  /// Hapus seluruh PIN biometrik tersimpan pada perangkat ini (mis. saat logout).
  Future<void> clearAll() async {}
}

/// Implementasi Android memakai `local_auth` + `flutter_secure_storage`.
class DeviceBiometricUnlockService extends BiometricUnlockService {
  const DeviceBiometricUnlockService();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();

  static String _key(String guardId) => 'guard_pin_bio_$guardId';

  bool get _supportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> isAvailable() async {
    if (!_supportedPlatform) return false;
    try {
      if (!await _auth.isDeviceSupported()) return false;
      final enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on LocalAuthException {
      return false;
    }
  }

  @override
  Future<bool> hasSavedPin(String guardId) async {
    if (!_supportedPlatform) return false;
    try {
      return await _storage.containsKey(key: _key(guardId));
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> savePin({required String guardId, required String pin}) async {
    if (!_supportedPlatform || !RegExp(r'^\d{6}$').hasMatch(pin)) return;
    try {
      await _storage.write(key: _key(guardId), value: pin);
    } on PlatformException {
      // Penyimpanan aman tidak tersedia: tetap pakai PIN manual.
    } on MissingPluginException {
      // Idem.
    }
  }

  @override
  Future<String?> unlockPin(String guardId) async {
    if (!_supportedPlatform) return null;
    try {
      final ok = await _auth.authenticate(
        localizedReason:
            'Tempel sidik jari atau tatap kamera untuk masuk shift',
        biometricOnly: true,
      );
      if (!ok) return null;
      return await _storage.read(key: _key(guardId));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on LocalAuthException {
      return null;
    }
  }

  @override
  Future<void> clear(String guardId) async {
    if (!_supportedPlatform) return;
    try {
      await _storage.delete(key: _key(guardId));
    } on PlatformException {
      // Abaikan.
    } on MissingPluginException {
      // Abaikan.
    }
  }

  @override
  Future<void> clearAll() async {
    if (!_supportedPlatform) return;
    try {
      final all = await _storage.readAll();
      for (final key in all.keys) {
        if (key.startsWith('guard_pin_bio_')) {
          await _storage.delete(key: key);
        }
      }
    } on PlatformException {
      // Abaikan.
    } on MissingPluginException {
      // Abaikan.
    } on FlutterError {
      // Abaikan di unit test murni tanpa binding.
    }
  }
}
