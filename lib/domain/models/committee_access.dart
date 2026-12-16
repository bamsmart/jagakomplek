import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// One pengurus as shown on the "Akses pengurus" card (F-11).
@immutable
class CommitteeAccessMember {
  const CommitteeAccessMember({
    required this.userId,
    required this.fullName,
    required this.positions,
    required this.canManage,
    this.isMe = false,
  });

  final String userId;
  final String fullName;
  final List<CommitteePosition> positions;

  /// True when this person may manage every pengurus feature. Pemeriksa Kas
  /// only when the complex turned on "pemeriksa kas ikut mengatur".
  final bool canManage;
  final bool isMe;

  String get positionsLabel => positions.map((p) => p.label).join(', ');
}

/// A pending proposal to stop someone's pengurus access (F-11). It only takes
/// effect after another pengurus approves it, within 7 days. Removing the
/// ketua needs two approvals and then waits 48 hours, during which the ketua
/// can cancel it with a reason (AB-21).
@immutable
class CommitteeRemovalRequest {
  const CommitteeRemovalRequest({
    required this.id,
    required this.targetUserId,
    required this.targetName,
    required this.requestedByUserId,
    required this.requestedByName,
    required this.reason,
    this.expiresAtUtc,
    this.approvalsRequired = 1,
    this.approvalsCount = 0,
    this.approvedByMe = false,
    this.targetIsKetua = false,
    this.effectiveAtUtc,
  });

  factory CommitteeRemovalRequest.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String) {
      throw const FormatException(
        'Format respon list_committee_removal_requests tidak valid',
      );
    }
    final expires = json['expires_at'];
    final effective = json['effective_at'];
    return CommitteeRemovalRequest(
      id: id,
      targetUserId: (json['target_user_id'] as String?) ?? '',
      targetName: (json['target_name'] as String?) ?? 'Pengurus',
      requestedByUserId: (json['requested_by'] as String?) ?? '',
      requestedByName: (json['requested_by_name'] as String?) ?? 'Pengurus',
      reason: (json['reason'] as String?) ?? '',
      expiresAtUtc: expires is String
          ? DateTime.tryParse(expires)?.toUtc()
          : null,
      approvalsRequired: (json['approvals_required'] as num?)?.toInt() ?? 1,
      approvalsCount: (json['approvals_count'] as num?)?.toInt() ?? 0,
      approvedByMe: json['approved_by_me'] == true,
      targetIsKetua: json['target_is_ketua'] == true,
      effectiveAtUtc: effective is String
          ? DateTime.tryParse(effective)?.toUtc()
          : null,
    );
  }

  final String id;
  final String targetUserId;
  final String targetName;
  final String requestedByUserId;
  final String requestedByName;
  final String reason;
  final DateTime? expiresAtUtc;
  final int approvalsRequired;
  final int approvalsCount;
  final bool approvedByMe;
  final bool targetIsKetua;

  /// Set once enough pengurus approved a ketua removal: it takes effect at
  /// this time unless the ketua cancels it first.
  final DateTime? effectiveAtUtc;

  bool get isWaitingPeriod => effectiveAtUtc != null;

  /// Whether one more approval finishes the approvals (for the snackbar).
  bool get isLastApprovalNeeded => approvalsCount + 1 >= approvalsRequired;
}
