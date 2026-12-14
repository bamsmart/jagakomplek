import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/features/pengurus/pos_device_list_card.dart';

class _FakePosBackend implements PosDeviceBackend {
  _FakePosBackend(this.devices);

  List<RemotePosDevice> devices;
  final List<String> calls = <String>[];

  @override
  Future<AppResult<List<RemotePosDevice>>> list() async => AppSuccess(devices);

  @override
  Future<AppResult<void>> rename(String id, String label) async {
    calls.add('rename:$id:$label');
    devices = <RemotePosDevice>[
      for (final d in devices)
        d.id == id
            ? RemotePosDevice(id: d.id, label: label, isActive: d.isActive)
            : d,
    ];
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> revoke(String id) async {
    calls.add('revoke:$id');
    devices = <RemotePosDevice>[
      for (final d in devices)
        d.id == id
            ? RemotePosDevice(id: d.id, label: d.label, isActive: false)
            : d,
    ];
    return const AppSuccess<void>(null);
  }
}

Widget _host(KomplekRepository repo, PosDeviceBackend backend) {
  return MaterialApp(
    locale: const Locale('id'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    home: Scaffold(
      body: SingleChildScrollView(
        child: PosDeviceListCard(repository: repo, backend: backend),
      ),
    ),
  );
}

void main() {
  test('RemotePosDevice membaca baris server', () {
    final d = RemotePosDevice.fromJson(<String, dynamic>{
      'id': 'p1',
      'label': '  ',
      'is_active': true,
      'paired_by_name': 'Sari',
      'last_seen_at': '2026-12-14T01:00:00Z',
    });
    expect(d.label, 'HP Pos');
    expect(d.isActive, isTrue);
    expect(d.pairedByName, 'Sari');
    expect(d.lastSeenAtUtc, DateTime.utc(2026, 12, 14, 1));
  });

  testWidgets('pengurus bisa ganti nama dan cabut HP Pos', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    final backend = _FakePosBackend(<RemotePosDevice>[
      RemotePosDevice(
        id: 'p1',
        label: 'HP Pos Depan',
        isActive: true,
        pairedByName: 'Sari',
        lastSeenAtUtc: DateTime.utc(2026, 12, 14, 1),
      ),
      const RemotePosDevice(id: 'p2', label: 'HP Lama', isActive: false),
    ]);
    await tester.pumpWidget(_host(repo, backend));
    await tester.pumpAndSettle();

    expect(find.text('HP Pos Depan'), findsOneWidget);
    expect(find.text('HP Lama'), findsOneWidget);
    // HP yang sudah dicabut tidak punya tombol.
    expect(find.byKey(const ValueKey<String>('pos_revoke_p2')), findsNothing);

    // Nama terlalu pendek ditolak di dialog.
    await tester.tap(find.byKey(const ValueKey<String>('pos_rename_p1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('pos_rename_field')),
      'A',
    );
    await tester.tap(find.byKey(const ValueKey<String>('pos_rename_save')));
    await tester.pumpAndSettle();
    expect(backend.calls, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey<String>('pos_rename_field')),
      '  Pos   Gerbang ',
    );
    await tester.tap(find.byKey(const ValueKey<String>('pos_rename_save')));
    await tester.pumpAndSettle();
    expect(backend.calls, <String>['rename:p1:Pos Gerbang']);
    expect(find.text('Pos Gerbang'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('pos_revoke_p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('pos_revoke_confirm')));
    await tester.pumpAndSettle();
    expect(backend.calls.last, 'revoke:p1');
    expect(find.byKey(const ValueKey<String>('pos_revoke_p1')), findsNothing);
  });

  testWidgets('mode demo menampilkan catatan, bukan daftar', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(body: PosDeviceListCard(repository: repo)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('pos_device_list_card')),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
