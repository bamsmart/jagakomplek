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

  /// Generates a fair, non-backdated schedule starting on [effectiveStartDate]
  /// through [endDateInclusive], honoring the coordinator's chosen guard
  /// rotation order ([orderedGuards]: who starts first, who follows next) and
  /// balancing total shifts, per-shift-type (`pagi/siang/malam`) counts, and
  /// weekend counts across all active guards (`max - min <= 1`).
  AppResult<ScheduleGenerationReport> generateFairSchedule({
    required String complexId,
    required DateTime effectiveStartDate,
    required DateTime endDateInclusive,
    required DateTime todayWib,
    required List<GuardProfile> orderedGuards,
    required List<ShiftConfig> shiftConfigs,
    DateTime? minEndAfterWib,
  }) {
    final startDay = DateTime.utc(
      effectiveStartDate.year,
      effectiveStartDate.month,
      effectiveStartDate.day,
    );
    final today = DateTime.utc(todayWib.year, todayWib.month, todayWib.day);
    if (startDay.isBefore(today)) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'BACKDATE_NOT_ALLOWED',
          message: 'Tanggal mulai berlaku tidak boleh sebelum hari ini.',
        ),
      );
    }

    final seenGuardIds = <String>{};
    final activeGuards = <GuardProfile>[
      for (final g in orderedGuards)
        if (g.isActive && seenGuardIds.add(g.id)) g,
    ];
    if (activeGuards.isEmpty) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'NO_GUARDS',
          message: 'Tambah satpam dulu sebelum membuat jadwal.',
        ),
      );
    }
    if (shiftConfigs.isEmpty) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'NO_SHIFTS',
          message: 'Konfigurasi shift belum tersedia.',
        ),
      );
    }

    final endDay = DateTime.utc(
      endDateInclusive.year,
      endDateInclusive.month,
      endDateInclusive.day,
    );
    if (endDay.isBefore(startDay)) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'INVALID_RANGE',
          message:
              'Tanggal akhir jadwal harus sama atau setelah tanggal mulai.',
        ),
      );
    }

    final totalDays = endDay.difference(startDay).inDays + 1;
    final n = activeGuards.length;
    final totalCounts = <String, int>{for (final g in activeGuards) g.id: 0};
    final shiftTypeCounts = <String, Map<ShiftCode, int>>{
      for (final g in activeGuards)
        g.id: <ShiftCode, int>{for (final s in shiftConfigs) s.code: 0},
    };
    final nightCounts = <String, int>{for (final g in activeGuards) g.id: 0};
    final weekendCounts = <String, int>{for (final g in activeGuards) g.id: 0};

    final assignments = <ShiftAssignment>[];
    String? previousShiftGuardId;

    for (var dayIdx = 0; dayIdx < totalDays; dayIdx++) {
      final dateWib = startDay.add(Duration(days: dayIdx));
      final isWeekend =
          dateWib.weekday == DateTime.saturday ||
          dateWib.weekday == DateTime.sunday;

      for (var sIdx = 0; sIdx < shiftConfigs.length; sIdx++) {
        final shift = shiftConfigs[sIdx];
        final candidateAssignment = ShiftAssignment(
          id:
              'sched_${dateWib.year}_${dateWib.month.toString().padLeft(2, '0')}_'
              '${dateWib.day}_${shift.code.name}',
          complexId: complexId,
          shiftDateWib: dateWib,
          shiftConfig: shift,
          guardId: activeGuards.first.id,
        );

        if (minEndAfterWib != null &&
            !candidateAssignment.endWib.isAfter(minEndAfterWib)) {
          continue;
        }

        // Pick the fairest guard, honoring the chosen rotation order on ties
        // and avoiding immediate back-to-back shifts when >= 2 guards exist.
        final rotationOffset = (dayIdx + sIdx) % n;
        var pool = <int>[for (var i = 0; i < n; i++) (rotationOffset + i) % n];
        if (n >= 2 && previousShiftGuardId != null) {
          final nonConsecutive = pool
              .where((i) => activeGuards[i].id != previousShiftGuardId)
              .toList();
          if (nonConsecutive.isNotEmpty) {
            pool = nonConsecutive;
          }
        }

        pool.sort((a, b) {
          final ga = activeGuards[a].id;
          final gb = activeGuards[b].id;
          final totalCmp = (totalCounts[ga] ?? 0).compareTo(
            totalCounts[gb] ?? 0,
          );
          if (totalCmp != 0) return totalCmp;

          final typeCmp = (shiftTypeCounts[ga]?[shift.code] ?? 0).compareTo(
            shiftTypeCounts[gb]?[shift.code] ?? 0,
          );
          if (typeCmp != 0) return typeCmp;

          if (isWeekend) {
            final wkCmp = (weekendCounts[ga] ?? 0).compareTo(
              weekendCounts[gb] ?? 0,
            );
            if (wkCmp != 0) return wkCmp;
          }
          return 0; // preserve rotation order
        });

        final eligibleIdx = pool.cast<int?>().firstWhere(
          (i) => validateAssignmentLimits(
            guardId: activeGuards[i!].id,
            candidate: candidateAssignment.copyWith(
              guardId: activeGuards[i].id,
            ),
            existingAssignments: assignments,
          ).isSuccess,
          orElse: () => null,
        );
        if (eligibleIdx == null) {
          continue;
        }

        final chosen = activeGuards[eligibleIdx];
        previousShiftGuardId = chosen.id;

        totalCounts[chosen.id] = (totalCounts[chosen.id] ?? 0) + 1;
        shiftTypeCounts[chosen.id]![shift.code] =
            (shiftTypeCounts[chosen.id]![shift.code] ?? 0) + 1;
        if (shift.code == ShiftCode.malam) {
          nightCounts[chosen.id] = (nightCounts[chosen.id] ?? 0) + 1;
        }
        if (isWeekend) {
          weekendCounts[chosen.id] = (weekendCounts[chosen.id] ?? 0) + 1;
        }

        assignments.add(candidateAssignment.copyWith(guardId: chosen.id));
      }
    }

    int diffOf(Map<String, int> counts) {
      if (counts.isEmpty) return 0;
      final vals = counts.values.toList()..sort();
      return vals.last - vals.first;
    }

    final nightDiff = diffOf(nightCounts);
    final weekendDiff = diffOf(weekendCounts);

    return AppSuccess<ScheduleGenerationReport>(
      ScheduleGenerationReport(
        assignments: assignments,
        openSlotsForReserve: const <ShiftAssignment>[],
        nightShiftDiff: nightDiff,
        weekendShiftDiff: weekendDiff,
        requiresBalanceReview: nightDiff > 1 || weekendDiff > 1,
      ),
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
    ShiftAssignment? assignment,
    List<ShiftAssignment>? claimantAssignments,
  }) {
    if (offer.status != ShiftOfferStatus.open) {
      return const AppFailure(
        AppException(
          code: 'OFFER_ALREADY_TAKEN',
          message: 'Shift sudah diambil',
        ),
      );
    }
    if (assignment != null && assignment.guardId == guardId) {
      return const AppFailure(
        AppException(
          code: 'SELF_CLAIM_FORBIDDEN',
          message: 'Tidak bisa mengambil tawaran shift milik sendiri.',
        ),
      );
    }
    if (assignment != null && !assignment.endWib.isAfter(nowWib)) {
      return const AppFailure(
        AppException(
          code: 'OFFER_EXPIRED',
          message: 'Tawaran shift sudah lewat.',
        ),
      );
    }
    if (assignment != null && claimantAssignments != null) {
      final candidate = assignment.copyWith(guardId: guardId);
      final limitCheck = validateAssignmentLimits(
        guardId: guardId,
        candidate: candidate,
        existingAssignments: claimantAssignments,
      );
      if (limitCheck.isFailure) return AppFailure(limitCheck.errorOrNull!);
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
    final intervalHours = config.patrolIntervalHours.clamp(1, 24);
    var cursor = assignment.startWib;
    var roundNum = 1;

    while (cursor.isBefore(assignment.endWib)) {
      final nextEnd = cursor.add(Duration(hours: intervalHours));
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
      final selfieUrl = activeAttendance.selfieUrl?.trim();
      final hasSelfieUrl = selfieUrl != null && selfieUrl.isNotEmpty;
      final profilePhotoUrl = activeGuard.photoUrl?.trim();
      final hasProfilePhotoUrl =
          profilePhotoUrl != null && profilePhotoUrl.isNotEmpty;

      // Priority (T01): selfieBytes -> selfieUrl -> profilePhotoBytes -> profilePhotoUrl.
      Uint8List? activePhoto;
      String? activePhotoUrl;
      String? activePhotoBucket;
      String? activePhotoCaption;
      if (selfie != null) {
        activePhoto = selfie;
        activePhotoUrl = hasSelfieUrl ? selfieUrl : null;
        activePhotoBucket = hasSelfieUrl ? 'selfies' : null;
        activePhotoCaption =
            'Foto masuk shift ${WibDateTime.formatClock(activeAttendance.loginAtWib)}';
      } else if (hasSelfieUrl) {
        activePhotoUrl = selfieUrl;
        activePhotoBucket = 'selfies';
        activePhotoCaption =
            'Foto masuk shift ${WibDateTime.formatClock(activeAttendance.loginAtWib)}';
      } else if (activeGuard.photoBytes != null) {
        activePhoto = activeGuard.photoBytes;
        activePhotoUrl = hasProfilePhotoUrl ? profilePhotoUrl : null;
        activePhotoBucket = hasProfilePhotoUrl ? 'avatars' : null;
        activePhotoCaption = 'Foto profil';
      } else if (hasProfilePhotoUrl) {
        activePhotoUrl = profilePhotoUrl;
        activePhotoBucket = 'avatars';
        activePhotoCaption = 'Foto profil';
      }

      if (activeAttendance.isEmergencyWeb) {
        return GuardCurrentDisplayState(
          kind: GuardDisplayKind.webEmergencyMode,
          headline: 'Satpam bertugas sekarang',
          subtitle: shiftDesc,
          guardName: activeGuard.fullName,
          guardInitials: activeGuard.initials,
          guardPhotoBytes: activePhoto,
          guardPhotoUrl: activePhotoUrl,
          guardPhotoBucket: activePhotoBucket,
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
          guardPhotoBucket: activePhotoBucket,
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
        guardPhotoBucket: activePhotoBucket,
        guardPhotoCaption: activePhotoCaption,
        phoneToCall: activePhone,
        phoneLabel: 'Telepon ${activeGuard.fullName}',
        offlineUpdatedAtLabel: offlineUpdatedAtLabel,
      );
    }

    if (holdingPreviousGuard != null) {
      final holdingPhotoUrl = holdingPreviousGuard.photoUrl?.trim();
      final hasHoldingPhotoUrl =
          holdingPhotoUrl != null && holdingPhotoUrl.isNotEmpty;
      return GuardCurrentDisplayState(
        kind: GuardDisplayKind.previousGuardHolding,
        headline: 'Satpam bertugas sekarang',
        subtitle: 'Menunggu pengganti · tetap berjaga',
        guardName: holdingPreviousGuard.fullName,
        guardInitials: holdingPreviousGuard.initials,
        guardPhotoBytes: holdingPreviousGuard.photoBytes,
        guardPhotoUrl: hasHoldingPhotoUrl ? holdingPhotoUrl : null,
        guardPhotoBucket: hasHoldingPhotoUrl ? 'avatars' : null,
        guardPhotoCaption:
            holdingPreviousGuard.photoBytes != null || hasHoldingPhotoUrl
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
