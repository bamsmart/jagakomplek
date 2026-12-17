// 0120: dasbor pengurus inti memperingatkan rumah yang dipakai dua pengurus.
// Hanya membaca; tidak ada data yang diubah. Lihat docs/usecase/Onboarding.md
// (K4).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

class _Fake implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> answers =
      <String, Map<String, dynamic>>{};
  final Map<String, List<Map<String, dynamic>>> listAnswers =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, int> calls = <String, int>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    final answer = answers[functionName];
    if (answer == null) throw StateError('Unhandled RPC: $functionName');
    return answer;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls[functionName] = (calls[functionName] ?? 0) + 1;
    final answer = listAnswers[functionName];
    if (answer == null) throw StateError('Unhandled list RPC: $functionName');
    return answer;
  }
}

Map<String, dynamic> _sharedA01() => <String, dynamic>{
  'house_label': 'A-01',
  'officers': <Map<String, dynamic>>[
    <String, dynamic>{
      'user_id': 'u_ketua',
      'full_name': 'Pak Ketua',
      'role_label': 'Ketua',
    },
    <String, dynamic>{
      'user_id': 'u_bendahara',
      'full_name': 'Rina',
      'role_label': 'Bendahara',
    },
  ],
};

KomplekRepository _repo({List<String> roles = const <String>['ketua']}) =>
    SupabaseSnapshotHydrator.buildRepository(
      profile: RemoteSessionProfile(
        hasActiveComplex: true,
        complexId: 'c1',
        complexName: 'Griya Asri',
        userId: 'u_ketua',
        fullName: 'Pak Ketua',
        isApproved: true,
        committeeRoles: roles,
      ),
      snapshot: const RemoteComplexSnapshot(
        complexId: 'c1',
        houses: <Map<String, dynamic>>[],
        registrationRequests: <Map<String, dynamic>>[],
        bankAccounts: <Map<String, dynamic>>[],
        feeComponents: <Map<String, dynamic>>[],
        guards: <Map<String, dynamic>>[],
        checkpoints: <Map<String, dynamic>>[],
        announcements: <Map<String, dynamic>>[],
        complaints: <Map<String, dynamic>>[],
        configurations: <String, dynamic>{},
      ),
      clock: () => WibDateTime.wib(2026, 12, 17, 13),
    );

Future<void> _pumpCard(
  WidgetTester tester,
  _Fake fake,
  KomplekRepository repo, {
  VoidCallback? onOpenCommittee,
}) async {
  final session = AppSession(
    repo,
    rpcGatewayOverride: SupabaseRpcGateway(fake),
    realtimeDebounceDuration: Duration.zero,
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      home: AppSessionScope(
        session: session,
        child: Scaffold(
          body: SingleChildScrollView(
            child: SharedCommitteeHousesCard(
              repository: repo,
              onOpenCommittee: onOpenCommittee,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 10));
  await tester.pump();
}

void main() {
  group('Peringatan rumah ganda di dasbor ketua', () {
    testWidgets('menyebut rumah dan kedua pengurus, lalu membuka daftar', (
      tester,
    ) async {
      final fake = _Fake()
        ..listAnswers['list_shared_committee_houses'] = <Map<String, dynamic>>[
          _sharedA01(),
        ];
      var opened = 0;
      await _pumpCard(tester, fake, _repo(), onOpenCommittee: () => opened++);

      expect(fake.calls['list_shared_committee_houses'], 1);
      expect(
        find.byKey(const ValueKey<String>('shared_houses_card')),
        findsOneWidget,
      );
      expect(
        find.text('Rumah A-01: Pak Ketua (Ketua), Rina (Bendahara)'),
        findsOneWidget,
      );
      expect(find.textContaining('Tidak ada data yang dihapus'), findsOne);

      await tester.tap(
        find.byKey(const ValueKey<String>('shared_houses_open_committee')),
      );
      expect(opened, 1);
    });

    testWidgets('tersembunyi saat tidak ada rumah ganda', (tester) async {
      final fake = _Fake()
        ..listAnswers['list_shared_committee_houses'] =
            const <Map<String, dynamic>>[];
      await _pumpCard(tester, fake, _repo());

      expect(fake.calls['list_shared_committee_houses'], 1);
      expect(
        find.byKey(const ValueKey<String>('shared_houses_card')),
        findsNothing,
      );
    });

    testWidgets('tersembunyi saat daftar gagal dimuat', (tester) async {
      final fake = _Fake();
      await _pumpCard(tester, fake, _repo());

      expect(
        find.byKey(const ValueKey<String>('shared_houses_card')),
        findsNothing,
      );
    });

    testWidgets('warga biasa tidak memanggil server', (tester) async {
      final fake = _Fake();
      await _pumpCard(tester, fake, _repo(roles: const <String>[]));

      expect(fake.calls['list_shared_committee_houses'], isNull);
      expect(
        find.byKey(const ValueKey<String>('shared_houses_card')),
        findsNothing,
      );
    });
  });

  test('membaca baris dari server', () {
    final row = RemoteSharedCommitteeHouse.fromJson(_sharedA01());
    expect(row.houseLabel, 'A-01');
    expect(row.officers.map((o) => o.fullName), <String>['Pak Ketua', 'Rina']);
    expect(row.officers.last.roleLabel, 'Bendahara');
  });
}
