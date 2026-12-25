import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dijalankan otomatis oleh `flutter test` untuk semua berkas di `test/`.
///
/// Penyimpanan lokal selalu tiruan dan kosong di awal tiap tes. Tanpa ini,
/// kode yang menyimpan di latar belakang (mis. `PinAuthService.restore`)
/// memanggil plugin yang tidak ada, dan galatnya kadang baru muncul setelah
/// tes selesai sehingga CI gagal secara acak.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  await testMain();
}
