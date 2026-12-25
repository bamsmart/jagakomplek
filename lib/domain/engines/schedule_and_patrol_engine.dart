import 'dart:math';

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

/// Running fairness score of one guard while a schedule is being made.
class _GuardLoad {
  double total = 0;
  double weekend = 0;
  final Map<ShiftCode, double> byShift = <ShiftCode, double>{};

  void add(ShiftAssignment shift, double amount) {
    total += amount;
    final code = shift.shiftConfig.code;
    byShift[code] = (byShift[code] ?? 0) + amount;
    if (ScheduleAndPatrolEngine._isWeekend(shift)) weekend += amount;
  }

  _GuardLoad copy() => _GuardLoad()
    ..total = total
    ..weekend = weekend
    ..byShift.addAll(byShift);

  double get unevenness =>
      weekend * weekend + byShift.values.fold(0, (sum, v) => sum + v * v);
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
  /// weekend counts across all active guards.
  ///
  /// [previousAssignments] is the schedule so far: whoever had more nights or
  /// weekends last month gets fewer now, and nobody gets a shift right after
  /// their last one of the old schedule. A slot nobody may take stays in the
  /// result without a guard.
  AppResult<ScheduleGenerationReport> generateFairSchedule({
    required String complexId,
    required DateTime effectiveStartDate,
    required DateTime endDateInclusive,
    required DateTime todayWib,
    required List<GuardProfile> orderedGuards,
    required List<ShiftConfig> shiftConfigs,
    DateTime? minEndAfterWib,
    List<ShiftAssignment> previousAssignments = const <ShiftAssignment>[],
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
    final slots = <ShiftAssignment>[
      for (var dayIdx = 0; dayIdx < totalDays; dayIdx++)
        for (final shift in shiftConfigs)
          _emptySlot(complexId, startDay.add(Duration(days: dayIdx)), shift),
    ];
    if (minEndAfterWib != null) {
      slots.removeWhere((s) => !s.endWib.isAfter(minEndAfterWib));
    }
    if (slots.isEmpty) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'INVALID_RANGE',
          message: 'Semua shift di rentang ini sudah lewat.',
        ),
      );
    }

    final history =
        previousAssignments
            .where(
              (a) =>
                  a.guardId != null &&
                  !a.isWeeklyOffSlot &&
                  a.startWib.isBefore(slots.first.startWib) &&
                  !a.startWib.isBefore(startDay.subtract(fairnessWindow)),
            )
            .toList()
          ..sort((a, b) => a.startWib.compareTo(b.startWib));
    final loads = _carriedLoads(history, activeGuards, shiftConfigs);

    // Shift yang sedang berjalan tetap milik satpam yang sudah dijadwalkan.
    final running = <DateTime, String>{
      if (minEndAfterWib != null)
        for (final a in previousAssignments)
          if (a.guardId != null &&
              !a.isWeeklyOffSlot &&
              seenGuardIds.contains(a.guardId) &&
              !a.startWib.isAfter(minEndAfterWib) &&
              a.endWib.isAfter(minEndAfterWib))
            a.startWib: a.guardId!,
    };

    // Dua hari terakhir ikut diperiksa supaya pergantian jadwal tidak membuat
    // satpam jaga beruntun.
    final recent = history
        .where(
          (a) => a.endWib.isAfter(
            slots.first.startWib.subtract(const Duration(days: 2)),
          ),
        )
        .toList();
    final assignments = <ShiftAssignment>[];
    final lockedIdx = <int>{};
    final guardBefore =
        recent.isNotEmpty && recent.last.endWib == slots.first.startWib
        ? recent.last.guardId
        : null;
    var previousGuardId = guardBefore;
    // Putaran pertama mengikuti urutan pilihan koordinator.
    final opening = <String>[for (final g in activeGuards) g.id];

    bool canTake(String guardId, ShiftAssignment slot) =>
        validateAssignmentLimits(
          guardId: guardId,
          candidate: slot.copyWith(guardId: guardId),
          existingAssignments: <ShiftAssignment>[
            ...recent,
            ...assignments.skip(
              assignments.length > 9 ? assignments.length - 9 : 0,
            ),
          ],
        ).isSuccess;

    for (var idx = 0; idx < slots.length; idx++) {
      final slot = slots[idx];
      var chosen = running[slot.startWib];
      if (chosen != null) {
        lockedIdx.add(idx);
        opening.remove(chosen);
      } else if (opening.isNotEmpty) {
        chosen = opening
            .where(
              (id) => (n == 1 || id != previousGuardId) && canTake(id, slot),
            )
            .firstOrNull;
        if (chosen != null) {
          lockedIdx.add(idx);
          opening.remove(chosen);
        }
      }
      if (chosen == null) {
        var pool = <String>[
          for (var i = 0; i < n; i++) activeGuards[(idx + i) % n].id,
        ];
        if (n >= 2) pool = pool.where((id) => id != previousGuardId).toList();
        // Dua shift di hari yang sama hanya bila satpamnya memang kurang.
        final free = pool
            .where(
              (id) => !_worksThatDay(assignments, idx, id, slot.shiftDateWib),
            )
            .toList();
        if (free.isNotEmpty) pool = free;
        final order = <String, int>{
          for (var i = 0; i < pool.length; i++) pool[i]: i,
        };
        pool.sort((a, b) {
          final la = loads[a]!;
          final lb = loads[b]!;
          var cmp = la.total.compareTo(lb.total);
          if (cmp != 0) return cmp;
          final code = slot.shiftConfig.code;
          cmp = (la.byShift[code] ?? 0).compareTo(lb.byShift[code] ?? 0);
          if (cmp != 0) return cmp;
          if (_isWeekend(slot)) {
            cmp = la.weekend.compareTo(lb.weekend);
            if (cmp != 0) return cmp;
          }
          return order[a]!.compareTo(order[b]!);
        });
        chosen = pool.where((id) => canTake(id, slot)).firstOrNull;
      }
      // Tidak ada yang boleh jaga: slot tetap ada supaya terlihat kosong.
      assignments.add(chosen == null ? slot : slot.copyWith(guardId: chosen));
      if (chosen != null) loads[chosen]!.add(slot, 1);
      previousGuardId = chosen;
    }
    if (n >= 2) _balanceBySwapping(assignments, lockedIdx, loads, guardBefore);

    int diffOf(double Function(_GuardLoad) valueOf) {
      final vals = loads.values.map(valueOf).toList()..sort();
      return (vals.last - vals.first).round();
    }

    final nightDiff = diffOf((l) => l.byShift[ShiftCode.malam] ?? 0);
    final weekendDiff = diffOf((l) => l.weekend);

    return AppSuccess<ScheduleGenerationReport>(
      ScheduleGenerationReport(
        assignments: assignments,
        openSlotsForReserve: assignments
            .where((a) => a.guardId == null)
            .toList(),
        nightShiftDiff: nightDiff,
        weekendShiftDiff: weekendDiff,
        requiresBalanceReview: nightDiff > 2 || weekendDiff > 2,
      ),
    );
  }

  /// How far back earlier schedules still count for fairness.
  static const Duration fairnessWindow = Duration(days: 366);

  /// Largest imbalance carried from earlier schedules, so one guard never has
  /// to repay months of unfairness at once.
  static const double _maxCarriedShifts = 1.5;

  static bool _isWeekend(ShiftAssignment a) =>
      a.shiftDateWib.weekday == DateTime.saturday ||
      a.shiftDateWib.weekday == DateTime.sunday;

  static ShiftAssignment _emptySlot(
    String complexId,
    DateTime dateWib,
    ShiftConfig shift,
  ) => ShiftAssignment(
    id:
        'sched_${dateWib.year}_${dateWib.month.toString().padLeft(2, '0')}_'
        '${dateWib.day}_${shift.code.name}',
    complexId: complexId,
    shiftDateWib: dateWib,
    shiftConfig: shift,
    guardId: null,
  );

  /// Starting load per guard: how many shifts (total, per kind, weekend) they
  /// were given above or below an equal share of [history]. Only days on which
  /// the guard already worked here count, so a new guard starts at zero, and a
  /// shift taken over by a substitute stays with the planned guard, so leave is
  /// not punished and helping out is not either.
  static Map<String, _GuardLoad> _carriedLoads(
    List<ShiftAssignment> history,
    List<GuardProfile> guards,
    List<ShiftConfig> shiftConfigs,
  ) {
    final firstSeen = <String, DateTime>{};
    final lastSeen = <String, DateTime>{};
    for (final a in history) {
      final id = a.scheduledGuardId!;
      // Giliran pertama bisa jatuh beberapa hari setelah jadwal dimulai; itu
      // bukan satpam baru.
      firstSeen.putIfAbsent(
        id,
        () => a.shiftDateWib.difference(history.first.shiftDateWib).inDays <= 7
            ? history.first.shiftDateWib
            : a.shiftDateWib,
      );
      lastSeen[id] = a.shiftDateWib;
    }
    for (final g in guards) {
      if (lastSeen.containsKey(g.id)) {
        lastSeen[g.id] = history.last.shiftDateWib;
      }
    }
    final loads = <String, _GuardLoad>{
      for (final id in <String>{...firstSeen.keys, ...guards.map((g) => g.id)})
        id: _GuardLoad(),
    };
    for (final a in history) {
      final present = firstSeen.keys
          .where(
            (id) =>
                !firstSeen[id]!.isAfter(a.shiftDateWib) &&
                !lastSeen[id]!.isBefore(a.shiftDateWib),
          )
          .toList();
      for (final id in present) {
        loads[id]!.add(a, -1 / present.length);
      }
      loads[a.scheduledGuardId!]!.add(a, 1);
    }
    double capped(double v) => v.clamp(-_maxCarriedShifts, _maxCarriedShifts);
    return <String, _GuardLoad>{
      for (final g in guards)
        g.id: _GuardLoad()
          ..total = capped(loads[g.id]!.total)
          ..weekend = capped(loads[g.id]!.weekend)
          ..byShift.addAll(<ShiftCode, double>{
            for (final s in shiftConfigs)
              s.code: capped(loads[g.id]!.byShift[s.code] ?? 0),
          }),
    };
  }

  /// Whether [guardId] has another shift than slot [idx] on [date].
  static bool _worksThatDay(
    List<ShiftAssignment> assignments,
    int idx,
    String guardId,
    DateTime date,
  ) {
    for (var i = idx - 1; i >= 0; i--) {
      if (assignments[i].shiftDateWib != date) break;
      if (assignments[i].guardId == guardId) return true;
    }
    for (var i = idx + 1; i < assignments.length; i++) {
      if (assignments[i].shiftDateWib != date) break;
      if (assignments[i].guardId == guardId) return true;
    }
    return false;
  }

  /// Trades shifts between guards while that makes the night, morning,
  /// afternoon and weekend shares more equal. Totals per guard never change,
  /// and nobody ends up with two shifts in a row or an extra double day.
  static void _balanceBySwapping(
    List<ShiftAssignment> assignments,
    Set<int> lockedIdx,
    Map<String, _GuardLoad> loads,
    String? guardBefore,
  ) {
    double score() =>
        loads.values.fold<double>(0, (sum, l) => sum + l.unevenness);

    /// Swaps the guards of slots [i] and [j] when the rules allow it and, with
    /// [onlyIfBetter], when it helps.
    bool trySwap(int i, int j, {bool onlyIfBetter = true}) {
      final a = assignments[i];
      final b = assignments[j];
      final ga = a.guardId;
      final gb = b.guardId;
      if (ga == null || gb == null || ga == gb) return false;
      if (lockedIdx.contains(i) || lockedIdx.contains(j)) return false;
      final la = loads[ga]!;
      final lb = loads[gb]!;
      final before = la.unevenness + lb.unevenness;
      void move(ShiftAssignment from, ShiftAssignment to) {
        la
          ..add(from, -1)
          ..add(to, 1);
        lb
          ..add(to, -1)
          ..add(from, 1);
      }

      move(a, b);
      if (!onlyIfBetter || la.unevenness + lb.unevenness < before - 1e-6) {
        bool clashes(int idx, String guardId, ShiftAssignment slot) =>
            (idx > 0 ? assignments[idx - 1].guardId : guardBefore) == guardId ||
            (idx + 1 < assignments.length &&
                assignments[idx + 1].guardId == guardId) ||
            _worksThatDay(assignments, idx, guardId, slot.shiftDateWib);
        assignments[i] = a.copyWith(guardId: gb);
        assignments[j] = b.copyWith(guardId: ga);
        if (!clashes(i, gb, a) && !clashes(j, ga, b)) return true;
        assignments[i] = a;
        assignments[j] = b;
      }
      move(b, a);
      return false;
    }

    void improve() {
      for (var pass = 0; pass < 12; pass++) {
        var improved = false;
        for (var i = 0; i < assignments.length; i++) {
          for (var j = i + 1; j < assignments.length; j++) {
            if (trySwap(i, j)) improved = true;
          }
        }
        if (!improved) return;
      }
    }

    improve();
    if (assignments.length < 3) return;
    // Kadang tidak ada satu tukaran pun yang membantu padahal susunan lain
    // lebih adil. Acak sedikit lalu rapikan lagi; benihnya tetap supaya
    // pratinjau dan jadwal yang terbit selalu sama.
    final random = Random(assignments.length);
    for (var round = 0; round < 25; round++) {
      final malam = loads.values.map((l) => l.byShift[ShiftCode.malam] ?? 0);
      final pekan = loads.values.map((l) => l.weekend);
      if (malam.reduce(max) - malam.reduce(min) <= 1.01 &&
          pekan.reduce(max) - pekan.reduce(min) <= 1.01) {
        return;
      }
      final bestScore = score();
      final best = List<ShiftAssignment>.of(assignments);
      final bestLoads = <String, _GuardLoad>{
        for (final e in loads.entries) e.key: e.value.copy(),
      };
      for (var k = 0; k < 12; k++) {
        trySwap(
          random.nextInt(assignments.length),
          random.nextInt(assignments.length),
          onlyIfBetter: false,
        );
      }
      improve();
      if (score() < bestScore - 1e-6) continue;
      assignments.setAll(0, best);
      loads.addAll(bestLoads);
    }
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
          guardProfilePhotoBytes: activeGuard.photoBytes,
          guardProfilePhotoUrl: hasProfilePhotoUrl ? profilePhotoUrl : null,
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
          guardProfilePhotoBytes: activeGuard.photoBytes,
          guardProfilePhotoUrl: hasProfilePhotoUrl ? profilePhotoUrl : null,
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
        guardProfilePhotoBytes: activeGuard.photoBytes,
        guardProfilePhotoUrl: hasProfilePhotoUrl ? profilePhotoUrl : null,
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
