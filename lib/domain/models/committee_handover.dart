import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Status serah terima jabatan (migrasi 0078, `committee_handovers.status`).
enum HandoverStatus {
  menungguPenerus('menunggu_penerus'),
  ditolak('ditolak'),
  diterima('diterima'),
  menungguSaldo('menunggu_saldo'),
  menungguKonfirmasiSaldo('menunggu_konfirmasi_saldo'),
  menungguPenjelasan('menunggu_penjelasan'),
  siapSelesai('siap_selesai'),
  selesai('selesai'),
  selesaiPaksa('selesai_paksa'),
  dibatalkan('dibatalkan'),
  kedaluwarsa('kedaluwarsa');

  const HandoverStatus(this.serverCode);

  final String serverCode;

  static HandoverStatus fromServer(String? code) {
    for (final s in HandoverStatus.values) {
      if (s.serverCode == code) return s;
    }
    return HandoverStatus.menungguPenerus;
  }

  /// Masih berjalan (bisa dibatalkan atau dilanjutkan).
  bool get isActive => switch (this) {
    HandoverStatus.menungguPenerus ||
    HandoverStatus.diterima ||
    HandoverStatus.menungguSaldo ||
    HandoverStatus.menungguKonfirmasiSaldo ||
    HandoverStatus.menungguPenjelasan ||
    HandoverStatus.siapSelesai => true,
    _ => false,
  };

  bool get isDone =>
      this == HandoverStatus.selesai || this == HandoverStatus.selesaiPaksa;

  /// Langkah saldo: pengurus lama mencatat, penerus mengonfirmasi.
  bool get isBalanceStep =>
      this == HandoverStatus.menungguSaldo ||
      this == HandoverStatus.menungguKonfirmasiSaldo;
}

/// Posisi pengguna saat ini terhadap satu serah terima.
enum HandoverSide {
  /// Yang menyerahkan jabatan.
  from,

  /// Penerus.
  to,

  /// Pengurus lain yang ikut melihat.
  committee;

  static HandoverSide fromServer(String? code) => switch (code) {
    'from' => HandoverSide.from,
    'to' => HandoverSide.to,
    _ => HandoverSide.committee,
  };
}

int _int(Object? v) => switch (v) {
  final int i => i,
  final num n => n.toInt(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

int? _intOrNull(Object? v) => v == null ? null : _int(v);

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toUtc() : null;

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

/// Satu rekening atau kas tunai yang ikut diserahkan.
@immutable
class HandoverAccountLine {
  const HandoverAccountLine({
    required this.accountId,
    required this.label,
    required this.isCash,
    required this.appBalanceIdr,
    this.toAccountId,
    this.toLabel,
    this.transferredIdr,
    this.hasProof = false,
    this.recordedAt,
    this.receivedIdr,
    this.confirmedAt,
    this.varianceIdr,
    this.needsExplanation = false,
    this.varianceNote,
  });

  factory HandoverAccountLine.fromJson(Map<String, dynamic> json) {
    return HandoverAccountLine(
      accountId: json['account_id'] as String? ?? '',
      label: json['label'] as String? ?? '-',
      isCash: json['is_cash'] == true,
      appBalanceIdr: _int(json['app_balance_idr']),
      toAccountId: _str(json['to_account_id']),
      toLabel: _str(json['to_label']),
      transferredIdr: _intOrNull(json['transferred_idr']),
      hasProof: json['has_proof'] == true,
      recordedAt: _date(json['recorded_at']),
      receivedIdr: _intOrNull(json['received_idr']),
      confirmedAt: _date(json['confirmed_at']),
      varianceIdr: _intOrNull(json['variance_idr']),
      needsExplanation: json['needs_explanation'] == true,
      varianceNote: _str(json['variance_note']),
    );
  }

  final String accountId;
  final String label;
  final bool isCash;
  final int appBalanceIdr;
  final String? toAccountId;
  final String? toLabel;
  final int? transferredIdr;
  final bool hasProof;
  final DateTime? recordedAt;
  final int? receivedIdr;
  final DateTime? confirmedAt;
  final int? varianceIdr;
  final bool needsExplanation;
  final String? varianceNote;

  bool get isRecorded => recordedAt != null;
  bool get isConfirmed => confirmedAt != null;

  /// Selisih yang masih menunggu penjelasan pengurus lama.
  bool get awaitsExplanation => needsExplanation && varianceNote == null;
}

@immutable
class HandoverSuccessorAccount {
  const HandoverSuccessorAccount({
    required this.accountId,
    required this.label,
  });

  factory HandoverSuccessorAccount.fromJson(Map<String, dynamic> json) =>
      HandoverSuccessorAccount(
        accountId: json['account_id'] as String? ?? '',
        label: json['label'] as String? ?? '-',
      );

  final String accountId;
  final String label;
}

/// Ringkasan laporan serah terima (§3.7 use case).
@immutable
class HandoverReport {
  const HandoverReport({
    this.totalBalanceIdr = 0,
    this.pendingPaymentsCount = 0,
    this.pendingPaymentsIdr = 0,
    this.pendingExpensesCount = 0,
    this.pendingCashAdvancesCount = 0,
    this.openComplaintsAssignedCount = 0,
    this.housesInArrearsCount = 0,
    this.lastReconciliationAt,
  });

  factory HandoverReport.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const HandoverReport();
    return HandoverReport(
      totalBalanceIdr: _int(json['total_balance_idr']),
      pendingPaymentsCount: _int(json['pending_payments_count']),
      pendingPaymentsIdr: _int(json['pending_payments_idr']),
      pendingExpensesCount: _int(json['pending_expenses_count']),
      pendingCashAdvancesCount: _int(json['pending_cash_advances_count']),
      openComplaintsAssignedCount: _int(json['open_complaints_assigned_count']),
      housesInArrearsCount: _int(json['houses_in_arrears_count']),
      lastReconciliationAt: _date(json['last_reconciliation_at']),
    );
  }

  final int totalBalanceIdr;
  final int pendingPaymentsCount;
  final int pendingPaymentsIdr;
  final int pendingExpensesCount;
  final int pendingCashAdvancesCount;
  final int openComplaintsAssignedCount;
  final int housesInArrearsCount;
  final DateTime? lastReconciliationAt;
}

/// Satu serah terima jabatan, seperti dikirim `list_my_handovers`.
@immutable
class CommitteeHandover {
  const CommitteeHandover({
    required this.id,
    required this.position,
    required this.roleLabel,
    required this.status,
    required this.fromUserId,
    required this.fromName,
    required this.toUserId,
    required this.toName,
    required this.side,
    this.note,
    this.createdAt,
    this.expiresAt,
    this.responseReason,
    this.cancelReason,
    this.completedAt,
    this.willEndAuditor = false,
    this.varianceToleranceIdr = 10000,
    this.report = const HandoverReport(),
    this.accounts = const <HandoverAccountLine>[],
    this.successorAccounts = const <HandoverSuccessorAccount>[],
  });

  factory CommitteeHandover.fromJson(Map<String, dynamic> json) {
    final rawAccounts = json['accounts'];
    final rawSuccessor = json['successor_accounts'];
    final rawReport = json['report'];
    return CommitteeHandover(
      id: json['id'] as String? ?? '',
      position: CommitteePosition.fromServerCode(json['role_code'] as String?),
      roleLabel: json['role_label'] as String? ?? 'Pengurus',
      status: HandoverStatus.fromServer(json['status'] as String?),
      fromUserId: json['from_user_id'] as String? ?? '',
      fromName: json['from_name'] as String? ?? '-',
      toUserId: _str(json['to_user_id']),
      toName: json['to_name'] as String? ?? '-',
      side: HandoverSide.fromServer(json['my_side'] as String?),
      note: _str(json['note']),
      createdAt: _date(json['created_at']),
      expiresAt: _date(json['expires_at']),
      responseReason: _str(json['response_reason']),
      cancelReason: _str(json['cancel_reason']),
      completedAt: _date(json['completed_at']),
      willEndAuditor: json['will_end_auditor'] == true,
      varianceToleranceIdr: json['variance_tolerance_idr'] == null
          ? 10000
          : _int(json['variance_tolerance_idr']),
      report: HandoverReport.fromJson(
        rawReport is Map ? Map<String, dynamic>.from(rawReport) : null,
      ),
      accounts: rawAccounts is List
          ? rawAccounts
                .whereType<Map<dynamic, dynamic>>()
                .map(
                  (e) => HandoverAccountLine.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <HandoverAccountLine>[],
      successorAccounts: rawSuccessor is List
          ? rawSuccessor
                .whereType<Map<dynamic, dynamic>>()
                .map(
                  (e) => HandoverSuccessorAccount.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <HandoverSuccessorAccount>[],
    );
  }

  final String id;
  final CommitteePosition? position;
  final String roleLabel;
  final HandoverStatus status;
  final String fromUserId;
  final String fromName;
  final String? toUserId;
  final String toName;
  final HandoverSide side;
  final String? note;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String? responseReason;
  final String? cancelReason;
  final DateTime? completedAt;
  final bool willEndAuditor;
  final int varianceToleranceIdr;
  final HandoverReport report;
  final List<HandoverAccountLine> accounts;
  final List<HandoverSuccessorAccount> successorAccounts;

  bool get hasMoney => accounts.isNotEmpty;
  bool get hasBankLines => accounts.any((a) => !a.isCash);

  /// Penerus perlu mendaftarkan rekening sebelum saldo bisa dipindah.
  bool get needsSuccessorAccount =>
      status.isBalanceStep && hasBankLines && successorAccounts.isEmpty;

  /// Ada saldo yang sudah dikonfirmasi penerus: tidak bisa dibatalkan lagi.
  bool get balanceMoved => accounts.any(
    (a) => a.isConfirmed && (a.receivedIdr ?? 0) > 0 && !a.isCash,
  );

  int get totalAppBalanceIdr =>
      accounts.fold<int>(0, (sum, a) => sum + a.appBalanceIdr);

  CommitteeHandover copyWith({
    HandoverStatus? status,
    String? cancelReason,
    String? responseReason,
  }) {
    return CommitteeHandover(
      id: id,
      position: position,
      roleLabel: roleLabel,
      status: status ?? this.status,
      fromUserId: fromUserId,
      fromName: fromName,
      toUserId: toUserId,
      toName: toName,
      side: side,
      note: note,
      createdAt: createdAt,
      expiresAt: expiresAt,
      responseReason: responseReason ?? this.responseReason,
      cancelReason: cancelReason ?? this.cancelReason,
      completedAt: completedAt,
      willEndAuditor: willEndAuditor,
      varianceToleranceIdr: varianceToleranceIdr,
      report: report,
      accounts: accounts,
      successorAccounts: successorAccounts,
    );
  }
}

/// Calon penerus untuk satu jabatan (`list_handover_candidates`).
@immutable
class HandoverCandidate {
  const HandoverCandidate({
    required this.userId,
    required this.fullName,
    this.houseLabel,
    this.positions = const <CommitteePosition>[],
    this.auditorConflict = false,
    this.willEndAuditor = false,
  });

  factory HandoverCandidate.fromJson(Map<String, dynamic> json) {
    final raw = json['positions'];
    return HandoverCandidate(
      userId: json['user_id'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '-',
      houseLabel: _str(json['house_label']),
      positions: raw is List
          ? raw
                .whereType<String>()
                .map(CommitteePosition.fromServerCode)
                .whereType<CommitteePosition>()
                .toList()
          : const <CommitteePosition>[],
      auditorConflict: json['auditor_conflict'] == true,
      willEndAuditor: json['will_end_auditor'] == true,
    );
  }

  final String userId;
  final String fullName;
  final String? houseLabel;
  final List<CommitteePosition> positions;

  /// Tidak boleh dipilih: pengurus pengelola tidak boleh jadi pemeriksa kas.
  final bool auditorConflict;

  /// Bila menerima, jabatan pemeriksa kasnya berakhir (K2).
  final bool willEndAuditor;
}
