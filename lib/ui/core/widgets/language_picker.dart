import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// Full settings card allowing users to switch live between:
/// - **ID** (Bahasa Indonesia)
/// - **EN** (English)
/// - **JV** (Basa Jawa)
/// - **SU** (Basa Sunda)
/// - **BTW** (Bahase Betawi Jakarte)
///
/// Placed right alongside [ThemePickerCard] in Profile and Pengurus Settings.
class LanguagePickerCard extends StatelessWidget {
  const LanguagePickerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppLocaleController.instance;
    final s = AppStrings.current;
    return AppSurfaceCard(
      key: const ValueKey<String>('language_picker_card'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSectionHeader(
            title: s.languageSectionTitle,
            subtitle: s.languageSectionSubtitle,
          ),
          const SizedBox(height: 10),
          for (final lang in AppLanguage.values)
            _LanguageOptionTile(
              language: lang,
              selected: controller.language == lang,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                unawaited(controller.select(lang));
                final messenger = ScaffoldMessenger.maybeOf(context);
                if (messenger != null) {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text(
                          AppStrings.forLanguage(
                            lang,
                          ).languageChangedToast(lang),
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                }
              },
            ),
        ],
      ),
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  const _LanguageOptionTile({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final AppLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: selected,
        button: true,
        label: '${language.nativeName} (${language.shortBadge})',
        child: InkWell(
          key: ValueKey<String>('language_option_${language.code}'),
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
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.primary
                        : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Text(
                    language.shortBadge,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        language.nativeName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${language.flavorSubtitle} · “${language.sampleGreeting}”',
                        style: TextStyle(
                          fontSize: 12,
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
}

/// Compact 5-pill switcher (`ID · EN · JV · SU · BTW`) ideal for [IntroSplashView]
/// and [LoginView] so first-time users can immediately experience all 5
/// languages without opening settings.
class CompactLanguageChipBar extends StatelessWidget {
  const CompactLanguageChipBar({super.key, this.onDarkBackground = false});

  final bool onDarkBackground;

  @override
  Widget build(BuildContext context) {
    final controller = AppLocaleController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Wrap(
          key: const ValueKey<String>('compact_language_chip_bar'),
          spacing: 6,
          runSpacing: 6,
          children: AppLanguage.values
              .map((lang) {
                final selected = controller.language == lang;
                final bg = selected
                    ? AppColors.primary
                    : onDarkBackground
                    ? Colors.white.withValues(alpha: 0.14)
                    : AppColors.surface;
                final border = selected
                    ? AppColors.primary
                    : onDarkBackground
                    ? Colors.white.withValues(alpha: 0.28)
                    : AppColors.border;
                final fg = selected
                    ? Colors.white
                    : onDarkBackground
                    ? Colors.white
                    : AppColors.textPrimary;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: lang.nativeName,
                  child: InkWell(
                    key: ValueKey<String>('lang_chip_${lang.code}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      unawaited(controller.select(lang));
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: border),
                      ),
                      child: Text(
                        lang.shortBadge,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                );
              })
              .toList(growable: false),
        );
      },
    );
  }
}
