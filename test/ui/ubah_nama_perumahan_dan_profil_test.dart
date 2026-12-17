import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/features/warga/info_rating_profile_views.dart';
import 'package:jaga_komplek/ui/features/warga/my_profile_sheet.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('id'),
  home: home,
);

KomplekRepository _repoAs(
  bool Function(UserAccount u) pick, {
  AppMode mode = AppMode.pengurus,
}) {
  final repo = KomplekRepository.createPilotDemo();
  repo.switchDemoAccount(repo.demoAccounts.firstWhere(pick), mode: mode);
  return repo;
}

void main() {
  group('Ubah nama perumahan (pengurus)', () {
    testWidgets('pengurus mengubah nama dari Pengurus & pengaturan', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _repoAs(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ListenableBuilder(
              listenable: repo,
              builder: (_, _) => SingleChildScrollView(
                child: AdminGovernanceSettingsSection(repository: repo),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Komplek Melati Asri'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('complex_name_edit_btn')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('complex_name_field')),
        'X',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('complex_name_save_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nama perumahan 3 sampai 80 huruf.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('complex_name_field')),
        '  Perumahan   Melati Indah ',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('complex_name_save_btn')),
      );
      await tester.pumpAndSettle();
      expect(repo.config.complexName, 'Perumahan Melati Indah');
      expect(
        find.byKey(const ValueKey<String>('complex_name_save_btn')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('complex_name_text')),
            )
            .data,
        'Perumahan Melati Indah',
      );
      expect(
        repo.auditLogs.first.action,
        'Ubah nama perumahan → Perumahan Melati Indah',
      );
    });

    testWidgets('pemeriksa kas hanya melihat nama, tanpa tombol ubah', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _repoAs((u) => u.isReadOnlyCommittee);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: AdminGovernanceSettingsSection(repository: repo),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('complex_name_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('complex_name_edit_btn')),
        findsNothing,
      );
      expect(repo.renameComplex('Nama Lain').isFailure, isTrue);
    });

    test('warga biasa tidak bisa mengubah nama perumahan', () {
      final repo = _repoAs((u) => !u.hasCommitteeRole, mode: AppMode.warga);
      final before = repo.config.complexName;
      expect(repo.renameComplex('Komplek Baru').isFailure, isTrue);
      expect(repo.config.complexName, before);
    });

    test('pesan galat server untuk nama tidak sah', () {
      final e = SupabaseErrorMapper.map(
        Exception('PostgrestException(message: INVALID_COMPLEX_NAME)'),
      );
      expect(e.code, 'INVALID_COMPLEX_NAME');
      expect(e.message, 'Nama perumahan 3 sampai 80 huruf.');
    });

    test('RPC rename_complex ada di migrasi dengan cek pengurus', () {
      final sql = File(
        'supabase/migrations/0125_ubah_nama_komplek.sql',
      ).readAsStringSync();
      expect(sql, contains('FUNCTION public.rename_complex(p_name TEXT)'));
      expect(sql, contains('app.is_executive_committee'));
      expect(sql, contains('INSERT INTO audit_logs'));
    });
  });

  group('Ubah profil warga (nama & nomor WA)', () {
    testWidgets('tombol Ubah membuka satu lembar nama + nomor WA', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _repoAs(
        (u) => u.houseIds.contains('house_A12'),
        mode: AppMode.warga,
      );
      final oldName = repo.currentUser.fullName;
      final nav = AppNavigationController(initialRoute: AppRoute.wargaProfil);
      await tester.pumpWidget(
        _app(
          ListenableBuilder(
            listenable: repo,
            builder: (_, _) => HouseProfileView(repository: repo, nav: nav),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('my_profile_edit_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('my_house_edit_btn')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('my_profile_edit_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ubah profil'), findsOneWidget);
      // Hanya pengurus yang punya rumah bisa lanjut ke ubah blok/nomor rumah.
      expect(
        find.byKey(const ValueKey<String>('my_profile_edit_house_btn')),
        repo.currentUser.canManageCommitteeFeatures
            ? findsOneWidget
            : findsNothing,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('my_profile_phone_field')),
        '021-555-1234',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('my_profile_save_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Nomor WhatsApp harus nomor HP (diawali 08).'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('my_profile_name_field')),
        'Budi Santoso Baru',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('my_profile_phone_field')),
        '081311112222',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('my_profile_save_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ubah profil'), findsNothing);
      expect(repo.currentUser.fullName, 'Budi Santoso Baru');
      expect(repo.currentUser.phone, '081311112222');
      final house = repo.houses.firstWhere((h) => h.id == 'house_A12');
      expect(house.residentNames, isNot(contains(oldName)));
      expect(find.textContaining('0813-1111-2222'), findsOneWidget);
    });

    test('nama baru menggantikan nama lama di daftar penghuni rumah', () {
      final repo = _repoAs(
        (u) => u.houseIds.contains('house_A12'),
        mode: AppMode.warga,
      );
      final houseId = repo.currentUser.houseIds.first;
      final before = repo.houses.firstWhere((h) => h.id == houseId);
      repo.updateOwnProfile(fullName: before.residentNames.first);
      final res = repo.updateOwnProfile(fullName: 'Nama Baru Sekali');
      expect(res.isSuccess, isTrue);
      final after = repo.houses.firstWhere((h) => h.id == houseId);
      expect(after.residentNames.first, 'Nama Baru Sekali');
      expect(after.residentNames.length, before.residentNames.length);
      expect(repo.updateOwnProfile(fullName: 'ab').isFailure, isTrue);
    });

    test('validasi nomor WA mengikuti aturan server', () {
      expect(validateWhatsAppNumber('0812-3456-7890'), isNull);
      expect(validateWhatsAppNumber('+62 812 3456 7890'), isNull);
      expect(validateWhatsAppNumber('0215551234'), isNotNull);
      expect(validateWhatsAppNumber(''), isNotNull);
    });
  });
}
