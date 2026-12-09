import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// "Tampilan aplikasi": lets anyone on this phone switch between the three
/// visual themes. The choice is stored on the device only.
class ThemePickerCard extends StatelessWidget {
  const ThemePickerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppThemeController.instance;
    final s = AppStrings.current;
    return AppSurfaceCard(
      key: const ValueKey<String>('theme_picker_card'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: s.themeSectionTitle,
            subtitle: s.themeSectionSubtitle,
          ),
          const SizedBox(height: 10),
          for (final variant in AppThemeVariant.values)
            _ThemeOption(
              variant: variant,
              selected: controller.variant == variant,
              onTap: () {
                HapticFeedback.selectionClick();
                controller.select(variant);
              },
            ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.variant,
    required this.selected,
    required this.onTap,
  });

  final AppThemeVariant variant;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppThemeController.paletteOf(variant);
    final s = AppThemeController.shapeOf(variant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: selected,
        button: true,
        label: 'Tema ${variant.label}',
        child: InkWell(
          key: ValueKey<String>('theme_option_${variant.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: selected ? AppColors.primarySoft : Colors.transparent,
              borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                // A tiny sample of the theme: its paper, ink and accent, with
                // "Aa" set in its display face.
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: p.background,
                    borderRadius: BorderRadius.circular(
                      s.cardRadius.clamp(2, 14),
                    ),
                    border: Border.all(color: p.darkInk.withAlpha(40)),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        left: 7,
                        top: 4,
                        child: Text(
                          'Aa',
                          style: TextStyle(
                            fontFamily: s.displayFont,
                            fontSize: 24,
                            fontWeight: s.displayWeight,
                            color: p.darkInk,
                            height: 1.2,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 7,
                        bottom: 7,
                        child: Row(
                          children: <Widget>[
                            _dot(p.primary),
                            const SizedBox(width: 3),
                            _dot(p.accent),
                            const SizedBox(width: 3),
                            _dot(p.successBorder),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        variant == AppThemeVariant.kawung
                            ? '${variant.label} (bawaan)'
                            : variant.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        variant.tagline,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? AppColors.primary : AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dot(Color c) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}
