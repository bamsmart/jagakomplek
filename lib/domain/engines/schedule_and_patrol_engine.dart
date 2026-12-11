import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/config/complex_config.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/geo_math.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';

@immutable
class ScheduleGenerationReport {
  const ScheduleGenerationReport({
    required this.assignments,
    required this.openSlotsForReserve,
    required this.nightShiftDiff,
    required this.weekendShiftDiff,
    required this.requiresBalanceReview,
  });

  final List<ShiftAssignment> assignments;
  final List<ShiftAssignment> openSlotsForReserve;
  final int nightShiftDiff;
  final int weekendShiftDiff;
  final bool requiresBalanceReview;
}

@immutable
class MidShiftHandoverSplit {
  const MidShiftHandoverSplit({
    required this.outgoingFraction,
    required this.incomingFraction,
  });

  final double outgoingFraction;
  final double incomingFraction;
}

@immutable
class OfferCancellationOutcome {
  const OfferCancellationOutcome({
    required this.reopenOffer,
    required this.isSuddenCancellation,
    required this.notifyCoordinator,
  });

  final bool reopenOffer;
  final bool isSuddenCancellation;
  final bool notifyCoordinator;
}

@immutable
class PhotoValidationResult {
  const PhotoValidationResult({
    required this.accepted,
    required this.isFlagged,
    required this.flagReasons,
    this.rejectionMessage,
  });

  final bool accepted;
  final bool isFlagged;
  final List<String> flagReasons;
  final String? rejectionMessage;
}

/// Pure business engine for guard schedules, atomic swaps/offers, night shifts,
/// patrol windows, GPS/hash anti-cheat, offline clock checks, and Warga display
/// state resolution (Tasks 4.1–4.29).
final class ScheduleAndPatrolEngine {
  const ScheduleAndPatrolEngine();

  /// Generates a balanced monthly schedule for 3 permanent guards with weekly
  /// rotation (`pagi -> siang -> malam`), rotating weekly day-off slots offered to
  /// reserve guards, and checks night/weekend shift fairness (`diff <= 2`).
  ScheduleGenerationReport generateMonthlySchedule({
    required String complexId,
    required BillingMonth month,
    required List<GuardProfile> permanentGuards,
    required List<ShiftConfig> shiftConfigs,
  }) {
    final activePermanent = permanentGuards
        .where((g) => g.guardType == GuardType.permanent && g.isActive)
        .toList();
    final daysInMonth = DateTime.utc(month.year, month.month + 1, 0).day;
    final assignments = <ShiftAssignment>[];
    final openSlots = <ShiftAssignment>[];

    final nightCounts = <String, int>{for (final g in activePermanent) g.id: 0};
    final weekendCounts = <String, int>{
      for (final g in activePermanent) g.id: 0,
    };

    for (var day = 1; day <= daysInMonth; day++) {
      final dateWib = DateTime.utc(month.year, month.month, day);
      final weekIndex = (day - 1) ~/ 7;
      final weekday = dateWib.weekday; // 1=Mon..7=Sun
      final isWeekend =
          weekday == DateTime.saturday || weekday == DateTime.sunday;

      for (var sIdx = 0; sIdx < shiftConfigs.length; sIdx++) {
        final shift = shiftConfigs[sIdx];
        String? assignedGuardId;
        var isOffSlot = false;

        if (activePermanent.length >= 3) {
          // Weekly rotation for weeks 1-3 (`pagi -> siang -> malam`), then balanced
          // daily rotation from day 22 onward so night/weekend shifts remain fair (`diff <= 2`).
          final guardIndex = day <= 21
              ? (sIdx + weekIndex) % activePermanent.length
              : (sIdx + day + 1) % activePermanent.length;
          final candidate = activePermanent[guardIndex];

          // Rotating weekly off day: each guard gets 1 rotating weekday off per week
          final offWeekday = ((guardIndex + weekIndex) % 7) + 1;
          if (weekday == offWeekday) {
            isOffSlot = true;
            assignedGuardId = null;
          } else {
            assignedGuardId = candidate.id;
            if (shift.code == ShiftCode.malam) {
              nightCounts[candidate.id] = (nightCounts[candidate.id] ?? 0) + 1;
            }
            if (isWeekend) {
              weekendCounts[candidate.id] =
                  (weekendCounts[candidate.id] ?? 0) + 1;
            }
          }
        }

        final assignment = ShiftAssignment(
          id: 'sched_${month.isoMonth}_${day}_${shift.code.name}',
          complexId: complexId,
          shiftDateWib: dateWib,
          shiftConfig: shift,
          guardId: assignedGuardId,
          isWeeklyOffSlot: isOffSlot,
          isPublished: false,
        );

        assignments.add(assignment);
        if (isOffSlot || assignedGuardId == null) {
          openSlots.add(assignment);
        }
      }
    }

    int diffOf(Map<String, int> counts) {
      if (counts.isEmpty) return 0;
      final vals = counts.values.toList();
      vals.sort();
      return vals.last - vals.first;
    }

    final nightDiff = diffOf(nightCounts);
    final weekendDiff = diffOf(weekendCounts);

    return ScheduleGenerationReport(
      assignments: assignments,
      openSlotsForReserve: openSlots,
      nightShiftDiff: nightDiff,
      weekendShiftDiff: weekendDiff,
      requiresBalanceReview: nightDiff > 2 || weekendDiff > 2,
    );
  }

  /// Validates max 2 consecutive shifts (16h) and mandatory 8h rest afterward.
  AppResult<void> validateAssignmentLimits({
    required String guardId,
    required ShiftAssignment candidate,
    required List<ShiftAssignment> existingAssignments,
  }) {
    final guardShifts =
        existingAssignments
            .where((a) => a.guardId == guardId && a.id != candidate.id)
            .toList()
          ..add(candidate)
          ..sort((a, b) => a.startWib.compareTo(b.startWib));

    var consecutiveHours = 0;
    DateTime? prevEnd;

    for (var i = 0; i < guardShifts.length; i++) {
      final current = guardShifts[i];
      if (prevEnd == null) {
        consecutiveHours = current.shiftConfig.durationHours;
      } else {
        final gapMinutes = current.startWib.difference(prevEnd).inMinutes;
        if (gapMinutes < 0) {
          return const AppFailure(
            AppException(
              code: 'OVERLAPPING_SHIFT',
              message: 'Satpam sudah terjadwal pada jam yang sama.',
            ),
          );
        }
        if (gapMinutes == 0) {
          consecutiveHours += current.shiftConfig.durationHours;
          if (consecutiveHours > 16) {
            return const AppFailure(
              AppException(
                code: 'MAX_CONSECUTIVE_SHIFTS',
                message:
                    'Satpam tidak boleh jaga lebih dari 2 shift beruntun (16 jam).',
              ),
            );
          }
        } else {
          if (consecutiveHours >= 16 && gapMinutes < 8 * 60) {
            return const AppFailure(
              AppException(
                code: 'MIN_REST_VIOLATION',
                message:
                    'Setelah 2 shift beruntun (16 jam), wajib istirahat minimal 8 jam.',
              ),
            );
          }
          consecutiveHours = current.shiftConfig.durationHours;
        }
      }
      prevEnd = current.endWib;
    }

    return const AppSuccess<void>(null);
  }

  /// Prevents publishing a monthly schedule while unapproved empty slots remain.
  AppResult<void> validateBeforePublish({
    required List<ShiftAssignment> assignments,
    required Set<String> coordinatorApprovedEmptySlotIds,
  }) {
    final unapprovedEmpty = assignments.where(
      (a) =>
          a.guardId == null && !coordinatorApprovedEmptySlotIds.contains(a.id),
    );
    if (unapprovedEmpty.isNotEmpty) {
      return AppFailure(
        AppException(
          code: 'EMPTY_SLOTS_UNAPPROVED',
          message:
              'Ada ${unapprovedEmpty.length} slot kosong yang belum diisi atau disetujui koordinator.',
        ),
      );
    }
    return const AppSuccess<void>(null);
  }

  /// Resolves the calendar month a shift belongs to (Dec 31 night shift -> December,
  /// even at `2027-01-01 03.00 WIB`).
  BillingMonth resolveShiftOwnerMonth({
    required DateTime wibWallTime,
    required int nightShiftStartHour,
    required int nightShiftEndHour,
  }) {
    final ownerDate = WibDateTime.resolveShiftOwnerDate(
      wibWallTime: wibWallTime,
      nightShiftStartHour: nightShiftStartHour,
      nightShiftEndHour: nightShiftEndHour,
    );
    return BillingMonth(ownerDate.year, ownerDate.month);
  }

  /// Splits shift proportionally when a guard falls sick mid-shift, rounded to `0.5`.
  MidShiftHandoverSplit splitMidShiftHandover({
    required ShiftAssignment assignment,
    required DateTime handoverWib,
  }) {
    final totalMinutes = assignment.endWib
        .difference(assignment.startWib)
        .inMinutes;
    final workedMinutes = handoverWib
        .difference(assignment.startWib)
        .inMinutes
        .clamp(0, totalMinutes);

    final rawOutgoing = totalMinutes == 0 ? 0.0 : workedMinutes / totalMinutes;
    final roundedOutgoing = ((rawOutgoing * 2).round() / 2).clamp(0.0, 1.0);
    final roundedIncoming = (1.0 - roundedOutgoing).clamp(0.0, 1.0);
    return MidShiftHandoverSplit(
      outgoingFraction: roundedOutgoing,
      incomingFraction: roundedIncoming,
    );
  }

  /// Atomic offer claim: first guard succeeds, concurrent second guard gets `"Shift sudah diambil"`.
  AppResult<ShiftOffer> claimShiftOfferAtomic({
    required ShiftOffer offer,
    required String guardId,
    required DateTime nowWib,
  }) {
    if (offer.status != ShiftOfferStatus.open) {
      return const AppFailure(
        AppException(
          code: 'OFFER_ALREADY_TAKEN',
          message: 'Shift sudah diambil',
        ),
      );
    }

    return AppSuccess(
      offer.copyWith(
        status: ShiftOfferStatus.claimed,
        claimedByGuardId: guardId,
        claimedAtWib: nowWib,
      ),
    );
  }

  /// Cancellation rule:
  /// - `> 2 hours` before shift start: re-offer slot automatically.
  /// - `<= 2 hours` before shift start: sudden cancellation flagged to coordinator.
  OfferCancellationOutcome evaluateOfferCancellation({
    required ShiftAssignment assignment,
    required DateTime cancelledAtWib,
  }) {
    final minutesBeforeStart = assignment.startWib
        .difference(cancelledAtWib)
        .inMinutes;
    if (minutesBeforeStart > 120) {
      return const OfferCancellationOutcome(
        reopenOffer: true,
        isSuddenCancellation: false,
        notifyCoordinator: false,
      );
    }
    return const OfferCancellationOutcome(
      reopenOffer: false,
      isSuddenCancellation: true,
      notifyCoordinator: true,
    );
  }

  /// Atomic cross-swap between two shifts: either both swap cleanly, or neither changes.
  AppResult<({ShiftAssignment a, ShiftAssignment b})> executeAtomicCrossSwap({
    required ShiftAssignment assignmentA,
    required ShiftAssignment assignmentB,
    required String expectedGuardAId,
    required String expectedGuardBId,
    required List<ShiftAssignment> allAssignments,
  }) {
    if (assignmentA.guardId != expectedGuardAId ||
        assignmentB.guardId != expectedGuardBId) {
      return const AppFailure(
        AppException(
          code: 'SWAP_STALE_STATE',
          message:
              'Jadwal salah satu satpam sudah berubah; tukar shift dibatalkan.',
        ),
      );
    }

    final swappedA = assignmentA.copyWith(guardId: expectedGuardBId);
    final swappedB = assignmentB.copyWith(guardId: expectedGuardAId);

    final listAfterSwap = allAssignments.map((item) {
      if (item.id == swappedA.id) return swappedA;
      if (item.id == swappedB.id) return swappedB;
      return item;
    }).toList();

    final checkB = validateAssignmentLimits(
      guardId: expectedGuardBId,
      candidate: swappedA,
      existingAssignments: listAfterSwap,
    );
    if (checkB.isFailure) {
      return AppFailure(checkB.errorOrNull!);
    }

    final checkA = validateAssignmentLimits(
      guardId: expectedGuardAId,
      candidate: swappedB,
      existingAssignments: listAfterSwap,
    );
    if (checkA.isFailure) {
      return AppFailure(checkA.errorOrNull!);
    }

    return AppSuccess((a: swappedA, b: swappedB));
  }

  /// Generates 3-hour patrol windows cut at shift end (e.g., 0–3h, 3–6h, 6–8h),
  /// adding `toleranceMinutes` (default 15m), plus `+30m` if a handover occurred
  /// during that window.
  List<PatrolWindow> generatePatrolWindows({
    required ShiftAssignment assignment,
    required ComplexConfig config,
    DateTime? handoverOccurredAtWib,
  }) {
    final windows = <PatrolWindow>[];
    var cursor = assignment.startWib;
    var roundNum = 1;

    while (cursor.isBefore(assignment.endWib)) {
      final nextEnd = cursor.add(Duration(hours: config.patrolIntervalHours));
      final windowEnd = nextEnd.isAfter(assignment.endWib)
          ? assignment.endWib
          : nextEnd;
      var toleranceEnd = windowEnd.add(
        Duration(minutes: config.patrolToleranceMinutes),
      );

      if (handoverOccurredAtWib != null &&
          !handoverOccurredAtWib.isBefore(cursor) &&
          !handoverOccurredAtWib.isAfter(toleranceEnd)) {
        final extended = handoverOccurredAtWib.add(const Duration(minutes: 30));
        if (extended.isAfter(toleranceEnd)) {
          toleranceEnd = extended;
        }
      }

      windows.add(
        PatrolWindow(
          roundNumber: roundNum,
          windowStartWib: cursor,
          windowEndWib: windowEnd,
          toleranceEndWib: toleranceEnd,
        ),
      );

      cursor = windowEnd;
      roundNum++;
    }

    return windows;
  }

  bool isWithinPatrolWindow({
    required PatrolWindow window,
    required DateTime capturedAtWib,
  }) {
    return !capturedAtWib.isBefore(window.windowStartWib) &&
        !capturedAtWib.isAfter(window.toleranceEndWib);
  }

  /// Validates a patrol photo capture:
  /// - Rejects duplicate / near-duplicate photos or `< 5s` interval at same checkpoint.
  /// - Flags GPS outside checkpoint radius, poor GPS accuracy (`> 50m`), mock location,
  ///   or monotonic uptime anomalies when offline.
  PhotoValidationResult validatePatrolPhoto({
    required PatrolPhotoCapture candidate,
    required Checkpoint checkpoint,
    required List<PatrolPhotoCapture> existingPhotosInRound,
    required ComplexConfig config,
    int? previousOfflineUptimeMs,
  }) {
    final sameCheckpointPhotos = existingPhotosInRound
        .where((p) => p.checkpointId == checkpoint.id)
        .toList();

    for (final existing in sameCheckpointPhotos) {
      final isDup = ImageHasher.isNearDuplicate(
        shaA: candidate.photoSha256,
        sigA: candidate.photoPerceptualSig,
        shaB: existing.photoSha256,
        sigB: existing.photoPerceptualSig,
      );
      if (isDup) {
        return const PhotoValidationResult(
          accepted: false,
          isFlagged: true,
          flagReasons: <String>['Foto identik atau terlalu mirip'],
          rejectionMessage:
              'Foto terlalu mirip dengan jepretan sebelumnya. Ambil dari sudut berbeda.',
        );
      }

      final gapSeconds = candidate.clientCapturedAtWib
          .difference(existing.clientCapturedAtWib)
          .inSeconds
          .abs();
      if (gapSeconds < config.patrolPhotoMinGapSeconds) {
        return PhotoValidationResult(
          accepted: false,
          isFlagged: false,
          flagReasons: const <String>[],
          rejectionMessage:
              'Tunggu jeda minimal ${config.patrolPhotoMinGapSeconds} detik antar foto.',
        );
      }
    }

    final flags = <String>[];

    final distance = GeoMath.distanceMeters(
      lat1: candidate.latitude,
      lon1: candidate.longitude,
      lat2: checkpoint.latitude,
      lon2: checkpoint.longitude,
    );
    if (distance > checkpoint.radiusMeters) {
      flags.add(
        'Lokasi GPS ${distance.round()} m di luar radius ${checkpoint.name} (${checkpoint.radiusMeters} m)',
      );
    }

    if (candidate.gpsAccuracyMeters > config.maxGpsAccuracyWarningMeters) {
      flags.add(
        'Akurasi GPS rendah (±${candidate.gpsAccuracyMeters.round()} m)',
      );
    }

    if (candidate.isMockLocation) {
      flags.add('Terdeteksi aplikasi lokasi palsu (mock GPS)');
    }

    if (candidate.isOfflineQueued &&
        previousOfflineUptimeMs != null &&
        candidate.deviceUptimeMs != null &&
        candidate.deviceUptimeMs! < previousOfflineUptimeMs) {
      flags.add('HP sempat dinyalakan ulang saat offline; perlu cek waktu');
    }

    return PhotoValidationResult(
      accepted: true,
      isFlagged: flags.isNotEmpty,
      flagReasons: flags,
    );
  }

  /// Resolves the Warga home `"Satpam bertugas sekarang"` card strictly from
  /// attendance records (never from planned schedules alone). Covers all 6 states.
  GuardCurrentDisplayState resolveCurrentGuardCard({
    required ShiftAssignment? currentAssignment,
    required ShiftAttendance? activeAttendance,
    required GuardProfile? activeGuard,
    required GuardProfile? holdingPreviousGuard,
    required String coordinatorPhone,
    required String postPhone,
    required String emergencyNumber,
    String? offlineUpdatedAtLabel,
  }) {
    if (activeAttendance != null && activeGuard != null) {
      final activePhone = activeGuard.phoneMode == GuardPhoneMode.postShared
          ? postPhone
          : activeGuard.phone;
      final shiftDesc = currentAssignment != null
          ? 'Shift ${currentAssignment.shiftConfig.label.toLowerCase()} · ${currentAssignment.shiftConfig.timeRangeLabel}'
          : 'Sedang bertugas';
      final selfie = activeAttendance.selfieBytes;
      final selfieUrl = activeAttendance.selfieUrl;
      final profilePhotoUrl = activeGuard.photoUrl;
      final activePhoto = selfie ?? activeGuard.photoBytes;
      final activePhotoUrl = selfie != null
          ? selfieUrl
          : (activeGuard.photoBytes != null ? null : (selfieUrl ?? profilePhotoUrl));
      final activePhotoCaption = (selfie != null || (selfieUrl != null && selfieUrl.isNotEmpty))
          ? 'Foto masuk shift ${WibDateTime.formatClock(activeAttendance.loginAtWib)}'
          : ((activeGuard.photoBytes != null || (profilePhotoUrl != null && profilePhotoUrl.isNotEmpty))
              ? 'Foto profil'
              : null);

      if (activeAttendance.isEmergencyWeb) {
        return GuardCurrentDisplayState(
          kind: GuardDisplayKind.webEmergencyMode,
          headline: 'Satpam bertugas sekarang',
          subtitle: shiftDesc,
          guardName: activeGuard.fullName,
          guardInitials: activeGuard.initials,
          guardPhotoBytes: activePhoto,
          guardPhotoUrl: activePhotoUrl,
          guardPhotoCaption: activePhotoCaption,
          badgeText: 'Mode darurat',
          phoneToCall: activePhone,
          phoneLabel: 'Telepon ${activeGuard.fullName}',
          offlineUpdatedAtLabel: offlineUpdatedAtLabel,
        );
      }

      if (activeAttendance.isSubstitute) {
        return GuardCurrentDisplayState(
          kind: GuardDisplayKind.substituteLoggedIn,
          headline: 'Satpam bertugas sekarang',
          subtitle: shiftDesc,
          guardName: activeGuard.fullName,
          guardInitials: activeGuard.initials,
          guardPhotoBytes: activePhoto,
          guardPhotoUrl: activePhotoUrl,
          guardPhotoCaption: activePhotoCaption,
          badgeText: 'Pengganti',
          phoneToCall: activePhone,
          phoneLabel: 'Telepon ${activeGuard.fullName}',
          offlineUpdatedAtLabel: offlineUpdatedAtLabel,
        );
      }

      return GuardCurrentDisplayState(
        kind: GuardDisplayKind.scheduledLoggedIn,
        headline: 'Satpam bertugas sekarang',
        subtitle: shiftDesc,
        guardName: activeGuard.fullName,
        guardInitials: activeGuard.initials,
        guardPhotoBytes: activePhoto,
        guardPhotoUrl: activePhotoUrl,
        guardPhotoCaption: activePhotoCaption,
        phoneToCall: activePhone,
        phoneLabel: 'Telepon ${activeGuard.fullName}',
        offlineUpdatedAtLabel: offlineUpdatedAtLabel,
      );
    }

    if (holdingPreviousGuard != null) {
      return GuardCurrentDisplayState(
        kind: GuardDisplayKind.previousGuardHolding,
        headline: 'Satpam bertugas sekarang',
        subtitle: 'Menunggu pengganti · tetap berjaga',
        guardName: holdingPreviousGuard.fullName,
        guardInitials: holdingPreviousGuard.initials,
        guardPhotoBytes: holdingPreviousGuard.photoBytes,
        guardPhotoUrl: holdingPreviousGuard.photoUrl,
        guardPhotoCaption: holdingPreviousGuard.photoBytes != null ||
                (holdingPreviousGuard.photoUrl != null &&
                    holdingPreviousGuard.photoUrl!.isNotEmpty)
            ? 'Foto profil'
            : null,
        phoneToCall: holdingPreviousGuard.phoneMode == GuardPhoneMode.postShared
            ? postPhone
            : holdingPreviousGuard.phone,
        phoneLabel: 'Telepon ${holdingPreviousGuard.fullName}',
        offlineUpdatedAtLabel: offlineUpdatedAtLabel,
      );
    }

    if (currentAssignment != null && currentAssignment.guardId != null) {
      return GuardCurrentDisplayState(
        kind: GuardDisplayKind.gracePeriodTransition,
        headline: 'Pergantian jaga sedang berlangsung',
        subtitle:
            'Shift ${currentAssignment.shiftConfig.label.toLowerCase()} (${currentAssignment.shiftConfig.timeRangeLabel}) · hubungi koordinator jika mendesak',
        phoneToCall: coordinatorPhone,
        phoneLabel: 'Telepon koordinator keamanan',
        offlineUpdatedAtLabel: offlineUpdatedAtLabel,
      );
    }

    return GuardCurrentDisplayState(
      kind: GuardDisplayKind.noGuardAssigned,
      headline: 'Belum ada satpam bertugas',
      subtitle: 'Hubungi koordinator keamanan atau nomor darurat',
      phoneToCall: coordinatorPhone,
      phoneLabel: 'Telepon koordinator',
      emergencyNumber: emergencyNumber,
      offlineUpdatedAtLabel: offlineUpdatedAtLabel,
    );
  }
}
