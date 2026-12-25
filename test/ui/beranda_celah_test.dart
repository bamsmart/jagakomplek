import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_language.dart';
import 'package:jaga_komplek/core/l10n/app_locale_controller.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

final _now = WibDateTime.wib(2026, 12, 14, 10);

EmergencyAlert _alert(
  String houseId, {
  Duration age = Duration.zero,
  EmergencyStatus status = EmergencyStatus.sent,
}) => EmergencyAlert(
  id: 'srv-$houseId',
  houseId: houseId,
  houseLabel: houseId,
  triggeredAtWib: _now.subtract(age),
  status: status,
);

void main() {
  late KomplekRepository repo;
  late List<EmergencyAlert> sent;
  late Completer<AppResult<String>> reply;
  late BillItem sample;

  // Huruf asli aplikasi: huruf bawaan tes jauh lebih lebar, jadi ukuran
  // "muat" atau "terpotong" tidak akan sama dengan di HP.
  setUpAll(() async {
    final manifest =
        json.decode(await rootBundle.loadString('FontManifest.json'))
            as List<dynamic>;
    for (final entry in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(entry['family'] as String);
      for (final font in entry['fonts'] as List<dynamic>) {
        loader.addFont(
          rootBundle.load((font as Map<String, dynamic>)['asset'] as String),
        );
      }
      await loader.load();
    }
  });

  setUp(() {
    repo = KomplekRepository.createPilotDemo(clock: () => _now);
    sample = repo.bills.firstWhere(
      (b) =>
          b.houseId == repo.currentHouse.id &&
          b.month == BillingMonth.fromWib(_now),
    );
    sent = <EmergencyAlert>[];
    reply = Completer<AppResult<String>>();
    repo.attachCloudSync(
      onCloudTriggerEmergency: (a) {
        sent.add(a);
        return reply.future;
      },
    );
  });

  group('SOS', () {
    test('tetap terkirim saat alarm tetangga masih aktif', () {
      repo.activeEmergencyAlert = _alert('house_lain');
      repo.triggerEmergency();
      expect(sent.single.houseId, repo.currentHouse.id);
      expect(repo.ownEmergencyAlert?.status, EmergencyStatus.sending);
    });

    test('alarm lama yang tidak pernah ditutup tidak menahan SOS baru', () {
      final own = repo.currentHouse.id;
      repo.activeEmergencyAlert = _alert(own, age: const Duration(minutes: 5));
      repo.triggerEmergency();
      expect(sent, isEmpty, reason: 'server memakai ulang alarm yang sama');
      repo.activeEmergencyAlert = _alert(own, age: const Duration(minutes: 11));
      repo.triggerEmergency();
      expect(sent, hasLength(1));
    });

    test('muat ulang data tidak menghapus SOS yang belum terkirim', () async {
      repo.triggerEmergency();
      repo.applySlicePatch(updateEmergency: true);
      expect(repo.ownEmergencyAlert?.status, EmergencyStatus.sending);
      reply.complete(
        const AppFailure<String>(
          AppException(code: 'NETWORK_OFFLINE', message: 'Putus.'),
        ),
      );
      await pumpEventQueue();
      repo.applySlicePatch(
        activeEmergencyAlert: _alert('house_lain'),
        updateEmergency: true,
      );
      expect(repo.ownEmergencyAlert?.status, EmergencyStatus.failed);
      // Alarm rumah sendiri dari server menggantikannya.
      repo.applySlicePatch(
        activeEmergencyAlert: _alert(repo.currentHouse.id),
        updateEmergency: true,
      );
      expect(repo.ownEmergencyAlert?.status, EmergencyStatus.sent);
    });

    test('alarm rumah sendiri didahulukan dari alarm tetangga', () {
      SupabaseSnapshotHydrator.applySliceToRepository(
        repo,
        RemoteComplexSlice(
          slice: SnapshotSlice.emergency,
          complexId: repo.config.complexId,
          emergencyAlerts: <Map<String, dynamic>>[
            for (final h in <String>['house_lain', repo.currentHouse.id])
              <String, dynamic>{
                'id': 'a-$h',
                'house_id': h,
                'status': 'sent',
                'created_at': '2026-12-14T02:55:00Z',
              },
          ],
        ),
      );
      expect(repo.ownEmergencyAlert?.id, 'a-${repo.currentHouse.id}');
    });

    test('SOS yang hanya dicatat tidak disebut sudah membunyikan pos', () {
      SupabaseSnapshotHydrator.applySliceToRepository(
        repo,
        RemoteComplexSlice(
          slice: SnapshotSlice.emergency,
          complexId: repo.config.complexId,
          emergencyAlerts: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'a-1',
              'house_id': repo.currentHouse.id,
              'status': 'sent',
              'needs_confirmation': true,
              'created_at': '2026-12-14T02:55:00Z',
            },
          ],
        ),
      );
      expect(repo.ownEmergencyAlert?.status, EmergencyStatus.failed);
    });
  });

  Future<AppNavigationController> pump(
    WidgetTester tester,
    AppRoute route, {
    Size size = const Size(390, 1400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final nav = AppNavigationController(initialRoute: route);
    await tester.pumpWidget(
      JagaKomplekApp(key: UniqueKey(), repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return nav;
  }

  Finder key(String k) => find.byKey(ValueKey<String>(k));

  testWidgets('alarm sendiri yang masih aktif bisa dibuka lagi dari Beranda', (
    tester,
  ) async {
    repo.activeEmergencyAlert = _alert('house_lain');
    final nav = await pump(tester, AppRoute.wargaHome);
    expect(key('home_own_alarm_card'), findsNothing);
    repo.applySlicePatch(
      activeEmergencyAlert: _alert(repo.currentHouse.id),
      updateEmergency: true,
    );
    await tester.pumpAndSettle();
    await tester.tap(key('home_own_alarm_card'));
    await tester.pumpAndSettle();
    expect(nav.currentRoute, AppRoute.wargaDarurat);
    expect(key('cancel_emergency_btn'), findsOneWidget);
  });

  testWidgets('layar darurat tidak mengaku satpam datang bila alarm tertutup', (
    tester,
  ) async {
    repo.activeEmergencyAlert = _alert('house_lain');
    await pump(tester, AppRoute.wargaDarurat);
    expect(find.textContaining('menuju'), findsNothing);
    expect(find.text('Sudah ditutup'), findsOneWidget);
    expect(key('cancel_emergency_btn'), findsNothing);
    expect(key('emergency_call_112_btn'), findsOneWidget);
  });

  BillItem copy(BillItem b, BillStatus status) => b.copyWith(status: status);

  void setBills(BillStatus? current, {BillStatus? prior}) {
    final house = repo.currentHouse.id;
    repo.applySlicePatch(
      bills: <BillItem>[
        for (final b in repo.bills)
          if (b.houseId != house) b,
        if (current != null) copy(sample, current),
        if (prior != null)
          BillItem(
            id: 'lama',
            complexId: sample.complexId,
            houseId: house,
            month: sample.month.addMonths(-1),
            componentId: sample.componentId,
            label: sample.label,
            amountIdr: 150000,
            status: prior,
          ),
      ],
    );
  }

  testWidgets('bulan tanpa tagihan tidak disebut belum bayar', (tester) async {
    setBills(null);
    await pump(tester, AppRoute.wargaHome);
    expect(find.text('Belum terbit'), findsOneWidget);
    expect(find.text('Belum bayar'), findsNothing);
    expect(find.text('Rp0'), findsNothing);
    expect(key('home_bayar_btn'), findsNothing);

    setBills(BillStatus.exempt);
    await tester.pumpAndSettle();
    expect(find.text('Bebas iuran'), findsOneWidget);
    expect(key('home_bayar_btn'), findsNothing);
  });

  testWidgets('tunggakan lama tetap terlihat saat bulan ini diperiksa', (
    tester,
  ) async {
    setBills(BillStatus.pendingVerification, prior: BillStatus.unpaid);
    await pump(tester, AppRoute.wargaHome);
    expect(find.text('Rp150.000'), findsOneWidget);
    expect(find.text('Total tunggakan 1 bulan'), findsOneWidget);
    expect(key('home_bayar_btn'), findsOneWidget);
  });

  test('shift satpam yang tidak dikenal tidak diganti shift lain', () {
    repo.applySlicePatch(
      attendances: <ShiftAttendance>[
        for (final a in repo.attendances)
          if (a.logoutAtWib == null)
            ShiftAttendance(
              id: a.id,
              assignmentId: 'tidak_ada',
              guardId: a.guardId,
              selfieCaptured: true,
              loginAtWib: _now.subtract(const Duration(hours: 1)),
            ),
      ],
    );
    expect(repo.currentGuardDisplayState().guardName, isNotNull);
    expect(repo.currentGuardDisplayState().subtitle, 'Sedang bertugas');
  });

  // Setiap keadaan iuran di tiap tema, HP sempit, dan teks besar.
  for (final variant in AppThemeVariant.values) {
    testWidgets('Beranda muat di semua keadaan, ${variant.id}', (tester) async {
      AppThemeController.instance.debugSet(variant);
      addTearDown(
        () => AppThemeController.instance.debugSet(AppThemeVariant.hijau),
      );
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      repo.activeEmergencyAlert = _alert(repo.currentHouse.id);
      for (final (width, scale) in <(double, double)>[
        (320, 1),
        (320, 2),
        (390, 1.3),
        (1280, 1),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await pump(tester, AppRoute.wargaHome, size: Size(width, 900));
        for (final (current, prior) in <(BillStatus?, BillStatus?)>[
          (null, null),
          (null, BillStatus.unpaid),
          (BillStatus.exempt, null),
          (BillStatus.paid, null),
          (BillStatus.paid, BillStatus.unpaid),
          (BillStatus.pendingVerification, null),
          (BillStatus.pendingVerification, BillStatus.unpaid),
          (BillStatus.unpaid, BillStatus.unpaid),
        ]) {
          setBills(current, prior: prior);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$width x$scale $current $prior',
          );
        }
        // Tidak ada satu pun rumah dengan tagihan.
        repo.applySlicePatch(bills: const <BillItem>[]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        repo = KomplekRepository.createPilotDemo(clock: () => _now);
        repo.activeEmergencyAlert = _alert(repo.currentHouse.id);
      }
    });
  }

  final guardStates = <String, void Function()>{
    'bertugas': () {},
    'pos kosong': () => repo.applySlicePatch(attendances: <ShiftAttendance>[]),
    'tanpa jadwal': () => repo.applySlicePatch(
      attendances: <ShiftAttendance>[],
      shiftAssignments: <ShiftAssignment>[],
      bankAccounts: <BankAccount>[],
      announcements: <Announcement>[],
    ),
    'judul panjang': () => repo.applySlicePatch(
      announcements: <Announcement>[
        Announcement(
          id: 'panjang',
          complexId: repo.config.complexId,
          title: 'Pemadamanlistrikbergilirkompleks ' * 4,
          body: 'isi ' * 60,
          publishedAtWib: _now,
          publishedByName: 'Pengurus',
          isImportant: true,
          targetBlocks: const <String>['A', 'B', 'C', 'D', 'E'],
          eventAtWib: _now.add(const Duration(days: 2)),
        ),
      ],
    ),
  };

  // Layar dibuat sangat tinggi supaya bagian bawah Beranda ikut diperiksa.
  for (final language in AppLanguage.values) {
    testWidgets('Beranda muat dan semua tombolnya membuka layar, '
        '${language.name}', (tester) async {
      AppLocaleController.instance.debugSet(language);
      addTearDown(() => AppLocaleController.instance.debugSet(AppLanguage.id));
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final state in guardStates.entries) {
        for (final (width, scale) in <(double, double)>[
          (320, 1),
          (320, 1.4),
          (320, 2),
          (390, 1.3),
          (844, 1),
        ]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          repo = KomplekRepository.createPilotDemo(clock: () => _now);
          state.value();
          await pump(tester, AppRoute.wargaHome, size: Size(width, 3000));
          expect(
            tester.takeException(),
            isNull,
            reason: '${state.key} $width x$scale',
          );
        }
        for (final name in <String>[
          'home_profile_avatar',
          'home_announcement_bell',
          'home_all_houses_progress',
          'home_bayar_btn',
          'quick_kas',
          'quick_info',
          'quick_rating',
          'home_announcements_all',
        ]) {
          tester.platformDispatcher.textScaleFactorTestValue = 1;
          await pump(tester, AppRoute.wargaHome, size: const Size(320, 3000));
          if (key(name).evaluate().isEmpty) continue;
          await tester.tap(key(name));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${state.key}: buka $name',
          );
          expect(key('quick_kas').hitTestable(), findsNothing, reason: name);
        }
      }
    });
  }

  // Isi Beranda berganti menurut jam: ganti shift, satpam yang tetap berjaga,
  // dan sapaan. Tiap jam diperiksa di HP sempit dan teks besar.
  for (final variant in AppThemeVariant.values) {
    testWidgets('Beranda muat sepanjang hari, ${variant.id}', (tester) async {
      AppThemeController.instance.debugSet(variant);
      addTearDown(
        () => AppThemeController.instance.debugSet(AppThemeVariant.hijau),
      );
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (var hour = 0; hour < 24; hour += 2) {
        for (final (width, scale) in <(double, double)>[
          (320, 1),
          (320, 1.3),
          (320, 2),
          (360, 1),
        ]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          repo = KomplekRepository.createPilotDemo(
            clock: () => WibDateTime.wib(2026, 12, 25, hour, 48),
          );
          await pump(tester, AppRoute.wargaHome, size: Size(width, 3000));
          expect(
            tester.takeException(),
            isNull,
            reason: 'jam $hour.48, $width x$scale',
          );
        }
        for (final name in <String>['quick_kas', 'home_bayar_btn']) {
          await pump(tester, AppRoute.wargaHome, size: const Size(320, 3000));
          if (key(name).evaluate().isEmpty) continue;
          await tester.tap(key(name));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'jam $hour $name');
        }
      }
    });
  }
}
