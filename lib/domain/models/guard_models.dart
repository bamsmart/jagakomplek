import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';

enum GuardType { permanent, reserve }

enum GuardPhoneMode { postShared, personal }

enum ShiftCode { pagi, siang, malam }

enum PatrolRoundStatus {
  open,
  valid,
  missed,
  excusedIncident,
  excusedWeather,
  flagged,
  disputed;

  String get label => switch (this) {
    PatrolRoundStatus.open => 'Berjalan',
    PatrolRoundStatus.valid => 'Lengkap',
    PatrolRoundStatus.missed => 'Terlewat',
    PatrolRoundStatus.excusedIncident => 'Dimaklumi',
    PatrolRoundStatus.excusedWeather => 'Cuaca',
    PatrolRoundStatus.flagged => 'Ditandai',
    PatrolRoundStatus.disputed => 'Disanggah',
  };
}

enum GuardDisplayKind {
  scheduledLoggedIn,
  substituteLoggedIn,
  gracePeriodTransition,
  noGuardAssigned,
  webEmergencyMode,
  previousGuardHolding,
}

enum ShiftOfferStatus { open, claimed, approved, cancelled }

enum ShiftSwapStatus {
  pendingGuard,
  pendingCoordinator,
  approved,
  rejected,
  cancelled,
}

/// Monthly salary and reserve per-shift rate valid from [effectiveMonth].
@immutable
class GuardRate {
  const GuardRate({
    required this.effectiveMonth,
    required this.baseSalaryIdr,
    required this.reserveShiftRateIdr,
  });

  final BillingMonth effectiveMonth;
  final int baseSalaryIdr;
  final int reserveShiftRateIdr;
}

@immutable
class GuardProfile {
  const GuardProfile({
    required this.id,
    required this.complexId,
    required this.userId,
    required this.fullName,
    required this.initials,
    required this.phone,
    required this.guardType,
    required this.phoneMode,
    required this.baseSalaryIdr,
    required this.reserveShiftRateIdr,
    required this.joinDateWib,
    this.endDateWib,
    this.isActive = true,
    this.photoBytes,
    this.photoUrl,
    this.rateHistory = const <GuardRate>[],
  });

  final String id;
  final String complexId;
  final String userId;
  final String fullName;
  final String initials;
  final String phone;
  final GuardType guardType;
  final GuardPhoneMode phoneMode;
  final int baseSalaryIdr;
  final int reserveShiftRateIdr;
  final DateTime joinDateWib;
  final DateTime? endDateWib;
  final bool isActive;

  /// Official face photo shown to residents (set by pengurus or the guard).
  final Uint8List? photoBytes;
  final String? photoUrl;

  /// Known rates, oldest first. Empty in demo mode or on phones that may not
  /// see salaries.
  final List<GuardRate> rateHistory;

  /// The guard with the salary that applied in [month], so a raise this month
  /// does not change the payslip of an earlier month.
  GuardProfile withRatesFor(BillingMonth month) {
    if (rateHistory.isEmpty) return this;
    var rate = rateHistory.first;
    for (final r in rateHistory) {
      if (r.effectiveMonth.compareTo(month) <= 0) rate = r;
    }
    return _withPay(rate.baseSalaryIdr, rate.reserveShiftRateIdr, rateHistory);
  }

  GuardProfile copyWith({
    String? fullName,
    String? initials,
    String? phone,
    GuardType? guardType,
    GuardPhoneMode? phoneMode,
    int? baseSalaryIdr,
    int? reserveShiftRateIdr,
    DateTime? endDateWib,
    bool clearEndDateWib = false,
    bool? isActive,
    Uint8List? photoBytes,
    bool clearPhotoBytes = false,
    String? photoUrl,
    bool clearPhotoUrl = false,
  }) => GuardProfile(
    id: id,
    complexId: complexId,
    userId: userId,
    fullName: fullName ?? this.fullName,
    initials: initials ?? this.initials,
    phone: phone ?? this.phone,
    guardType: guardType ?? this.guardType,
    phoneMode: phoneMode ?? this.phoneMode,
    baseSalaryIdr: baseSalaryIdr ?? this.baseSalaryIdr,
    reserveShiftRateIdr: reserveShiftRateIdr ?? this.reserveShiftRateIdr,
    joinDateWib: joinDateWib,
    endDateWib: clearEndDateWib ? null : (endDateWib ?? this.endDateWib),
    isActive: isActive ?? this.isActive,
    photoBytes: clearPhotoBytes ? null : (photoBytes ?? this.photoBytes),
    photoUrl: clearPhotoUrl ? null : (photoUrl ?? this.photoUrl),
    rateHistory: rateHistory,
  );

  /// Same guard with a new monthly salary and reserve per-shift rate, valid
  /// from [effectiveMonth] when given.
  GuardProfile withRates({
    required int baseSalaryIdr,
    required int reserveShiftRateIdr,
    BillingMonth? effectiveMonth,
  }) => _withPay(
    baseSalaryIdr,
    reserveShiftRateIdr,
    rateHistory.isEmpty || effectiveMonth == null
        ? rateHistory
        : <GuardRate>[
            for (final r in rateHistory)
              if (r.effectiveMonth.compareTo(effectiveMonth) < 0) r,
            GuardRate(
              effectiveMonth: effectiveMonth,
              baseSalaryIdr: baseSalaryIdr,
              reserveShiftRateIdr: reserveShiftRateIdr,
            ),
          ],
  );

  GuardProfile _withPay(int base, int reserve, List<GuardRate> history) =>
      GuardProfile(
        id: id,
        complexId: complexId,
        userId: userId,
        fullName: fullName,
        initials: initials,
        phone: phone,
        guardType: guardType,
        phoneMode: phoneMode,
        baseSalaryIdr: base,
        reserveShiftRateIdr: reserve,
        joinDateWib: joinDateWib,
        endDateWib: endDateWib,
        isActive: isActive,
        photoBytes: photoBytes,
        photoUrl: photoUrl,
        rateHistory: history,
      );

  GuardProfile withPhoto(
    Uint8List? bytes, {
    String? photoUrl,
    bool clearPhotoUrl = false,
  }) => GuardProfile(
    id: id,
    complexId: complexId,
    userId: userId,
    fullName: fullName,
    initials: initials,
    phone: phone,
    guardType: guardType,
    phoneMode: phoneMode,
    baseSalaryIdr: baseSalaryIdr,
    reserveShiftRateIdr: reserveShiftRateIdr,
    joinDateWib: joinDateWib,
    endDateWib: endDateWib,
    isActive: isActive,
    photoBytes: bytes,
    photoUrl: clearPhotoUrl ? null : (photoUrl ?? this.photoUrl),
    rateHistory: rateHistory,
  );

  GuardProfile withPhotoUrl(String? url) => GuardProfile(
    id: id,
    complexId: complexId,
    userId: userId,
    fullName: fullName,
    initials: initials,
    phone: phone,
    guardType: guardType,
    phoneMode: phoneMode,
    baseSalaryIdr: baseSalaryIdr,
    reserveShiftRateIdr: reserveShiftRateIdr,
    joinDateWib: joinDateWib,
    endDateWib: endDateWib,
    isActive: isActive,
    photoBytes: photoBytes,
    photoUrl: url,
    rateHistory: rateHistory,
  );
}

@immutable
class ShiftConfig {
  const ShiftConfig({
    required this.code,
    required this.label,
    required this.startHour,
    required this.endHour,
  });

  final ShiftCode code;
  final String label;
  final int startHour;
  final int endHour;

  int get durationHours =>
      endHour > startHour ? endHour - startHour : (24 - startHour) + endHour;

  String get timeRangeLabel {
    final startStr = '${startHour.toString().padLeft(2, '0')}.00';
    final endStr = '${endHour.toString().padLeft(2, '0')}.00';
    return '$startStr–$endStr';
  }

  /// Codes used for a plan of [count] shifts: 2 shifts are Pagi and Malam,
  /// 3 shifts add Siang in between.
  static List<ShiftCode> codesFor(int count) => count == 2
      ? const <ShiftCode>[ShiftCode.pagi, ShiftCode.malam]
      : const <ShiftCode>[ShiftCode.pagi, ShiftCode.siang, ShiftCode.malam];

  static String labelFor(ShiftCode code) => switch (code) {
    ShiftCode.pagi => 'Pagi',
    ShiftCode.siang => 'Siang',
    ShiftCode.malam => 'Malam',
  };

  /// Common starting hours: 06/18 for two shifts, 06/14/22 for three.
  static List<int> defaultStartsFor(int count) =>
      count == 2 ? const <int>[6, 18] : const <int>[6, 14, 22];

  /// Builds back-to-back shifts from their start hours: each shift ends when
  /// the next one starts, and the last ends when the first starts, so the
  /// plan always covers 24 hours.
  static List<ShiftConfig> planFromStarts(List<int> starts) {
    final codes = codesFor(starts.length);
    return <ShiftConfig>[
      for (var i = 0; i < starts.length; i++)
        ShiftConfig(
          code: codes[i],
          label: labelFor(codes[i]),
          startHour: starts[i],
          endHour: starts[(i + 1) % starts.length],
        ),
    ];
  }

  /// Why [plan] cannot be saved, or null. Same rules as `set_shift_configs`
  /// (0023, 0025): 2 or 3 shifts, start differs from end, every shift starts
  /// at a different hour and ends when another starts, 24 hours in total.
  static String? validatePlan(List<ShiftConfig> plan) {
    if (plan.length != 2 && plan.length != 3) return 'Pilih 2 atau 3 shift.';
    if (plan.map((s) => s.code).toSet().length != plan.length) {
      return 'Ada shift yang sama dua kali.';
    }
    for (final s in plan) {
      if (s.startHour < 0 ||
          s.startHour > 23 ||
          s.endHour < 0 ||
          s.endHour > 23 ||
          s.startHour == s.endHour) {
        return 'Jam mulai dan selesai shift ${s.label} tidak boleh sama.';
      }
    }
    final starts = plan.map((s) => s.startHour).toSet();
    final ends = plan.map((s) => s.endHour).toSet();
    if (starts.length != plan.length ||
        ends.length != plan.length ||
        !starts.containsAll(ends)) {
      return 'Jam shift harus bersambung: tiap shift selesai saat shift '
          'berikutnya mulai.';
    }
    final total = plan.fold<int>(0, (sum, s) => sum + s.durationHours);
    if (total != 24) {
      return 'Jam shift harus berurutan dan menutup 24 jam tanpa celah.';
    }
    return null;
  }

  Map<String, dynamic> toServerJson() => <String, dynamic>{
    'code': code.name,
    'start_hour': startHour,
    'end_hour': endHour,
  };
}

@immutable
class ShiftAssignment {
  const ShiftAssignment({
    required this.id,
    required this.complexId,
    required this.shiftDateWib,
    required this.shiftConfig,
    required this.guardId,
    this.plannedGuardId,
    this.isWeeklyOffSlot = false,
    this.isPublished = true,
    this.acknowledged = true,
    this.note,
  });

  final String id;
  final String complexId;

  /// Night shifts (`22.00–06.00`) always belong to the date they started on.
  final DateTime shiftDateWib;
  final ShiftConfig shiftConfig;
  final String? guardId;

  /// Guard originally scheduled when a substitute took over this shift; null
  /// when [guardId] is the planned guard.
  final String? plannedGuardId;
  final bool isWeeklyOffSlot;
  final bool isPublished;
  final bool acknowledged;
  final String? note;

  DateTime get startWib => DateTime.utc(
    shiftDateWib.year,
    shiftDateWib.month,
    shiftDateWib.day,
    shiftConfig.startHour,
  );

  DateTime get endWib =>
      startWib.add(Duration(hours: shiftConfig.durationHours));

  /// Whose schedule (and salary) this shift belongs to.
  String? get scheduledGuardId => plannedGuardId ?? guardId;

  /// The shift taken over by [substituteGuardId], keeping the planned guard.
  ShiftAssignment reassignedTo(String substituteGuardId) {
    final planned = plannedGuardId ?? guardId;
    return ShiftAssignment(
      id: id,
      complexId: complexId,
      shiftDateWib: shiftDateWib,
      shiftConfig: shiftConfig,
      guardId: substituteGuardId,
      plannedGuardId: planned == substituteGuardId ? null : planned,
      isWeeklyOffSlot: isWeeklyOffSlot,
      isPublished: isPublished,
      acknowledged: false,
      note: note,
    );
  }

  ShiftAssignment copyWith({
    String? guardId,
    bool? isWeeklyOffSlot,
    bool? isPublished,
    bool? acknowledged,
    String? note,
  }) {
    return ShiftAssignment(
      id: id,
      complexId: complexId,
      shiftDateWib: shiftDateWib,
      shiftConfig: shiftConfig,
      guardId: guardId ?? this.guardId,
      plannedGuardId: plannedGuardId,
      isWeeklyOffSlot: isWeeklyOffSlot ?? this.isWeeklyOffSlot,
      isPublished: isPublished ?? this.isPublished,
      acknowledged: acknowledged ?? this.acknowledged,
      note: note ?? this.note,
    );
  }
}

@immutable
class ShiftAttendance {
  const ShiftAttendance({
    required this.id,
    required this.assignmentId,
    required this.guardId,
    required this.loginAtWib,
    required this.selfieCaptured,
    this.logoutAtWib,
    this.isSubstitute = false,
    this.isEmergencyWeb = false,
    this.isHoldingFromPrevious = false,
    this.shiftFraction = 1.0,
    this.completedRoundsCount = 0,
    this.selfieBytes,
    this.selfieUrl,
  });

  final String id;
  final String assignmentId;
  final String guardId;
  final DateTime loginAtWib;
  final DateTime? logoutAtWib;
  final bool selfieCaptured;
  final bool isSubstitute;
  final bool isEmergencyWeb;
  final bool isHoldingFromPrevious;
  final double shiftFraction;
  final int completedRoundsCount;

  /// Check-in selfie taken at the post (null in demo without a camera).
  final Uint8List? selfieBytes;
  final String? selfieUrl;

  /// Counted as attended if logged in with selfie & completed at least 1 patrol round
  /// (or logged in emergency mode).
  bool get countsAsAttended =>
      (selfieCaptured && completedRoundsCount >= 1) || isEmergencyWeb;

  ShiftAttendance copyWith({
    DateTime? logoutAtWib,
    double? shiftFraction,
    int? completedRoundsCount,
    Uint8List? selfieBytes,
    String? selfieUrl,
  }) {
    return ShiftAttendance(
      id: id,
      assignmentId: assignmentId,
      guardId: guardId,
      loginAtWib: loginAtWib,
      selfieCaptured: selfieCaptured,
      logoutAtWib: logoutAtWib ?? this.logoutAtWib,
      isSubstitute: isSubstitute,
      isEmergencyWeb: isEmergencyWeb,
      isHoldingFromPrevious: isHoldingFromPrevious,
      shiftFraction: shiftFraction ?? this.shiftFraction,
      completedRoundsCount: completedRoundsCount ?? this.completedRoundsCount,
      selfieBytes: selfieBytes ?? this.selfieBytes,
      selfieUrl: selfieUrl ?? this.selfieUrl,
    );
  }
}

/// Monthly attendance recap for one guard, derived from the published schedule,
/// real shift check-ins and patrol rounds (never typed in by hand).
@immutable
class GuardAttendanceRecap {
  const GuardAttendanceRecap({
    required this.guardId,
    required this.scheduledShifts,
    required this.attendedShifts,
    required this.extraShifts,
    required this.absentShifts,
    required this.validPatrolRounds,
    required this.missedPatrolRounds,
  });

  final String guardId;

  /// Own (non day-off) shifts on the schedule for the month.
  final double scheduledShifts;

  /// Own scheduled shifts actually worked (fractions for split shifts).
  final double attendedShifts;

  /// Shifts worked as a substitute outside the guard's own schedule.
  final double extraShifts;

  /// Own scheduled shifts that already ended without a valid attendance.
  final double absentShifts;
  final int validPatrolRounds;

  /// Rounds not completed on shifts the guard did attend (basis for deductions).
  final int missedPatrolRounds;
}

@immutable
class Checkpoint {
  const Checkpoint({
    required this.id,
    required this.complexId,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.radiusMeters = 30,
    this.sortOrder = 0,
  });

  final String id;
  final String complexId;
  final String name;
  final double latitude;
  final double longitude;
  final int radiusMeters;
  final int sortOrder;

  /// Id prefix of the virtual "Keliling komplek" point that stands in until
  /// the coordinator saves real points. It never exists on the server: its
  /// photos are stored there with `checkpoint_id = NULL`.
  static const String wholeComplexIdPrefix = 'cp_keliling_';

  static String wholeComplexId(String complexId) =>
      '$wholeComplexIdPrefix$complexId';

  static bool isWholeComplexId(String id) =>
      id.startsWith(wholeComplexIdPrefix);

  /// True for the virtual "Keliling komplek" point.
  bool get isWholeComplex => isWholeComplexId(id);
}

@immutable
class PatrolPhotoCapture {
  const PatrolPhotoCapture({
    required this.clientOperationId,
    required this.roundId,
    required this.checkpointId,
    required this.guardId,
    required this.photoSha256,
    required this.photoPerceptualSig,
    required this.latitude,
    required this.longitude,
    required this.gpsAccuracyMeters,
    required this.isMockLocation,
    required this.clientCapturedAtWib,
    this.deviceUptimeMs,
    this.isOfflineQueued = false,
    this.isFlagged = false,
    this.flagReason,
    this.imageBytes,
    this.filePath,
  });

  final String clientOperationId;
  final String roundId;
  final String checkpointId;
  final String guardId;
  final String photoSha256;
  final String photoPerceptualSig;
  final double latitude;
  final double longitude;
  final double gpsAccuracyMeters;
  final bool isMockLocation;
  final DateTime clientCapturedAtWib;
  final int? deviceUptimeMs;
  final bool isOfflineQueued;
  final bool isFlagged;
  final String? flagReason;
  final Uint8List? imageBytes;

  /// Server storage path for photos loaded from the cloud, or the camera's
  /// temporary file on the phone that took the photo.
  final String? filePath;

  static final RegExp _serverPath = RegExp(r'^[0-9a-fA-F-]{36}/');

  /// Path in the `patrol-photos` bucket, or null for a photo that is only on
  /// this phone.
  String? get storagePath {
    final path = filePath?.trim();
    return path != null && _serverPath.hasMatch(path) ? path : null;
  }
}

@immutable
class PatrolWindow {
  const PatrolWindow({
    required this.roundNumber,
    required this.windowStartWib,
    required this.windowEndWib,
    required this.toleranceEndWib,
  });

  final int roundNumber;
  final DateTime windowStartWib;
  final DateTime windowEndWib;
  final DateTime toleranceEndWib;
}

@immutable
class PatrolRound {
  const PatrolRound({
    required this.id,
    required this.assignmentId,
    required this.guardId,
    required this.window,
    required this.status,
    required this.photos,
    this.flagReason,
    this.isPaperFallback = false,
  });

  final String id;
  final String assignmentId;
  final String guardId;
  final PatrolWindow window;
  final PatrolRoundStatus status;
  final List<PatrolPhotoCapture> photos;
  final String? flagReason;
  final bool isPaperFallback;

  PatrolRound copyWith({
    PatrolRoundStatus? status,
    List<PatrolPhotoCapture>? photos,
    String? flagReason,
    bool? isPaperFallback,
  }) {
    return PatrolRound(
      id: id,
      assignmentId: assignmentId,
      guardId: guardId,
      window: window,
      status: status ?? this.status,
      photos: photos ?? this.photos,
      flagReason: flagReason ?? this.flagReason,
      isPaperFallback: isPaperFallback ?? this.isPaperFallback,
    );
  }
}

@immutable
class PatrolDispute {
  const PatrolDispute({
    required this.id,
    required this.roundId,
    required this.guardId,
    required this.guardName,
    required this.reasonCategory,
    required this.explanation,
    required this.submittedAtWib,
    this.isApproved,
    this.decidedByName,
    this.decisionNote,
  });

  final String id;
  final String roundId;
  final String guardId;
  final String guardName;
  final String reasonCategory;
  final String explanation;
  final DateTime submittedAtWib;
  final bool? isApproved;
  final String? decidedByName;
  final String? decisionNote;

  PatrolDispute copyWith({
    String? id,
    bool? isApproved,
    String? decidedByName,
    String? decisionNote,
  }) {
    return PatrolDispute(
      id: id ?? this.id,
      roundId: roundId,
      guardId: guardId,
      guardName: guardName,
      reasonCategory: reasonCategory,
      explanation: explanation,
      submittedAtWib: submittedAtWib,
      isApproved: isApproved ?? this.isApproved,
      decidedByName: decidedByName ?? this.decidedByName,
      decisionNote: decisionNote ?? this.decisionNote,
    );
  }
}

enum HouseWatchStatus {
  active,
  completed,
  cancelled;

  static HouseWatchStatus fromServer(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'completed' => HouseWatchStatus.completed,
      'cancelled' => HouseWatchStatus.cancelled,
      _ => HouseWatchStatus.active,
    };
  }

  String get serverValue => name;

  String get label => switch (this) {
    HouseWatchStatus.active => 'Aktif dititipkan',
    HouseWatchStatus.completed => 'Sudah pulang',
    HouseWatchStatus.cancelled => 'Dibatalkan',
  };
}

@immutable
class EntrustedHouseEntry {
  const EntrustedHouseEntry({
    required this.id,
    required this.houseId,
    required this.houseLabel,
    required this.ownerName,
    required this.startDateWib,
    required this.endDateWib,
    this.status = HouseWatchStatus.active,
    this.emergencyContact = '',
    this.submittedByUserId,
    this.lastCheckedAtWib,
    this.lastCheckedByGuardName,
    this.notes,
    this.lastCheckPhotoBytes,
    this.lastCheckPhotoUrl,
    this.checkCount = 0,
    this.completedAtWib,
    this.lastCheckSuspicious = false,
    this.lastCheckNote,
  });

  final String id;
  final String houseId;
  final String houseLabel;
  final String ownerName;
  final DateTime startDateWib;
  final DateTime endDateWib;
  final HouseWatchStatus status;
  final String emergencyContact;
  final String? submittedByUserId;
  final DateTime? lastCheckedAtWib;
  final String? lastCheckedByGuardName;
  final String? notes;
  final Uint8List? lastCheckPhotoBytes;
  final String? lastCheckPhotoUrl;
  final int checkCount;
  final DateTime? completedAtWib;

  /// Cek terakhir ditandai "ada kejanggalan" oleh satpam (`0070`).
  final bool lastCheckSuspicious;

  /// Catatan satpam pada cek terakhir; terpisah dari [notes] milik penghuni.
  final String? lastCheckNote;

  bool isActiveOn(DateTime dateWib) {
    if (status != HouseWatchStatus.active) return false;
    final d = DateTime(dateWib.year, dateWib.month, dateWib.day);
    final start = DateTime(
      startDateWib.year,
      startDateWib.month,
      startDateWib.day,
    );
    final end = DateTime(endDateWib.year, endDateWib.month, endDateWib.day);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  EntrustedHouseEntry copyWith({
    HouseWatchStatus? status,
    String? emergencyContact,
    String? submittedByUserId,
    DateTime? lastCheckedAtWib,
    String? lastCheckedByGuardName,
    String? notes,
    Uint8List? lastCheckPhotoBytes,
    String? lastCheckPhotoUrl,
    int? checkCount,
    DateTime? completedAtWib,
    bool? lastCheckSuspicious,
    String? lastCheckNote,
  }) {
    return EntrustedHouseEntry(
      id: id,
      houseId: houseId,
      houseLabel: houseLabel,
      ownerName: ownerName,
      startDateWib: startDateWib,
      endDateWib: endDateWib,
      status: status ?? this.status,
      emergencyContact: emergencyContact ?? this.emergencyContact,
      submittedByUserId: submittedByUserId ?? this.submittedByUserId,
      lastCheckedAtWib: lastCheckedAtWib ?? this.lastCheckedAtWib,
      lastCheckedByGuardName:
          lastCheckedByGuardName ?? this.lastCheckedByGuardName,
      notes: notes ?? this.notes,
      lastCheckPhotoBytes: lastCheckPhotoBytes ?? this.lastCheckPhotoBytes,
      lastCheckPhotoUrl: lastCheckPhotoUrl ?? this.lastCheckPhotoUrl,
      checkCount: checkCount ?? this.checkCount,
      completedAtWib: completedAtWib ?? this.completedAtWib,
      lastCheckSuspicious: lastCheckSuspicious ?? this.lastCheckSuspicious,
      lastCheckNote: lastCheckNote ?? this.lastCheckNote,
    );
  }
}

@immutable
class ShiftOffer {
  const ShiftOffer({
    required this.id,
    required this.assignmentId,
    required this.shiftDateWib,
    required this.shiftConfig,
    required this.reason,
    required this.status,
    this.claimedByGuardId,
    this.claimedAtWib,
    this.approvedByUserId,
  });

  final String id;
  final String assignmentId;
  final DateTime shiftDateWib;
  final ShiftConfig shiftConfig;
  final String reason;
  final ShiftOfferStatus status;
  final String? claimedByGuardId;
  final DateTime? claimedAtWib;
  final String? approvedByUserId;

  ShiftOffer copyWith({
    String? id,
    ShiftOfferStatus? status,
    String? claimedByGuardId,
    DateTime? claimedAtWib,
    String? approvedByUserId,
  }) {
    return ShiftOffer(
      id: id ?? this.id,
      assignmentId: assignmentId,
      shiftDateWib: shiftDateWib,
      shiftConfig: shiftConfig,
      reason: reason,
      status: status ?? this.status,
      claimedByGuardId: claimedByGuardId ?? this.claimedByGuardId,
      claimedAtWib: claimedAtWib ?? this.claimedAtWib,
      approvedByUserId: approvedByUserId ?? this.approvedByUserId,
    );
  }
}

@immutable
class ShiftSwapRequest {
  const ShiftSwapRequest({
    required this.id,
    required this.requesterGuardId,
    required this.requesterAssignmentId,
    required this.targetGuardId,
    required this.reason,
    required this.status,
    this.targetAssignmentId,
    this.isCrossSwap = false,
  });

  final String id;
  final String requesterGuardId;
  final String requesterAssignmentId;
  final String targetGuardId;
  final String? targetAssignmentId;
  final bool isCrossSwap;
  final String reason;
  final ShiftSwapStatus status;
}

/// A guard before, at, or after the current moment, for residents.
@immutable
class GuardDutyTurn {
  const GuardDutyTurn({
    required this.guard,
    this.slot,
    this.endedAtWib,
    this.attended = false,
  });

  final GuardProfile guard;

  /// The scheduled shift, when it is known.
  final ShiftAssignment? slot;

  /// When the guard checked out; null when that is not known.
  final DateTime? endedAtWib;

  /// Checked in at the post. False when only the schedule names the guard.
  final bool attended;
}

/// Who kept the post before, who should be there now, and who comes next.
@immutable
class GuardDutyOutlook {
  const GuardDutyOutlook({this.previous, this.expected, this.next});

  final GuardDutyTurn? previous;

  /// Scheduled for this moment, whether or not the guard has checked in.
  final GuardDutyTurn? expected;
  final GuardDutyTurn? next;
}

@immutable
class GuardCurrentDisplayState {
  const GuardCurrentDisplayState({
    required this.kind,
    required this.headline,
    required this.subtitle,
    required this.phoneToCall,
    required this.phoneLabel,
    this.guardName,
    this.guardInitials,
    this.guardPhotoBytes,
    this.guardPhotoUrl,
    this.guardPhotoBucket,
    this.guardPhotoCaption,
    this.guardProfilePhotoBytes,
    this.guardProfilePhotoUrl,
    this.badgeText,
    this.emergencyNumber,
    this.offlineUpdatedAtLabel,
  });

  final GuardDisplayKind kind;
  final String headline;
  final String subtitle;
  final String phoneToCall;
  final String phoneLabel;
  final String? guardName;
  final String? guardInitials;

  /// Face of the guard on duty: today's check-in selfie, else the profile photo.
  final Uint8List? guardPhotoBytes;
  final String? guardPhotoUrl;

  /// Storage bucket name (`'selfies'` or `'avatars'`) for [guardPhotoUrl].
  final String? guardPhotoBucket;
  final String? guardPhotoCaption;

  /// Profile photo (`'avatars'`), shown while or when the check-in selfie
  /// cannot be loaded, so the card still has a face.
  final Uint8List? guardProfilePhotoBytes;
  final String? guardProfilePhotoUrl;
  final String? badgeText;
  final String? emergencyNumber;
  final String? offlineUpdatedAtLabel;
}
