import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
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
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: NavigationBar(
              key: const ValueKey<String>('warga_bottom_nav'),
              selectedIndex: nav.wargaTabIndex,
              onDestinationSelected: onSelect,
              destinations: <NavigationDestination>[
                for (final d in destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected, color: AppColors.primary),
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
  });

  final AppNavigationController nav;

  /// Optional pill FAB pinned bottom-right ("Lapor baru").
  final Widget? floatingActionButton;

  /// Main action pinned to the bottom of the page ("Bayar sekarang"), so it
  /// stays visible on small phones instead of scrolling out of view.
  final Widget? bottomAction;
  final Widget body;
  final String? title;

  /// Optional house chip shown beside the title ("Tagihan rumah [A-12]").
  final String? titleBadge;
  final bool showBackButton;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final insideShell = WargaPersistentShell.isInside(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomAction == null
          ? null
          : _BottomActionBar(safeBottom: !insideShell, child: bottomAction!),
      appBar: title == null
          ? null
          : AppBar(
              // Tab pages get a larger title; pushed pages keep 18pt beside
              // the round back button.
              titleSpacing: showBackButton ? null : 20,
              toolbarHeight: adaptiveToolbarHeight(
                MediaQuery.textScalerOf(context),
                base: showBackButton ? kToolbarHeight : 68,
                fontSize: 20,
              ),
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: AppBarTitle(
                      title!,
                      style: AppTypography.title(20, weight: FontWeight.w700),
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
                  ? IconButton(
                      tooltip: AppStrings.current.back,
                      // A small round back button, like the bell on Beranda.
                      icon: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          size: 18,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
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
      body: SafeArea(
        top: title == null,
        bottom: !insideShell,
        child: MobileResponsiveFrame(safeAreaBottom: !insideShell, child: body),
      ),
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
        border: Border(top: BorderSide(color: AppColors.border)),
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
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
