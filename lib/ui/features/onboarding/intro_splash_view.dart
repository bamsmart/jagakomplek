import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_version_footer.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 3-slide product highlight splash / walkthrough shown on first launch (`#6`):
/// 1) Patroli Satpam Terpantau
/// 2) Iuran & Kas Transparan (Multi-Struk OCR + Grafik Anomali)
/// 3) Warga Tenang & Tanggap Darurat
class IntroSplashView extends StatefulWidget {
  const IntroSplashView({
    super.key,
    required this.onFinished,
    this.isDemoMode = false,
  });

  static const String prefSeenKey = 'jk_intro_splash_seen_v1';

  final VoidCallback onFinished;
  final bool isDemoMode;

  static Future<bool> hasBeenSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(prefSeenKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefSeenKey, true);
    } catch (_) {
      // Ignore storage write failures.
    }
  }

  @override
  State<IntroSplashView> createState() => _IntroSplashViewState();
}

class _IntroSlide {
  const _IntroSlide({
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.highlights,
    required this.illustration,
    required this.accentColor,
  });

  final String badge;
  final String title;
  final String subtitle;
  final List<String> highlights;

  /// Ilustrasi fitur unggulan (Melati Asri), lihat `assets/illustrations/`.
  final String illustration;
  final Color accentColor;
}

class _IntroSplashViewState extends State<IntroSplashView> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  List<_IntroSlide> get _slides {
    final s = AppStrings.current;
    return <_IntroSlide>[
      _IntroSlide(
        badge: s.introSlide1Badge,
        title: s.introSlide1Title,
        subtitle: s.introSlide1Subtitle,
        highlights: s.introSlide1Highlights,
        illustration: 'assets/illustrations/intro_patroli.png',
        accentColor: AppColors.primary,
      ),
      _IntroSlide(
        badge: s.introSlide2Badge,
        title: s.introSlide2Title,
        subtitle: s.introSlide2Subtitle,
        highlights: s.introSlide2Highlights,
        illustration: 'assets/illustrations/intro_iuran_kas.png',
        accentColor: AppColors.primaryDeep,
      ),
      _IntroSlide(
        badge: s.introSlide3Badge,
        title: s.introSlide3Title,
        subtitle: s.introSlide3Subtitle,
        highlights: s.introSlide3Highlights,
        illustration: 'assets/illustrations/intro_darurat.png',
        accentColor: AppColors.dangerCard,
      ),
    ];
  }

  void _complete() {
    unawaited(HapticFeedback.mediumImpact());
    unawaited(IntroSplashView.markSeen());
    widget.onFinished();
  }

  void _next() {
    unawaited(HapticFeedback.selectionClick());
    if (_pageIndex < _slides.length - 1) {
      unawaited(
        _pageController.nextPage(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      _complete();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppLocaleController.instance,
      builder: (context, _) {
        final s = AppStrings.current;
        final slides = _slides;
        final isLast = _pageIndex == slides.length - 1;

        return Scaffold(
          backgroundColor: AppColors.background,
          // Desktop: keep the intro a phone-width column, not a full-screen banner.
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.formMaxWidth,
              ),
              child: SafeArea(
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                      child: Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.shield_rounded,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  widget.isDemoMode
                                      ? 'Jaga Komplek · Demo'
                                      : 'Jaga Komplek',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            key: const ValueKey<String>('intro_skip_btn'),
                            onPressed: _complete,
                            child: Text(s.skip),
                          ),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 2, 20, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: CompactLanguageChipBar(),
                      ),
                    ),
                    Expanded(
                      child: PageView.builder(
                        key: const ValueKey<String>('intro_pageview'),
                        controller: _pageController,
                        itemCount: slides.length,
                        onPageChanged: (index) =>
                            setState(() => _pageIndex = index),
                        itemBuilder: (context, index) {
                          final slide = slides[index];
                          return SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(24),
                                  child: AspectRatio(
                                    aspectRatio: 4 / 3,
                                    child: Image.asset(
                                      slide.illustration,
                                      key: ValueKey<String>(
                                        'intro_illustration_$index',
                                      ),
                                      fit: BoxFit.cover,
                                      excludeFromSemantics: true,
                                      errorBuilder:
                                          (context, error, stackTrace) =>
                                              ColoredBox(
                                                color: AppColors.primarySoft,
                                              ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    slide.badge,
                                    style: TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  slide.title,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  slide.subtitle,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                for (final bullet in slide.highlights)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Icon(
                                          Icons.check_circle_rounded,
                                          size: 20,
                                          color: slide.accentColor,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            bullet,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List<Widget>.generate(slides.length, (
                              index,
                            ) {
                              final active = index == _pageIndex;
                              return GestureDetector(
                                onTap: () => _pageController.animateToPage(
                                  index,
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                ),
                                child: AnimatedContainer(
                                  key: ValueKey<String>('intro_dot_$index'),
                                  duration: const Duration(milliseconds: 220),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  width: active ? 28 : 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? AppColors.primary
                                        : AppColors.border,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              );
                            }),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            height: 52,
                            child: FilledButton(
                              key: const ValueKey<String>('intro_next_btn'),
                              onPressed: _next,
                              child: Text(isLast ? s.startNow : s.next),
                            ),
                          ),
                          const AppVersionFooter(
                            padding: EdgeInsets.only(top: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
