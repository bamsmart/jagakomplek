import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/complaint_journey.dart';

/// Look of a stage; the icons are those of the milestones in the detail page.
({IconData icon, Color fill, Color ink}) _stageLook(ComplaintStatus s) =>
    switch (s) {
      ComplaintStatus.received => (
        icon: Icons.campaign_rounded,
        fill: AppColors.primaryTint,
        ink: AppColors.primary,
      ),
      ComplaintStatus.inProgress => (
        icon: Icons.handyman_rounded,
        fill: AppColors.warningBg,
        ink: AppColors.warningText,
      ),
      ComplaintStatus.resolved => (
        icon: Icons.check_rounded,
        fill: AppColors.successBg,
        ink: AppColors.successText,
      ),
      ComplaintStatus.rejected => (
        icon: Icons.close_rounded,
        fill: AppColors.dangerPillBg,
        ink: AppColors.dangerPillText,
      ),
    };

String _stageLabel(AppLocalizations l10n, ComplaintStatus s) => switch (s) {
  ComplaintStatus.received => l10n.clWaiting,
  ComplaintStatus.inProgress => l10n.cjHandled,
  ComplaintStatus.resolved => l10n.cjDone,
  ComplaintStatus.rejected => l10n.cjRejected,
};

/// How many reports stand at each stage, on the road they travel. A stage is
/// also the filter of the list below: tap it to choose, again to see all.
class ComplaintStageBoard extends StatelessWidget {
  const ComplaintStageBoard({
    super.key,
    required this.complaints,
    required this.selected,
    required this.onSelected,
  });

  final List<Complaint> complaints;

  /// Null shows every report.
  final ComplaintStatus? selected;
  final ValueChanged<ComplaintStatus?> onSelected;

  @override
  Widget build(BuildContext context) {
    int count(ComplaintStatus s) =>
        complaints.where((c) => c.status == s).length;
    final stages = <ComplaintStatus>[
      ComplaintStatus.received,
      ComplaintStatus.inProgress,
      ComplaintStatus.resolved,
      if (count(ComplaintStatus.rejected) > 0) ComplaintStatus.rejected,
    ];
    return AppSummaryCard(
      padding: const EdgeInsets.all(8),
      motif: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final s in stages)
            Expanded(
              child: _Stage(
                status: s,
                count: count(s),
                selected: selected == s,
                // "Ditolak" is a way out, not a next step on the road.
                roadBefore:
                    s == ComplaintStatus.inProgress ||
                    s == ComplaintStatus.resolved,
                roadAfter:
                    s == ComplaintStatus.received ||
                    s == ComplaintStatus.inProgress,
                onTap: () => onSelected(selected == s ? null : s),
              ),
            ),
        ],
      ),
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({
    required this.status,
    required this.count,
    required this.selected,
    required this.roadBefore,
    required this.roadAfter,
    required this.onTap,
  });

  final ComplaintStatus status;
  final int count;
  final bool selected;
  final bool roadBefore;
  final bool roadAfter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = _stageLook(status);
    final label = _stageLabel(context.l10n, status);
    final empty = count == 0;
    final radius = BorderRadius.circular(AppSpacing.r(16));
    Widget road(bool visible) => Expanded(
      child: Container(
        height: 2,
        color: visible ? AppColors.summaryLine : null,
      ),
    );
    return Semantics(
      button: !empty,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      onTap: empty ? null : onTap,
      child: Material(
        key: ValueKey<String>('complaint_stage_${status.name}'),
        color: selected ? AppColors.summaryTrack : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: empty
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    road(roadBefore),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: empty ? null : look.fill,
                        shape: BoxShape.circle,
                        border: empty
                            ? Border.all(
                                color: AppColors.summaryLine,
                                width: 1.5,
                              )
                            : AppSpacing.inkOutline,
                      ),
                      child: Icon(
                        look.icon,
                        size: 22,
                        color: empty ? AppColors.summaryMuted : look.ink,
                      ),
                    ),
                    road(roadAfter),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$count',
                  style: AppTypography.title(
                    26,
                    color: empty
                        ? AppColors.summaryMuted
                        : AppColors.summaryAmount,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? AppColors.summaryInk
                            : AppColors.summaryMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One report: the photos themselves, what is wrong, whose report it is, and
/// how long it has taken. Each fact appears once.
class ComplaintCard extends StatelessWidget {
  const ComplaintCard({
    super.key,
    required this.complaint,
    required this.photoHeld,
    required this.nowWib,
    required this.onTap,
  });

  final Complaint complaint;

  /// The photo still waits for the committee's check.
  final bool photoHeld;
  final DateTime nowWib;
  final VoidCallback onTap;

  static const double _inset = 8;

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    final gang = c.isAnonymous
        ? null
        : gangBesideHouse(c.locationLabel, c.houseLabel);
    // Date, clock and zone (WIB, WITA or WIT) as on this phone.
    final moment =
        '${WibDateTime.formatMomentDate(c.createdAtWib)} · '
        '${WibDateTime.formatClockZone(c.createdAtWib)}';
    final photos = _photos(context);
    return AppPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
      child: AppSurfaceCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (photos != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(_inset, _inset, _inset, 0),
                child: photos,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Semantics(
                    label: c.category.label,
                    child: AppTintedIcon(
                      icon: _categoryIcon(c.category),
                      size: 44,
                      iconSize: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          c.description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.title(
                            17,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          // A street name puts the moment on its own line, so
                          // the clock never breaks off from its zone.
                          gang == null
                              ? '${c.visibleHouseLabel} · $moment'
                              : '${c.visibleHouseLabel} · $gang\n$moment',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _StageStrip(complaint: c, nowWib: nowWib),
          ],
        ),
      ),
    );
  }

  Widget? _photos(BuildContext context) {
    final c = complaint;
    final l10n = context.l10n;
    final hasBefore =
        c.hasBeforePhoto ||
        c.beforePhotoBytes != null ||
        (c.beforePhotoPath?.isNotEmpty ?? false);
    final hasAfter =
        c.hasAfterPhoto ||
        c.afterPhotoBytes != null ||
        (c.afterPhotoPath?.isNotEmpty ?? false);
    if (!hasBefore && !hasAfter) return null;
    final both = hasBefore && hasAfter;
    final height = both ? 132.0 : 168.0;
    final radius = (AppSpacing.cardRadius - _inset).clamp(0.0, 40.0);

    Widget photo(
      String label,
      SemanticTone tone,
      Uint8List? bytes,
      String? path,
    ) => AppPhotoThumbnail(
      height: height,
      borderRadius: radius,
      imageBytes: bytes,
      storageBucket: StorageBuckets.complaints,
      storagePath: path,
      label: c.category.label,
      badgeLabel: label,
      badgeTone: tone,
    );

    final before = !hasBefore
        ? null
        : photoHeld
        ? HeldPhotoTile(height: height)
        : photo(
            l10n.clBefore,
            SemanticTone.neutral,
            c.beforePhotoBytes,
            c.beforePhotoPath,
          );
    final after = !hasAfter
        ? null
        : photo(
            l10n.clAfter,
            SemanticTone.success,
            c.afterPhotoBytes,
            c.afterPhotoPath,
          );
    if (!both) return before ?? after;
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: before!),
            const SizedBox(width: 6),
            Expanded(child: after!),
          ],
        ),
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            border: AppSpacing.inkOutline,
          ),
          child: Icon(
            Icons.arrow_forward_rounded,
            size: 18,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// Foot of the card in the colour of its stage, with how long it took.
class _StageStrip extends StatelessWidget {
  const _StageStrip({required this.complaint, required this.nowWib});

  final Complaint complaint;
  final DateTime nowWib;

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    final l10n = context.l10n;
    final look = _stageLook(c.status);
    final open = complaintDuration(l10n, nowWib.difference(c.createdAtWib));
    final text = switch (c.status) {
      ComplaintStatus.received => l10n.clWaitingFor(open),
      ComplaintStatus.inProgress => l10n.clWorkingFor(open),
      ComplaintStatus.resolved => complaintElapsed(l10n, c, nowWib),
      ComplaintStatus.rejected => l10n.cjRejected,
    };
    return ColoredBox(
      color: look.fill,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(
          children: <Widget>[
            Icon(look.icon, size: 18, color: look.ink),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: look.ink,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: look.ink),
          ],
        ),
      ),
    );
  }
}

IconData _categoryIcon(ComplaintCategory c) => switch (c) {
  ComplaintCategory.lampuJalan => Icons.lightbulb_outline_rounded,
  ComplaintCategory.sampah => Icons.delete_outline_rounded,
  ComplaintCategory.jalanRusak => Icons.construction_rounded,
  ComplaintCategory.keamanan => Icons.shield_outlined,
  ComplaintCategory.lainnya => Icons.chat_bubble_outline_rounded,
};
