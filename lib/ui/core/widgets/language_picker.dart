import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/menu_group.dart';

/// One-line language setting: the current language at the end of the row, the
/// five choices (ID, EN, JV, SU, BTW) in a menu on tap.
class LanguagePickerRow extends StatelessWidget {
  const LanguagePickerRow({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppLocaleController.instance;
    final s = AppStrings.current;
    return PopupMenuButton<AppLanguage>(
      key: const ValueKey<String>('language_dropdown'),
      tooltip: s.languageSectionTitle,
      initialValue: controller.language,
      position: PopupMenuPosition.under,
      offset: const Offset(12, 0),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 360),
      color: AppColors.surface,
      onSelected: (lang) {
        if (lang == controller.language) return;
        unawaited(HapticFeedback.selectionClick());
        unawaited(controller.select(lang));
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(
                AppStrings.forLanguage(lang).languageChangedToast(lang),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
      },
      itemBuilder: (context) => <PopupMenuEntry<AppLanguage>>[
        for (final lang in AppLanguage.values)
          PopupMenuItem<AppLanguage>(
            key: ValueKey<String>('language_option_${lang.code}'),
            value: lang,
            child: AppPickerOption(
              leading: _LanguageBadge(
                badge: lang.shortBadge,
                selected: lang == controller.language,
              ),
              title: lang.nativeName,
              subtitle: '${lang.flavorSubtitle} · “${lang.sampleGreeting}”',
            ),
          ),
      ],
      child: AppMenuRow(
        icon: Icons.translate_rounded,
        label: s.languageSectionTitle,
        value: _LanguageBadge(
          badge: controller.language.shortBadge,
          selected: false,
        ),
      ),
    );
  }
}

class _LanguageBadge extends StatelessWidget {
  const _LanguageBadge({required this.badge, required this.selected});

  final String badge;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      // Fits the 24px line of a closed dropdown.
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? AppColors.primary : AppColors.border,
        ),
      ),
      child: Text(
        badge,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          height: 1.2,
          letterSpacing: 0.4,
          color: selected ? Colors.white : AppColors.textPrimary,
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
        final current = controller.language;
        final fg = onDarkBackground ? AppColors.onPanel : AppColors.textPrimary;
        final border = onDarkBackground
            ? AppColors.onPanel.withValues(alpha: 0.28)
            : AppColors.border;
        // D-02: one small "ID ▾" button instead of five chips.
        return PopupMenuButton<AppLanguage>(
          key: const ValueKey<String>('compact_language_chip_bar'),
          tooltip: AppStrings.current.languageSectionTitle,
          initialValue: current,
          onSelected: (lang) {
            unawaited(HapticFeedback.selectionClick());
            unawaited(controller.select(lang));
          },
          itemBuilder: (context) => AppLanguage.values
              .map(
                (lang) => PopupMenuItem<AppLanguage>(
                  key: ValueKey<String>('lang_chip_${lang.code}'),
                  value: lang,
                  child: Text(
                    lang.nativeName,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: lang == current
                          ? FontWeight.w800
                          : FontWeight.w500,
                    ),
                  ),
                ),
              )
              .toList(growable: false),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
              color: onDarkBackground
                  ? Colors.white.withValues(alpha: 0.14)
                  : AppColors.surface,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.translate, size: 16, color: fg),
                const SizedBox(width: 6),
                Text(
                  current.shortBadge,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: fg,
                  ),
                ),
                Icon(Icons.arrow_drop_down, size: 20, color: fg),
              ],
            ),
          ),
        );
      },
    );
  }
}
