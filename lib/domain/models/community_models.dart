import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';

enum ComplaintCategory {
  lampuJalan,
  sampah,
  jalanRusak,
  keamanan,
  lainnya;

  String get label => switch (this) {
    ComplaintCategory.lampuJalan => 'Lampu jalan',
    ComplaintCategory.sampah => 'Sampah',
    ComplaintCategory.jalanRusak => 'Jalan rusak',
    ComplaintCategory.keamanan => 'Keamanan',
    ComplaintCategory.lainnya => 'Lainnya',
  };
}

enum ComplaintStatus {
  received,
  inProgress,
  resolved,
  rejected;

  String get label => switch (this) {
    ComplaintStatus.received => 'Diterima',
    ComplaintStatus.inProgress => 'Diproses',
    ComplaintStatus.resolved => 'Selesai',
    ComplaintStatus.rejected => 'Ditolak',
  };
}

/// Pemeriksaan foto keluhan warga oleh pengurus (0134).
enum PhotoModeration {
  none,
  pending,
  approved,
  rejected;

  /// Server lama belum mengirim kolomnya; fotonya dianggap boleh tampil.
  static PhotoModeration fromServer(Object? raw) => switch (raw) {
    'pending' => PhotoModeration.pending,
    'rejected' => PhotoModeration.rejected,
    'none' => PhotoModeration.none,
    _ => PhotoModeration.approved,
  };
}

enum EmergencyType { maling, kebakaran, medis, lainnya }

enum EmergencyStatus {
  sending,
  sent,
  guardResponding,
  resolved,
  falseAlarmCancelled,
  failed,
}

enum GuestVisitStatus {
  pendingGuard,
  pendingResident,
  allowed,
  rejected,
  checkedOut,
  expired,
}

enum PackageStatus { atPost, unclearTarget, pickedUp, returned }

@immutable
class ComplaintHistoryItem {
  const ComplaintHistoryItem({
    required this.status,
    required this.actorName,
    required this.atWib,
    required this.note,
  });

  final ComplaintStatus status;
  final String actorName;
  final DateTime atWib;
  final String note;
}

@immutable
class Complaint {
  const Complaint({
    required this.id,
    required this.complexId,
    required this.houseId,
    required this.houseLabel,
    required this.reporterUserId,
    required this.category,
    required this.description,
    required this.isAnonymous,
    required this.status,
    required this.createdAtWib,
    this.locationLabel,
    this.hasBeforePhoto = true,
    this.hasAfterPhoto = false,
    this.beforePhotoBytes,
    this.afterPhotoBytes,
    this.beforePhotoPath,
    this.afterPhotoPath,
    this.assignedGuardId,
    this.assignedGuardName,
    this.mergedIntoComplaintId,
    this.history = const <ComplaintHistoryItem>[],
    this.beforePhotoModeration = PhotoModeration.approved,
    this.isHidden = false,
  });

  final String id;
  final String complexId;
  final String houseId;
  final String houseLabel;
  final String reporterUserId;
  final ComplaintCategory category;
  final String description;
  final bool isAnonymous;
  final ComplaintStatus status;
  final DateTime createdAtWib;
  final String? locationLabel;
  final bool hasBeforePhoto;
  final bool hasAfterPhoto;
  final Uint8List? beforePhotoBytes;
  final Uint8List? afterPhotoBytes;
  final String? beforePhotoPath;
  final String? afterPhotoPath;
  final String? assignedGuardId;
  final String? assignedGuardName;
  final String? mergedIntoComplaintId;
  final List<ComplaintHistoryItem> history;
  final PhotoModeration beforePhotoModeration;

  /// Hanya terlihat pengirim, pengurus, dan satpam.
  final bool isHidden;

  /// Ada foto dari pelapor yang menunggu diperiksa pengurus. Keluhan tanpa
  /// nama tidak terlihat warga lain, jadi fotonya tidak perlu diperiksa.
  bool get needsPhotoReview =>
      hasBeforePhoto &&
      !isAnonymous &&
      beforePhotoModeration == PhotoModeration.pending;

  String get visibleHouseLabel => isAnonymous ? 'Anonim' : houseLabel;

  /// Keluhan setelah fotonya ditolak pengurus: fotonya hilang.
  Complaint withRejectedPhoto() => Complaint(
    id: id,
    complexId: complexId,
    houseId: houseId,
    houseLabel: houseLabel,
    reporterUserId: reporterUserId,
    category: category,
    description: description,
    isAnonymous: isAnonymous,
    status: status,
    createdAtWib: createdAtWib,
    locationLabel: locationLabel,
    hasBeforePhoto: false,
    hasAfterPhoto: hasAfterPhoto,
    afterPhotoBytes: afterPhotoBytes,
    afterPhotoPath: afterPhotoPath,
    assignedGuardId: assignedGuardId,
    assignedGuardName: assignedGuardName,
    mergedIntoComplaintId: mergedIntoComplaintId,
    history: history,
    beforePhotoModeration: PhotoModeration.rejected,
    isHidden: isHidden,
  );

  Complaint copyWith({
    String? id,
    ComplaintStatus? status,
    bool? hasAfterPhoto,
    Uint8List? beforePhotoBytes,
    Uint8List? afterPhotoBytes,
    String? beforePhotoPath,
    String? afterPhotoPath,
    String? assignedGuardId,
    String? assignedGuardName,
    String? mergedIntoComplaintId,
    List<ComplaintHistoryItem>? history,
    PhotoModeration? beforePhotoModeration,
    bool? isHidden,
  }) {
    return Complaint(
      id: id ?? this.id,
      complexId: complexId,
      houseId: houseId,
      houseLabel: houseLabel,
      reporterUserId: reporterUserId,
      category: category,
      description: description,
      isAnonymous: isAnonymous,
      status: status ?? this.status,
      createdAtWib: createdAtWib,
      locationLabel: locationLabel,
      hasBeforePhoto: hasBeforePhoto,
      hasAfterPhoto: hasAfterPhoto ?? this.hasAfterPhoto,
      beforePhotoBytes: beforePhotoBytes ?? this.beforePhotoBytes,
      afterPhotoBytes: afterPhotoBytes ?? this.afterPhotoBytes,
      beforePhotoPath: beforePhotoPath ?? this.beforePhotoPath,
      afterPhotoPath: afterPhotoPath ?? this.afterPhotoPath,
      assignedGuardId: assignedGuardId ?? this.assignedGuardId,
      assignedGuardName: assignedGuardName ?? this.assignedGuardName,
      mergedIntoComplaintId:
          mergedIntoComplaintId ?? this.mergedIntoComplaintId,
      history: history ?? this.history,
      beforePhotoModeration:
          beforePhotoModeration ?? this.beforePhotoModeration,
      isHidden: isHidden ?? this.isHidden,
    );
  }
}

@immutable
class Announcement {
  const Announcement({
    required this.id,
    required this.complexId,
    required this.title,
    required this.body,
    required this.publishedAtWib,
    required this.publishedByName,
    this.targetBlocks = const <String>[],
    this.eventAtWib,
    this.isImportant = false,
    this.readHouseIds = const <String>{},
    this.hasSensitiveContent = false,
    this.isHeld = false,
    this.version = 1,
  });

  final String id;
  final String complexId;
  final String title;
  final String body;
  final DateTime publishedAtWib;
  final String publishedByName;

  /// Blocks that get this announcement; empty means every resident.
  final List<String> targetBlocks;

  /// When the event starts. Null for an ordinary announcement.
  final DateTime? eventAtWib;
  final bool isImportant;
  final Set<String> readHouseIds;

  /// AB-24: the text holds a link or a long number (account, phone). Residents
  /// see a warning under it.
  final bool hasSensitiveContent;

  /// AB-24: waiting for a second committee member's approval; not yet sent
  /// to residents.
  final bool isHeld;

  /// Goes up when an edit is sent to residents again, which makes the
  /// announcement unread. A quiet edit keeps the version.
  final int version;

  /// True once the event time is over. Ordinary announcements never pass.
  bool hasPassed(DateTime nowWib) =>
      eventAtWib != null && !eventAtWib!.isAfter(nowWib);

  bool isForAnyBlock(Set<String> blocks) =>
      targetBlocks.isEmpty || targetBlocks.any(blocks.contains);

  Announcement copyWith({String? id, Set<String>? readHouseIds, bool? isHeld}) {
    return Announcement(
      id: id ?? this.id,
      complexId: complexId,
      title: title,
      body: body,
      publishedAtWib: publishedAtWib,
      publishedByName: publishedByName,
      targetBlocks: targetBlocks,
      eventAtWib: eventAtWib,
      isImportant: isImportant,
      readHouseIds: readHouseIds ?? this.readHouseIds,
      hasSensitiveContent: hasSensitiveContent,
      isHeld: isHeld ?? this.isHeld,
      version: version,
    );
  }
}

/// Server answer to `update_announcement`.
@immutable
class AnnouncementUpdateResult {
  const AnnouncementUpdateResult({
    this.needsApproval = false,
    this.pushSent = false,
  });

  /// The new text holds a link or long number: residents keep seeing the old
  /// text until a second committee member approves.
  final bool needsApproval;

  /// Residents got a notification for this edit.
  final bool pushSent;
}

/// AB-24: server answer to `publish_announcement`.
@immutable
class PublishedAnnouncement {
  const PublishedAnnouncement({required this.id, this.needsApproval = false});

  final String id;

  /// The announcement holds a link or long number and waits for a second
  /// committee member before residents get it.
  final bool needsApproval;
}

@immutable
class EmergencyAlert {
  const EmergencyAlert({
    required this.id,
    required this.houseId,
    required this.houseLabel,
    required this.triggeredAtWib,
    required this.status,
    this.incidentType,
    this.respondingGuardName,
    this.respondedAtWib,
    this.resolutionNote,
  });

  final String id;
  final String houseId;
  final String houseLabel;
  final DateTime triggeredAtWib;
  final EmergencyStatus status;
  final EmergencyType? incidentType;
  final String? respondingGuardName;
  final DateTime? respondedAtWib;
  final String? resolutionNote;

  EmergencyAlert copyWith({
    String? id,
    EmergencyType? incidentType,
    EmergencyStatus? status,
    String? respondingGuardName,
    DateTime? respondedAtWib,
    String? resolutionNote,
  }) {
    return EmergencyAlert(
      id: id ?? this.id,
      houseId: houseId,
      houseLabel: houseLabel,
      triggeredAtWib: triggeredAtWib,
      status: status ?? this.status,
      incidentType: incidentType ?? this.incidentType,
      respondingGuardName: respondingGuardName ?? this.respondingGuardName,
      respondedAtWib: respondedAtWib ?? this.respondedAtWib,
      resolutionNote: resolutionNote ?? this.resolutionNote,
    );
  }
}

@immutable
class ComplexLink {
  const ComplexLink({
    required this.id,
    required this.category,
    required this.title,
    required this.targetValue,
    this.subtitle,
  });

  final String id;
  final String category; // cctv, whatsapp, sosmed, emergency_number
  final String title;
  final String targetValue;
  final String? subtitle;
}

@immutable
class GuestVisit {
  const GuestVisit({
    required this.id,
    required this.guestName,
    required this.targetHouseId,
    required this.targetHouseLabel,
    required this.purpose,
    required this.visitorCount,
    required this.status,
    required this.createdAtWib,
    this.plateNormalized,
    this.isOvernight = false,
  });

  final String id;
  final String guestName;
  final String targetHouseId;
  final String targetHouseLabel;
  final String purpose;
  final int visitorCount;
  final GuestVisitStatus status;
  final DateTime createdAtWib;
  final String? plateNormalized;
  final bool isOvernight;

  static String normalizePlate(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();
}

@immutable
class PackageItem {
  const PackageItem({
    required this.id,
    required this.houseId,
    required this.houseLabel,
    required this.recipientName,
    required this.pickupCode,
    required this.status,
    required this.receivedAtWib,
    this.isPerishable = false,
    this.isDamaged = false,
  });

  final String id;
  final String houseId;
  final String houseLabel;
  final String recipientName;
  final String pickupCode;
  final PackageStatus status;
  final DateTime receivedAtWib;
  final bool isPerishable;
  final bool isDamaged;
}

@immutable
class LogbookEntry {
  const LogbookEntry({
    required this.id,
    required this.guardName,
    required this.entryType,
    required this.notes,
    required this.occurredAtWib,
    this.inventorySummary,
    this.isConfidential = false,
  });

  final String id;
  final String guardName;
  final String entryType;
  final String notes;
  final DateTime occurredAtWib;
  final String? inventorySummary;
  final bool isConfidential;
}

@immutable
class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.occurredAtWib,
    required this.actorName,
    required this.module,
    required this.action,
    required this.oldValue,
    required this.newValue,
    this.actorUserId,
    this.targetTable,
    this.targetId,
    this.oldData,
    this.newData,
  });

  final String id;
  final DateTime occurredAtWib;
  final String actorName;
  final String module;
  final String action;
  final String oldValue;
  final String newValue;

  /// 0119: data mentah dari server, supaya layar bisa menampilkan hanya kolom
  /// yang berubah dengan label yang terbaca (lihat audit_log_format.dart).
  final String? actorUserId;
  final String? targetTable;
  final String? targetId;
  final Map<String, Object?>? oldData;
  final Map<String, Object?>? newData;
}

@immutable
class AppFeedbackItem {
  const AppFeedbackItem({
    required this.id,
    required this.houseLabel,
    required this.category,
    required this.satisfactionScore,
    required this.description,
    required this.submittedAtWib,
    this.isResolved = false,
  });

  final String id;
  final String houseLabel;
  final String category; // Masalah aplikasi / Saran fitur / Survei
  final int satisfactionScore; // 1..5
  final String description;
  final DateTime submittedAtWib;
  final bool isResolved;

  AppFeedbackItem copyWith({bool? isResolved}) {
    return AppFeedbackItem(
      id: id,
      houseLabel: houseLabel,
      category: category,
      satisfactionScore: satisfactionScore,
      description: description,
      submittedAtWib: submittedAtWib,
      isResolved: isResolved ?? this.isResolved,
    );
  }
}

@immutable
class AccountReconciliation {
  const AccountReconciliation({
    required this.id,
    required this.periodMonth,
    required this.accountId,
    required this.accountLabel,
    required this.bankStatementBalanceIdr,
    required this.appBalanceIdr,
    required this.hasPhysicalCashPhoto,
    this.cashPhotoBytes,
    this.photoStoragePath,
    this.varianceNote,
    this.auditorCheckedBy,
    this.checkedAtWib,
  });

  final String id;
  final BillingMonth periodMonth;
  final String accountId;
  final String accountLabel;
  final int bankStatementBalanceIdr;
  final int appBalanceIdr;
  final bool hasPhysicalCashPhoto;
  final Uint8List? cashPhotoBytes;

  /// Path of the balance photo in the private `expense-receipts` bucket.
  final String? photoStoragePath;
  final String? varianceNote;
  final String? auditorCheckedBy;
  final DateTime? checkedAtWib;

  int get varianceIdr => bankStatementBalanceIdr - appBalanceIdr;

  AccountReconciliation copyWith({
    String? id,
    int? bankStatementBalanceIdr,
    bool? hasPhysicalCashPhoto,
    Uint8List? cashPhotoBytes,
    String? varianceNote,
    String? auditorCheckedBy,
    DateTime? checkedAtWib,
  }) {
    return AccountReconciliation(
      id: id ?? this.id,
      periodMonth: periodMonth,
      accountId: accountId,
      accountLabel: accountLabel,
      bankStatementBalanceIdr:
          bankStatementBalanceIdr ?? this.bankStatementBalanceIdr,
      appBalanceIdr: appBalanceIdr,
      hasPhysicalCashPhoto: hasPhysicalCashPhoto ?? this.hasPhysicalCashPhoto,
      cashPhotoBytes: cashPhotoBytes ?? this.cashPhotoBytes,
      photoStoragePath: photoStoragePath,
      varianceNote: varianceNote ?? this.varianceNote,
      auditorCheckedBy: auditorCheckedBy ?? this.auditorCheckedBy,
      checkedAtWib: checkedAtWib ?? this.checkedAtWib,
    );
  }
}
