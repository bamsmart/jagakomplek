import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// "Tampilan aplikasi": lets anyone on this phone switch between the three
/// visual themes via a compact dropdown. The choice is stored on the device only.
class ThemePickerCard extends StatelessWidget {
  const ThemePickerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppThemeController.instance;
    final s = AppStrings.current;
    return AppSurfaceCard(
      key: const ValueKey<String>('theme_picker_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: s.themeSectionTitle,
            subtitle: s.themeSectionSubtitle,
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<AppThemeVariant>(
            key: const ValueKey<String>('theme_dropdown'),
            initialValue: controller.variant,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: s.themeSectionTitle,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            selectedItemBuilder: (context) => AppThemeVariant.values
                .map(
                  (variant) => Row(
                    children: <Widget>[
                      _ThemeSwatch(variant: variant),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          variant == AppThemeVariant.fallback
                              ? '${variant.label} (bawaan)'
                              : variant.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
                .toList(growable: false),
            items: AppThemeVariant.values
                .map(
                  (variant) => DropdownMenuItem<AppThemeVariant>(
                    key: ValueKey<String>('theme_option_${variant.id}'),
                    value: variant,
                    child: ColoredBox(
                      color: Colors.transparent,
                      child: Row(
                        children: <Widget>[
                          _ThemeSwatch(variant: variant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  variant == AppThemeVariant.fallback
                                      ? '${variant.label} (bawaan)'
                                      : variant.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  variant.tagline,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                    ),
                  ),
                )
                .toList(growable: false),
            onChanged: (variant) {
              if (variant == null || variant == controller.variant) return;
              HapticFeedback.selectionClick();
              controller.select(variant);
            },
          ),
        ],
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
