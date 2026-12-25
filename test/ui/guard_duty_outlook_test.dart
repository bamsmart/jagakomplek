import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';

/// Kartu satpam di Beranda: siapa seharusnya berjaga, sebelumnya, berikutnya.
/// Demo berjalan pada 7 Des 2026 sore: Joko pagi, Darto siang, Slamet malam.
void main() {
  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  Finder inside(String key, String text) => find.descendant(
    of: find.byKey(ValueKey<String>(key)),
    matching: find.text(text),
  );

  Future<void> pump(
    WidgetTester tester,
    KomplekRepository repo, {
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(JagaKomplekApp(repository: repo));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('satpam bertugas: tampil sebelumnya dan berikutnya', (
    tester,
  ) async {
    await pump(tester, KomplekRepository.createPilotDemo());
    expect(
      find.byKey(const ValueKey<String>('guard_expected_now')),
      findsNothing,
    );
    // Joko tidak tercatat masuk pagi tadi, jadi jamnya disebut jadwal.
    expect(inside('guard_previous', 'Pak Joko'), findsOne);
    expect(inside('guard_previous', 'Jadwal'), findsOne);
    expect(inside('guard_previous', '06.00–14.00'), findsOne);
    expect(inside('guard_next', 'Pak Slamet'), findsOne);
    expect(inside('guard_next', '22.00–06.00'), findsOne);
  });

  for (final (width, textScale) in <(double, double)>[(390, 1), (320, 1.6)]) {
    testWidgets(
      'pos kosong: nama yang seharusnya berjaga, $width x$textScale',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo();
        repo.endGuardShift('guard_darto');
        await pump(tester, repo, width: width, textScale: textScale);
        expect(find.text('Belum ada satpam bertugas'), findsOne);
        expect(inside('guard_expected_now', 'Pak Darto'), findsOne);
        expect(
          inside('guard_expected_now', 'Shift siang · 14.00–22.00'),
          findsOne,
        );
        // Yang terakhir di pos dan jam pulangnya, dari absen.
        expect(inside('guard_previous', 'Pak Darto'), findsOne);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('guard_previous')),
            matching: find.textContaining('Sampai '),
          ),
          findsOne,
        );
        expect(inside('guard_next', 'Pak Slamet'), findsOne);
      },
    );
  }
}
