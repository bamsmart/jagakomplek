// Jadwal satpam per minggu dan hari ini/besok, nama bank Indonesia, nomor
// rekening bertitik, sheet tertutup setelah simpan, dan ubah alamat rumah.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

KomplekRepository _newComplex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Asri',
  founderName: 'Ibu Ratna',
  founderBlock: 'b',
  founderNumber: '7',
  clock: () => WibDateTime.wib(2027, 1, 15, 9),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Nama bank Indonesia', () {
    test('variasi ketikan menjadi nama baku', () {
      expect(IndonesianBanks.canonicalName('bank bca'), 'BCA');
      expect(IndonesianBanks.canonicalName('Bank Central Asia'), 'BCA');
      expect(IndonesianBanks.canonicalName('PT Bank Rakyat Indonesia'), 'BRI');
      expect(IndonesianBanks.canonicalName('bank mandiri'), 'Mandiri');
      expect(IndonesianBanks.canonicalName('cimb'), 'CIMB Niaga');
      expect(IndonesianBanks.canonicalName('bsi'), startsWith('BSI'));
    });

    test('bank yang tidak ada di daftar tetap bisa diketik manual', () {
      expect(
        IndonesianBanks.canonicalName('  BPR Sejahtera  Makmur '),
        'BPR Sejahtera Makmur',
      );
    });

    test('saran muncul dari huruf awal', () {
      expect(IndonesianBanks.suggestionsFor('bn'), contains('BNI'));
      expect(IndonesianBanks.suggestionsFor('man'), contains('Mandiri'));
      expect(IndonesianBanks.suggestionsFor('').length, 8);
    });
  });

  group('Nomor rekening bertitik', () {
    test('tampil per 4 angka, yang tersimpan hanya angka', () {
      expect(BankAccountNumber.display('1234567890'), '1234.5678.90');
      expect(BankAccountNumber.display('****1234'), '****1234');
      expect(BankAccountNumber.digitsOf('1234.5678.90'), '1234567890');
    });

    test('formatter menambah titik saat mengetik dan membatasi 20 angka', () {
      const f = BankAccountNumberInputFormatter();
      final v = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '123456789',
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      expect(v.text, '1234.5678.9');
      expect(v.selection.baseOffset, v.text.length);
      final long = f.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(
          text: '1' * 25,
          selection: const TextSelection.collapsed(offset: 25),
        ),
      );
      expect(BankAccountNumber.digitsOf(long.text).length, 20);
    });
  });

  group('Ubah blok dan nomor rumah', () {
    test('alamat dirapikan, rumah yang sudah ada ditolak', () {
      final repo = _newComplex();
      final house = repo.houses.first;
      final res = repo.updateHouseAddress(
        houseId: house.id,
        block: ' c ',
        number: '012',
      );
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
      expect(res.valueOrNull!.displayLabel, 'C-12');
      expect(
        repo
            .updateHouseAddress(houseId: house.id, block: '', number: '1')
            .errorOrNull
            ?.code,
        'INVALID_ADDRESS',
      );
    });
  });

  testWidgets('sheet rekening tertutup setelah simpan berhasil', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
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
    await tester.enterText(
      find.byKey(const ValueKey<String>('account_bank_field')),
      'bank bni',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('account_number_field')),
      '9876543210',
    );
    expect(find.text('9876.5432.10'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('account_save_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('account_save_btn')),
      findsNothing,
    );
    expect(
      repo.bankAccounts.any(
        (a) => a.bankName == 'BNI' && a.accountNumberMasked.endsWith('3210'),
      ),
      isTrue,
    );
  });

  testWidgets('info komplek menampilkan jadwal hari ini dan besok', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final nav = AppNavigationController();
    addTearDown(nav.dispose);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    nav.push(AppRoute.wargaInfo);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('home_guard_schedule_card')),
      findsNothing,
    );
    repo.addGuardQuick(fullName: 'Pak Andi');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('home_guard_schedule_card')),
      findsOneWidget,
    );
    expect(find.text('Hari ini'), findsOneWidget);
    expect(find.text('Besok'), findsOneWidget);
    expect(find.textContaining('Pak Andi'), findsWidgets);
  });

  testWidgets('jadwal per minggu menyebut nama satpam tiap shift', (
    WidgetTester tester,
  ) async {
    final repo = _newComplex()..addGuardQuick(fullName: 'Pak Andi');
    final day = DateTime.utc(2027, 1, 16);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuardScheduleDays(
              repository: repo,
              firstDay: day,
              dayCount: 7,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Sabtu, 16 Jan'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('schedule_slot_2027-01-16_pagi')),
      findsOneWidget,
    );
    expect(find.text('Pak Andi'), findsWidgets);
  });
}
