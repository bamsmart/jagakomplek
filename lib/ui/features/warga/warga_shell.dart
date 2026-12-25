import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Persistent outer shell hosting the Warga bottom [NavigationBar] once so all
/// Warga pages transition smoothly *inside* the viewport above the bar without
/// sliding or duplicating the bottom navigation bar across pages.
class WargaPersistentShell extends StatelessWidget {
  const WargaPersistentShell({
    super.key,
    required this.nav,
    required this.child,
  });

  final AppNavigationController nav;
  final Widget child;

  static bool isInside(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_WargaShellScope>() !=
        null;
  }

  /// The theme's compact bar holds one-line labels. When a label has to wrap
  /// (enlarged text on a narrow phone, a longer language) the bar goes back
  /// to the Material height so the second line is never cut off.
  static double? _barHeight(
    BuildContext context,
    Iterable<String> labels,
    double width,
  ) {
    final theme = NavigationBarTheme.of(context);
    final style = theme.labelTextStyle?.resolve(<WidgetState>{
      WidgetState.selected,
    });
    // NavigationBar itself caps label scaling at 1.3.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final cell = width / labels.length;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final wraps = painter.width > cell;
      painter.dispose();
      if (wraps) return math.max(theme.height ?? 80, 80);
    }
    return theme.height;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.current;
    final destinations = <({IconData icon, IconData selected, String label})>[
      (
        icon: Icons.home_outlined,
        selected: Icons.home_rounded,
        label: s.navHome,
      ),
      (
        icon: Icons.receipt_long_outlined,
        selected: Icons.receipt_long_rounded,
        label: s.navBills,
      ),
      (
        icon: Icons.chat_bubble_outline_rounded,
        selected: Icons.chat_bubble_rounded,
        label: s.navReport,
      ),
      (
        icon: Icons.grid_view_outlined,
        selected: Icons.grid_view_rounded,
        label: s.navMore,
      ),
    ];
    void onSelect(int index) {
      HapticFeedback.selectionClick();
      nav.selectWargaTab(index);
    }

    final width = MediaQuery.sizeOf(context).width;
    // Tablets and desktop browsers: navigation moves to a side rail so the
    // page can use the full height and a wider column.
    if (width >= AppSpacing.wideBreakpoint) {
      final extended = width >= AppSpacing.desktopBreakpoint;
      return _WargaShellScope(
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(right: BorderSide(color: AppColors.border)),
                ),
                child: SafeArea(
                  right: false,
                  child: NavigationRail(
                    key: const ValueKey<String>('warga_side_nav'),
                    backgroundColor: AppColors.surface,
                    extended: extended,
                    minExtendedWidth: 208,
                    labelType: extended
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    groupAlignment: -0.9,
                    selectedIndex: nav.wargaTabIndex,
                    onDestinationSelected: onSelect,
                    destinations: <NavigationRailDestination>[
                      for (final d in destinations)
                        NavigationRailDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(
                            d.selected,
                            color: AppColors.primary,
                          ),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }

    return _WargaShellScope(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: child,
        bottomNavigationBar: AnnotatedRegion<SystemUiOverlayStyle>(
          // Navigation buttons sit on the bar's own color (dark in Papan Pos).
          value: AppSystemBars.overlayStyle(
            bottom:
                NavigationBarTheme.of(context).backgroundColor ??
                AppColors.surface,
          ),
          child: DecoratedBox(
            // In front of the bar, whose own fill would hide the line.
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: NavigationBar(
              key: const ValueKey<String>('warga_bottom_nav'),
              height: _barHeight(
                context,
                destinations.map((d) => d.label),
                width,
              ),
              selectedIndex: nav.wargaTabIndex,
              onDestinationSelected: onSelect,
              destinations: <NavigationDestination>[
                for (final d in destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    // Tint comes from the nav bar theme (yellow in Papan Pos).
                    selectedIcon: Icon(d.selected),
                    label: d.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WargaShellScope extends InheritedWidget {
  const _WargaShellScope({required super.child});

  @override
  bool updateShouldNotify(_WargaShellScope oldWidget) => false;
}

/// Page scaffold for Warga screens (`AppBar` + responsive content body).
/// When rendered inside [WargaPersistentShell], it omits `bottomNavigationBar`
/// so the page lives cleanly inside the persistent bottom-navigation shell.
/// When opened standalone outside the Warga shell (e.g. `Pasang aplikasi`
/// pushed from Login), it renders cleanly without attaching a Warga bottom bar.
class WargaShell extends StatelessWidget {
  const WargaShell({
    super.key,
    required this.nav,
    required this.body,
    this.title,
    this.showBackButton = false,
    this.actions,
    this.titleBadge,
    this.floatingActionButton,
    this.bottomAction,
    this.overlapsHeader = false,
  });

  final AppNavigationController nav;

  /// Optional pill FAB pinned bottom-right ("Lapor baru").
  final Widget? floatingActionButton;

  /// Main action pinned to the bottom of the page ("Bayar sekarang"), so it
  /// stays visible on small phones instead of scrolling out of view.
  final Widget? bottomAction;
  final Widget body;

  /// The body starts with a [HeaderBandOverlap], which draws the rounded lower
  /// edge of the header band itself.
  final bool overlapsHeader;
  final String? title;

  /// Optional house chip shown beside the title ("Tagihan rumah [A-12]").
  final String? titleBadge;
  final bool showBackButton;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final insideShell = WargaPersistentShell.isInside(context);
    // Tab pages carry the coloured header; pushed pages keep the quiet bar.
    final onBand = !showBackButton && HeaderBand.isActive(context);
    final page = SafeArea(
      top: title == null,
      bottom: !insideShell,
      child: MobileResponsiveFrame(safeAreaBottom: !insideShell, child: body),
    );
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomAction == null
          ? null
          : _BottomActionBar(safeBottom: !insideShell, child: bottomAction!),
      appBar: title == null
          ? null
          : AppBar(
              backgroundColor: onBand ? AppColors.panel : null,
              foregroundColor: onBand ? AppColors.onPanel : null,
              systemOverlayStyle: onBand ? AppSystemBars.onBand() : null,
              shape: onBand && !overlapsHeader
                  ? const RoundedRectangleBorder(
                      borderRadius: HeaderBand.bottomRadius,
                    )
                  : null,
              // Tab pages get a larger title; pushed pages keep 18pt beside
              // the round back button.
              titleSpacing: showBackButton ? 4 : 16,
              toolbarHeight: showBackButton
                  ? adaptiveToolbarHeight(
                      MediaQuery.textScalerOf(context),
                      fontSize: 20,
                    )
                  : HeaderBand.toolbarHeight(context),
              // Clipped to the bar: the flower is taller than it, and the bar
              // is painted over the page.
              flexibleSpace: onBand
                  ? ClipRRect(
                      borderRadius: overlapsHeader
                          ? BorderRadius.zero
                          : HeaderBand.bottomRadius,
                      child: Stack(
                        children: <Widget>[
                          BrandRingsMotif.headerBand(
                            bandTop: MediaQuery.paddingOf(context).top,
                          ),
                        ],
                      ),
                    )
                  : null,
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: AppBarTitle(
                      title!,
                      style: AppTypography.title(
                        showBackButton ? 18 : 20,
                        color: onBand ? AppColors.onPanel : null,
                      ),
                    ),
                  ),
                  if (titleBadge != null) ...<Widget>[
                    const SizedBox(width: 8),
                    HouseBadge(label: titleBadge!),
                  ],
                ],
              ),
              automaticallyImplyLeading: showBackButton,
              leading: showBackButton
                  ? AppRoundBackButton(
                      onPressed: () {
                        if (!nav.pop()) {
                          nav.go(AppRoute.wargaHome);
                        }
                      },
                    )
                  : null,
              actions: actions == null
                  ? null
                  : <Widget>[...actions!, const SizedBox(width: 12)],
            ),
      // The strip under the status bar stays coloured while the page scrolls.
      body: title == null && onBand
          ? AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppSystemBars.onBand(),
              child: ColoredBox(
                color: AppColors.panel,
                child: SafeArea(
                  bottom: false,
                  left: false,
                  right: false,
                  child: ColoredBox(color: AppColors.background, child: page),
                ),
              ),
            )
          : page,
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({required this.child, required this.safeBottom});

  final Widget child;
  final bool safeBottom;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.cardBorder)),
      ),
      child: SafeArea(
        top: false,
        bottom: safeBottom,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppSpacing.contentMaxWidthFor(
                MediaQuery.sizeOf(context).width,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
