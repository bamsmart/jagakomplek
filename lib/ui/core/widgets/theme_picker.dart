import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/menu_group.dart';

/// "Tampilan aplikasi": the theme in use at the end of the row, all themes in
/// a menu on tap. The choice is stored on the device only.
class ThemePickerRow extends StatelessWidget {
  const ThemePickerRow({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppThemeController.instance;
    final s = AppStrings.current;
    return PopupMenuButton<AppThemeVariant>(
      key: const ValueKey<String>('theme_dropdown'),
      tooltip: s.themeSectionTitle,
      initialValue: controller.variant,
      position: PopupMenuPosition.under,
      offset: const Offset(12, 0),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 360),
      color: AppColors.surface,
      onSelected: (variant) {
        if (variant == controller.variant) return;
        HapticFeedback.selectionClick();
        controller.select(variant);
      },
      itemBuilder: (context) => <PopupMenuEntry<AppThemeVariant>>[
        for (final variant in AppThemeVariant.values)
          PopupMenuItem<AppThemeVariant>(
            key: ValueKey<String>('theme_option_${variant.id}'),
            value: variant,
            child: AppPickerOption(
              leading: _ThemeSwatch(variant: variant),
              title: variant == AppThemeVariant.fallback
                  ? '${variant.label} (bawaan)'
                  : variant.label,
              subtitle: variant.tagline,
            ),
          ),
      ],
      child: AppMenuRow(
        icon: Icons.palette_outlined,
        label: s.themeSectionTitle,
        value: _ThemeSwatch(variant: controller.variant),
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.variant});

  final AppThemeVariant variant;

  @override
  Widget build(BuildContext context) {
    final p = AppThemeController.paletteOf(variant);
    final s = AppThemeController.shapeOf(variant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(s.cardRadius.clamp(4, 10)),
        border: Border.all(color: p.darkInk.withAlpha(45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _dot(p.action ?? p.primary),
          const SizedBox(width: 3),
          _dot(p.accent),
          const SizedBox(width: 3),
          _dot(p.successBorder),
        ],
      ),
    );
  }

  Widget _dot(Color c) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}
