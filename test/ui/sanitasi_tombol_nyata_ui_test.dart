import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/features/warga/info_rating_profile_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(body: child),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Widget opener(Future<void> Function(BuildContext) open) => Builder(
    builder: (context) =>
        TextButton(onPressed: () => open(context), child: const Text('buka')),
  );

  KomplekRepository asChairman() {
    final repo = KomplekRepository.createPilotDemo();
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.ketua),
      ),
      mode: AppMode.pengurus,
    );
    return repo;
  }

  testWidgets('pengaturan notifikasi hanya berisi sakelar yang bekerja', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    await pump(
      tester,
      ListenableBuilder(
        listenable: repo,
        builder: (_, _) => NotificationSettingsView(
          repository: repo,
          nav: AppNavigationController(),
        ),
      ),
    );
    expect(find.byType(SwitchListTile), findsNWidgets(2));
    await tester.tap(
      find.byKey(const ValueKey<String>('notif_announcement_switch')),
    );
    await tester.pump();
    expect(repo.currentUser.announcementPushEnabled, isFalse);
  });

  testWidgets('nomor penting di Info Komplek menelepon atau menyalin nomor', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    final number = repo.links.firstWhere(
      (l) => l.category == 'emergency_number',
    );
    // HP tanpa aplikasi telepon: nomornya disalin dan warga diberi tahu.
    const channel = MethodChannel('com.yubana.jagakomplek/media_ocr');
    String? dialed;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      dialed = (call.arguments as Map<Object?, Object?>)['phone'] as String?;
      return false;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await pump(
      tester,
      ComplexInfoView(repository: repo, nav: AppNavigationController()),
    );
    await tester.tap(find.text(number.title));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(dialed, number.targetValue);
    expect(copied, number.targetValue);
  });

  testWidgets('tombol simulasi alarm tidak ada di komplek sungguhan', (
    tester,
  ) async {
    for (final demo in <bool>[true, false]) {
      final repo = KomplekRepository.createPilotDemo(isDemoMode: demo);
      await pump(
        tester,
        GuardEmergencyView(
          key: ValueKey<bool>(demo),
          repository: repo,
          nav: AppNavigationController(),
        ),
      );
      expect(
        find.textContaining('imulasi', skipOffstage: false),
        demo ? findsWidgets : findsNothing,
      );
    }
  });

  testWidgets(
    'ketuk status Online di komplek sungguhan tidak memutus koneksi',
    (tester) async {
      final repo = KomplekRepository.createPilotDemo(isDemoMode: false);
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.primaryRole == AppRole.satpam),
        mode: AppMode.warga,
      );
      await pump(
        tester,
        SatpamHomeView(repository: repo, nav: AppNavigationController()),
      );
      final chip = find.byType(ActionChip).first;
      await tester.tap(chip);
      await tester.pump(const Duration(milliseconds: 300));
      expect(repo.syncQueue.isOnline, isTrue);
    },
  );

  testWidgets('ubah nama satpam tidak mengubah upah shift tambahannya', (
    tester,
  ) async {
    final repo = asChairman();
    final guard = repo.guards.firstWhere(
      (g) => g.guardType == GuardType.permanent,
    );
    repo.setGuardRates(
      guardId: guard.id,
      baseSalaryIdr: 3000000,
      reserveShiftRateIdr: 175000,
    );
    GuardProfile now() => repo.guards.firstWhere((g) => g.id == guard.id);
    await pump(tester, opener((c) => showEditGuardDialog(c, repo, now())));
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();

    // Gaji bulanan tidak ikut terbawa menjadi upah per shift.
    TextField pay() => tester.widget<TextField>(
      find.byKey(const ValueKey<String>('edit_guard_pay_field')),
    );
    expect(pay().controller!.text, '3.000.000');
    await tester.tap(
      find.byKey(const ValueKey<String>('edit_guard_type_reserve')),
    );
    await tester.pump();
    expect(pay().controller!.text, '175.000');
    await tester.tap(
      find.byKey(const ValueKey<String>('edit_guard_type_permanent')),
    );
    await tester.pump();
    expect(pay().controller!.text, '3.000.000');

    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(now().baseSalaryIdr, 3000000);
    expect(now().reserveShiftRateIdr, 175000);
  });

  testWidgets('info komplek bisa diubah dan dihapus dari layar pengurus', (
    tester,
  ) async {
    final repo = asChairman();
    final link = repo.links.first;
    await pump(tester, opener((c) => showComplexInfoSheet(c, repo)));
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey<String>('info_edit_${link.id}')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('info_title_field')),
      'Judul Baru',
    );
    await tester.tap(find.byKey(const ValueKey<String>('info_save_btn')));
    await tester.pumpAndSettle();
    expect(repo.links.firstWhere((l) => l.id == link.id).title, 'Judul Baru');

    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey<String>('info_delete_${link.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('confirm_dialog_ok')));
    await tester.pumpAndSettle();
    expect(repo.links.any((l) => l.id == link.id), isFalse);
  });

  test('ketukan notifikasi saat aplikasi terbuka diteruskan ke halaman', () {
    final worker = File('web/firebase-messaging-sw.js').readAsStringSync();
    final page = File('web/push_foreground.js').readAsStringSync();
    expect(worker, contains("type: 'jk-notification-tap'"));
    expect(page, contains("msg.type !== 'jk-notification-tap'"));
    expect(page, contains('jkOnNotificationTap'));
  });
}
