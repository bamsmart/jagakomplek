import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';

/// Migration settings of a complex that ran before the app (`ML-09`).
/// Stored on the server as `configurations` keys.
@immutable
class LegacyMigrationSettings {
  const LegacyMigrationSettings({
    this.appStartMonth,
    this.isExplicitStart = false,
    this.isLocked = false,
    this.lockedAtUtc,
    this.disputeDeadline,
    this.defaultRateIdr,
    this.noneConfirmed = false,
  });

  /// First month billed by the app. Months before it are "pra-aplikasi".
  final BillingMonth? appStartMonth;

  /// True when the committee chose the month (not the creation default).
  final bool isExplicitStart;

  /// `legacy_setup_locked`: corrections now need a second officer.
  final bool isLocked;
  final DateTime? lockedAtUtc;

  /// Last day residents may dispute the initial data (inclusive, WIB date).
  final DateTime? disputeDeadline;

  /// Helper rate for the old period (e.g. Rp150.000).
  final int? defaultRateIdr;

  /// The committee confirmed there are no old arrears.
  final bool noneConfirmed;

  /// Residents may still dispute the initial data.
  bool isReviewOpen(DateTime todayWib) {
    if (isLocked) return false;
    final deadline = disputeDeadline;
    if (deadline == null) return true;
    final today = DateTime(todayWib.year, todayWib.month, todayWib.day);
    final last = DateTime(deadline.year, deadline.month, deadline.day);
    return !today.isAfter(last);
  }

  bool isPreApp(BillingMonth month) {
    final start = appStartMonth;
    return start != null && month.isBefore(start);
  }

  LegacyMigrationSettings copyWith({
    BillingMonth? appStartMonth,
    bool? isExplicitStart,
    bool? isLocked,
    DateTime? lockedAtUtc,
    DateTime? disputeDeadline,
    bool clearDisputeDeadline = false,
    int? defaultRateIdr,
    bool? noneConfirmed,
  }) {
    return LegacyMigrationSettings(
      appStartMonth: appStartMonth ?? this.appStartMonth,
      isExplicitStart: isExplicitStart ?? this.isExplicitStart,
      isLocked: isLocked ?? this.isLocked,
      lockedAtUtc: lockedAtUtc ?? this.lockedAtUtc,
      disputeDeadline: clearDisputeDeadline
          ? null
          : (disputeDeadline ?? this.disputeDeadline),
      defaultRateIdr: defaultRateIdr ?? this.defaultRateIdr,
      noneConfirmed: noneConfirmed ?? this.noneConfirmed,
    );
  }

  /// Reads the server `configurations` map (`config_key -> config_value`).
  /// Missing keys fall back to [fallbackStart] (the month the complex began).
  factory LegacyMigrationSettings.fromConfigurations(
    Map<String, dynamic> configurations, {
    BillingMonth? fallbackStart,
  }) {
    final rawStart = configurations['app_start_month'];
    final start = parseMonthOrNull(rawStart);
    final rawDeadline = configurations['legacy_dispute_deadline'];
    DateTime? deadline;
    if (rawDeadline is String && rawDeadline.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(rawDeadline.trim());
      if (parsed != null) {
        deadline = DateTime(parsed.year, parsed.month, parsed.day);
      }
    }
    final rawLockedAt = configurations['legacy_locked_at'];
    final rate = configurations['legacy_default_rate_idr'];
    return LegacyMigrationSettings(
      appStartMonth: start ?? fallbackStart,
      isExplicitStart: start != null,
      isLocked: _isTrue(configurations['legacy_setup_locked']),
      lockedAtUtc: rawLockedAt is String
          ? DateTime.tryParse(rawLockedAt)?.toUtc()
          : null,
      disputeDeadline: deadline,
      defaultRateIdr: switch (rate) {
        final num n when n > 0 => n.toInt(),
        final String s => int.tryParse(s),
        _ => null,
      },
      noneConfirmed: _isTrue(configurations['legacy_none_confirmed']),
    );
  }

  static bool _isTrue(Object? v) => v == true || v == 'true';

  /// Parses `YYYY-MM` / `YYYY-MM-DD`; null when invalid.
  static BillingMonth? parseMonthOrNull(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})').firstMatch(raw.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    if (month < 1 || month > 12) return null;
    return BillingMonth(year, month);
  }
}

enum LegacyDisputeStatus {
  pending('pending'),
  approved('approved'),
  rejected('rejected');

  const LegacyDisputeStatus(this.apiValue);

  final String apiValue;

  static LegacyDisputeStatus fromApi(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'approved' => LegacyDisputeStatus.approved,
        'rejected' => LegacyDisputeStatus.rejected,
        _ => LegacyDisputeStatus.pending,
      };
}

/// A resident's objection to one month of the initial data (`ML-09`).
@immutable
class LegacyBillDispute {
  const LegacyBillDispute({
    required this.id,
    required this.complexId,
    required this.houseId,
    required this.billId,
    required this.submittedBy,
    required this.reason,
    this.proofPath,
    this.status = LegacyDisputeStatus.pending,
    this.decidedBy,
    this.decidedAtUtc,
    this.decisionNote,
    required this.createdAtUtc,
  });

  final String id;
  final String complexId;
  final String houseId;
  final String billId;
  final String submittedBy;
  final String reason;
  final String? proofPath;
  final LegacyDisputeStatus status;
  final String? decidedBy;
  final DateTime? decidedAtUtc;
  final String? decisionNote;
  final DateTime createdAtUtc;

  bool get isPending => status == LegacyDisputeStatus.pending;

  /// Null when the row lacks the ids it needs.
  static LegacyBillDispute? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final houseId = json['house_id'];
    final billId = json['bill_id'];
    if (id is! String || houseId is! String || billId is! String) {
      return null;
    }
    DateTime? ts(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toUtc() : null;
    return LegacyBillDispute(
      id: id,
      complexId: (json['complex_id'] as String?) ?? '',
      houseId: houseId,
      billId: billId,
      submittedBy: (json['submitted_by'] as String?) ?? '',
      reason: (json['reason'] as String?) ?? '',
      proofPath: json['proof_path'] as String?,
      status: LegacyDisputeStatus.fromApi(json['status'] as String?),
      decidedBy: json['decided_by'] as String?,
      decidedAtUtc: ts(json['decided_at']),
      decisionNote: json['decision_note'] as String?,
      createdAtUtc:
          ts(json['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  LegacyBillDispute copyWith({
    LegacyDisputeStatus? status,
    String? decidedBy,
    DateTime? decidedAtUtc,
    String? decisionNote,
  }) {
    return LegacyBillDispute(
      id: id,
      complexId: complexId,
      houseId: houseId,
      billId: billId,
      submittedBy: submittedBy,
      reason: reason,
      proofPath: proofPath,
      status: status ?? this.status,
      decidedBy: decidedBy ?? this.decidedBy,
      decidedAtUtc: decidedAtUtc ?? this.decidedAtUtc,
      decisionNote: decisionNote ?? this.decisionNote,
      createdAtUtc: createdAtUtc,
    );
  }
}

/// One cell of the yearly read-only matrix. Never carries a Rupiah amount.
enum YearlyHouseStatus {
  paid('paid'),
  paidLegacy('paid_legacy'),
  pending('pending'),
  underpaid('underpaid'),
  unpaid('unpaid'),
  exempt('exempt'),
  none('none');

  const YearlyHouseStatus(this.apiValue);

  final String apiValue;

  bool get isOwed =>
      this == YearlyHouseStatus.unpaid || this == YearlyHouseStatus.underpaid;

  static YearlyHouseStatus fromApi(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'paid' => YearlyHouseStatus.paid,
        'paid_legacy' => YearlyHouseStatus.paidLegacy,
        'pending' => YearlyHouseStatus.pending,
        'underpaid' => YearlyHouseStatus.underpaid,
        'unpaid' => YearlyHouseStatus.unpaid,
        'exempt' => YearlyHouseStatus.exempt,
        _ => YearlyHouseStatus.none,
      };

  /// Same rule as `get_yearly_house_status_matrix` on the server.
  static YearlyHouseStatus aggregate(Iterable<BillItem> monthBills) {
    final bills = monthBills.toList(growable: false);
    if (bills.isEmpty) return YearlyHouseStatus.none;
    if (bills.any((b) => b.status == BillStatus.pendingVerification)) {
      return YearlyHouseStatus.pending;
    }
    if (bills.any(
      (b) => b.status == BillStatus.unpaid && b.paidAmountIdr > 0,
    )) {
      return YearlyHouseStatus.underpaid;
    }
    if (bills.any((b) => b.status == BillStatus.unpaid)) {
      return YearlyHouseStatus.unpaid;
    }
    if (bills.every((b) => b.status == BillStatus.exempt)) {
      return YearlyHouseStatus.exempt;
    }
    if (bills.any((b) => b.origin == BillOrigin.legacyPrepaid)) {
      return YearlyHouseStatus.paidLegacy;
    }
    return YearlyHouseStatus.paid;
  }
}

@immutable
class YearlyHouseStatusRow {
  const YearlyHouseStatusRow({
    required this.houseId,
    required this.block,
    required this.number,
    required this.month,
    required this.status,
    this.gang = '',
    this.isPreApp = false,
  });

  final String houseId;
  final String block;
  final String number;
  final String gang;
  final BillingMonth month;
  final YearlyHouseStatus status;
  final bool isPreApp;

  static YearlyHouseStatusRow? fromJson(Map<String, dynamic> json) {
    final houseId = json['house_id'];
    final month = LegacyMigrationSettings.parseMonthOrNull(
      json['billing_month'],
    );
    if (houseId is! String || month == null) return null;
    return YearlyHouseStatusRow(
      houseId: houseId,
      block: (json['block'] as String?) ?? '',
      number: (json['number'] as String?) ?? '',
      gang: (json['gang'] as String?) ?? '',
      month: month,
      status: YearlyHouseStatus.fromApi(json['aggregate_status'] as String?),
      isPreApp: json['is_pre_app'] == true,
    );
  }
}

/// One month (or lump sum) of old data to save for a house.
@immutable
class LegacyBillInput {
  const LegacyBillInput({
    required this.origin,
    required this.amountIdr,
    this.month,
    this.paidAmountIdr = 0,
    this.note,
  }) : assert(origin != BillOrigin.routine);

  final BillOrigin origin;

  /// Null only for a lump sum (the server books it one month before start).
  final BillingMonth? month;
  final int amountIdr;
  final int paidAmountIdr;
  final String? note;

  String get kindApi => switch (origin) {
    BillOrigin.legacyLumpsum => 'lumpsum',
    BillOrigin.legacyPrepaid => 'prepaid',
    _ => 'arrears',
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': kindApi,
    if (month != null) 'month': month!.isoMonth,
    'amount_idr': amountIdr,
    if (paidAmountIdr > 0) 'paid_amount_idr': paidAmountIdr,
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
  };
}

/// One house in a batch save. Either [houseId] or [block] + [number].
@immutable
class LegacyHouseEntry {
  const LegacyHouseEntry({
    this.houseId,
    this.block,
    this.number,
    this.gang,
    this.status,
    required this.items,
  });

  final String? houseId;
  final String? block;
  final String? number;
  final String? gang;

  /// `occupied` / `rented` / `vacant` for a house created by the batch.
  final String? status;
  final List<LegacyBillInput> items;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (houseId != null) 'house_id': houseId,
    if (houseId == null && block != null) 'block': block,
    if (houseId == null && number != null) 'number': number,
    if (houseId == null && gang != null) 'gang': gang,
    if (houseId == null && status != null) 'status': status,
    'items': <Map<String, dynamic>>[for (final i in items) i.toJson()],
  };
}

@immutable
class LegacyConflict {
  const LegacyConflict({required this.code, this.houseId, this.month});

  final String code;
  final String? houseId;
  final BillingMonth? month;

  static LegacyConflict fromJson(Map<String, dynamic> json) => LegacyConflict(
    code: (json['code'] as String?) ?? 'CONFLICT',
    houseId: json['house_id'] as String?,
    month: LegacyMigrationSettings.parseMonthOrNull(json['month']),
  );
}

@immutable
class LegacySaveResult {
  const LegacySaveResult({
    this.houses = 0,
    this.housesCreated = 0,
    this.inserted = 0,
    this.updated = 0,
    this.skipped = 0,
    this.deleted = 0,
    this.conflicts = const <LegacyConflict>[],
  });

  final int houses;
  final int housesCreated;
  final int inserted;
  final int updated;
  final int skipped;
  final int deleted;
  final List<LegacyConflict> conflicts;

  factory LegacySaveResult.fromJson(Map<String, dynamic> json) {
    int n(String k) => (json[k] as num?)?.toInt() ?? 0;
    final raw = json['conflicts'];
    return LegacySaveResult(
      houses: n('houses'),
      housesCreated: n('houses_created'),
      inserted: n('inserted'),
      updated: n('updated'),
      skipped: n('skipped'),
      deleted: n('deleted'),
      conflicts: <LegacyConflict>[
        if (raw is List)
          for (final c in raw)
            if (c is Map) LegacyConflict.fromJson(Map<String, dynamic>.from(c)),
      ],
    );
  }
}

enum LegacyAdjustAction {
  exempt('exempt'),
  adjust('adjust'),
  delete('delete');

  const LegacyAdjustAction(this.apiValue);

  final String apiValue;
}

@immutable
class LegacyAdjustOutcome {
  const LegacyAdjustOutcome({
    required this.applied,
    this.pendingApproval = false,
    this.approvalId,
  });

  final bool applied;
  final bool pendingApproval;
  final String? approvalId;

  factory LegacyAdjustOutcome.fromJson(Map<String, dynamic> json) =>
      LegacyAdjustOutcome(
        applied: json['applied'] == true,
        pendingApproval: json['pending_approval'] == true,
        approvalId: json['approval_id'] as String?,
      );
}

/// Arrears of one house across every year (`ML-12`).
@immutable
class HouseArrearsSummary {
  const HouseArrearsSummary({
    required this.openMonths,
    required this.openIdr,
    required this.priorMonths,
    required this.priorIdr,
    required this.currentMonthOpen,
  });

  /// Due months (up to the current month, any year) still owed, oldest
  /// first.
  final List<BillingMonth> openMonths;
  final int openIdr;

  /// Owed months before [currentMonth] (previous periods), oldest first.
  final List<BillingMonth> priorMonths;
  final int priorIdr;

  /// The current month itself is still owed.
  final bool currentMonthOpen;

  bool get hasAnyOpen => openMonths.isNotEmpty;
  bool get hasPrior => priorMonths.isNotEmpty;

  static const HouseArrearsSummary empty = HouseArrearsSummary(
    openMonths: <BillingMonth>[],
    openIdr: 0,
    priorMonths: <BillingMonth>[],
    priorIdr: 0,
    currentMonthOpen: false,
  );

  /// Builds the summary from one house's bills.
  factory HouseArrearsSummary.fromBills(
    Iterable<BillItem> houseBills, {
    required BillingMonth currentMonth,
  }) {
    final openByMonth = <BillingMonth, int>{};
    for (final b in houseBills) {
      // Months not due yet (bills issued ahead) are not arrears.
      if (!b.isOpen || b.month.isAfter(currentMonth)) continue;
      openByMonth.update(
        b.month,
        (v) => v + b.remainingIdr,
        ifAbsent: () => b.remainingIdr,
      );
    }
    final months = openByMonth.keys.toList()..sort();
    final prior = months.where((m) => m.isBefore(currentMonth)).toList();
    return HouseArrearsSummary(
      openMonths: months,
      openIdr: openByMonth.values.fold(0, (a, b) => a + b),
      priorMonths: prior,
      priorIdr: prior.fold(0, (a, m) => a + openByMonth[m]!),
      currentMonthOpen: openByMonth.containsKey(currentMonth),
    );
  }
}
