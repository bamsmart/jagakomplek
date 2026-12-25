import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/features/pengurus/announcement_editor.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  tearDown(() => WibDateTime.debugDeviceOffset = null);

  test(
    'Jam tampil dalam zona HP, tanggal ikut bergeser lewat tengah malam',
    () {
      final at = WibDateTime.wib(2026, 12, 31, 23, 15);
      const cases = <int, (String, String)>{
        7: ('23.15 WIB', '31 Des 2026'),
        8: ('00.15 WITA', '1 Jan 2027'),
        9: ('01.15 WIT', '1 Jan 2027'),
        // Di luar Indonesia tetap WIB.
        1: ('23.15 WIB', '31 Des 2026'),
      };
      cases.forEach((offset, shown) {
        WibDateTime.debugDeviceOffset = Duration(hours: offset);
        expect(WibDateTime.formatClockZone(at), shown.$1);
        expect(WibDateTime.formatMomentDate(at), shown.$2);
        expect(WibDateTime.fromDisplay(WibDateTime.toDisplay(at)), at);
        expect(WibDateTime.formatClockWib(at), '23.15');
        for (var h = 0; h < 24; h++) {
          expect(WibDateTime.hourFromDisplay(WibDateTime.hourToDisplay(h)), h);
        }
      });
      WibDateTime.debugDeviceOffset = const Duration(hours: 9);
      expect(WibDateTime.formatEventTime(at), 'Jumat, 1 Jan · 01.15 WIT');
    },
  );

  testWidgets('Pengurus di WITA mengisi jam shift dalam WITA', (tester) async {
    WibDateTime.debugDeviceOffset = const Duration(hours: 8);
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.canManageGuards),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AdminPublishScheduleView(
          repository: repo,
          nav: AppNavigationController(
            initialRoute: AppRoute.pengurusTerbitkanJadwal,
          ),
        ),
      ),
    );
    final edit = find.byKey(
      const ValueKey<String>('publish_schedule_edit_shift_btn'),
    );
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();

    final count = find.byKey(const ValueKey<String>('shift_setup_count_2'));
    await tester.tap(count);
    await tester.pumpAndSettle();
    expect(find.text('sampai 18.00 WITA (12 jam)'), findsOneWidget);

    final save = find.byKey(const ValueKey<String>('shift_setup_save_btn'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final pagi = repo.shiftConfigs.firstWhere((s) => s.code == ShiftCode.pagi);
    expect(pagi.startHour, 5, reason: '06.00 WITA disimpan sebagai 05.00 WIB');
    expect(pagi.timeRangeLabel, '06.00–18.00 WITA');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Waktu acara yang diisi di WIT disimpan sebagai WIB', (
    tester,
  ) async {
    WibDateTime.debugDeviceOffset = const Duration(hours: 9);
    final repo = KomplekRepository.createPilotDemo();
    final draft = AnnouncementDraft();
    addTearDown(draft.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnnouncementFields(draft: draft, repository: repo),
          ),
        ),
      ),
    );
    final button = find.byKey(const ValueKey<String>('announcement_time_btn'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(draft.eventAt!.hour, 5);
    expect(find.textContaining('07.00 WIT'), findsOneWidget);
  });
}
