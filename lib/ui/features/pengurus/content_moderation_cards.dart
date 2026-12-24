import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/content_safety_backend.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';

/// Keputusan pengurus pada satu kartu keluhan: foto yang menunggu, foto yang
/// telanjur ditampilkan, dan keluhan yang disembunyikan.
class ComplaintModeration extends StatefulWidget {
  const ComplaintModeration({
    super.key,
    required this.repository,
    required this.complaint,
  });

  final KomplekRepository repository;
  final Complaint complaint;

  @override
  State<ComplaintModeration> createState() => _ComplaintModerationState();
}

class _ComplaintModerationState extends State<ComplaintModeration> {
  bool _busy = false;

  ContentSafetyBackend get _backend =>
      contentSafetyBackendOf(context, widget.repository);

  Future<void> _run(Future<AppResult<void>> call, String success) async {
    setState(() => _busy = true);
    final res = await call;
    if (!mounted) return;
    setState(() => _busy = false);
    showActionResult(ScaffoldMessenger.of(context), res, success);
  }

  Future<void> _reject() async {
    final l10n = context.l10n;
    final ok = await askConfirm(
      context,
      title: l10n.photoRejectBtn,
      message: l10n.photoRejectBody,
      confirmLabel: l10n.photoRejectBtn,
    );
    if (!ok || !mounted) return;
    await _run(
      _backend.moderatePhoto(widget.complaint, approve: false),
      l10n.photoRejected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = widget.complaint;
    final canRetract =
        c.beforePhotoModeration == PhotoModeration.approved &&
        c.hasBeforePhoto &&
        !c.isAnonymous;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (c.needsPhotoReview) ModerationNote(l10n.photoReviewHint),
        if (c.isHidden) ModerationNote(l10n.complaintHiddenNote),
        if (c.needsPhotoReview || canRetract || c.isHidden)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (c.needsPhotoReview)
                  FilledButton.icon(
                    key: ValueKey<String>('photo_approve_${c.id}'),
                    onPressed: _busy
                        ? null
                        : () => _run(
                            _backend.moderatePhoto(c, approve: true),
                            l10n.photoShown,
                          ),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: Text(l10n.photoApproveBtn),
                  ),
                if (c.needsPhotoReview || canRetract)
                  OutlinedButton.icon(
                    key: ValueKey<String>('photo_reject_${c.id}'),
                    onPressed: _busy ? null : _reject,
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: Text(l10n.photoRejectBtn),
                  ),
                if (c.isHidden)
                  OutlinedButton.icon(
                    key: ValueKey<String>('complaint_restore_${c.id}'),
                    onPressed: _busy
                        ? null
                        : () => _run(
                            _backend.restoreComplaint(c),
                            l10n.complaintRestored,
                          ),
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: Text(l10n.complaintRestoreBtn),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Kiriman yang dilaporkan warga dan menunggu keputusan pengurus.
class ContentReportsPanel extends StatefulWidget {
  const ContentReportsPanel({
    super.key,
    required this.repository,
    this.backend,
  });

  final KomplekRepository repository;

  /// Diisi di tes.
  final ContentSafetyBackend? backend;

  @override
  State<ContentReportsPanel> createState() => _ContentReportsPanelState();
}

class _ContentReportsPanelState extends State<ContentReportsPanel> {
  ContentSafetyBackend? _backend;
  List<ContentReport> _reports = const <ContentReport>[];
  AppException? _error;
  bool _busy = false;
  DateTime _loadedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Data komplek yang dimuat ulang membangun ulang layar ini, jadi laporan
  /// baru ikut diambil. Dibatasi supaya ketukan biasa tidak memanggil server.
  @override
  void didUpdateWidget(ContentReportsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_backend == null || _busy) return;
    if (DateTime.now().difference(_loadedAt) < const Duration(seconds: 30)) {
      return;
    }
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backend != null) return;
    _backend =
        widget.backend ?? contentSafetyBackendOf(context, widget.repository);
    _load();
  }

  Future<void> _load() async {
    _loadedAt = DateTime.now();
    final res = await _backend!.listReports();
    if (!mounted) return;
    setState(() {
      _error = res.errorOrNull;
      _reports = res.valueOrNull ?? _reports;
    });
  }

  Future<void> _decide(ContentReport report, bool remove) async {
    final l10n = context.l10n;
    if (remove) {
      final ok = await askConfirm(
        context,
        title: _removeLabel(l10n, report.target),
        message: switch (report.target) {
          ContentReportTarget.complaint => l10n.reportHideComplaintBody,
          ContentReportTarget.complaintAuthor => l10n.reportRestrictAuthorBody,
          ContentReportTarget.announcement => l10n.reportDeleteAnnouncementBody,
        },
        confirmLabel: _removeLabel(l10n, report.target),
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    final res = await _backend!.decideReport(report, remove: remove);
    if (!mounted) return;
    setState(() => _busy = false);
    showActionResult(ScaffoldMessenger.of(context), res, l10n.reportDecided);
    await _load();
  }

  static String _removeLabel(AppLocalizations l10n, ContentReportTarget t) =>
      switch (t) {
        ContentReportTarget.complaint => l10n.reportHideComplaint,
        ContentReportTarget.complaintAuthor => l10n.reportRestrictAuthor,
        ContentReportTarget.announcement => l10n.reportDeleteAnnouncement,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppSurfaceCard(
          child: Row(
            children: <Widget>[
              Expanded(child: Text(l10n.reportsLoadFailed)),
              TextButton(onPressed: _load, child: Text(l10n.retry)),
            ],
          ),
        ),
      );
    }
    if (_reports.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.reportsPanelTitle(_reports.length),
            style: AppTypography.title(16, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final r in _reports)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${switch (r.target) {
                        ContentReportTarget.complaint => l10n.reportedComplaint,
                        ContentReportTarget.complaintAuthor => l10n.reportedAuthor,
                        ContentReportTarget.announcement => l10n.reportedAnnouncement,
                      }} · ${contentReportReasonLabel(l10n, r.reason)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(r.excerpt),
                    const SizedBox(height: 4),
                    Text(
                      '${r.authorName} · ${WibDateTime.formatDayMonthYear(r.createdAtWib)}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (r.note.isNotEmpty)
                      ModerationNote(l10n.reportNoteFromResident(r.note)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton(
                          key: ValueKey<String>('report_remove_${r.id}'),
                          style: AppButtonStyles.destructiveFilled(),
                          onPressed: _busy ? null : () => _decide(r, true),
                          child: Text(_removeLabel(l10n, r.target)),
                        ),
                        OutlinedButton(
                          key: ValueKey<String>('report_dismiss_${r.id}'),
                          onPressed: _busy ? null : () => _decide(r, false),
                          child: Text(l10n.reportDismiss),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
