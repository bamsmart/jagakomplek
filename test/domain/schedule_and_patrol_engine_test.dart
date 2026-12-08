import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/engines/schedule_and_patrol_engine.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';

void main() {
  const engine = ScheduleAndPatrolEngine();
  const config = ComplexConfig(complexId: 'complex_1', complexName: 'Melati');

  const shiftConfigs = <ShiftConfig>[
    ShiftConfig(code: ShiftCode.pagi, label: 'Pagi', startHour: 6, endHour: 14),
    ShiftConfig(
      code: ShiftCode.siang,
      label: 'Siang',
      startHour: 14,
      endHour: 22,
    ),
    ShiftConfig(
      code: ShiftCode.malam,
      label: 'Malam',
      startHour: 22,
      endHour: 6,
    ),
  ];

  final guards = <GuardProfile>[
    GuardProfile(
      id: 'g1',
      complexId: 'complex_1',
      userId: 'u1',
      fullName: 'Pak Joko',
      initials: 'JK',
      phone: '0811',
      guardType: GuardType.permanent,
      phoneMode: GuardPhoneMode.postShared,
      baseSalaryIdr: 2600000,
      reserveShiftRateIdr: 100000,
      joinDateWib: WibDateTime.wib(2025, 1, 1),
    ),
    GuardProfile(
      id: 'g2',
      complexId: 'complex_1',
      userId: 'u2',
      fullName: 'Pak Darto',
      initials: 'DS',
      phone: '0812',
      guardType: GuardType.permanent,
      phoneMode: GuardPhoneMode.postShared,
      baseSalaryIdr: 2600000,
      reserveShiftRateIdr: 100000,
      joinDateWib: WibDateTime.wib(2025, 1, 1),
    ),
    GuardProfile(
      id: 'g3',
      complexId: 'complex_1',
      userId: 'u3',
      fullName: 'Pak Slamet',
      initials: 'SL',
      phone: '0813',
      guardType: GuardType.permanent,
      phoneMode: GuardPhoneMode.postShared,
      baseSalaryIdr: 2600000,
      reserveShiftRateIdr: 100000,
      joinDateWib: WibDateTime.wib(2025, 1, 1),
    ),
  ];

  group('ScheduleAndPatrolEngine (Tasks 4.28 & 4.29)', () {
    test(
      'monthly rotation produces balanced shifts & blocks publishing with open slots',
      () {
        final report = engine.generateMonthlySchedule(
          complexId: 'complex_1',
          month: const BillingMonth(2026, 12),
          permanentGuards: guards,
          shiftConfigs: shiftConfigs,
        );

        expect(report.assignments.length, 31 * 3);
        expect(report.openSlotsForReserve, isNotEmpty);
        expect(report.nightShiftDiff, lessThanOrEqualTo(2));
        expect(report.weekendShiftDiff, lessThanOrEqualTo(2));

        final publishBlocked = engine.validateBeforePublish(
          assignments: report.assignments,
          coordinatorApprovedEmptySlotIds: const <String>{},
        );
        expect(publishBlocked.isFailure, isTrue);
        expect(publishBlocked.errorOrNull!.code, 'EMPTY_SLOTS_UNAPPROVED');
      },
    );

    test(
      'enforces max 2 consecutive shifts (16h) + mandatory 8h rest afterward',
      () {
        final day = WibDateTime.wib(2026, 12, 7);
        final sPagi = ShiftAssignment(
          id: 's1',
          complexId: 'complex_1',
          shiftDateWib: day,
          shiftConfig: shiftConfigs[0],
          guardId: 'g1',
        );
        final sSiang = ShiftAssignment(
          id: 's2',
          complexId: 'complex_1',
          shiftDateWib: day,
          shiftConfig: shiftConfigs[1],
          guardId: 'g1',
        );
        final sMalam = ShiftAssignment(
          id: 's3',
          complexId: 'complex_1',
          shiftDateWib: day,
          shiftConfig: shiftConfigs[2],
          guardId: 'g1',
        );

        // 3rd consecutive shift = 24h -> rejected
        final thirdRes = engine.validateAssignmentLimits(
          guardId: 'g1',
          candidate: sMalam,
          existingAssignments: <ShiftAssignment>[sPagi, sSiang],
        );
        expect(thirdRes.isFailure, isTrue);
        expect(thirdRes.errorOrNull!.code, 'MAX_CONSECUTIVE_SHIFTS');

        // 8h rest after 2 consecutive shifts -> allowed
        final nextDaySiang = ShiftAssignment(
          id: 's4',
          complexId: 'complex_1',
          shiftDateWib: WibDateTime.wib(2026, 12, 8),
          shiftConfig: shiftConfigs[1],
          guardId: 'g1',
        );
        final restedRes = engine.validateAssignmentLimits(
          guardId: 'g1',
          candidate: nextDaySiang,
          existingAssignments: <ShiftAssignment>[sPagi, sSiang],
        );
        expect(restedRes.isSuccess, isTrue);
      },
    );

    test('night shift crossing midnight & Dec 31 belongs to December', () {
      final ownerMonth = engine.resolveShiftOwnerMonth(
        wibWallTime: WibDateTime.wib(2027, 1, 1, 2, 30),
        nightShiftStartHour: 22,
        nightShiftEndHour: 6,
      );
      expect(ownerMonth, const BillingMonth(2026, 12));
    });

    test(
      'mid-shift sick handover splits at 0.5 & extends active patrol window +30m',
      () {
        final assign = ShiftAssignment(
          id: 's_siang',
          complexId: 'complex_1',
          shiftDateWib: WibDateTime.wib(2026, 12, 7),
          shiftConfig: shiftConfigs[1], // 14.00-22.00
          guardId: 'g2',
        );
        final split = engine.splitMidShiftHandover(
          assignment: assign,
          handoverWib: WibDateTime.wib(2026, 12, 7, 17, 50),
        );
        expect(split.outgoingFraction, 0.5);
        expect(split.incomingFraction, 0.5);

        final windows = engine.generatePatrolWindows(
          assignment: assign,
          config: config,
          handoverOccurredAtWib: WibDateTime.wib(2026, 12, 7, 17),
        );
        // Round 1 ends 17.00, +15m tolerance = 17.15, handover at 17.00 extends to 17.30
        expect(
          windows.first.toleranceEndWib,
          WibDateTime.wib(2026, 12, 7, 17, 30),
        );
        expect(
          engine.isWithinPatrolWindow(
            window: windows.first,
            capturedAtWib: WibDateTime.wib(2026, 12, 7, 17, 25),
          ),
          isTrue,
        );
      },
    );

    test(
      'atomic offer claim, cancellation >2h vs <=2h, and atomic cross-swap',
      () {
        final assignA = ShiftAssignment(
          id: 'a1',
          complexId: 'complex_1',
          shiftDateWib: WibDateTime.wib(2026, 12, 8),
          shiftConfig: shiftConfigs[0], // 06.00
          guardId: 'g1',
        );
        final assignB = ShiftAssignment(
          id: 'b1',
          complexId: 'complex_1',
          shiftDateWib: WibDateTime.wib(2026, 12, 9),
          shiftConfig: shiftConfigs[1],
          guardId: 'g2',
        );

        final openOffer = ShiftOffer(
          id: 'off_1',
          assignmentId: assignA.id,
          shiftDateWib: assignA.shiftDateWib,
          shiftConfig: assignA.shiftConfig,
          reason: 'Izin',
          status: ShiftOfferStatus.open,
        );

        final firstClaim = engine.claimShiftOfferAtomic(
          offer: openOffer,
          guardId: 'g_reserve_1',
          nowWib: WibDateTime.wib(2026, 12, 7, 15),
        );
        expect(firstClaim.isSuccess, isTrue);

        final secondClaim = engine.claimShiftOfferAtomic(
          offer: firstClaim.valueOrNull!,
          guardId: 'g_reserve_2',
          nowWib: WibDateTime.wib(2026, 12, 7, 15, 1),
        );
        expect(secondClaim.isFailure, isTrue);
        expect(secondClaim.errorOrNull!.message, 'Shift sudah diambil');

        final earlyCancel = engine.evaluateOfferCancellation(
          assignment: assignA,
          cancelledAtWib: WibDateTime.wib(2026, 12, 8, 2), // 4h before
        );
        expect(earlyCancel.reopenOffer, isTrue);
        expect(earlyCancel.isSuddenCancellation, isFalse);

        final suddenCancel = engine.evaluateOfferCancellation(
          assignment: assignA,
          cancelledAtWib: WibDateTime.wib(2026, 12, 8, 5), // 1h before
        );
        expect(suddenCancel.reopenOffer, isFalse);
        expect(suddenCancel.isSuddenCancellation, isTrue);

        final swapRes = engine.executeAtomicCrossSwap(
          assignmentA: assignA,
          assignmentB: assignB,
          expectedGuardAId: 'g1',
          expectedGuardBId: 'g2',
          allAssignments: <ShiftAssignment>[assignA, assignB],
        );
        expect(swapRes.isSuccess, isTrue);
        expect(swapRes.valueOrNull!.a.guardId, 'g2');
        expect(swapRes.valueOrNull!.b.guardId, 'g1');
      },
    );

    test(
      'patrol photo anti-cheat: rejects <5s & duplicate, flags outside GPS, mock & clock tamper',
      () {
        const cp = Checkpoint(
          id: 'cp_melati',
          complexId: 'complex_1',
          name: 'Gang Melati',
          latitude: -6.2088,
          longitude: 106.8456,
        );

        final bytes1 = Uint8List.fromList(
          utf8.encode('unique_patrol_photo_alpha_1'),
        );
        final bytes2 = Uint8List.fromList(
          List<int>.generate(64, (i) => (i * 19 + 7) % 256),
        );

        final first = PatrolPhotoCapture(
          clientOperationId: 'op1',
          roundId: 'r1',
          checkpointId: cp.id,
          guardId: 'g2',
          photoSha256: ImageHasher.sha256Hex(bytes1),
          photoPerceptualSig: ImageHasher.perceptualSignatureHex(bytes1),
          latitude: cp.latitude,
          longitude: cp.longitude,
          gpsAccuracyMeters: 8,
          isMockLocation: false,
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 7, 15),
          deviceUptimeMs: 500000,
        );

        // Duplicate image -> rejected
        final dupAttempt = engine.validatePatrolPhoto(
          candidate: first,
          checkpoint: cp,
          existingPhotosInRound: <PatrolPhotoCapture>[first],
          config: config,
        );
        expect(dupAttempt.accepted, isFalse);

        // Different photo < 5s gap -> rejected
        final fastAttempt = PatrolPhotoCapture(
          clientOperationId: 'op2',
          roundId: 'r1',
          checkpointId: cp.id,
          guardId: 'g2',
          photoSha256: ImageHasher.sha256Hex(bytes2),
          photoPerceptualSig: ImageHasher.perceptualSignatureHex(bytes2),
          latitude: cp.latitude,
          longitude: cp.longitude,
          gpsAccuracyMeters: 8,
          isMockLocation: false,
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 7, 15, 0, 2),
        );
        final fastRes = engine.validatePatrolPhoto(
          candidate: fastAttempt,
          checkpoint: cp,
          existingPhotosInRound: <PatrolPhotoCapture>[first],
          config: config,
        );
        expect(fastRes.accepted, isFalse);

        // Outside GPS radius, mock GPS, and offline reboot uptime drop -> accepted with flags
        final tampered = PatrolPhotoCapture(
          clientOperationId: 'op3',
          roundId: 'r1',
          checkpointId: cp.id,
          guardId: 'g2',
          photoSha256: ImageHasher.sha256Hex(bytes2),
          photoPerceptualSig: ImageHasher.perceptualSignatureHex(bytes2),
          latitude: -6.2120, // > 300m away
          longitude: 106.8456,
          gpsAccuracyMeters: 80,
          isMockLocation: true,
          isOfflineQueued: true,
          deviceUptimeMs: 120000, // lower than previous 500000
          clientCapturedAtWib: WibDateTime.wib(2026, 12, 7, 15, 0, 15),
        );
        final flaggedRes = engine.validatePatrolPhoto(
          candidate: tampered,
          checkpoint: cp,
          existingPhotosInRound: <PatrolPhotoCapture>[first],
          config: config,
          previousOfflineUptimeMs: 500000,
        );
        expect(flaggedRes.accepted, isTrue);
        expect(flaggedRes.isFlagged, isTrue);
        expect(flaggedRes.flagReasons.length, 4);
      },
    );

    test(
      'resolves all 6 Warga "Satpam bertugas sekarang" states strictly from attendance',
      () {
        final assign = ShiftAssignment(
          id: 's1',
          complexId: 'complex_1',
          shiftDateWib: WibDateTime.wib(2026, 12, 7),
          shiftConfig: shiftConfigs[1],
          guardId: 'g2',
        );
        final loggedIn = ShiftAttendance(
          id: 'att1',
          assignmentId: assign.id,
          guardId: 'g2',
          loginAtWib: WibDateTime.wib(2026, 12, 7, 14),
          selfieCaptured: true,
        );

        final s1 = engine.resolveCurrentGuardCard(
          currentAssignment: assign,
          activeAttendance: loggedIn,
          activeGuard: guards[1],
          holdingPreviousGuard: null,
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s1.kind, GuardDisplayKind.scheduledLoggedIn);
        expect(s1.phoneToCall, '0811-pos');

        final s2 = engine.resolveCurrentGuardCard(
          currentAssignment: assign,
          activeAttendance: ShiftAttendance(
            id: 'att2',
            assignmentId: assign.id,
            guardId: 'g3',
            loginAtWib: WibDateTime.wib(2026, 12, 7, 14, 2),
            selfieCaptured: true,
            isSubstitute: true,
          ),
          activeGuard: guards[2],
          holdingPreviousGuard: null,
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s2.kind, GuardDisplayKind.substituteLoggedIn);
        expect(s2.badgeText, 'Pengganti');

        final s3 = engine.resolveCurrentGuardCard(
          currentAssignment: assign,
          activeAttendance: ShiftAttendance(
            id: 'att3',
            assignmentId: assign.id,
            guardId: 'g2',
            loginAtWib: WibDateTime.wib(2026, 12, 7, 14, 2),
            selfieCaptured: true,
            isEmergencyWeb: true,
          ),
          activeGuard: guards[1],
          holdingPreviousGuard: null,
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s3.kind, GuardDisplayKind.webEmergencyMode);
        expect(s3.badgeText, 'Mode darurat');

        final s4 = engine.resolveCurrentGuardCard(
          currentAssignment: assign,
          activeAttendance: null,
          activeGuard: null,
          holdingPreviousGuard: guards[0],
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s4.kind, GuardDisplayKind.previousGuardHolding);

        final s5 = engine.resolveCurrentGuardCard(
          currentAssignment: assign,
          activeAttendance: null,
          activeGuard: null,
          holdingPreviousGuard: null,
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s5.kind, GuardDisplayKind.gracePeriodTransition);
        expect(s5.phoneToCall, '0803');

        final s6 = engine.resolveCurrentGuardCard(
          currentAssignment: null,
          activeAttendance: null,
          activeGuard: null,
          holdingPreviousGuard: null,
          coordinatorPhone: '0803',
          postPhone: '0811-pos',
          emergencyNumber: '112',
        );
        expect(s6.kind, GuardDisplayKind.noGuardAssigned);
        expect(s6.emergencyNumber, '112');
      },
    );
  });
}
