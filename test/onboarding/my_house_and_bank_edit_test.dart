// Rumah pengurus tercatat dan bisa diubah dari profil, rekening bisa diedit.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

KomplekRepository _complex({String? block, String? number}) =>
    KomplekRepository.createNewComplex(
      complexName: 'Griya Utsmani',
      founderName: 'Pak Bambang',
      founderBlock: block,
      founderNumber: number,
      clock: () => WibDateTime.wib(2026, 12, 11, 7),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('ketua tanpa rumah bisa mengisi lalu mengubah rumahnya', () {
    final repo = _complex();
    expect(repo.ownHouse, isNull);
    final first = repo.setMyHouse(block: ' a ', number: '07', rented: false);
    expect(first.isSuccess, isTrue, reason: first.errorOrNull?.message);
    expect(repo.ownHouse?.displayLabel, 'A-7');
    expect(repo.currentUser.houseIds, <String>[repo.ownHouse!.id]);
    final id = repo.ownHouse!.id;
    final second = repo.setMyHouse(block: 'B', number: '2', rented: true);
    expect(second.isSuccess, isTrue, reason: second.errorOrNull?.message);
    expect(repo.ownHouse!.id, id, reason: 'rumah yang sama, bukan rumah baru');
    expect(repo.ownHouse!.displayLabel, 'B-2');
    expect(repo.ownHouse!.status, HouseStatus.rented);
    expect(
      repo.setMyHouse(block: '', number: '1', rented: false).errorOrNull?.code,
      'INVALID_ADDRESS',
    );
  });

  test('rekening yang tersimpan bisa diubah', () {
    final repo = _complex(block: 'A', number: '1');
    final acc = repo
        .addBankAccount(
          bankName: 'BCA',
          accountNumber: '1234567890',
          holderName: 'Pak Bambang',
        )
        .valueOrNull!;
    final res = repo.updateBankAccount(
      bankAccountId: acc.id,
      bankName: 'BNI',
      accountNumber: '9876.5432.10',
      holderName: 'Bambang S',
    );
    expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    final saved = repo.bankAccounts.firstWhere((a) => a.id == acc.id);
    expect(saved.bankName, 'BNI');
    expect(saved.accountNumberMasked, '9876543210');
    expect(saved.holderName, 'Bambang S');
    expect(
      repo
          .updateBankAccount(
            bankAccountId: acc.id,
            bankName: 'BNI',
            accountNumber: '12',
            holderName: 'Bambang S',
          )
          .errorOrNull
          ?.code,
      'INVALID_ACCOUNT',
    );
  });

  testWidgets('sheet rekening: ubah rekening lama lalu tertutup', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _complex(block: 'A', number: '1');
    final acc = repo
        .addBankAccount(
          bankName: 'BCA',
          accountNumber: '1234567890',
          holderName: 'Pak Bambang',
        )
        .valueOrNull!;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBankAccountSheet(context, repo),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey<String>('account_edit_${acc.id}')));
    await tester.pumpAndSettle();
    expect(find.text('1234.5678.90'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey<String>('account_number_field')),
      '1234567899',
    );
    await tester.tap(find.byKey(const ValueKey<String>('account_save_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('account_save_btn')),
      findsNothing,
    );
    expect(
      repo.bankAccounts.where((a) => a.isActive && !a.isCashRegister).length,
      1,
    );
    expect(
      repo.bankAccounts.firstWhere((a) => a.id == acc.id).accountNumberMasked,
      '1234567899',
    );
  });

  testWidgets('profil pengurus: isi rumah saya dari kartu Rumah saya', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _complex();
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    nav.go(AppRoute.wargaProfil);
    await tester.pumpAndSettle();
    expect(find.text('Rumah Anda belum tercatat'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('my_house_edit_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('my_house_block_field')),
      'a',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('my_house_number_field')),
      '12',
    );
    await tester.tap(find.byKey(const ValueKey<String>('my_house_save_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('my_house_save_btn')),
      findsNothing,
    );
    expect(repo.ownHouse?.displayLabel, 'A-12');
    expect(find.text('Rumah A-12'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('my_profile_edit_btn')),
      findsOneWidget,
    );
  });

  test('fungsi server yang belum terpasang memberi pesan jelas', () {
    final e = SupabaseErrorMapper.map(
      Exception(
        'PostgrestException(message: Could not find the function '
        'public.set_my_house(p_block, p_number, p_status) in the schema '
        'cache, code: PGRST202)',
      ),
    );
    expect(e.code, 'SERVER_NOT_UPDATED');
    expect(e.message, startsWith('Fitur ini belum aktif di server.'));
  });

  test('setiap RPC yang dipanggil aplikasi ada di migrasi', () {
    final migrations = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .map((f) => f.readAsStringSync().toLowerCase())
        .join('\n');
    final called = <String>{};
    final rpc = RegExp(r"""callRpc\(\s*'([a-z0-9_]+)'""");
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in rpc.allMatches(f.readAsStringSync())) {
        called.add(m.group(1)!);
      }
    }
    expect(called, isNotEmpty);
    final missing = called
        .where(
          (name) => !RegExp(
            'function\\s+(public\\.)?$name\\s*\\(',
          ).hasMatch(migrations),
        )
        .toList();
    expect(missing, isEmpty, reason: 'RPC tanpa migrasi: $missing');
  });

  test('tabel yang didengar aplikasi terdaftar di Realtime', () {
    final migrations = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .map((f) => f.readAsStringSync())
        .join('\n');
    for (final t in <String>[
      ...SupabaseDataGateway.liveDataTables,
      'attendance',
      'emergency_alerts',
      'payments',
    ]) {
      expect(migrations, contains("'$t'"), reason: '$t belum didaftarkan');
    }
  });
}
