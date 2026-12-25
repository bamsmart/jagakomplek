import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/content_safety_backend.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

ContentSafetyBackend contentSafetyBackendOf(
  BuildContext context,
  KomplekRepository repository,
) {
  final session = AppSessionScope.maybeOf(context);
  final gateway = session?.effectiveRpcGateway;
  if (repository.isDemoMode) return DemoContentSafetyBackend(repository);
  if (gateway != null) {
    return LiveContentSafetyBackend(
      gateway: gateway,
      repository: repository,
      onChanged: () => session?.refreshOnScreenOpen(minInterval: Duration.zero),
    );
  }
  return const UnavailableContentSafetyBackend();
}

String contentReportReasonLabel(AppLocalizations l10n, ContentReportReason r) =>
    switch (r) {
      ContentReportReason.pornography => l10n.reportReasonPornography,
      ContentReportReason.violence => l10n.reportReasonViolence,
      ContentReportReason.hate => l10n.reportReasonHate,
      ContentReportReason.scam => l10n.reportReasonScam,
      ContentReportReason.personalData => l10n.reportReasonPersonalData,
      ContentReportReason.other => l10n.reportReasonOther,
    };

/// Pesan hasil aksi: galat dari server, atau [success].
void showActionResult(
  ScaffoldMessengerState messenger,
  AppResult<void> res,
  String success,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: res.isFailure ? AppColors.dangerCard : null,
        content: Text(res.isFailure ? res.errorOrNull!.message : success),
      ),
    );
}

/// Opens the public terms page in the browser.
Future<void> openTerms(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.termsLinkCopied;
  final opened = await ShareService.openUrl(OnboardingLinks.terms);
  if (!opened) messenger.showSnackBar(SnackBar(content: Text(copied)));
}

/// Google Play: pengguna menyetujui syarat sebelum mengirim konten. Ditanya
/// sekali per versi syarat. Mengembalikan false bila pengguna batal.
///
/// Persetujuan juga dicatat di HP, supaya keluhan tetap bisa dikirim lewat
/// antrean saat sinyal hilang. Yang belum sampai server dikirim ulang nanti.
Future<bool> ensureTermsAccepted(
  BuildContext context,
  KomplekRepository repository, {
  ContentSafetyBackend? backend,
}) async {
  if (repository.contentSafety.hasAcceptedCurrentTerms) return true;
  final safety = backend ?? contentSafetyBackendOf(context, repository);
  final messenger = ScaffoldMessenger.of(context);
  final prefs = repository.isDemoMode
      ? null
      : await SharedPreferences.getInstance();
  final prefKey = 'terms_accepted_${repository.currentUser.id}';
  const sent = currentTermsVersion;
  const unsent = '$currentTermsVersion|unsent';

  Future<AppResult<void>> send() async {
    final res = await safety.acceptTerms();
    if (res.isSuccess) await prefs?.setString(prefKey, sent);
    return res;
  }

  final saved = prefs?.getString(prefKey);
  if (saved == sent || saved == unsent) {
    if (saved == unsent) unawaited(send());
    return true;
  }
  // Sinyal buruk tidak boleh menahan warga yang mau mengirim keluhan.
  await safety.load().timeout(
    const Duration(seconds: 5),
    onTimeout: () => const AppSuccess<void>(null),
  );
  if (repository.contentSafety.hasAcceptedCurrentTerms) {
    await prefs?.setString(prefKey, sent);
    return true;
  }
  if (!context.mounted) return false;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final l10n = ctx.l10n;
      return AlertDialog(
        scrollable: true,
        title: AppDialogTitle(title: l10n.termsTitle, closeResult: false),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.termsIntro),
            const SizedBox(height: 10),
            for (final rule in <String>[
              l10n.termsRulePornography,
              l10n.termsRuleHate,
              l10n.termsRulePrivacy,
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.block, size: 18, color: AppColors.dangerText),
                    const SizedBox(width: 8),
                    Expanded(child: Text(rule)),
                  ],
                ),
              ),
            Text(l10n.termsConsequence),
            TextButton(
              key: const ValueKey<String>('terms_read_full'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => openTerms(ctx),
              child: Text(l10n.termsReadFull),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('terms_accept_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.termsAccept),
          ),
        ],
      );
    },
  );
  if (agreed != true) return false;
  final res = await send();
  if (res.isSuccess) return true;
  if (OfflineSyncQueue.isNetworkErrorCode(res.errorOrNull!.code)) {
    await prefs?.setString(prefKey, unsent);
    return true;
  }
  showActionResult(messenger, res, '');
  return false;
}

/// Memilih alasan lalu mengirim laporan ke pengurus.
Future<void> reportContent(
  BuildContext context, {
  required KomplekRepository repository,
  required ContentReportTarget target,
  required String targetId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final backend = contentSafetyBackendOf(context, repository);
  final picked = await showDialog<(ContentReportReason, String)>(
    context: context,
    builder: (_) => _ReportDialog(target: target),
  );
  if (picked == null) return;
  final res = await backend.report(
    target: target,
    targetId: targetId,
    reason: picked.$1,
    note: picked.$2,
  );
  showActionResult(messenger, res, l10n.reportSent);
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.target});

  final ContentReportTarget target;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final TextEditingController _note = TextEditingController();
  ContentReportReason? _reason;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: AppDialogTitle(
        title: switch (widget.target) {
          ContentReportTarget.complaint => l10n.reportComplaintContent,
          ContentReportTarget.complaintAuthor => l10n.reportAuthor,
          ContentReportTarget.announcement => l10n.reportAnnouncement,
        },
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(l10n.reportDialogIntro),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final r in ContentReportReason.values)
                ChoiceChip(
                  key: ValueKey<String>('report_reason_${r.serverCode}'),
                  label: Text(contentReportReasonLabel(l10n, r)),
                  selected: _reason == r,
                  onSelected: (_) => setState(() => _reason = r),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 2,
            inputFormatters: AppInputFormatters.note,
            decoration: InputDecoration(labelText: l10n.reportNoteLabel),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('report_send_btn'),
          onPressed: _reason == null
              ? null
              : () => Navigator.of(context).pop((_reason!, _note.text.trim())),
          child: Text(l10n.reportSend),
        ),
      ],
    );
  }
}

/// Menu titik tiga di detail keluhan warga lain.
class ComplaintSafetyMenu extends StatelessWidget {
  const ComplaintSafetyMenu({
    super.key,
    required this.repository,
    required this.complaint,
    required this.onBlocked,
    this.color,
  });

  final KomplekRepository repository;
  final Complaint complaint;
  final VoidCallback onBlocked;
  final Color? color;

  Future<void> _block(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final backend = contentSafetyBackendOf(context, repository);
    final ok = await askConfirm(
      context,
      title: l10n.blockAuthor,
      message: l10n.blockAuthorBody(complaint.houseLabel),
      confirmLabel: l10n.blockConfirm,
    );
    if (!ok) return;
    final res = await backend.blockAuthor(complaint);
    showActionResult(messenger, res, l10n.blockDone);
    if (res.isSuccess && context.mounted) onBlocked();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopupMenuButton<VoidCallback>(
      key: const ValueKey<String>('complaint_safety_menu'),
      tooltip: l10n.reportOrBlock,
      icon: Icon(Icons.more_vert_rounded, color: color),
      onSelected: (action) => action(),
      itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
        PopupMenuItem<VoidCallback>(
          value: () => reportContent(
            context,
            repository: repository,
            target: ContentReportTarget.complaint,
            targetId: complaint.id,
          ),
          child: Text(l10n.reportComplaintContent),
        ),
        PopupMenuItem<VoidCallback>(
          value: () => reportContent(
            context,
            repository: repository,
            target: ContentReportTarget.complaintAuthor,
            targetId: complaint.id,
          ),
          child: Text(l10n.reportAuthor),
        ),
        PopupMenuItem<VoidCallback>(
          value: () => _block(context),
          child: Text(l10n.blockAuthor),
        ),
      ],
    );
  }
}

/// Daftar pengirim yang diblokir, dibuka dari Profil.
Future<void> showBlockedUsers(
  BuildContext context,
  KomplekRepository repository,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final backend = contentSafetyBackendOf(context, repository);
  final loaded = await backend.load();
  if (loaded.isFailure) {
    showActionResult(messenger, loaded, '');
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: repository,
      builder: (ctx, _) {
        final l10n = ctx.l10n;
        final blocked = repository.contentSafety.blocked;
        return AlertDialog(
          scrollable: true,
          title: AppDialogTitle(title: l10n.blockedUsersTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (blocked.isEmpty) Text(l10n.blockedUsersEmpty),
              for (final b in blocked)
                Row(
                  children: <Widget>[
                    Expanded(child: Text(b.name)),
                    TextButton(
                      onPressed: () async {
                        final res = await backend.unblock(b);
                        if (res.isFailure) showActionResult(messenger, res, '');
                      },
                      child: Text(l10n.unblock),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Pengganti foto yang belum diperiksa pengurus: buram, tanpa memuat fotonya.
class HeldPhotoTile extends StatelessWidget {
  const HeldPhotoTile({super.key, this.height = 112});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('held_photo_tile'),
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF5B6472),
            Color(0xFF7C7468),
            Color(0xFF4A5563),
          ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.visibility_off_outlined, color: Colors.white),
          const SizedBox(height: 6),
          Text(
            context.l10n.photoAwaitingReview,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Catatan kecil di bawah foto (menunggu diperiksa, ditolak, disembunyikan).
class ModerationNote extends StatelessWidget {
  const ModerationNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
