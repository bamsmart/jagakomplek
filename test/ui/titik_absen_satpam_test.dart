import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/data/services/connectivity_monitor.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/check_in_point_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/check_in_point_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0131: titik absen satpam di layar pengurus dan layar Masuk shift.
typedef _Handler = Object? Function(Map<String, dynamic> params);

class _Rpc implements SupabaseRpcTransport {
  final Map<String, _Handler> on = <String, _Handler>{};
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];

  Iterable<Map<String, dynamic>> paramsOf(String fn) =>
      calls.where((c) => c.$1 == fn).map((c) => c.$2);

  Object? _run(String fn, Map<String, dynamic> params) {
    calls.add((fn, params));
    final handler = on[fn];
    if (handler == null) throw StateError('Missing RPC handler for $fn');
    return handler(params);
  }

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async => _run(functionName, params)! as Map<String, dynamic>;

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => _run(functionName, params)! as List<Map<String, dynamic>>;
}

class _Storage extends Fake implements SupabaseStorageService {
  @override
  Future<AppResult<String>> uploadJpeg({
    required String bucket,
    required String complexId,
    required String objectName,
    required Uint8List bytes,
    DateTime? timestampUtc,
    String? ownerUserId,
  }) async => AppSuccess<String>('cx/$objectName');
}

class _Data extends Fake implements SupabaseDataGateway {
  @override
  final OfflinePhotoBlobStore photoBlobStore = InMemoryOfflinePhotoBlobStore();

  @override
  Stream<ComplexLiveEvent> subscribeComplexLiveEvents(
    String complexId, {
    String primaryRole = 'warga',
    bool isCommittee = true,
    bool isPosDevice = false,
  }) => const Stream<ComplexLiveEvent>.empty();
}

class _Push extends Fake implements PushNotificationService {
  @override
  Future<void> dispose() async {}
}

class _CloudAuth extends Fake implements FirebaseSupabaseSessionService {
  _CloudAuth(this.rpcGateway);

  @override
  final SupabaseRpcGateway rpcGateway;

  @override
  late final SupabaseStorageService storageService = _Storage();

  @override
  late final SupabaseDataGateway dataGateway = _Data();

  @override
  late final PushNotificationService pushService = _Push();

  @override
  Stream<fb_auth.User?> get authStateChanges => const Stream.empty();

  @override
  fb_auth.User? get currentFirebaseUser => null;
}

class _Online extends Fake implements ConnectivityMonitor {
  @override
  Stream<bool> get onStatusChanged => const Stream.empty();
  @override
  void start() {}
  @override
  void dispose() {}
}

class _NoBiometric extends Fake implements BiometricUnlockService {
  @override
  Future<bool> isAvailable() async => false;
}

class _Camera extends Fake implements DeviceMediaOcrService {
  @override
  Future<CapturedMediaResult?> capturePhoto({
    bool preferFrontCamera = false,
    bool runOcr = false,
    int maxDimension = DeviceMediaOcrService.defaultMaxDimension,
    int jpegQuality = DeviceMediaOcrService.defaultJpegQuality,
  }) async => CapturedMediaResult(
    bytes: Uint8List.fromList(List<int>.generate(64, (i) => i * 3)),
    filePath: '/tmp/selfie.jpg',
  );

  @override
  Future<CapturedMediaResult?> recoverLostPhoto() async => null;
}

class _Gps implements DeviceLocationService {
  LocationFix fix = const LocationFix(
    latitude: -6.2,
    longitude: 106.8,
    accuracyMeters: 8,
  );
  LocationException? error;
  int reads = 0;

  @override
  Future<LocationFix> currentFix() async {
    reads++;
    if (error != null) throw error!;
    return fix;
  }
}

Finder _key(String k) => find.byKey(ValueKey<String>(k));

Map<String, dynamic> _statusJson({
  bool required = true,
  Map<String, dynamic>? check,
  String? permit,
}) => <String, dynamic>{
  'required': required,
  'points': <Map<String, dynamic>>[
    if (required) <String, dynamic>{'name': 'Pos Depan', 'radius_m': 50},
  ],
  'check': check,
  'permit': permit == null
      ? null
      : <String, dynamic>{
          'id': 'pm1',
          'status': permit,
          'valid_until': '2026-12-23T15:30:00Z',
        },
};

const Map<String, dynamic> _outside = <String, dynamic>{
  'ok': false,
  'required': true,
  'code': 'OUTSIDE_CHECK_IN_POINT',
  'message': 'Anda sekitar 320 m dari Pos Depan. Dekati titik absen.',
  'point_name': 'Pos Depan',
  'distance_m': 320,
  'check_id': 'ck1',
};

void main() {
  late _Rpc rpc;
  late _Gps gps;
  final originalBio = BiometricUnlockService.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    BiometricUnlockService.instance = _NoBiometric();
    rpc = _Rpc();
    gps = _Gps();
  });
  tearDown(() => BiometricUnlockService.instance = originalBio);

  Future<KomplekRepository> pump(
    WidgetTester tester,
    Widget Function(KomplekRepository repo, AppNavigationController nav)
    child, {
    bool asCommittee = false,
  }) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = KomplekRepository.createPilotDemo(
      isDemoMode: false,
      locationService: gps,
      mediaOcrService: _Camera(),
    );
    if (asCommittee) {
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
    }
    final session = AppSession(
      repo,
      cloudAuth: _CloudAuth(SupabaseRpcGateway(rpc)),
      connectivityMonitor: _Online(),
    );
    addTearDown(session.dispose);
    final nav = AppNavigationController(
      initialRoute: AppRoute.satpamMasukShift,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppSessionScope(
          session: session,
          child: Scaffold(body: SingleChildScrollView(child: child(repo, nav))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> pumpCheckIn(WidgetTester tester) async {
    final repo = await pump(
      tester,
      (repo, nav) => SizedBox(
        height: 1900,
        child: GuardShiftCheckInView(repository: repo, nav: nav),
      ),
    );
    final guard = repo.guards.firstWhere((g) => g.isActive);
    await tester.tap(find.text(guard.fullName).first);
    await tester.pump();
    await tester.enterText(_key('guard_pin_field'), '482915');
    await tester.tap(_key('capture_selfie_btn'));
    await tester.pumpAndSettle();
  }

  Future<void> tapStart(WidgetTester tester) async {
    await tester.tap(_key('start_shift_btn'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('Layar Masuk shift', () {
    testWidgets('belum diatur: tanpa kartu, GPS mati tidak menghalangi', (
      tester,
    ) async {
      gps.error = const LocationException(code: 'GPS_OFF', message: 'mati');
      rpc.on['check_in_point_status'] = (_) => _statusJson(required: false);
      rpc.on['guard_check_in'] = (_) => <String, dynamic>{
        'ok': true,
        'attendance_id': 'att1',
      };
      await pumpCheckIn(tester);
      expect(_key('check_in_point_card'), findsNothing);

      await tapStart(tester);
      final sent = rpc.paramsOf('guard_check_in').single;
      expect(sent['p_lat'], isNull);
      expect(sent['p_location_error'], 'GPS_OFF');
      expect(_key('check_in_point_problem'), findsNothing);
    });

    testWidgets('server tanpa 0131: absen memakai panggilan lama', (
      tester,
    ) async {
      rpc.on['check_in_point_status'] = (_) =>
          throw Exception('PGRST202 Could not find the function');
      rpc.on['guard_check_in'] = (p) => p.containsKey('p_is_mock')
          ? throw Exception('PGRST202 Could not find the function')
          : <String, dynamic>{'ok': true, 'attendance_id': 'att1'};
      await pumpCheckIn(tester);
      await tapStart(tester);
      expect(rpc.paramsOf('guard_check_in'), hasLength(2));
      expect(find.textContaining('belum aktif di server'), findsNothing);
    });

    testWidgets('sudah diatur: nama titik tampil dan cek jarak bekerja', (
      tester,
    ) async {
      rpc.on['check_in_point_status'] = (p) => _statusJson(
        check: p['p_lat'] == null
            ? null
            : <String, dynamic>{
                'ok': true,
                'required': true,
                'code': 'OK',
                'point_name': 'Pos Depan',
                'distance_m': 12,
              },
      );
      await pumpCheckIn(tester);
      expect(find.text('Pos Depan, dalam jarak 50 m'), findsOneWidget);
      await tester.tap(_key('check_in_point_check_btn'));
      await tester.pumpAndSettle();
      expect(_key('check_in_point_ok'), findsOneWidget);
      expect(rpc.paramsOf('guard_check_in'), isEmpty);
    });

    testWidgets('di luar titik: ditolak, minta izin, lalu diizinkan', (
      tester,
    ) async {
      String? permit;
      rpc.on['check_in_point_status'] = (_) => _statusJson(permit: permit);
      rpc.on['guard_check_in'] = (_) => _outside;
      rpc.on['request_check_in_permit'] = (_) {
        permit = 'pending';
        return <String, dynamic>{'id': 'pm1', 'status': 'pending'};
      };
      await pumpCheckIn(tester);
      await tapStart(tester);
      expect(find.textContaining('320 m dari Pos Depan'), findsOneWidget);
      expect(_key('start_shift_btn'), findsOneWidget);

      await tester.tap(_key('check_in_permit_btn'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('note_dialog_field'), 'GPS HP rusak');
      await tester.pump();
      await tester.tap(_key('note_dialog_confirm'));
      await tester.pumpAndSettle();
      expect(rpc.paramsOf('request_check_in_permit').single, <String, dynamic>{
        'p_check_id': 'ck1',
        'p_reason': 'GPS HP rusak',
      });
      expect(_key('check_in_permit_waiting'), findsOneWidget);
      expect(_key('check_in_permit_btn'), findsNothing);

      // Pengurus mengizinkan; layar memuat ulang sendiri.
      permit = 'approved';
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(_key('check_in_permit_approved'), findsOneWidget);
      expect(_key('check_in_point_problem'), findsNothing);
      final loads = rpc.paramsOf('check_in_point_status').length;
      await tester.pump(const Duration(seconds: 30));
      expect(
        rpc.paramsOf('check_in_point_status'),
        hasLength(loads),
        reason: 'berhenti memuat ulang setelah diputuskan',
      );
    });

    testWidgets('lokasi palsu dikirim ke server dan tidak bisa minta izin', (
      tester,
    ) async {
      gps.fix = const LocationFix(
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 5,
        isMocked: true,
      );
      rpc.on['check_in_point_status'] = (_) => _statusJson(permit: 'approved');
      rpc.on['guard_check_in'] = (_) => <String, dynamic>{
        'ok': false,
        'required': true,
        'code': 'FAKE_GPS',
        'message': 'Lokasi palsu (Fake GPS) terdeteksi.',
        'check_id': 'ck2',
      };
      await pumpCheckIn(tester);
      await tapStart(tester);
      expect(rpc.paramsOf('guard_check_in').single['p_is_mock'], isTrue);
      expect(_key('check_in_point_problem'), findsOneWidget);
      expect(_key('check_in_permit_btn'), findsNothing);
    });
  });

  group('Atur titik absen (pengurus)', () {
    final points = <Map<String, dynamic>>[];
    setUp(() {
      points.clear();
      rpc.on['list_check_in_points'] = (_) => <String, dynamic>{
        'can_manage': true,
        'points': points,
      };
      rpc.on['save_check_in_point'] = (p) {
        points.add(<String, dynamic>{
          'id': 'pt${points.length + 1}',
          'name': p['p_name'],
          'latitude': -6.2,
          'longitude': 106.8,
          'radius_m': p['p_radius_meters'],
        });
        return <String, dynamic>{'id': 'pt1'};
      };
      rpc.on['delete_check_in_point'] = (_) {
        points.clear();
        return <String, dynamic>{'ok': true};
      };
    });

    Future<void> openPanel(WidgetTester tester) => pump(
      tester,
      (repo, _) => CheckInPointPanel(repository: repo),
      asCommittee: true,
    );

    testWidgets('titik pertama: satu tombol, nama dan jarak sudah terisi', (
      tester,
    ) async {
      await openPanel(tester);
      expect(find.text('Belum diatur'), findsOneWidget);
      await tester.tap(_key('check_in_point_save_here_btn'));
      await tester.pumpAndSettle();
      final sent = rpc.paramsOf('save_check_in_point').single;
      expect(sent['p_name'], 'Pos Satpam');
      expect(sent['p_radius_meters'], 50);
      expect(sent['p_latitude'], -6.2);
      expect(find.text('Aktif dan wajib'), findsOneWidget);
      expect(_key('check_in_point_pt1'), findsOneWidget);
    });

    testWidgets('GPS kabur atau nama kosong tidak dikirim ke server', (
      tester,
    ) async {
      gps.fix = const LocationFix(
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 120,
      );
      await openPanel(tester);
      await tester.tap(_key('check_in_point_save_here_btn'));
      await tester.pumpAndSettle();
      expect(_key('check_in_point_error'), findsOneWidget);
      await tester.enterText(_key('check_in_point_name'), ' ');
      await tester.tap(_key('check_in_point_save_here_btn'));
      await tester.pumpAndSettle();
      expect(gps.reads, 1, reason: 'nama diperiksa sebelum GPS');
      expect(rpc.paramsOf('save_check_in_point'), isEmpty);
    });

    testWidgets('ubah jarak tidak memindahkan titik', (tester) async {
      points.add(<String, dynamic>{
        'id': 'pt1',
        'name': 'Pos Depan',
        'latitude': -6.2,
        'longitude': 106.8,
        'radius_m': 75,
      });
      await openPanel(tester);
      await tester.tap(_key('check_in_point_edit_pt1'));
      await tester.pumpAndSettle();
      expect(_key('check_in_point_radius_75'), findsOneWidget);
      await tester.tap(_key('check_in_point_radius_100'));
      await tester.pump();
      await tester.tap(_key('check_in_point_save_edit_btn'));
      await tester.pumpAndSettle();
      final sent = rpc.paramsOf('save_check_in_point').single;
      expect(sent['p_point_id'], 'pt1');
      expect(sent['p_radius_meters'], 100);
      expect(sent['p_latitude'], isNull);
      expect(gps.reads, 0);
    });

    testWidgets('hapus titik terakhir minta konfirmasi mematikan aturan', (
      tester,
    ) async {
      points.add(<String, dynamic>{
        'id': 'pt1',
        'name': 'Pos Depan',
        'latitude': -6.2,
        'longitude': 106.8,
        'radius_m': 50,
      });
      await openPanel(tester);
      await tester.tap(_key('check_in_point_delete_pt1'));
      await tester.pumpAndSettle();
      expect(find.text('Matikan aturan titik absen?'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(rpc.paramsOf('delete_check_in_point'), isEmpty);
      await tester.tap(_key('check_in_point_delete_pt1'));
      await tester.pumpAndSettle();
      await tester.tap(_key('check_in_point_confirm_btn'));
      await tester.pumpAndSettle();
      expect(find.text('Belum diatur'), findsOneWidget);
    });

    testWidgets('riwayat menampilkan yang ditolak dan yang diizinkan', (
      tester,
    ) async {
      rpc.on['list_check_in_locations'] = (_) => <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'l1',
          'guard_name': 'Pak Anto',
          'code': 'OUTSIDE_CHECK_IN_POINT',
          'point_name': 'Pos Depan',
          'distance_m': 1240,
        },
        <String, dynamic>{
          'id': 'l2',
          'guard_name': 'Pak Budi',
          'code': 'PERMIT',
          'permit_by': 'Bu Ratna',
          'permit_reason': 'GPS rusak',
        },
      ];
      await openPanel(tester);
      await tester.tap(_key('check_in_point_history'));
      await tester.pumpAndSettle();
      expect(find.text('Ditolak: di luar titik'), findsOneWidget);
      expect(find.text('1,2 km dari Pos Depan'), findsOneWidget);
      expect(
        find.text('Diizinkan Bu Ratna. Alasan: GPS rusak'),
        findsOneWidget,
      );
    });
  });

  testWidgets('kartu izin: izinkan sekali, permintaan sendiri tanpa tombol', (
    tester,
  ) async {
    final pending = <Map<String, dynamic>>[
      for (final (id, mine) in <(String, bool)>[('a', false), ('b', true)])
        <String, dynamic>{
          'id': id,
          'guard_name': 'Pak $id',
          'shift_label': 'Malam',
          'reason': 'GPS rusak',
          'can_decide': !mine,
        },
    ];
    rpc.on['list_check_in_permits'] = (_) => List.of(pending);
    rpc.on['decide_check_in_permit'] = (p) {
      pending.removeWhere((r) => r['id'] == p['p_permit_id']);
      return <String, dynamic>{'status': 'approved'};
    };
    await pump(
      tester,
      (repo, _) => CheckInPermitRequestsCard(repository: repo),
    );
    expect(_key('check_in_permit_approve_b'), findsNothing);
    await tester.tap(_key('check_in_permit_approve_a'));
    await tester.pumpAndSettle();
    expect(rpc.paramsOf('decide_check_in_permit').single, <String, dynamic>{
      'p_permit_id': 'a',
      'p_approve': true,
    });
    expect(_key('check_in_permit_a'), findsNothing);
    expect(_key('check_in_permit_b'), findsOneWidget);
  });

  test('jarak ditulis mudah dibaca', () {
    expect(formatMeters(12.2), '13 m');
    expect(formatMeters(1240), '1,2 km');
  });
}
