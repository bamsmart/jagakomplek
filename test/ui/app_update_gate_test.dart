import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/app_version.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/app_update_gate.dart';

class _Transport implements SupabaseRpcTransport {
  _Transport(this.response);

  final Map<String, dynamic> response;
  final List<(String, Map<String, dynamic>)> calls = [];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((functionName, params));
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final blocker = find.byKey(const ValueKey<String>('update_required_view'));

  test('nomor build dibaca dari versi', () {
    expect(AppVersionInfo.buildNumberOf('1.1.5+10024'), 10024);
    expect(AppVersionInfo.buildNumberOf('1.0.0-beta.17+10023'), 10023);
    expect(AppVersionInfo.buildNumberOf('1.1.5'), isNull);
  });

  test('getMinAppBuild membaca angka dari server', () async {
    final transport = _Transport(<String, dynamic>{'min_build': 10024});
    final res = await SupabaseRpcGateway(transport).getMinAppBuild('android');
    expect(res.valueOrNull, 10024);
    expect(transport.calls.single.$1, 'get_min_app_build');
    expect(transport.calls.single.$2, <String, dynamic>{
      'p_platform': 'android',
    });
  });

  test('laporan error memakai versi aplikasi yang sebenarnya', () async {
    AppVersionInfo.debugReset(override: '1.1.5+10024');
    addTearDown(AppVersionInfo.debugReset);
    final transport = _Transport(<String, dynamic>{});
    await ClientErrorReporter(
      rpcGateway: SupabaseRpcGateway(transport),
    ).report(error: StateError('Boom'));
    expect(transport.calls.single.$2['p_app_version'], '1.1.5+10024');
  });

  group('AppUpdateController (Android)', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    AppUpdateController make(
      Future<int?> Function() min, {
      DateTime Function()? clock,
    }) {
      final c = AppUpdateController(
        fetchMinBuild: min,
        resolveVersion: () async => '1.1.5+10024',
        clock: clock,
      );
      addTearDown(c.dispose);
      return c;
    }

    test('versi sama atau lebih baru tetap boleh dipakai', () async {
      for (final min in <int>[0, 10024]) {
        final c = make(() async => min);
        await c.check();
        expect(c.updateRequired, isFalse, reason: 'min $min');
      }
    });

    test('tanpa internet atau server gagal: tidak mengunci', () async {
      final offline = make(() async => null);
      await offline.check();
      expect(offline.updateRequired, isFalse);
      final broken = make(() async => throw StateError('x'));
      await broken.check();
      expect(broken.updateRequired, isFalse);
    });

    test('paling sering sekali per jam, kecuali sedang terkunci', () async {
      var now = DateTime.utc(2027, 1, 2, 7);
      int? min = 0;
      var calls = 0;
      final c = make(() async {
        calls++;
        return min;
      }, clock: () => now);
      await c.check();
      await c.check();
      expect(calls, 1);
      now = now.add(const Duration(hours: 1));
      min = 10025;
      await c.check();
      expect(c.updateRequired, isTrue);
      // Gagal tersambung tidak membuka kunci; batas yang diturunkan membuka.
      min = null;
      await c.check();
      expect(c.updateRequired, isTrue);
      min = 0;
      await c.check();
      expect(calls, 4);
      expect(c.updateRequired, isFalse);
    });

    test('iPhone tidak diperiksa', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final c = make(() async => 99999);
      await c.check();
      expect(c.updateRequired, isFalse);
    });
  });

  testWidgets('aplikasi lama tertutup layar update, darurat membuka 15 menit', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var now = DateTime.utc(2027, 1, 2, 7);
    final controller = AppUpdateController(
      fetchMinBuild: () async => 10025,
      resolveVersion: () async => '1.1.5+10024',
      clock: () => now,
    );
    await tester.pumpWidget(JagaKomplekApp(updateController: controller));
    await tester.pump(const Duration(seconds: 1));
    expect(blocker, findsOneWidget);
    expect(tester.takeException(), isNull);

    final emergency = find.byKey(
      const ValueKey<String>('update_required_sos_btn'),
    );
    await tester.ensureVisible(emergency);
    await tester.pump();
    await tester.tap(emergency);
    await tester.pump();
    expect(blocker, findsNothing);

    now = now.add(AppUpdateController.emergencyPass);
    await tester.pump(AppUpdateController.emergencyPass);
    expect(blocker, findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
