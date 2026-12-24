import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_residents_billing_views.dart';
import 'package:jaga_komplek/ui/features/warga/my_house_card.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

const List<Map<String, dynamic>> _houses = <Map<String, dynamic>>[
  <String, dynamic>{
    'id': 'h1',
    'block': 'F',
    'number': '12',
    'gang': 'F',
    'unique_code': 1,
    'status': 'occupied',
  },
];

const List<Map<String, dynamic>> _users = <Map<String, dynamic>>[
  <String, dynamic>{'id': 'u1', 'full_name': 'Taufik'},
  <String, dynamic>{'id': 'u2', 'full_name': 'Rina'},
  <String, dynamic>{'id': 'u3', 'full_name': 'Andi'},
];

Map<String, dynamic> _member(String userId, String? type) => <String, dynamic>{
  'house_id': 'h1',
  'user_id': userId,
  'member_type': type,
  'is_active': true,
};

KomplekRepository _repo(
  List<Map<String, dynamic>> members, {
  List<Map<String, dynamic>> users = _users,
  List<String> houseIds = const <String>['h1'],
  List<String> roles = const <String>['ketua'],
  List<Map<String, dynamic>> requests = const <Map<String, dynamic>>[],
}) => SupabaseSnapshotHydrator.buildRepository(
  profile: RemoteSessionProfile.fromJson(<String, dynamic>{
    'has_active_complex': true,
    'complex_id': 'c1',
    'complex_name': 'Griya Asri',
    'user_id': 'u1',
    'full_name': 'Taufik',
    'phone': '08112271009',
    'primary_role': 'warga',
    'is_approved': true,
    'house_ids': houseIds,
    'committee_roles': roles,
  }),
  snapshot: RemoteComplexSnapshot(
    complexId: 'c1',
    houses: _houses,
    houseMembers: members,
    users: users,
    registrationRequests: requests,
    bankAccounts: const <Map<String, dynamic>>[],
    feeComponents: const <Map<String, dynamic>>[],
    guards: const <Map<String, dynamic>>[],
    checkpoints: const <Map<String, dynamic>>[],
    announcements: const <Map<String, dynamic>>[],
    complaints: const <Map<String, dynamic>>[],
    configurations: const <String, dynamic>{},
  ),
);

void main() {
  test('status tampil di samping nama; yang tidak diketahui tidak ditebak', () {
    final repo = _repo(<Map<String, dynamic>>[
      _member('u1', 'owner'),
      _member('u2', 'family'),
      _member('u3', null),
    ]);
    expect(repo.houses.single.residentLabels, <String>[
      'Taufik (Pemilik)',
      'Rina (Keluarga)',
      'Andi',
    ]);
    // Nama polos tetap dipakai untuk pencarian, ekspor, dan kuitansi.
    expect(repo.houses.single.residentNames, <String>[
      'Taufik',
      'Rina',
      'Andi',
    ]);
  });

  test('dua orang bernama sama dengan status berbeda tidak diberi status', () {
    final repo = _repo(
      <Map<String, dynamic>>[_member('u1', 'owner'), _member('u2', 'family')],
      users: const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'u1', 'full_name': 'Taufik'},
        <String, dynamic>{'id': 'u2', 'full_name': 'Taufik'},
      ],
    );
    expect(repo.houses.single.residentLabels, <String>['Taufik', 'Taufik']);
  });

  test('status ikut diperbarui saat data warga dimuat ulang', () {
    final repo = _repo(<Map<String, dynamic>>[_member('u1', 'owner')]);
    SupabaseSnapshotHydrator.applySliceToRepository(
      repo,
      RemoteComplexSlice(
        slice: SnapshotSlice.residents,
        complexId: 'c1',
        houses: _houses,
        users: _users,
        houseMembers: <Map<String, dynamic>>[
          _member('u1', 'owner'),
          _member('u3', 'tenant'),
        ],
      ),
    );
    expect(repo.houses.single.residentLabels, <String>[
      'Taufik (Pemilik)',
      'Andi (Penyewa)',
    ]);
  });

  testWidgets('pengurus melihat status di daftar dan detail rumah', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminHousesResidentsSection(
              repository: _repo(<Map<String, dynamic>>[
                _member('u1', 'owner'),
                _member('u2', 'family'),
              ]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('Taufik (Pemilik), Rina (Keluarga) · F');
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      find.text('Penghuni: Taufik (Pemilik), Rina (Keluarga)'),
      findsOneWidget,
    );
  });

  test('hanya pemilik (atau pengurus) yang ditawari mendaftarkan penyewa', () {
    KomplekRepository as(String? type, {List<String> roles = const []}) =>
        _repo(<Map<String, dynamic>>[_member('u1', type)], roles: roles);
    expect(as('owner').canRegisterTenant, isTrue);
    expect(as('tenant').canRegisterTenant, isFalse);
    expect(as('family').canRegisterTenant, isFalse);
    expect(as('family', roles: <String>['ketua']).canRegisterTenant, isTrue);
    expect(as(null).canRegisterTenant, isTrue);
    expect(
      _repo(
        const <Map<String, dynamic>>[],
        houseIds: const <String>[],
        roles: const <String>[],
      ).canRegisterTenant,
      isFalse,
    );
    final res = as('tenant').registerTenantByOwner(
      tenantName: 'Budi Santoso',
      tenantPhone: '081122710099',
      leaseEndDateWib: DateTime.now().add(const Duration(days: 90)),
    );
    expect(res.errorOrNull?.code, 'FORBIDDEN');
  });

  test('masa sewa dihitung per bulan kalender', () {
    expect(leaseEndAfter(DateTime(2026, 12, 25), 12), DateTime(2027, 12, 25));
    expect(leaseEndAfter(DateTime(2026, 8, 31), 6), DateTime(2027, 2, 28));
  });

  testWidgets('warga tanpa rumah: beranda menjelaskan dan memberi jalan', (
    tester,
  ) async {
    Future<AppRoute> tapCard(String? status, String expected) async {
      final repo = _repo(
        const <Map<String, dynamic>>[],
        houseIds: const <String>[],
        roles: const <String>[],
        requests: <Map<String, dynamic>>[
          if (status != null)
            <String, dynamic>{
              'id': 'r1',
              'user_id': 'u1',
              'proposed_block': 'G',
              'proposed_number': '7',
              'member_type': 'owner',
              'status': status,
              'rejection_note': 'Alamat salah',
              'created_at': '2026-12-20T01:00:00Z',
            },
        ],
      );
      expect(ResidentHouseStatusCard.isNeeded(repo), isTrue);
      final nav = AppNavigationController(initialRoute: AppRoute.wargaHome);
      addTearDown(nav.dispose);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.buildTheme(),
          locale: const Locale('id'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: ResidentHouseStatusCard(repository: repo, nav: nav),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(expected), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('home_house_status_btn')),
      );
      return nav.currentRoute;
    }

    expect(await tapCard(null, 'belum tercatat'), AppRoute.wargaDaftar);
    expect(await tapCard('pending', 'menunggu'), AppRoute.wargaMenunggu);
    expect(await tapCard('rejected', 'Alamat salah'), AppRoute.wargaMenunggu);
    expect(
      ResidentHouseStatusCard.isNeeded(_repo(<Map<String, dynamic>>[])),
      isFalse,
    );
  });
}
