import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// Menu rows that belong together, in one card under a short heading.
class AppMenuGroup extends StatelessWidget {
  const AppMenuGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: AppTypography.title(15, weight: FontWeight.w700),
                ),
              ),
            ),
          AppSurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < children.length; i++) ...<Widget>[
                  // The rule starts at the text, so icons read as one column.
                  if (i > 0) const Divider(height: 1, indent: 58),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One menu row: icon plate, label, and what a tap does. A chevron opens a
/// page; a [value] with up/down arrows opens a list to choose from.
class AppMenuRow extends StatelessWidget {
  const AppMenuRow({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.value,
    this.danger = false,
  });

  final IconData icon;
  final String label;

  /// Null when a parent (a popup menu button) handles the tap.
  final VoidCallback? onTap;

  /// Current choice of a setting, shown at the end of the row.
  final Widget? value;

  /// Red icon, for the emergency page.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final choice = value;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 12, 7),
        child: Row(
          children: <Widget>[
            AppTintedIcon(
              icon: icon,
              size: 32,
              iconSize: 18,
              borderRadius: AppSpacing.r(8),
              iconColor: danger ? AppColors.dangerText : null,
              backgroundColor: danger ? AppColors.dangerSurface : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.3,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (choice != null) ...<Widget>[choice, const SizedBox(width: 4)],
            Icon(
              choice == null
                  ? Icons.chevron_right_rounded
                  : Icons.unfold_more_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
    if (tap == null) return row;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        tap();
      },
      child: Semantics(button: true, child: row),
    );
  }
}

/// One choice in the menu of a setting row: mark, name and a short hint.
class AppPickerOption extends StatelessWidget {
  const AppPickerOption({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
  });

  final Widget leading;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Text link inside a card ("Lihat semua"): link colour plus a chevron.
class AppLinkButton extends StatelessWidget {
  const AppLinkButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.fromLTRB(10, 0, 4, 0),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(child: Text(label)),
          const SizedBox(width: 2),
          const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}
