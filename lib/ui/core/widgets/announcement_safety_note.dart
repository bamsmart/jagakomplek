import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// AB-24: shown under an announcement that holds a link or a long number, so
/// residents check before they transfer money or open the link. An
/// announcement still waiting for a second pengurus gets a badge instead.
class AnnouncementSafetyNote extends StatelessWidget {
  const AnnouncementSafetyNote({super.key, required this.announcement});

  final Announcement announcement;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (announcement.isHeld) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: StatusPill(
          label: l10n.announcementHeldLabel,
          tone: SemanticTone.warning,
          icon: Icons.hourglass_top_rounded,
        ),
      );
    }
    if (!announcement.hasSensitiveContent) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: AppColors.warningText,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.announcementSensitiveWarning,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppColors.warningText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
