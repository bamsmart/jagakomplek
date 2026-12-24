import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';

/// Moderasi foto, laporan, blokir, dan persetujuan syarat (0134). Setiap aksi
/// menunggu jawaban server dulu, baru mengubah data di layar.
abstract interface class ContentSafetyBackend {
  Future<AppResult<void>> load();
  Future<AppResult<void>> acceptTerms();
  Future<AppResult<void>> moderatePhoto(
    Complaint complaint, {
    required bool approve,
  });
  Future<AppResult<void>> report({
    required ContentReportTarget target,
    required String targetId,
    required ContentReportReason reason,
    String note,
  });
  Future<AppResult<List<ContentReport>>> listReports();
  Future<AppResult<void>> decideReport(
    ContentReport report, {
    required bool remove,
  });
  Future<AppResult<void>> restoreComplaint(Complaint complaint);
  Future<AppResult<void>> blockAuthor(Complaint complaint);
  Future<AppResult<void>> unblock(BlockedUser user);
}

class LiveContentSafetyBackend implements ContentSafetyBackend {
  LiveContentSafetyBackend({
    required SupabaseRpcGateway gateway,
    required KomplekRepository repository,
    void Function()? onChanged,
  }) : _gateway = gateway,
       _repository = repository,
       _onChanged = onChanged;

  final SupabaseRpcGateway _gateway;
  final KomplekRepository _repository;
  final void Function()? _onChanged;

  Future<AppResult<void>> _then(
    Future<AppResult<void>> call,
    void Function() apply,
  ) async {
    final res = await call;
    if (res.isSuccess) apply();
    return res;
  }

  @override
  Future<AppResult<void>> load() async {
    final userId = _repository.currentUser.id;
    final res = await _gateway.getMyContentSafety();
    if (res.isFailure) return AppFailure(res.errorOrNull!);
    // Akun berganti saat menunggu: jangan simpan data akun lama.
    if (_repository.currentUser.id != userId) return const AppSuccess(null);
    _repository.contentSafety = res.valueOrNull!;
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<void>> acceptTerms() => _then(
    _gateway.acceptTerms(currentTermsVersion),
    () => _markTermsAccepted(_repository),
  );

  @override
  Future<AppResult<void>> moderatePhoto(
    Complaint complaint, {
    required bool approve,
  }) => _then(
    _gateway.moderateComplaintPhoto(
      complaintId: complaint.id,
      approve: approve,
    ),
    () => _applyPhoto(_repository, complaint, approve),
  );

  @override
  Future<AppResult<void>> report({
    required ContentReportTarget target,
    required String targetId,
    required ContentReportReason reason,
    String note = '',
  }) => _gateway.submitContentReport(
    target: target,
    targetId: targetId,
    reason: reason,
    note: note,
  );

  @override
  Future<AppResult<List<ContentReport>>> listReports() =>
      _gateway.listContentReports();

  @override
  Future<AppResult<void>> decideReport(
    ContentReport report, {
    required bool remove,
  }) => _then(
    _gateway.decideContentReport(reportId: report.id, remove: remove),
    () {
      if (remove) _applyRemoval(_repository, report);
      _onChanged?.call();
    },
  );

  @override
  Future<AppResult<void>> restoreComplaint(Complaint complaint) => _then(
    _gateway.restoreComplaint(complaint.id),
    () => _repository.updateComplaintModeration(complaint.id, hidden: false),
  );

  @override
  Future<AppResult<void>> blockAuthor(Complaint complaint) =>
      _then(_gateway.blockComplaintAuthor(complaint.id), () {
        _applyBlock(_repository, complaint);
        _onChanged?.call();
      });

  @override
  Future<AppResult<void>> unblock(BlockedUser user) =>
      _then(_gateway.unblockUser(user.userId), () {
        _applyUnblock(_repository, user);
        _onChanged?.call();
      });
}

/// Aplikasi asli tanpa sambungan server: tidak ada aksi yang pura-pura berhasil.
class UnavailableContentSafetyBackend implements ContentSafetyBackend {
  const UnavailableContentSafetyBackend();

  static const AppFailure<void> _failure = AppFailure<void>(
    AppException(
      code: 'SERVER_NOT_READY',
      message: BackendEnvironment.serverNotReadyMessage,
    ),
  );

  @override
  Future<AppResult<void>> load() async => _failure;

  @override
  Future<AppResult<void>> acceptTerms() async => _failure;

  @override
  Future<AppResult<void>> moderatePhoto(
    Complaint complaint, {
    required bool approve,
  }) async => _failure;

  @override
  Future<AppResult<void>> report({
    required ContentReportTarget target,
    required String targetId,
    required ContentReportReason reason,
    String note = '',
  }) async => _failure;

  @override
  Future<AppResult<List<ContentReport>>> listReports() async =>
      const AppSuccess<List<ContentReport>>(<ContentReport>[]);

  @override
  Future<AppResult<void>> decideReport(
    ContentReport report, {
    required bool remove,
  }) async => _failure;

  @override
  Future<AppResult<void>> restoreComplaint(Complaint complaint) async =>
      _failure;

  @override
  Future<AppResult<void>> blockAuthor(Complaint complaint) async => _failure;

  @override
  Future<AppResult<void>> unblock(BlockedUser user) async => _failure;
}

/// Versi demo: semuanya hanya di HP ini.
class DemoContentSafetyBackend implements ContentSafetyBackend {
  DemoContentSafetyBackend(this._repository);

  final KomplekRepository _repository;

  /// Dibagi antarlayar supaya laporan warga terlihat di layar pengurus demo.
  static final Expando<List<ContentReport>> _reportsByRepo =
      Expando<List<ContentReport>>();

  List<ContentReport> get _reports =>
      _reportsByRepo[_repository] ??= <ContentReport>[];

  static const AppSuccess<void> _ok = AppSuccess<void>(null);

  @override
  Future<AppResult<void>> load() async => _ok;

  @override
  Future<AppResult<void>> acceptTerms() async {
    _markTermsAccepted(_repository);
    return _ok;
  }

  @override
  Future<AppResult<void>> moderatePhoto(
    Complaint complaint, {
    required bool approve,
  }) async {
    _applyPhoto(_repository, complaint, approve);
    return _ok;
  }

  @override
  Future<AppResult<void>> report({
    required ContentReportTarget target,
    required String targetId,
    required ContentReportReason reason,
    String note = '',
  }) async {
    final complaint = _repository.complaints
        .where((c) => c.id == targetId)
        .firstOrNull;
    final announcement = _repository.announcements
        .where((a) => a.id == targetId)
        .firstOrNull;
    _reports.insert(
      0,
      ContentReport(
        id: 'rep_${_reports.length}_$targetId',
        target: target,
        targetId: targetId,
        authorName:
            announcement?.publishedByName ?? complaint?.houseLabel ?? '',
        reason: reason,
        note: note,
        excerpt: announcement?.title ?? complaint?.description ?? '',
        createdAtWib: _repository.nowWib,
      ),
    );
    return _ok;
  }

  @override
  Future<AppResult<List<ContentReport>>> listReports() async =>
      AppSuccess(List<ContentReport>.unmodifiable(_reports));

  @override
  Future<AppResult<void>> decideReport(
    ContentReport report, {
    required bool remove,
  }) async {
    _reports.removeWhere(
      (r) => r.target == report.target && r.targetId == report.targetId,
    );
    if (remove) _applyRemoval(_repository, report);
    return _ok;
  }

  @override
  Future<AppResult<void>> restoreComplaint(Complaint complaint) async {
    _repository.updateComplaintModeration(complaint.id, hidden: false);
    return _ok;
  }

  @override
  Future<AppResult<void>> blockAuthor(Complaint complaint) async {
    _applyBlock(_repository, complaint);
    return _ok;
  }

  @override
  Future<AppResult<void>> unblock(BlockedUser user) async {
    _applyUnblock(_repository, user);
    return _ok;
  }
}

void _markTermsAccepted(KomplekRepository repo) {
  final now = repo.contentSafety;
  repo.contentSafety = now.copyWith(
    acceptedTerms: <String>{...now.acceptedTerms, currentTermsVersion},
  );
}

void _applyPhoto(KomplekRepository repo, Complaint c, bool approve) =>
    repo.updateComplaintModeration(
      c.id,
      photo: approve ? PhotoModeration.approved : PhotoModeration.rejected,
    );

void _applyRemoval(KomplekRepository repo, ContentReport report) {
  switch (report.target) {
    case ContentReportTarget.announcement:
      repo.removeAnnouncement(report.targetId);
    case ContentReportTarget.complaint:
      repo.updateComplaintModeration(report.targetId, hidden: true);
    case ContentReportTarget.complaintAuthor:
      final author = repo.complaints
          .where((c) => c.id == report.targetId)
          .firstOrNull
          ?.reporterUserId;
      if (author == null || author.isEmpty) return;
      for (final c in repo.complaints.toList()) {
        if (c.reporterUserId == author) {
          repo.updateComplaintModeration(c.id, hidden: true);
        }
      }
  }
}

void _applyBlock(KomplekRepository repo, Complaint c) {
  final now = repo.contentSafety;
  if (c.reporterUserId.isEmpty || now.isBlocked(c.reporterUserId)) return;
  repo.contentSafety = now.copyWith(
    blocked: <BlockedUser>[
      BlockedUser(userId: c.reporterUserId, name: c.houseLabel),
      ...now.blocked,
    ],
  );
}

void _applyUnblock(KomplekRepository repo, BlockedUser user) {
  final now = repo.contentSafety;
  repo.contentSafety = now.copyWith(
    blocked: now.blocked.where((b) => b.userId != user.userId).toList(),
  );
}
