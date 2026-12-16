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
              onDestinationSelected: (index) {
                HapticFeedback.selectionClick();
                nav.selectWargaTab(index);
              },
              destinations: <NavigationDestination>[
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: Icon(
                    Icons.home_rounded,
                    color: AppColors.primary,
                  ),
                  label: s.navHome,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(
                    Icons.receipt_long_rounded,
                    color: AppColors.primary,
                  ),
                  label: s.navBills,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.chat_bubble_outline_rounded),
                  selectedIcon: Icon(
                    Icons.chat_bubble_rounded,
                    color: AppColors.primary,
                  ),
                  label: s.navReport,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(
                    Icons.grid_view_rounded,
                    color: AppColors.primary,
                  ),
                  label: s.navMore,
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
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
