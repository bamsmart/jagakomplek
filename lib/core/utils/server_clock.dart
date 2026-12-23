import 'package:jaga_komplek/core/utils/wib_date_time.dart';

/// Jam aplikasi yang mengikuti jam server.
///
/// Jam HP yang salah atau sengaja diubah tidak boleh menggeser shift, jam foto
/// patroli, maupun titik sinkron data. Koreksinya diperbarui setiap kali server
/// mengirim jamnya; di antaranya dipakai selisih terakhir.
abstract final class ServerClock {
  /// Selisih sekecil ini wajar karena jaringan, jadi jam HP dipakai apa adanya.
  static const Duration tolerance = Duration(minutes: 2);

  static Duration _correction = Duration.zero;

  /// True bila jam HP berbeda lebih dari [tolerance] dari jam server.
  static bool get isDeviceClockWrong => _correction != Duration.zero;

  static DateTime nowUtc() => DateTime.now().toUtc().add(_correction);

  /// Jam sekarang dalam bentuk jam dinding WIB (lihat [WibDateTime]).
  static DateTime nowWib() => WibDateTime.toWib(nowUtc());

  static void sync(DateTime serverUtc) {
    final skew = serverUtc.toUtc().difference(DateTime.now().toUtc());
    _correction = skew.abs() > tolerance ? skew : Duration.zero;
  }

  static void reset() => _correction = Duration.zero;
}
