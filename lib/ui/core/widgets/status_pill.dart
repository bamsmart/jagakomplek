import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

enum SemanticTone { success, warning, danger, neutral }

/// Accessible status pill always pairing Color + Icon + Label (never color alone).
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final SemanticTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData defaultIcon) = switch (tone) {
      SemanticTone.success => (
          AppColors.successBg,
          AppColors.successText,
          Icons.check_circle_outline,
        ),
      SemanticTone.warning => (
          AppColors.warningBg,
          AppColors.warningText,
          Icons.schedule,
        ),
      SemanticTone.danger => (
          AppColors.dangerPillBg,
          AppColors.dangerPillText,
          Icons.error_outline,
        ),
      SemanticTone.neutral => (
          AppColors.surfaceSubtle,
          AppColors.textSecondary,
          Icons.info_outline,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withAlpha(38)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon ?? defaultIcon, size: 13, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
