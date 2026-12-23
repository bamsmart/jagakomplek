import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_finance_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_payment_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Audit uang (0130): tidak ada catatan kas yang dobel atau saldo yang meleset.
KomplekRepository _repo() {
  final repo = KomplekRepository.createPilotDemo(
    isDemoMode: false,
    clock: () => WibDateTime.wib(2026, 12, 8, 10),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.ketua),
    ),
    mode: AppMode.pengurus,
  );
  return repo;
}

const AppFailure<String> _offline = AppFailure<String>(
  AppException(code: 'NETWORK_OFFLINE', message: 'Putus'),
);

int _balance(KomplekRepository repo, String id) =>
    repo.bankAccounts.firstWhere((a) => a.id == id).balanceIdr;

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late List<Duration> delays;
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    delays = KomplekRepository.moneyRetryDelays;
    KomplekRepository.moneyRetryDelays = const <Duration>[
      Duration.zero,
      Duration.zero,
    ];
  });
  tearDown(() => KomplekRepository.moneyRetryDelays = delays);

  test('sinyal putus: dikirim ulang dengan nomor yang sama', () async {
    final repo = _repo();
    final acc = repo.bankAccounts.first.id;
    final before = _balance(repo, acc);
    final ops = <String>[];
    final errors = <AppException>[];
    repo.attachCloudSync(
      onCloudRecordOtherIncome: (_, _, _, _, opId) async {
        ops.add(opId);
        return ops.length == 1 ? _offline : const AppSuccess<String>('tx-1');
      },
      onCloudWriteFailure: errors.add,
    );
    repo.recordOtherIncome(
      bankAccountId: acc,
      category: 'Lainnya',
      amountIdr: 123000,
      description: 'Sewa tenda',
    );
    await _settle();
    expect(ops, hasLength(2));
    expect(ops.toSet(), hasLength(1));
    expect(errors, isEmpty);
    expect(_balance(repo, acc), before + 123000);
  });

  test('tetap putus: saldo dikembalikan, catat ulang memakai nomor yang sama, '
      'catatan baru yang disengaja memakai nomor baru', () async {
    final repo = _repo();
    final acc = repo.bankAccounts.first.id;
    final before = _balance(repo, acc);
    final ops = <String>[];
    final errors = <AppException>[];
    var online = false;
    repo.attachCloudSync(
      onCloudRecordExpense: (opId, _) async {
        ops.add(opId);
        return online ? AppSuccess<String>('tx-${ops.length}') : _offline;
      },
      onCloudWriteFailure: errors.add,
    );
    void record() => repo.recordExpense(
      bankAccountId: acc,
      category: 'Sampah',
      amountIdr: 77000,
      description: 'Angkut sampah',
      hasReceiptPhoto: true,
    );
    record();
    // Uang lain yang masuk selagi menunggu tidak boleh hilang saat dibatalkan.
    repo.recordOtherIncome(
      bankAccountId: acc,
      category: 'Lainnya',
      amountIdr: 10000,
      description: 'Uang lain',
    );
    await _settle();
    expect(errors.single.message, contains('belum pasti tersimpan'));
    expect(_balance(repo, acc), before + 10000);
    expect(repo.transactions.where((t) => t.amountIdr == 77000), isEmpty);

    online = true;
    record();
    await _settle();
    expect(ops.toSet(), hasLength(1));

    record();
    await _settle();
    expect(ops.toSet(), hasLength(2));
    expect(_balance(repo, acc), before + 10000 - 2 * 77000);
  });

  test('transfer yang ditolak mengembalikan kedua rekening', () async {
    final repo = _repo();
    final from = repo.bankAccounts[0].id;
    final to = repo.bankAccounts[1].id;
    final b0 = _balance(repo, from);
    final b1 = _balance(repo, to);
    repo.attachCloudSync(
      onCloudCreateAccountTransfer: (_, _, _, _, _) async =>
          const AppFailure<void>(AppException(code: 'X', message: 'Ditolak')),
    );
    repo.createAccountTransfer(
      fromAccountId: from,
      toAccountId: to,
      amountIdr: 50000,
      note: 'Setor',
    );
    expect(_balance(repo, from), b0 - 50000);
    await _settle();
    expect(_balance(repo, from), b0);
    expect(_balance(repo, to), b1);
  });

  test('catatan kembar dikenali per rekening, jenis, dan nominal', () {
    final repo = _repo();
    final acc = repo.bankAccounts.first.id;
    TransactionEntry? similar(TransactionType type, int amount) =>
        repo.findSimilarCashEntry(
          bankAccountId: acc,
          type: type,
          amountIdr: amount,
        );
    expect(similar(TransactionType.income, 321000), isNull);
    repo.recordOtherIncome(
      bankAccountId: acc,
      category: 'Lainnya',
      amountIdr: 321000,
      description: 'Sewa lapangan',
    );
    expect(
      similar(TransactionType.income, 321000)?.description,
      'Sewa lapangan',
    );
    expect(similar(TransactionType.expense, 321000), isNull);
    expect(similar(TransactionType.income, 321001), isNull);
  });

  testWidgets('pemasukan kembar minta konfirmasi sebelum dicatat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _repo();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: repo,
            builder: (_, _) => SingleChildScrollView(
              child: AdminFinanceReportsSection(repository: repo),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int count() => repo.transactions.where((t) => t.amountIdr == 654000).length;
    Future<void> fill() async {
      await tester.tap(find.text('Pemasukan lain'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.at(0), '654000');
      await tester.enterText(fields.at(1), 'Sewa balai');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
    }

    await fill();
    expect(count(), 1);
    await fill();
    expect(find.text('Catatan yang sama sudah ada'), findsOneWidget);
    expect(count(), 1);
    await tester.tap(find.text('Batal').last);
    await tester.pumpAndSettle();
    expect(count(), 1);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('confirm_dialog_ok')));
    await tester.pumpAndSettle();
    expect(count(), 2);
  });

  testWidgets(
    'iuran: kirim ulang setelah sinyal putus memakai nomor yang sama',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _repo();
      final house = repo.houses.firstWhere(
        (h) =>
            !repo.isCurrentUserHouse(h.id) &&
            repo.bills.any(
              (b) => b.houseId == h.id && b.status == BillStatus.unpaid,
            ),
      );
      final ops = <String>[];
      repo.attachCloudSync(
        onCloudRecordCommitteePayment:
            ({
              required houseId,
              required billingMonths,
              required method,
              bankAccountId,
              amountIdr,
              paidAtDate,
              proofUrl,
              proofSha256,
              proofDhash,
              bankReference,
              senderName,
              receiverLabel,
              notes,
              required clientOperationId,
            }) async {
              ops.add(clientOperationId);
              return AppFailure(
                AppException(
                  code: ops.length < 3 ? 'NETWORK_OFFLINE' : 'INVALID_AMOUNT',
                  message: 'Gagal',
                ),
              );
            },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showRecordCommitteePaymentSheet(
                  context: ctx,
                  repository: repo,
                  initialHouse: house,
                  allowHouseSelection: false,
                  allowSaveAndNext: false,
                ),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      final ref = find.byKey(
        const ValueKey<String>('committee_payment_bank_ref_field'),
      );
      await tester.enterText(ref, 'REF12345');
      await tester.pumpAndSettle();
      final submit = find.byKey(
        const ValueKey<String>('cash_payment_confirm_btn'),
      );
      for (var i = 0; i < 4; i++) {
        await tester.tap(submit);
        await tester.pumpAndSettle();
      }
      expect(ops, hasLength(4));
      expect(ops.take(3).toSet(), hasLength(1));
      // Ditolak server: isian berikutnya adalah kiriman baru.
      expect(ops[3], isNot(ops[2]));
    },
  );
}
