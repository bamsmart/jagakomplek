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
/// effect after a second pengurus approves it, within 7 days.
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
  });

  factory CommitteeRemovalRequest.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String) {
      throw const FormatException(
        'Format respon list_committee_removal_requests tidak valid',
      );
    }
    final expires = json['expires_at'];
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
    );
  }

  final String id;
  final String targetUserId;
  final String targetName;
  final String requestedByUserId;
  final String requestedByName;
  final String reason;
  final DateTime? expiresAtUtc;
}
