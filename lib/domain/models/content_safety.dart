import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';

/// Tanggal berlaku `web/syarat-penggunaan.html`. Naikkan bila isinya berubah,
/// supaya pengguna diminta menyetujui lagi.
const String currentTermsVersion = '2026-12-24';

enum ContentReportTarget {
  complaint('complaint'),
  complaintAuthor('complaint_author'),
  announcement('announcement');

  const ContentReportTarget(this.serverCode);
  final String serverCode;

  static ContentReportTarget fromServer(Object? raw) => values.firstWhere(
    (t) => t.serverCode == raw,
    orElse: () => ContentReportTarget.complaint,
  );
}

enum ContentReportReason {
  pornography('pornografi'),
  violence('kekerasan'),
  hate('kebencian'),
  scam('penipuan'),
  personalData('data_pribadi'),
  other('lainnya');

  const ContentReportReason(this.serverCode);
  final String serverCode;

  static ContentReportReason fromServer(Object? raw) => values.firstWhere(
    (r) => r.serverCode == raw,
    orElse: () => ContentReportReason.other,
  );
}

/// Laporan yang menunggu keputusan pengurus. Nama pelapor tidak dikirim server.
@immutable
class ContentReport {
  const ContentReport({
    required this.id,
    required this.target,
    required this.targetId,
    required this.authorName,
    required this.reason,
    required this.note,
    required this.excerpt,
    required this.createdAtWib,
  });

  factory ContentReport.fromJson(Map<String, dynamic> json) => ContentReport(
    id: (json['report_id'] as String?) ?? '',
    target: ContentReportTarget.fromServer(json['target_type']),
    targetId: (json['target_id'] as String?) ?? '',
    authorName: (json['author_name'] as String?) ?? '',
    reason: ContentReportReason.fromServer(json['reason']),
    note: (json['note'] as String?) ?? '',
    excerpt: (json['excerpt'] as String?) ?? '',
    createdAtWib: WibDateTime.toWib(
      DateTime.tryParse((json['created_at'] as String?) ?? '') ??
          DateTime.now(),
    ),
  );

  final String id;
  final ContentReportTarget target;
  final String targetId;
  final String authorName;
  final ContentReportReason reason;
  final String note;
  final String excerpt;
  final DateTime createdAtWib;
}

@immutable
class BlockedUser {
  const BlockedUser({required this.userId, required this.name});

  final String userId;
  final String name;
}

@immutable
class ContentSafetyState {
  const ContentSafetyState({
    this.acceptedTerms = const <String>{},
    this.blocked = const <BlockedUser>[],
  });

  factory ContentSafetyState.fromJson(Map<String, dynamic> json) {
    final terms = json['accepted_terms'];
    final blocked = json['blocked'];
    return ContentSafetyState(
      acceptedTerms: <String>{if (terms is List) ...terms.whereType<String>()},
      blocked: <BlockedUser>[
        if (blocked is List)
          for (final b in blocked)
            if (b is Map && b['user_id'] is String)
              BlockedUser(
                userId: b['user_id'] as String,
                name: (b['name'] as String?) ?? '',
              ),
      ],
    );
  }

  final Set<String> acceptedTerms;
  final List<BlockedUser> blocked;

  bool get hasAcceptedCurrentTerms =>
      acceptedTerms.contains(currentTermsVersion);
  bool isBlocked(String userId) => blocked.any((b) => b.userId == userId);

  ContentSafetyState copyWith({
    Set<String>? acceptedTerms,
    List<BlockedUser>? blocked,
  }) => ContentSafetyState(
    acceptedTerms: acceptedTerms ?? this.acceptedTerms,
    blocked: blocked ?? this.blocked,
  );
}
