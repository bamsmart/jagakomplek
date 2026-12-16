import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/analytics_export_service.dart';
import 'package:jaga_komplek/domain/engines/guard_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';

void main() {
  group('GuardAnalyticsEngine & AnalyticsExportService', () {
    final rows = <GuardShiftAnalyticsRow>[
      GuardShiftAnalyticsRow(
        guardId: 'g1',
        guardName: 'Pak Darto',
        guardType: 'tetap',
        shiftDate: DateTime(2026, 12, 10),
        shiftCode: 'malam',
        shiftLabel: 'Malam',
        planned: true,
        attendedFraction: 1.0,
        isSubstitute: false,
        loginAtWib: WibDateTime.wib(2026, 12, 10, 22),
        logoutAtWib: WibDateTime.wib(2026, 12, 11, 7), // 9h midnight shift
        lateMinutes: 0,
        status: 'hadir',
        roundsExpected: 4,
        roundsValid: 4,
        roundsMissed: 0,
        checkpointPhotosExpected: 12,
        checkpointPhotosDone: 12,
        tasksAssigned: 1,
        tasksDone: 1,
      ),
      GuardShiftAnalyticsRow(
        guardId: 'g2',
        guardName: 'Pak Joko',
        guardType: 'cadangan',
        shiftDate: DateTime(2026, 12, 10),
        shiftCode: 'pagi',
        shiftLabel: 'Pagi',
        planned: false,
        attendedFraction: 1.0,
        isSubstitute: true,
        loginAtWib: WibDateTime.wib(2026, 12, 10, 7),
        logoutAtWib: WibDateTime.wib(2026, 12, 10, 15),
        lateMinutes: 0,
        status: 'pengganti',
        roundsExpected: 4,
        roundsValid: 3,
        roundsMissed: 1,
        checkpointPhotosExpected: 12,
        checkpointPhotosDone: 10,
        tasksAssigned: 0,
        tasksDone: 0,
      ),
    ];

    test(
      'computes actual hours for midnight-crossing shifts and counts substitute in daily points',
      () {
        final summaries = GuardAnalyticsEngine.aggregateGuardSummaries(rows);
        final darto = summaries.firstWhere((s) => s.guardId == 'g1');
        expect(darto.totalHoursOnDuty, closeTo(9.0, 0.01));
        expect(darto.actualMalam, 1);

        final points = GuardAnalyticsEngine.aggregateDailyPoints(
          rows,
          2026,
          12,
        );
        final dec10 = points.firstWhere((p) => p.date.day == 10);
        // Both 'hadir' and 'pengganti' count as present in daily chart points.
        expect(dec10.countPresent, 2);
        expect(dec10.countMissedPhotos, 2);
      },
    );

    test('Excel export contains Ringkasan, Harian, Definisi and no Sheet1', () {
      final summaries = GuardAnalyticsEngine.aggregateGuardSummaries(rows);
      final bytes = AnalyticsExportService.createAnalyticsExcel(
        complexName: 'Komplek Uji',
        month: DateTime(2026, 12),
        summaries: summaries,
        rows: rows,
      );
      expect(bytes, isNotEmpty);

      final workbook = Excel.decodeBytes(bytes);
      expect(workbook.tables.containsKey('Sheet1'), isFalse);
      expect(workbook.tables.containsKey('Ringkasan'), isTrue);
      expect(workbook.tables.containsKey('Detail Harian'), isTrue);
      expect(workbook.tables.containsKey('Definisi Istilah'), isTrue);
      // Title + month + header + 2 guards in Ringkasan (empty spacer row omitted on decode)
      expect(workbook.tables['Ringkasan']!.rows.length, 5);
      // Header + 2 rows in Detail Harian
      expect(workbook.tables['Detail Harian']!.rows.length, 3);
    });
  });
}
