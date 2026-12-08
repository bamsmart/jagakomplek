import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Shared shell for Warga screens with max 4 bottom navigation items
/// (`Beranda`, `Tagihan`, `Lapor`, `Lainnya`).
class WargaShell extends StatelessWidget {
  const WargaShell({
    super.key,
    required this.nav,
    required this.body,
    this.title,
    this.showBackButton = false,
    this.actions,
  });

  final AppNavigationController nav;
  final Widget body;
  final String? title;
  final bool showBackButton;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: title == null
          ? null
          : AppBar(
              title: Text(title!),
              leading: showBackButton
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        if (!nav.pop()) {
                          nav.go(AppRoute.wargaHome);
                        }
                      },
                    )
                  : null,
              actions: actions,
            ),
      body: SafeArea(
        top: title == null,
        child: MobileResponsiveFrame(child: body),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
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
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(
                Icons.home_rounded,
                color: AppColors.brandGreen,
              ),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(
                Icons.receipt_long_rounded,
                color: AppColors.brandGreen,
              ),
              label: 'Tagihan',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: Icon(
                Icons.chat_bubble_rounded,
                color: AppColors.brandGreen,
              ),
              label: 'Lapor',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(
                Icons.grid_view_rounded,
                color: AppColors.brandGreen,
              ),
              label: 'Lainnya',
            ),
          ],
        ),
      ),
    );
  }
}
