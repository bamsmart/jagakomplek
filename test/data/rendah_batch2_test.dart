import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/pin_auth_service.dart';
import 'package:jaga_komplek/domain/engines/billing_engine.dart';
import 'package:jaga_komplek/domain/engines/finance_and_payroll_engine.dart';
import 'package:jaga_komplek/domain/engines/guard_analytics_engine.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

class _InMemoryPinPersistence implements PinAuthPersistence {
  String? stored;

  @override
  Future<String?> load() async => stored;

  @override
  Future<void> save(String jsonPayload) async {
    stored = jsonPayload;
  }
}

class _FakeBiometricService extends BiometricUnlockService {
  final Map<String, String> pins = <String, String>{};

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> hasSavedPin(String guardId) async => pins.containsKey(guardId);

  @override
  Future<void> savePin({required String guardId, required String pin}) async {
    pins[guardId] = pin;
  }

  @override
  Future<String?> unlockPin(String guardId) async => pins[guardId];

  @override
  Future<void> clear(String guardId) async {
    pins.remove(guardId);
  }

  @override
  Future<void> clearAll() async {
    pins.clear();
  }
}

class _InMemoryQueueStorage implements OfflineQueueStorage {
  OfflineQueueSnapshot snapshot = const OfflineQueueSnapshot(
    items: <OfflineSyncItem>[],
    receipts: <String>[],
  );

  @override
  Future<OfflineQueueSnapshot> load() async => snapshot;

  @override
  Future<void> save(OfflineQueueSnapshot next) async {
    snapshot = next;
  }
}

void main() {
  group('Rendah Batch 2', () {
    test(
      'R-02: BiometricUnlockService.clearAll removes all saved pins',
      () async {
        final bio = _FakeBiometricService();
        await bio.savePin(guardId: 'g-1', pin: '123456');
        await bio.savePin(guardId: 'g-2', pin: '654321');
        expect(await bio.hasSavedPin('g-1'), isTrue);
        await bio.clearAll();
        expect(await bio.hasSavedPin('g-1'), isFalse);
        expect(await bio.hasSavedPin('g-2'), isFalse);
      },
    );

    test('R-03: PinAuthService persists attempts, lockout, and salt', () async {
      final store = _InMemoryPinPersistence();
      final auth1 = PinAuthService(persistence: store);
      await auth1.restore();
      auth1.registerGuardPin(guardId: 'g-1', initialPin: '246810');

      for (var i = 0; i < 5; i++) {
        auth1.verifyPin(guardId: 'g-1', enteredPin: '000000');
      }
      expect(auth1.recordFor('g-1')?.isLocked, isTrue);

      await Future<void>.delayed(Duration.zero);

      final auth2 = PinAuthService(persistence: store);
      await auth2.restore();
      expect(auth2.recordFor('g-1')?.isLocked, isTrue);
      expect(auth2.recordFor('g-1')?.failedAttempts, 5);
      final res = auth2.verifyPin(guardId: 'g-1', enteredPin: '246810');
      expect(res.isFailure, isTrue);
      expect(
        PinAuthService.hashPin('g-1', '246810', salt: 'saltA'),
        isNot(PinAuthService.hashPin('g-1', '246810', salt: 'saltB')),
      );
    });

    test(
      'R-05: OfflineSyncQueue.restore sorts pending items FIFO by capture time',
      () async {
        final t1 = DateTime.utc(2026, 12, 1, 8);
        final t2 = DateTime.utc(2026, 12, 1, 9);
        final t3 = DateTime.utc(2026, 12, 1, 10);
        final storage = _InMemoryQueueStorage()
          ..snapshot = OfflineQueueSnapshot(
            items: <OfflineSyncItem>[
              OfflineSyncItem(
                clientOperationId: 'op-3',
                type: SyncOperationType.patrolPhoto,
                payload: const <String, Object?>{},
                clientCapturedAtWib: t3,
                deviceUptimeMs: 3000,
              ),
              OfflineSyncItem(
                clientOperationId: 'op-1',
                type: SyncOperationType.patrolPhoto,
                payload: const <String, Object?>{},
                clientCapturedAtWib: t1,
                deviceUptimeMs: 1000,
              ),
            ],
            receipts: const <String>[],
          );
        final queue = OfflineSyncQueue(storage: storage);
        queue.enqueue(
          OfflineSyncItem(
            clientOperationId: 'op-2',
            type: SyncOperationType.patrolPhoto,
            payload: const <String, Object?>{},
            clientCapturedAtWib: t2,
            deviceUptimeMs: 2000,
          ),
        );
        await queue.restore();
        expect(
          queue.pendingItems.map((e) => e.clientOperationId).toList(),
          <String>['op-1', 'op-2', 'op-3'],
        );
      },
    );

    test(
      'R-08: BillingEngine labels rejected same-house resubmission as revision',
      () {
        const engine = BillingEngine();
        final rejectedOld = PaymentSubmission(
          id: 'pay-1',
          complexId: 'c-1',
          houseId: 'h-1',
          houseLabel: 'A-1',
          submittedByUserId: 'u-1',
          submittedByName: 'Warga A-1',
          bankAccountId: 'b-1',
          months: const <BillingMonth>[BillingMonth(2026, 12)],
          baseAmountIdr: 150000,
          uniqueCodeIdr: 11,
          totalTransferIdr: 150011,
          submittedAtWib: DateTime.utc(2026, 12, 1, 10),
          status: PaymentStatus.rejected,
          proofSha256: 'abc',
          proofPerceptualSig: 'sig1',
        );
        final candidate = PaymentSubmission(
          id: 'pay-2',
          complexId: 'c-1',
          houseId: 'h-1',
          houseLabel: 'A-1',
          submittedByUserId: 'u-1',
          submittedByName: 'Warga A-1',
          bankAccountId: 'b-1',
          months: const <BillingMonth>[BillingMonth(2026, 12)],
          baseAmountIdr: 150000,
          uniqueCodeIdr: 12,
          totalTransferIdr: 150012,
          submittedAtWib: DateTime.utc(2026, 12, 1, 11),
          proofSha256: 'abc',
          proofPerceptualSig: 'sig1',
        );
        final result = engine.evaluateProofAndMutationMatch(
          candidate: candidate,
          historicalSubmissions: <PaymentSubmission>[rejectedOld],
          bankMutations: const <BankMutationEntry>[],
        );
        expect(
          result.reasons.any(
            (r) => r.contains('Revisi bukti dari rumah yang sama'),
          ),
          isTrue,
        );
      },
    );

    test(
      'R-11: GuardAnalyticsEngine counts hadir, telat, pengganti consistently',
      () {
        final rows = <GuardShiftAnalyticsRow>[
          GuardShiftAnalyticsRow(
            guardId: 'g-1',
            guardName: 'Pak Budi',
            guardType: 'tetap',
            shiftDate: DateTime(2026, 12),
            shiftCode: 'pagi',
            shiftLabel: 'Pagi',
            planned: true,
            attendedFraction: 1,
            isSubstitute: false,
            lateMinutes: 0,
            status: 'hadir',
            roundsExpected: 1,
            roundsValid: 1,
            roundsMissed: 0,
            checkpointPhotosExpected: 1,
            checkpointPhotosDone: 1,
            tasksAssigned: 0,
            tasksDone: 0,
          ),
          GuardShiftAnalyticsRow(
            guardId: 'g-1',
            guardName: 'Pak Budi',
            guardType: 'tetap',
            shiftDate: DateTime(2026, 12, 2),
            shiftCode: 'pagi',
            shiftLabel: 'Pagi',
            planned: true,
            attendedFraction: 1,
            isSubstitute: false,
            lateMinutes: 15,
            status: 'telat',
            roundsExpected: 1,
            roundsValid: 1,
            roundsMissed: 0,
            checkpointPhotosExpected: 1,
            checkpointPhotosDone: 1,
            tasksAssigned: 0,
            tasksDone: 0,
          ),
          GuardShiftAnalyticsRow(
            guardId: 'g-1',
            guardName: 'Pak Budi',
            guardType: 'tetap',
            shiftDate: DateTime(2026, 12, 3),
            shiftCode: 'pagi',
            shiftLabel: 'Pagi',
            planned: false,
            attendedFraction: 1,
            isSubstitute: true,
            lateMinutes: 0,
            status: 'pengganti',
            roundsExpected: 1,
            roundsValid: 1,
            roundsMissed: 0,
            checkpointPhotosExpected: 1,
            checkpointPhotosDone: 1,
            tasksAssigned: 0,
            tasksDone: 0,
          ),
        ];
        final monthly = GuardAnalyticsEngine.aggregateGuardSummaries(rows);
        final daily = GuardAnalyticsEngine.aggregateDailyPoints(rows, 2026, 12);
        final dailyPresentTotal = daily.fold<int>(
          0,
          (int sum, DailyAnalyticsPoint p) => sum + p.countPresent,
        );
        expect(monthly.first.countPresent, 3);
        expect(dailyPresentTotal, 3);
      },
    );

    test(
      'R-13: THR calculation accounts for join day and avoids over-collection',
      () {
        const engine = FinanceAndPayrollEngine();
        final guard = GuardProfile(
          id: 'g-1',
          complexId: 'c-1',
          userId: 'u-g1',
          fullName: 'Pak Budi',
          initials: 'PB',
          phone: '0812',
          guardType: GuardType.permanent,
          phoneMode: GuardPhoneMode.postShared,
          baseSalaryIdr: 2400000,
          reserveShiftRateIdr: 100000,
          joinDateWib: DateTime(2026, 1, 25),
        );
        // Join 25 Jan, Lebaran 20 Mar -> 1 full month (not 2)
        final thr = engine.calculateThrAllocation(
          guards: <GuardProfile>[guard],
          eligibleHouseCount: 3,
          lebaranDateWib: DateTime(2026, 3, 20),
        );
        expect(thr.totalThrIdr, 200000);
        expect(
          thr.perHouseMonthlyInstallmentIdr * thr.installmentMonths,
          lessThanOrEqualTo(thr.perHouseTotalIdr),
        );
      },
    );

    test(
      'R-14: AppRouteGuard restricts persiapan and payroll routes by role',
      () {
        const auditor = UserAccount(
          id: 'u-aud',
          complexId: 'c-1',
          fullName: 'Auditor',
          phone: '0812',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[
            CommitteePosition.pemeriksaKas,
          ],
        );
        const sekretaris = UserAccount(
          id: 'u-sek',
          complexId: 'c-1',
          fullName: 'Sekretaris',
          phone: '0812',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.sekretaris],
        );
        const bendahara = UserAccount(
          id: 'u-ben',
          complexId: 'c-1',
          fullName: 'Bendahara',
          phone: '0812',
          primaryRole: AppRole.warga,
          committeePositions: <CommitteePosition>[CommitteePosition.bendahara],
        );

        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusPersiapan,
            user: auditor,
            isDemoMode: false,
          ),
          isFalse,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusPersiapan,
            user: sekretaris,
            isDemoMode: false,
          ),
          isTrue,
        );
        expect(
          AppRouteGuard.canAccess(
            AppRoute.pengurusPersiapan,
            user: bendahara,
            isDemoMode: false,
          ),
          isTrue,
        );
        expect(
          AppRouteGuard.canAccessPayroll(auditor, isDemoMode: false),
          isFalse,
        );
        expect(
          AppRouteGuard.canAccessPayroll(sekretaris, isDemoMode: false),
          isTrue,
        );
        expect(
          AppRouteGuard.canAccessPayroll(bendahara, isDemoMode: false),
          isTrue,
        );
      },
    );
  });
}
