import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_photo_store.dart';
import 'package:jaga_komplek/data/services/offline_photo_store_stub.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Audit pra-rilis (0129): bukti, ronda, izin, kasbon, dan tutup buku.
class _Transport implements SupabaseRpcTransport {
  _Transport([this.responses = const <String, Map<String, dynamic>>{}]);

  final Map<String, Map<String, dynamic>> responses;
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((functionName, params));
    return responses[functionName] ?? <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

const String _complexId = '11111111-1111-1111-1111-111111111111';
const String _userId = '22222222-2222-2222-2222-222222222222';

KomplekRepository _cloudRepo({
  CommitteePosition position = CommitteePosition.ketua,
}) {
  final repo = KomplekRepository.createPilotDemo(
    isDemoMode: false,
    clock: () => WibDateTime.wib(2026, 12, 8, 10),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(position),
    ),
  );
  return repo;
}

Uint8List _photo(int seed) =>
    Uint8List.fromList(List<int>.generate(64, (i) => (i * seed) % 256));

const AppException _denied = AppException(code: 'X', message: 'Ditolak');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Struk lebih dari satu', () {
    test('semua foto ikut masuk antrean kirim', () async {
      final repo = _cloudRepo();
      final sent = <OfflineSyncItem>[];
      final store = InMemoryOfflinePhotoBlobStore();
      repo.attachCloudSync(
        offlinePhotoBlobStore: store,
        cloudOfflineFlusher: (item) async {
          sent.add(item);
          return const AppSuccess<void>(null);
        },
      );
      final house = repo.houses.firstWhere(
        (h) => repo.bills.any(
          (b) => b.houseId == h.id && b.status == BillStatus.unpaid,
        ),
      );
      final res = repo.submitBatchPayment(
        house: house,
        bankAccountId: repo.bankAccounts.first.id,
        receipts: <ReceiptProofItem>[
          for (var i = 1; i <= 3; i++)
            ReceiptProofItem(
              id: 'r$i',
              imageBytes: _photo(i),
              sha256: 'hash$i',
              userAmountIdr: 100000,
            ),
        ],
      );
      expect(res.isSuccess, isTrue);
      await repo.flushOfflineSync(forceOnline: false);

      final refs = OfflineSyncQueue.extraBlobRefsOf(sent.single);
      expect(refs, hasLength(2));
      expect(OfflineSyncQueue.blobRefsOf(sent.single), hasLength(3));
      expect(await store.readBytes(refs.first), _photo(2));
      expect(sent.single.payload['extraProofSha256'], <String>[
        'hash2',
        'hash3',
      ]);
    });

    test('struk tambahan diunggah lalu ditempel ke pembayaran', () async {
      final uploads = <String>[];
      final client = MockClient((request) async {
        if (request.url.path.startsWith('/storage/v1/object/')) {
          uploads.add(request.url.path.split('/object/').last);
          return http.Response(
            jsonEncode(<String, String>{'Key': 'k', 'Id': 'i'}),
            200,
            headers: <String, String>{'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('[]', 200, request: request);
      });
      final supabase = SupabaseClient(
        'https://contoh.supabase.co',
        'kunci-uji',
        httpClient: client,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(supabase.dispose);
      final transport = _Transport(<String, Map<String, dynamic>>{
        'submit_payment_idempotent': <String, dynamic>{
          'payment_id': 'pay-1',
          'status': 'pending',
        },
      });
      final store = InMemoryOfflinePhotoBlobStore();
      await store.writeBytes('op', _photo(1));
      await store.writeBytes('op_2', _photo(2));
      final gateway = SupabaseDataGateway(
        supabase,
        rpcGateway: SupabaseRpcGateway(transport),
        storageService: SupabaseStorageService(supabase),
        photoBlobStore: store,
      );
      final res = await gateway.flushOfflineItem(
        complexId: _complexId,
        item: OfflineSyncItem(
          clientOperationId: '33333333-3333-4333-8333-333333333333',
          type: SyncOperationType.paymentProof,
          payload: <String, dynamic>{
            'houseId': 'h',
            'submittedByUserId': _userId,
            'bankAccountId': 'b',
            'billingMonthsIso': <String>['2026-12-01'],
            'photoBlobRef': OfflinePhotoBlobStore.referenceForOperation('op'),
            OfflineSyncQueue.extraBlobRefsKey: <dynamic>[
              OfflinePhotoBlobStore.referenceForOperation('op_2'),
            ],
            'extraProofSha256': <dynamic>['hash2'],
          },
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 8, 9),
          deviceUptimeMs: 0,
        ),
      );
      expect(res.isSuccess, isTrue);
      expect(uploads, hasLength(2));
      expect(uploads.last, endsWith('_2.jpg'));
      final attach = transport.calls.last;
      expect(attach.$1, 'attach_payment_proofs');
      expect(attach.$2['p_payment_id'], 'pay-1');
      expect(
        ((attach.$2['p_items'] as List<dynamic>).single as Map)['sha256'],
        'hash2',
      );
      expect(
        await store.readBytes(
          OfflinePhotoBlobStore.referenceForOperation('op_2'),
        ),
        isNull,
      );
    });
  });

  group('Foto dari server', () {
    PatrolPhotoCapture photo(String? path) => PatrolPhotoCapture(
      clientOperationId: 'op',
      roundId: 'r',
      checkpointId: 'c',
      guardId: 'g',
      photoSha256: '',
      photoPerceptualSig: '',
      latitude: 0,
      longitude: 0,
      gpsAccuracyMeters: 5,
      isMockLocation: false,
      clientCapturedAtWib: WibDateTime.wib(2026, 12, 8, 9),
      filePath: path,
    );

    test('hanya jalur server yang diunduh dari storage', () {
      expect(photo('$_complexId/2026/12/a.jpg').storagePath, isNotNull);
      expect(photo('/data/user/0/cache/a.jpg').storagePath, isNull);
      expect(photo('blob:https://app/x').storagePath, isNull);
      expect(photo(null).storagePath, isNull);
    });

    test('foto saldo rekonsiliasi terbaca', () {
      final repo = _cloudRepo();
      final recs = SupabaseSnapshotHydrator.mapReconciliations(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'rec',
            'bank_account_id': repo.bankAccounts.first.id,
            'statement_balance_idr': 900,
            'app_balance_idr': 1000,
            'photo_url': '$_complexId/2026/12/s.jpg',
            'created_at': '2026-12-08T03:00:00Z',
          },
        ],
        accounts: repo.bankAccounts,
        userById: const <String, Map<String, dynamic>>{},
        nowWib: repo.nowWib,
      );
      expect(recs.single.hasPhysicalCashPhoto, isTrue);
      expect(recs.single.photoStoragePath, endsWith('s.jpg'));
      expect(recs.single.varianceIdr, -100);
    });
  });

  test('catatan warga untuk satpam terkirim dan terbaca pengurus', () async {
    final repo = KomplekRepository.createPilotDemo(
      isDemoMode: false,
      clock: () => WibDateTime.wib(2026, 12, 25, 10),
    );
    List<Map<String, dynamic>>? sent;
    repo.attachCloudSync(
      onCloudSubmitGuardRatings: (_, ratings) async {
        sent = ratings;
        return const AppSuccess<int>(1);
      },
    );
    final guard = repo.guards.first;
    expect(
      repo
          .submitGuardRatings(
            starsByGuardId: <String, int>{guard.id: 5},
            commentsByGuardId: <String, String>{guard.id: ' Ramah '},
          )
          .isSuccess,
      isTrue,
    );
    expect(sent!.single['comment'], 'Ramah');

    final mapped = SupabaseSnapshotHydrator.mapGuardRatings(
      <Map<String, dynamic>>[
        <String, dynamic>{
          'guard_id': guard.id,
          'house_id': 'h1',
          'period_month': '2026-12-01',
          'stars': 5,
          'comment': 'Ramah',
          'is_coordinator_rating': false,
          'created_at': '2026-12-25T03:00:00Z',
        },
      ],
      nowWib: repo.nowWib,
    );
    expect(mapped.summaries.single.citizenComments, <String>['Ramah']);
  });

  group('Kasbon', () {
    test('HP yang tidak tahu gaji menyerahkan batasnya ke server', () async {
      final repo = _cloudRepo();
      final guard = repo.guards.firstWhere((g) => g.baseSalaryIdr > 0);
      expect(
        repo.financeEngine
            .validateCashAdvanceRequest(
              guard: guard,
              requestedAmountIdr: guard.baseSalaryIdr,
              existingAdvances: const [],
              salaryKnown: false,
            )
            .isSuccess,
        isTrue,
      );
      expect(
        repo.financeEngine
            .validateCashAdvanceRequest(
              guard: guard,
              requestedAmountIdr: guard.baseSalaryIdr,
              existingAdvances: const [],
            )
            .errorOrNull
            ?.code,
        'CASH_ADVANCE_EXCEEDS_LIMIT',
      );
    });

    test('pengajuan memakai id server lalu bisa ditolak', () async {
      final repo = _cloudRepo();
      final rejected = <(String, String)>[];
      repo.attachCloudSync(
        onCloudRequestCashAdvance: (_, _, _) async =>
            const AppSuccess<String>('srv-1'),
        onCloudRejectCashAdvance: (id, reason) async {
          rejected.add((id, reason));
          return const AppSuccess<void>(null);
        },
      );
      final guard = repo.guards.firstWhere(
        (g) =>
            g.baseSalaryIdr > 0 &&
            !repo.cashAdvances.any((a) => a.guardId == g.id),
      );
      final req = repo.requestCashAdvance(
        guardId: guard.id,
        amountIdr: 100000,
        reason: 'Biaya sekolah',
      );
      expect(req.isSuccess, isTrue);
      await pumpEventQueue();
      expect(repo.cashAdvances.any((a) => a.id == 'srv-1'), isTrue);

      expect(repo.rejectCashAdvance('srv-1', ' ').isFailure, isTrue);
      expect(repo.rejectCashAdvance('srv-1', 'Kas kosong').isSuccess, isTrue);
      await pumpEventQueue();
      expect(rejected.single, ('srv-1', 'Kas kosong'));
      expect(repo.cashAdvances.any((a) => a.id == 'srv-1'), isFalse);
    });

    test('server gagal menolak: kasbon muncul lagi', () async {
      final repo = _cloudRepo();
      final errors = <AppException>[];
      repo.attachCloudSync(
        onCloudRejectCashAdvance: (_, _) async =>
            const AppFailure<void>(_denied),
        onCloudWriteFailure: errors.add,
      );
      final guard = repo.guards.firstWhere(
        (g) =>
            g.baseSalaryIdr > 0 &&
            !repo.cashAdvances.any((a) => a.guardId == g.id),
      );
      final adv = repo
          .requestCashAdvance(
            guardId: guard.id,
            amountIdr: 100000,
            reason: 'Biaya sekolah',
          )
          .valueOrNull!;
      repo.rejectCashAdvance(adv.id, 'Kas kosong');
      await pumpEventQueue();
      expect(repo.cashAdvances.any((a) => a.id == adv.id), isTrue);
      expect(errors, hasLength(1));
    });
  });

  group('Izin dan tukar shift', () {
    test('pengganti yang diusulkan belum dianggap mengambil shift', () async {
      final repo = _cloudRepo();
      String? sentReason;
      repo.attachCloudSync(
        onCloudRequestLeaveOrSwap: (_, _, _, reason) async {
          sentReason = reason;
          return const AppSuccess<String>('offer-srv');
        },
      );
      final guard = repo.guards.firstWhere(
        (g) => repo.nextShiftForLeave(g.id) != null,
      );
      final substitute = repo.guards.firstWhere((g) => g.id != guard.id);
      final slot = repo.nextShiftForLeave(guard.id)!;
      final offer = repo
          .requestLeaveOrSwap(
            guardId: guard.id,
            requestType: 'Sakit',
            reason: 'Demam tinggi',
            targetGuardId: substitute.id,
          )
          .valueOrNull!;
      expect(offer.status, ShiftOfferStatus.open);
      expect(offer.assignmentId, slot.id);
      await pumpEventQueue();
      expect(sentReason, contains(substitute.fullName));
      expect(sentReason, contains('Demam tinggi'));
      expect(repo.shiftOffers.any((o) => o.id == 'offer-srv'), isTrue);
      // Shift yang sudah diajukan tidak ditawarkan dua kali.
      expect(repo.nextShiftForLeave(guard.id)?.id, isNot(slot.id));
    });
  });

  group('Tutup buku', () {
    test('bulan berjalan ditolak, bulan lalu diterima', () {
      final repo = _cloudRepo();
      expect(
        repo
            .closeMonthlyBookAndPublish(month: const BillingMonth(2026, 12))
            .errorOrNull
            ?.code,
        'MONTH_NOT_ENDED',
      );
      final month = repo.lastClosedPayrollMonth;
      final totals = repo.monthCashTotals(month);
      final report = repo.closeMonthlyBookAndPublish(month: month).valueOrNull!;
      expect(report.totalIncomeIdr, totals.incomeIdr);
      expect(report.endingBalanceIdr, totals.endingBalanceIdr);
    });

    test('pengeluaran hari ini tidak mengubah saldo akhir bulan lalu', () {
      final repo = _cloudRepo();
      final month = repo.lastClosedPayrollMonth;
      final before = repo.monthCashTotals(month);
      final res = repo.recordExpense(
        bankAccountId: repo.bankAccounts.firstWhere((a) => a.isActive).id,
        category: 'Operasional',
        amountIdr: 50000,
        description: 'Beli lampu',
        hasReceiptPhoto: true,
      );
      expect(res.isSuccess, isTrue);
      expect(
        repo.monthCashTotals(month).endingBalanceIdr,
        before.endingBalanceIdr,
      );
      expect(
        repo.monthCashTotals(const BillingMonth(2026, 12)).expenseIdr,
        greaterThanOrEqualTo(50000),
      );
    });
  });

  group('Sinyal putus di tengah jalan', () {
    const offline = AppException(code: 'NETWORK_OFFLINE', message: 'Putus');

    test('foto kegiatan disimpan dan dikirim ulang dengan id sama', () async {
      final repo = _cloudRepo();
      String? opId;
      final reported = <AppException>[];
      repo.attachCloudSync(
        offlinePhotoBlobStore: InMemoryOfflinePhotoBlobStore(),
        cloudOfflineFlusher: (_) async => const AppSuccess<void>(null),
        onCloudWriteFailure: reported.add,
        onCloudSubmitExtraActivity: (id, _, _, _, _, _) async {
          opId = id;
          return const AppFailure<String>(offline);
        },
      );
      final guard = repo.guards.firstWhere(
        (g) => !repo.extraActivities.any((e) => e.guardId == g.id),
      );
      final res = repo.submitExtraActivity(
        guardId: guard.id,
        activityType: 'Bersihkan pos',
        notes: '',
        beforePhotoBytes: _photo(1),
        afterPhotoBytes: _photo(2),
      );
      await pumpEventQueue();
      final item = repo.syncQueue.pendingItems.singleWhere(
        (i) => i.type == SyncOperationType.extraActivity,
      );
      expect(item.clientOperationId, opId);
      expect(OfflineSyncQueue.blobRefsOf(item), hasLength(2));
      expect(
        repo.extraActivities.any((e) => e.id == res.valueOrNull!.id),
        isTrue,
      );
      expect(reported.single.message, contains('terkirim otomatis'));
    });

    test('laporan kegiatan memakai id server', () async {
      final repo = _cloudRepo();
      repo.attachCloudSync(
        onCloudSubmitExtraActivity: (_, _, _, _, _, _) async =>
            const AppSuccess<String>('act-srv'),
      );
      repo.submitExtraActivity(
        guardId: repo.guards
            .firstWhere(
              (g) => !repo.extraActivities.any((e) => e.guardId == g.id),
            )
            .id,
        activityType: 'Bersihkan pos',
        notes: '',
        beforePhotoBytes: _photo(1),
        afterPhotoBytes: _photo(2),
      );
      await pumpEventQueue();
      expect(repo.extraActivities.first.id, 'act-srv');
    });

    test('bukti penyelesaian keluhan tidak hilang', () async {
      final repo = _cloudRepo();
      repo.attachCloudSync(
        offlinePhotoBlobStore: InMemoryOfflinePhotoBlobStore(),
        cloudOfflineFlusher: (_) async => const AppSuccess<void>(null),
        onCloudResolveComplaint: (_, _, _) async =>
            const AppFailure<void>(offline),
      );
      final complaint = repo.complaints.firstWhere(
        (c) =>
            c.status == ComplaintStatus.received ||
            c.status == ComplaintStatus.inProgress,
      );
      repo.completeComplaintTask(
        complaintId: complaint.id,
        actorName: 'Satpam',
        resolutionNote: 'Beres',
        hasAfterPhoto: true,
        afterPhotoBytes: _photo(3),
      );
      await pumpEventQueue();
      expect(
        repo.syncQueue.pendingItems.any(
          (i) => i.type == SyncOperationType.complaintResolve,
        ),
        isTrue,
      );
      expect(
        repo.complaints.firstWhere((c) => c.id == complaint.id).status,
        ComplaintStatus.resolved,
      );
    });

    test(
      'alarm yang dibatalkan saat mengirim ditutup juga di server',
      () async {
        final repo = _cloudRepo();
        final answer = Completer<AppResult<String>>();
        final closed = <(String, String)>[];
        repo.attachCloudSync(
          onCloudTriggerEmergency: (_) => answer.future,
          onCloudResolveEmergency: (id, status, _) async {
            closed.add((id, status));
            return const AppSuccess<void>(null);
          },
        );
        repo.activeEmergencyAlert = null;
        repo.triggerEmergency();
        repo.cancelEmergencyFalseAlarm();
        expect(closed, isEmpty);
        answer.complete(const AppSuccess<String>('alarm-srv'));
        await pumpEventQueue();
        expect(closed.single, ('alarm-srv', 'false_alarm_cancelled'));
        expect(repo.activeEmergencyAlert, isNull);
      },
    );
  });

  test('ketukan notifikasi baru membuka layar yang tepat', () {
    final routes = <String, AppRoute>{
      'complaint_submitted': AppRoute.pengurusDashboard,
      'complaint_assigned': AppRoute.satpamTugasKeluhan,
      'complaint_resolved': AppRoute.wargaKeluhan,
      'payment_dispute': AppRoute.pengurusDashboard,
      'payment_dispute_decided': AppRoute.wargaRiwayatBayar,
      'patrol_dispute_decided': AppRoute.satpamRiwayatPatroli,
      'cash_advance_approved': AppRoute.satpamKasbon,
      'house_watch_issue': AppRoute.wargaTitipRumah,
    };
    final worker = File('web/firebase-messaging-sw.js').readAsStringSync();
    routes.forEach((type, route) {
      expect(
        PushRouteResolver.resolveRoute(<String, dynamic>{'type': type}),
        route,
      );
      expect(worker, contains("case '$type':"));
      expect(worker, contains("return '${route.path}';"));
    });
  });

  group('Pesan galat server', () {
    test('penjelasan server mengalahkan teks umum', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'INVALID_MONTH',
          code: 'P0001',
          hint: 'Gaji bulan depan belum bisa dicatat dibayar.',
        ),
      );
      expect(e.code, 'INVALID_MONTH');
      expect(e.message, 'Gaji bulan depan belum bisa dicatat dibayar.');
    });

    test('kode yang belum dikenal tetap jelas', () {
      final hint = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'LEAVE_EXISTS',
          code: 'P0001',
          hint: 'Shift ini sudah diajukan izin.',
        ),
      );
      expect(hint.message, 'Shift ini sudah diajukan izin.');
      final detail = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'EMPTY_NOTE: Catatan minimal 5 karakter.',
          code: 'P0001',
        ),
      );
      expect(detail.code, 'EMPTY_NOTE');
      expect(detail.message, 'Catatan minimal 5 karakter.');
    });

    test('galat internal server tidak dibocorkan', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(
          message: 'null value in column "x"',
          code: '23502',
          hint: 'detail tabel',
        ),
      );
      expect(e.code, 'SERVER_ERROR');
    });
  });
}
