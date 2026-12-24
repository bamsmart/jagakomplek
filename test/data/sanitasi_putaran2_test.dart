import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/excel_house_importer.dart';

typedef _Rows = List<Map<String, dynamic>>;

class _MemoryPhotoStore implements OfflinePhotoBlobStore {
  _MemoryPhotoStore(this.onWrite);

  final Future<String> Function(String id) onWrite;

  @override
  Future<String> writeBytes(String operationId, Uint8List bytes) =>
      onWrite(operationId);

  @override
  Future<Uint8List?> readBytes(String reference) async => null;

  @override
  Future<void> delete(String reference) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> clearExcept(Set<String> keepReferences) async {}

  @override
  void protectReferences(Set<String> Function() keepReferences) {}
}

/// Bug yang ditemukan pada putaran kedua pemeriksaan sebelum UAT.
void main() {
  KomplekRepository cloudRepo({
    _Rows complaints = const [],
    _Rows history = const [],
    _Rows registrations = const [],
    Map<String, dynamic> configurations = const <String, dynamic>{},
  }) => SupabaseSnapshotHydrator.buildRepository(
    profile: const RemoteSessionProfile(
      hasActiveComplex: true,
      complexId: 'cx',
      userId: 'u1',
      fullName: 'Bu Sari',
      committeeRoles: <String>['ketua'],
    ),
    snapshot: RemoteComplexSnapshot(
      complexId: 'cx',
      houses: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'h1',
          'complex_id': 'cx',
          'block': 'A',
          'number': '1',
          'status': 'occupied',
        },
      ],
      registrationRequests: registrations,
      bankAccounts: const <Map<String, dynamic>>[],
      feeComponents: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'fc',
          'complex_id': 'cx',
          'name': 'Iuran',
          'is_routine': true,
          'billable_statuses': <String>['occupied', 'rented'],
        },
      ],
      feeRates: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'fr',
          'component_id': 'fc',
          'amount_idr': 150000,
          'effective_month': '2026-01-01',
        },
      ],
      guards: const <Map<String, dynamic>>[],
      checkpoints: const <Map<String, dynamic>>[],
      announcements: const <Map<String, dynamic>>[],
      complaints: complaints,
      complaintHistory: history,
      configurations: configurations,
    ),
    clock: () => WibDateTime.wib(2026, 12, 20, 9),
  );

  group('Data dari server', () {
    test('pendaftaran yang dibatalkan tidak tampil sebagai menunggu', () {
      Map<String, dynamic> row(String id, String status) => <String, dynamic>{
        'id': id,
        'complex_id': 'cx',
        'house_id': 'h1',
        'full_name': 'Warga $id',
        'phone': '081200000000',
        'status': status,
        'created_at': '2026-12-01T00:00:00Z',
      };
      final repo = cloudRepo(
        registrations: <Map<String, dynamic>>[
          row('r1', 'pending'),
          row('r2', 'cancelled'),
        ],
      );
      expect(repo.registrationRequests.map((r) => r.id), <String>['r1']);
    });

    test('riwayat keluhan tetap urut walau diambil dari yang terbaru', () {
      Map<String, dynamic> step(String status, int day) => <String, dynamic>{
        'id': 'ch$day',
        'complaint_id': 'c1',
        'new_status': status,
        'changed_at': '2026-12-${day.toString().padLeft(2, '0')}T02:00:00Z',
      };
      final repo = cloudRepo(
        complaints: const <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'c1',
            'complex_id': 'cx',
            'house_id': 'h1',
            'category': 'keamanan',
            'description': 'Lampu jalan mati di depan rumah',
            'status': 'resolved',
            'created_at': '2026-12-01T00:00:00Z',
          },
        ],
        history: <Map<String, dynamic>>[
          step('resolved', 5),
          step('in_progress', 3),
        ],
      );
      final steps = repo.complaints.single.history
          .map((h) => h.status)
          .toList();
      expect(steps.last, ComplaintStatus.resolved);
      expect(
        steps.indexOf(ComplaintStatus.inProgress),
        lessThan(steps.indexOf(ComplaintStatus.resolved)),
      );
    });

    test('tagihan sementara tidak dibuat sebelum bulan mulai aplikasi', () {
      expect(cloudRepo().bills.map((b) => b.month.isoMonth).toSet(), <String>{
        '2026-12',
        '2027-01',
      });
      final later = cloudRepo(
        configurations: const <String, dynamic>{
          'app_start_month': '2027-01-01',
        },
      );
      expect(later.bills.map((b) => b.month.isoMonth).toSet(), <String>{
        '2027-01',
      });
    });
  });

  group('Pengaturan pengurus', () {
    KomplekRepository asCommittee({DateTime Function()? clock}) {
      final repo = KomplekRepository.createPilotDemo(clock: clock);
      return repo..switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.canManageCommitteeFeatures),
        mode: AppMode.pengurus,
      );
    }

    test('memendekkan masa iuran tidak menghapus iuran khusus', () {
      final repo = asCommittee(clock: () => WibDateTime.wib(2026, 12, 10, 9));
      const month = BillingMonth(2026, 12);
      expect(repo.setDuesPeriod(month.addMonths(11)).isSuccess, isTrue);
      final fee = repo
          .createAdHocFee(
            name: 'Perbaikan gerbang',
            monthlyAmountIdr: 50000,
            startMonth: month.addMonths(8),
            installmentMonths: 2,
            targetStatuses: const <HouseStatus>{},
          )
          .valueOrNull!;
      final before = repo.bills.where((b) => b.componentId == fee.id).length;
      expect(before, greaterThan(0));
      final res = repo.setDuesPeriod(month.addMonths(6));
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
      expect(repo.bills.where((b) => b.componentId == fee.id).length, before);
      expect(repo.duesIssuedUntil, month.addMonths(6));
    });

    test('rumah yang sudah digabung tidak bisa digabung lagi', () {
      final repo = asCommittee();
      final h = repo.houses.where((x) => !x.isMergedChild).take(3).toList();
      expect(
        repo.mergeHouses(childHouseId: h[0].id, targetHouseId: h[1].id),
        isA<AppSuccess<House>>(),
      );
      final again = repo.mergeHouses(
        childHouseId: h[2].id,
        targetHouseId: h[0].id,
      );
      expect(again.errorOrNull?.code, 'HOUSE_MERGED');
    });

    test('paket struk menghitung sisa tagihan yang sudah dibayar sebagian', () {
      final repo = asCommittee();
      int remainingOf(String houseId, BillingMonth m) => repo.bills
          .where(
            (b) =>
                b.houseId == houseId &&
                b.month == m &&
                b.status == BillStatus.unpaid,
          )
          .fold<int>(0, (s, b) => s + b.remainingIdr);
      List<BillingMonth> openMonths(String houseId) =>
          repo.bills
              .where(
                (b) => b.houseId == houseId && b.status == BillStatus.unpaid,
              )
              .map((b) => b.month)
              .toSet()
              .toList()
            ..sort();
      final house = repo.houses.firstWhere(
        (h) => !h.isMergedChild && openMonths(h.id).length >= 2,
      );
      final months = openMonths(house.id).take(2).toList();
      expect(
        repo
            .recordCashPaymentByCommittee(
              houseId: house.id,
              month: months.first,
              amountIdr: remainingOf(house.id, months.first) ~/ 4,
            )
            .isSuccess,
        isTrue,
      );
      // Pas untuk sisa bulan pertama ditambah satu komponen bulan kedua.
      final due =
          remainingOf(house.id, months.first) +
          repo.bills
              .firstWhere(
                (b) => b.houseId == house.id && b.month == months.last,
              )
              .remainingIdr;
      final res = repo.submitBatchPayment(
        house: house,
        bankAccountId: repo.bankAccounts.first.id,
        receipts: <ReceiptProofItem>[
          ReceiptProofItem(
            id: 'r1',
            imageBytes: Uint8List.fromList(<int>[1, 2, 3]),
            sha256: 'hash-sisa',
            userAmountIdr: due,
          ),
        ],
      );
      expect(res.valueOrNull?.months, months);
    });
  });

  group('Kiriman ke server', () {
    test(
      'alarm yang ditutup saat masih dikirim ikut ditutup di server',
      () async {
        final repo = KomplekRepository.createPilotDemo();
        final reply = Completer<AppResult<String>>();
        final closed = <String>[];
        repo.attachCloudSync(
          onCloudTriggerEmergency: (_) => reply.future,
          onCloudResolveEmergency: (id, status, note) async {
            closed.add('$id|$status|$note');
            return const AppSuccess<void>(null);
          },
        );
        repo.activeEmergencyAlert = null;
        repo.triggerEmergency();
        repo.resolveEmergencyIncident(
          category: EmergencyType.medis,
          notes: 'Sudah aman',
        );
        expect(closed, isEmpty);
        reply.complete(const AppSuccess<String>('srv-1'));
        await pumpEventQueue();
        expect(closed, <String>['srv-1|resolved|Sudah aman']);
        expect(repo.activeEmergencyAlert, isNull);
      },
    );

    test(
      'gagal simpan tetap dilaporkan walau data sudah dimuat ulang',
      () async {
        final repo = cloudRepo();
        final reply = Completer<AppResult<String>>();
        final reported = <String>[];
        repo.attachCloudSync(
          onCloudAddVehicle: (_, _, _, _) => reply.future,
          onCloudWriteFailure: (e) => reported.add(e.code),
        );
        expect(
          repo
              .addVehicle(
                plate: 'B 1234 ABC',
                vehicleType: 'motor',
                label: 'Beat',
              )
              .isSuccess,
          isTrue,
        );
        repo.applyRemoteHydration(cloudRepo());
        reply.complete(
          const AppFailure<String>(AppException(code: 'LIMIT', message: 'x')),
        );
        await pumpEventQueue();
        expect(reported, <String>['LIMIT']);
      },
    );

    ({KomplekRepository repo, PatrolRound round}) onPatrol() {
      var now = WibDateTime.wib(2026, 12, 7, 13);
      final repo = KomplekRepository.createPilotDemo(clock: () => now);
      final shift = repo.shiftAssignments.firstWhere(
        (a) =>
            a.isPublished &&
            !a.isWeeklyOffSlot &&
            a.guardId != null &&
            a.startWib.isAfter(WibDateTime.wib(2026, 12, 8)),
      );
      now = shift.startWib;
      repo.startGuardShift(
        guardId: shift.guardId!,
        enteredPin: '000000',
        selfieCaptured: true,
        skipLocalPinCheck: true,
      );
      return (repo: repo, round: repo.activeRoundFor(shift.guardId!)!);
    }

    void capture(KomplekRepository repo, PatrolRound round) {
      final cp = repo.checkpoints.first;
      final res = repo.capturePatrolPhoto(
        roundId: round.id,
        checkpoint: cp,
        guardId: round.guardId,
        imageBytes: Uint8List.fromList(List<int>.generate(64, (i) => i * 3)),
        latitude: cp.latitude,
        longitude: cp.longitude,
        gpsAccuracyMeters: 5,
        capturedAtWib: repo.nowWib,
      );
      expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
    }

    test(
      'dua pengiriman bersamaan sama-sama menunggu foto tersimpan',
      () async {
        final d = onPatrol();
        final saved = Completer<String>();
        var sent = 0;
        d.repo.attachCloudSync(
          offlinePhotoBlobStore: _MemoryPhotoStore((_) => saved.future),
          cloudOfflineFlusher: (OfflineSyncItem _) async {
            expect(saved.isCompleted, isTrue, reason: 'foto belum tersimpan');
            sent++;
            return const AppSuccess<void>(null);
          },
        );
        capture(d.repo, d.round);
        unawaited(d.repo.flushOfflineSync());
        await pumpEventQueue();
        expect(sent, 0);
        saved.complete('ok');
        await pumpEventQueue();
        expect(sent, 1);
      },
    );

    test('memori HP penuh tidak menghentikan antrean', () async {
      final d = onPatrol();
      var sent = 0;
      d.repo.attachCloudSync(
        offlinePhotoBlobStore: _MemoryPhotoStore(
          (_) async => throw const FileSystemException('penuh'),
        ),
        cloudOfflineFlusher: (_) async {
          sent++;
          return const AppSuccess<void>(null);
        },
      );
      capture(d.repo, d.round);
      await pumpEventQueue();
      expect(sent, 1);
    });
  });

  group('Impor Excel', () {
    Uint8List file(List<CellValue?> row) {
      final excel = Excel.createExcel();
      final sheet = excel['Rumah'];
      excel.delete('Sheet1');
      sheet.appendRow(<CellValue>[
        TextCellValue('Blok'),
        TextCellValue('Nomor'),
        TextCellValue('Gang'),
        TextCellValue('Bulan Menunggak'),
        TextCellValue('Nominal per Bulan'),
      ]);
      sheet.appendRow(row);
      return Uint8List.fromList(excel.save()!);
    }

    LegacyExcelPlan plan(Uint8List bytes) => LegacyExcelPlan.build(
      ExcelHouseImporter.parseExcelBytes(bytes),
      appStartMonth: const BillingMonth(2026, 12),
    );

    test('bulan yang diubah Excel menjadi tanggal tetap terbaca', () {
      final res = plan(
        file(<CellValue?>[
          TextCellValue('A'),
          TextCellValue('1'),
          TextCellValue('Melati'),
          const DateCellValue(year: 2026, month: 8, day: 1),
          TextCellValue('150000'),
        ]),
      );
      expect(res.issues, isEmpty);
      expect(
        res.entries.single.items.single.month,
        const BillingMonth(2026, 8),
      );
    });

    test('bulan yang tidak terbaca dilaporkan, tidak hilang diam-diam', () {
      final res = plan(
        file(<CellValue?>[
          TextCellValue('A'),
          TextCellValue('1'),
          TextCellValue('Melati'),
          TextCellValue('8'),
          TextCellValue('150000'),
        ]),
      );
      expect(res.issues.single.message, contains('"8"'));
    });

    test('nomor rumah yang berubah menjadi tanggal ditolak', () {
      final rows = ExcelHouseImporter.parseExcelBytes(
        file(<CellValue?>[
          TextCellValue('A'),
          const DateCellValue(year: 2026, month: 2, day: 1),
        ]),
      );
      expect(rows.single.isValid, isFalse);
      expect(rows.single.errorMessage, contains('Teks'));
    });
  });

  test('ketukan notifikasi di web dan Android membuka layar yang sama', () {
    final worker = File('web/firebase-messaging-sw.js').readAsStringSync();
    final body = worker.substring(
      worker.indexOf('switch (type) {'),
      worker.indexOf('default:'),
    );
    final web = <String, String>{};
    for (final m in RegExp(
      r"((?:case '\w+':\s*)+)return '([^']+)';",
    ).allMatches(body)) {
      for (final c in RegExp(r"case '(\w+)'").allMatches(m.group(1)!)) {
        web[c.group(1)!] = m.group(2)!;
      }
    }
    // Setiap jenis notifikasi yang dikenal aplikasi juga dikenal web.
    final source = File(
      'lib/data/services/push_notification_service.dart',
    ).readAsStringSync();
    final table = source.substring(
      source.indexOf('return switch (type) {'),
      source.indexOf('_ => null'),
    );
    final types = RegExp(
      r"'(\w+)'",
    ).allMatches(table).map((m) => m.group(1)!).toSet();
    expect(web.keys.toSet(), types);
    web.forEach((type, path) {
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{'type': type})?.path,
        path,
        reason: type,
      );
    });
  });
}
