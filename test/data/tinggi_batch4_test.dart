import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/excel_house_importer.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeFirebaseMessaging extends Fake implements FirebaseMessaging {
  bool unregisteredCalled = false;

  @override
  Future<void> unregister() async {
    unregisteredCalled = true;
  }
}

class _FakeRpcGateway extends Fake implements SupabaseRpcGateway {
  bool failDelete = true;
  final List<String> deletedTokens = <String>[];

  @override
  Future<AppResult<void>> deletePushToken(String token) async {
    if (failDelete) {
      return const AppFailure<void>(
        AppException(code: 'NETWORK_OFFLINE', message: 'offline'),
      );
    }
    deletedTokens.add(token);
    return const AppSuccess<void>(null);
  }
}

void main() {
  group('T-18: Cash advance limit & approval guards', () {
    test('validateCashAdvanceRequest blocks second pending advance', () {
      const engine = FinanceAndPayrollEngine();
      final guard = GuardProfile(
        id: 'g-1',
        complexId: 'cx-1',
        userId: 'u-g1',
        fullName: 'Pak Slamet',
        initials: 'PS',
        phone: '081234567890',
        guardType: GuardType.permanent,
        phoneMode: GuardPhoneMode.postShared,
        baseSalaryIdr: 2000000,
        reserveShiftRateIdr: 100000,
        joinDateWib: DateTime(2026),
      );
      const pendingAdv = CashAdvance(
        id: 'adv-1',
        guardId: 'g-1',
        amountIdr: 500000,
        remainingIdr: 500000,
        reason: 'Keperluan keluarga',
        isActive: false,
      );

      final res = engine.validateCashAdvanceRequest(
        guard: guard,
        requestedAmountIdr: 500000,
        existingAdvances: const <CashAdvance>[pendingAdv],
      );
      expect(res.isFailure, isTrue);
      expect(res.errorOrNull?.code, 'ACTIVE_CASH_ADVANCE_EXISTS');
    });

    test('approveCashAdvance requires bendahara/ketua (canVerifyPayments)', () {
      final repo = KomplekRepository.createPilotDemo();
      final guard = repo.guards.first;
      final reqRes = repo.requestCashAdvance(
        guardId: guard.id,
        amountIdr: 100000,
        reason: 'Darurat',
      );
      expect(reqRes.isSuccess, isTrue);
      final advId = reqRes.valueOrNull!.id;

      // Switch to non-executive committee member (Pemeriksa Kas)
      final nonVerifier = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.isNotEmpty && !u.canVerifyPayments,
      );
      repo.switchDemoAccount(nonVerifier, mode: AppMode.pengurus);
      final denied = repo.approveCashAdvance(advId);
      expect(denied.isFailure, isTrue);
      expect(denied.errorOrNull?.code, anyOf('FORBIDDEN', 'AUDITOR_READ_ONLY'));

      // Switch to bendahara -> approval succeeds
      final bendahara = repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.bendahara),
      );
      repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
      final approved = repo.approveCashAdvance(advId);
      expect(approved.isSuccess, isTrue);
      expect(approved.valueOrNull?.isActive, isTrue);
    });
  });

  group('T-20: Excel house importer & structured repo import', () {
    test(
      'parseExcelBytes handles title rows, numeric 12.0, merged blocks, commas, and Kosong status',
      () {
        final excel = Excel.createExcel();
        final sheet = excel['Rumah'];
        excel.setDefaultSheet('Rumah');
        // Row 0: title banner (not header!)
        sheet.appendRow(<CellValue>[TextCellValue('Daftar Rumah Blok Z')]);
        // Row 1: header
        sheet.appendRow(<CellValue>[
          TextCellValue('Blok'),
          TextCellValue('Nomor'),
          TextCellValue('Gang'),
          TextCellValue('Status'),
        ]);
        // Row 2: numeric 12.0 + gang with comma + Kosong
        sheet.appendRow(<CellValue>[
          TextCellValue('Z'),
          const DoubleCellValue(12.0),
          TextCellValue('Gang Melati, RT 03'),
          TextCellValue('Kosong'),
        ]);
        // Row 3: merged block (empty cell) + Kontrak
        sheet.appendRow(<CellValue>[
          TextCellValue(''),
          const IntCellValue(14),
          TextCellValue('Gang Melati, RT 03'),
          TextCellValue('Kontrak'),
        ]);
        if (excel.tables.containsKey('Sheet1')) {
          excel.delete('Sheet1');
        }
        final bytes = Uint8List.fromList(excel.save()!);

        final rows = ExcelHouseImporter.parseExcelBytes(bytes);
        expect(rows.length, 2);

        expect(rows[0].block, 'Z');
        expect(rows[0].number, '12');
        expect(rows[0].gang, 'Gang Melati, RT 03');
        expect(rows[0].parsedStatus, HouseStatus.vacant);

        expect(rows[1].block, 'Z');
        expect(rows[1].number, '14');
        expect(rows[1].parsedStatus, HouseStatus.rented);

        final repo = KomplekRepository.createPilotDemo();
        final bendahara = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(bendahara, mode: AppMode.pengurus);
        final importRes = repo.importStructuredHouses(
          rows
              .map(
                (r) => (
                  block: r.block,
                  number: r.number,
                  gang: r.gang,
                  status: r.parsedStatus,
                ),
              )
              .toList(),
        );
        expect(importRes.isSuccess, isTrue);
        expect(importRes.valueOrNull, 2);

        final h12 = repo.findHouseByAddress('Z', '12');
        expect(h12, isNotNull);
        expect(h12!.status, HouseStatus.vacant);
        expect(h12.gang, 'Gang Melati, RT 03');

        final h14 = repo.findHouseByAddress('Z', '14');
        expect(h14, isNotNull);
        expect(h14!.status, HouseStatus.rented);
      },
    );
  });

  group('T-10: Push token pending-delete retry', () {
    test(
      'unregisterCurrentToken persists failed token delete and flushes on next online call',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final rpc = _FakeRpcGateway();
        final messaging = _FakeFirebaseMessaging();
        final push = PushNotificationService(
          rpcGateway: rpc,
          messaging: messaging,
        );

        await push.unregisterCurrentToken(explicitToken: 'fcm-tok-1');
        expect(messaging.unregisteredCalled, isTrue);
        expect(rpc.deletedTokens, isEmpty);

        // Next session comes online -> flushPendingTokenDeletions deletes it
        rpc.failDelete = false;
        await push.flushPendingTokenDeletions();
        expect(rpc.deletedTokens, <String>['fcm-tok-1']);

        // Calling flush again does not double-delete
        rpc.deletedTokens.clear();
        await push.flushPendingTokenDeletions();
        expect(rpc.deletedTokens, isEmpty);
      },
    );
  });
}
