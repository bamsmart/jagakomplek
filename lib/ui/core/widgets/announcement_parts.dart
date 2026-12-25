import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_safety_note.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/menu_group.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// Icon that fits the subject of an announcement.
IconData announcementIcon(String title) {
  final t = title.toLowerCase();
  bool has(List<String> words) => words.any(t.contains);
  if (has(<String>['kerja bakti', 'bersih', 'sampah'])) {
    return Icons.cleaning_services_outlined;
  }
  if (has(<String>['iuran', 'bayar', 'rekening'])) {
    return Icons.payments_outlined;
  }
  if (has(<String>['keamanan', 'satpam', 'ronda'])) {
    return Icons.shield_outlined;
  }
  if (has(<String>['rapat', 'musyawarah', 'kumpul'])) {
    return Icons.groups_outlined;
  }
  return Icons.campaign_outlined;
}

/// "Seluruh warga" or "Blok A, B".
String announcementAudience(AppLocalizations l10n, List<String> blocks) =>
    blocks.isEmpty
    ? l10n.announcementAudienceAll
    : l10n.announcementAudienceBlocks(blocks.join(', '));

/// Plain text for a WhatsApp group.
String announcementShareText({
  required String title,
  required String body,
  required String signature,
  DateTime? eventAtWib,
}) => <String>[
  '*${title.trim()}*',
  if (eventAtWib != null) WibDateTime.formatEventTime(eventAtWib),
  '',
  body.trim(),
  '',
  '— $signature',
].join('\n');

/// Event time (when there is one) and who the announcement is for.
class AnnouncementMeta extends StatelessWidget {
  const AnnouncementMeta({
    super.key,
    required this.announcement,
    this.nowWib,
    this.showEveryone = true,
  });

  final Announcement announcement;

  /// Set it to mark an event that is already over.
  final DateTime? nowWib;

  /// False leaves out "Seluruh warga": on a resident's own home it says
  /// nothing new.
  final bool showEveryone;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final eventAt = announcement.eventAtWib;
    final now = nowWib;
    final passed = now != null && announcement.hasPassed(now);
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: <Widget>[
        if (eventAt != null)
          _item(
            Icons.event_outlined,
            passed
                ? '${WibDateTime.formatEventTime(eventAt)} '
                      '(${l10n.announcementEventPassed})'
                : WibDateTime.formatEventTime(eventAt),
          ),
        if (showEveryone || announcement.targetBlocks.isNotEmpty)
          _item(
            Icons.place_outlined,
            announcementAudience(l10n, announcement.targetBlocks),
          ),
      ],
    );
  }

  Widget _item(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, size: 16, color: AppColors.textPrimary),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
            fontFeatures: AppTypography.tabular,
          ),
        ),
      ),
    ],
  );
}

/// Announcements on the resident's home: the unread ones, or the newest when
/// all are read. The first is shown in full, the next ones on fewer lines, so
/// the emergency button below stays close.
class HomeAnnouncementsCard extends StatelessWidget {
  const HomeAnnouncementsCard({
    super.key,
    required this.repository,
    required this.onSeeAll,
  });

  static const int maxShown = 3;

  final KomplekRepository repository;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final items = repository.homeAnnouncements;
    if (items.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final houseId = repository.currentHouse.id;
    final shown = items.take(maxShown).toList();
    final hidden = items.length - shown.length;
    final divider = Divider(
      height: 1,
      thickness: AppSpacing.inkOutline == null ? 1 : 1.5,
      color: AppColors.border,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppSurfaceCard(
        key: const ValueKey<String>('home_announcements'),
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
              child: Row(
                children: <Widget>[
                  Expanded(
                    // One word: shrink it rather than break it in two.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        l10n.announcementHomeTitle,
                        style: AppTypography.title(16),
                      ),
                    ),
                  ),
                  AppLinkButton(
                    key: const ValueKey<String>('home_announcements_all'),
                    label: l10n.announcementSeeAll,
                    onPressed: onSeeAll,
                  ),
                ],
              ),
            ),
            for (final (index, a) in shown.indexed) ...<Widget>[
              divider,
              _HomeAnnouncementRow(
                announcement: a,
                isRead: a.readHouseIds.contains(houseId),
                compact: index > 0,
                onTap: () {
                  HapticFeedback.selectionClick();
                  openAnnouncement(context, repository: repository, item: a);
                },
              ),
            ],
            if (hidden > 0) ...<Widget>[
              divider,
              TextButton(
                key: const ValueKey<String>('home_announcements_more'),
                onPressed: onSeeAll,
                child: Text(l10n.announcementMoreUnread(hidden)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HomeAnnouncementRow extends StatelessWidget {
  const _HomeAnnouncementRow({
    required this.announcement,
    required this.isRead,
    required this.compact,
    required this.onTap,
  });

  final Announcement announcement;
  final bool isRead;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = announcement;
    final l10n = context.l10n;
    final hasMeta = a.eventAtWib != null || a.targetBlocks.isNotEmpty;
    // Short notices often repeat the title as their text ("Ayo kerja bakti",
    // "Kerja bakti"): the title is enough here, the sheet shows it all.
    final showBody =
        !compact &&
        !a.title.toLowerCase().contains(a.body.trim().toLowerCase());
    return InkWell(
      key: ValueKey<String>('home_announcement_${a.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Row(
          children: <Widget>[
            AppTintedIcon(icon: announcementIcon(a.title), size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          a.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.title(
                            16,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                      // Read is the quiet state, so only the others get a label.
                      if (a.isImportant || !isRead) const SizedBox(width: 8),
                      if (a.isImportant)
                        StatusPill(
                          label: l10n.announcementImportant,
                          tone: SemanticTone.danger,
                          showIcon: false,
                        )
                      else if (!isRead)
                        StatusPill(
                          label: l10n.announcementNew,
                          tone: SemanticTone.success,
                          showIcon: false,
                        ),
                    ],
                  ),
                  if (hasMeta) ...<Widget>[
                    const SizedBox(height: 4),
                    AnnouncementMeta(announcement: a, showEveryone: false),
                  ],
                  if (showBody) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      a.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the whole announcement and marks it read.
Future<void> openAnnouncement(
  BuildContext context, {
  required KomplekRepository repository,
  required Announcement item,
}) {
  final sheet = showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    constraints: const BoxConstraints(maxWidth: AppSpacing.formMaxWidth),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey<String>('announcement_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(item.title, style: AppTypography.title(20)),
            const SizedBox(height: 8),
            AnnouncementMeta(announcement: item),
            const SizedBox(height: 12),
            Text(
              item.body,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppColors.textPrimary,
              ),
            ),
            AnnouncementSafetyNote(announcement: item),
            const SizedBox(height: 12),
            Text(
              '${item.publishedByName} · '
              '${WibDateTime.formatDayMonthYear(item.publishedAtWib)}',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            AppPrimaryButton(
              label: ctx.l10n.close,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    ),
  );
  repository.markAnnouncementRead(item.id);
  return sheet;
}
