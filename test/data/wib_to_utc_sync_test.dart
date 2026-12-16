import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';

void main() {
  test(
    'WibDateTime.wibToUtc subtracts 7 hours from fake-UTC WIB wall clock',
    () {
      final wib = WibDateTime.wib(2026, 12, 14, 10);
      final utc = WibDateTime.wibToUtc(wib);

      expect(utc.isUtc, isTrue);
      expect(utc, DateTime.utc(2026, 12, 14, 3));
      expect(utc.toIso8601String(), '2026-12-14T03:00:00.000Z');
    },
  );

  test('OfflineSyncQueue treats INVALID_CAPTURE_TIME as a permanent error', () {
    expect(
      OfflineSyncQueue.isPermanentError(
        const AppException(
          code: 'INVALID_CAPTURE_TIME',
          message: 'Waktu pengambilan foto tidak valid.',
        ),
      ),
      isTrue,
    );
  });
}
