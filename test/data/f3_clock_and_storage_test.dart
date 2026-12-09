import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/clock_integrity.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';

void main() {
  group('ClockIntegrityMonitor (F3.5)', () {
    test(
      'tidak menandai anomali saat jam HP wajar sejalan monotonic uptime',
      () {
        var now = DateTime.utc(2026, 12, 9, 10);
        final monitor = ClockIntegrityMonitor(wallClock: () => now);
        now = now.add(const Duration(minutes: 2));

        final snap = monitor.capture(
          overrideMonotonicElapsed: const Duration(minutes: 2, seconds: 3),
        );
        expect(snap.clockDriftSuspected, isFalse);
        expect(
          snap.monotonicUptimeMs,
          const Duration(minutes: 2, seconds: 3).inMilliseconds,
        );
      },
    );

    test(
      'menandai clockDriftSuspected saat jam HP diubah manual > 5 menit',
      () {
        var now = DateTime.utc(2026, 12, 9, 10);
        final monitor = ClockIntegrityMonitor(wallClock: () => now);
        // Simulasi satpam memundurkan jam HP 20 menit.
        now = now.subtract(const Duration(minutes: 20));

        final snap = monitor.capture(
          overrideMonotonicElapsed: const Duration(minutes: 1),
        );
        expect(snap.clockDriftSuspected, isTrue);
      },
    );
  });

  group('SupabaseStorageService.buildScopedPath (F5.1–F5.2)', () {
    test('membentuk path privat berawalan {complex_id}/{yyyy}/{mm}/ aman', () {
      final path = SupabaseStorageService.buildScopedPath(
        complexId: '11111111-1111-1111-1111-111111111111',
        timestampUtc: DateTime.utc(2026, 4, 8, 12),
        objectName: '../evil photo!.jpg',
      );
      expect(
        path,
        '11111111-1111-1111-1111-111111111111/2026/04/__evil_photo_.jpg',
      );
      expect(path.contains('..'), isFalse);
      expect(path.startsWith('11111111-1111-1111-1111-111111111111/'), isTrue);
    });
  });
}
