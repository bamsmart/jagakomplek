import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Dedicated standalone Demo App entrypoint (`#9`):
/// - Runs 100% offline with zero Firebase/Supabase keys required
/// - Installs side-by-side with production via Android `--flavor demo`
///   (`com.yubana.jagakomplek.demo` / "Jaga Komplek Demo")
/// - Starts with the 3-slide product highlight splash (`#6`)
/// - Provides a compact top role-switcher (Warga / Satpam / Pengurus) + Reset Demo.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 80
    ..maximumSizeBytes = 32 << 20;
  await AppSystemBars.init();
  unawaited(AppThemeController.instance.restore());
  unawaited(AppLocaleController.instance.restore());

  runApp(const JagaKomplekDemoApp());
}

/// Root widget for the dedicated demo app, supporting instant 1-tap state reset.
class JagaKomplekDemoApp extends StatefulWidget {
  const JagaKomplekDemoApp({super.key, this.showIntro = true});

  final bool showIntro;

  @override
  State<JagaKomplekDemoApp> createState() => _JagaKomplekDemoAppState();
}

class _JagaKomplekDemoAppState extends State<JagaKomplekDemoApp> {
  int _resetCounter = 0;
  late KomplekRepository _repository = KomplekRepository.createPilotDemo();
  late AppNavigationController _navController = AppNavigationController();

  void _resetDemoData() {
    unawaited(HapticFeedback.mediumImpact());
    final oldNav = _navController;
    setState(() {
      _resetCounter++;
      _repository = KomplekRepository.createPilotDemo();
      _navController = AppNavigationController();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldNav.dispose();
    });
  }

  @override
  void dispose() {
    _navController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return JagaKomplekApp(
      key: ValueKey<int>(_resetCounter),
      repository: _repository,
      navController: _navController,
      showIntroOnFirstLaunch: widget.showIntro && _resetCounter == 0,
      demoBannerBuilder: (context, repo, nav) => _DemoQuickControlBar(
        repository: repo,
        nav: nav,
        onResetDemo: _resetDemoData,
      ),
    );
  }
}

enum _DemoPersona { warga, satpam, pengurus }

class _DemoQuickControlBar extends StatelessWidget {
  const _DemoQuickControlBar({
    required this.repository,
    required this.nav,
    required this.onResetDemo,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;
  final VoidCallback onResetDemo;

  void _switchTo(_DemoPersona persona) {
    unawaited(HapticFeedback.selectionClick());
    final accounts = repository.demoAccounts;
    switch (persona) {
      case _DemoPersona.warga:
        final warga = accounts
            .where(
              (u) => u.primaryRole != AppRole.satpam && !u.hasCommitteeRole,
            )
            .firstOrNull;
        if (warga != null) repository.switchDemoAccount(warga);
        repository.setAppMode(AppMode.warga);
        nav.go(AppRoute.wargaHome);
      case _DemoPersona.satpam:
        final guard = accounts
            .where((u) => u.primaryRole == AppRole.satpam)
            .firstOrNull;
        if (guard != null) repository.switchDemoAccount(guard);
        nav.go(AppRoute.satpamHome);
      case _DemoPersona.pengurus:
        final admin = accounts.where((u) => u.hasCommitteeRole).firstOrNull;
        if (admin != null) repository.switchDemoAccount(admin);
        repository.setAppMode(AppMode.pengurus);
        nav.go(AppRoute.pengurusDashboard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localeCtrl = AppLocaleController.instance;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[nav, localeCtrl]),
      builder: (context, _) {
        final s = AppStrings.current;
        final path = nav.currentRoute.path;
        final activePersona = path.startsWith('/satpam')
            ? _DemoPersona.satpam
            : path.startsWith('/pengurus')
            ? _DemoPersona.pengurus
            : _DemoPersona.warga;
        return Material(
          color: AppColors.darkInk,
          child: SafeArea(
            bottom: false,
            child: Container(
              key: const ValueKey<String>('demo_control_bar'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'DEMO',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.accentInk,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _DemoRoleChip(
                            key: const ValueKey<String>('demo_switch_warga'),
                            label: s.demoRoleWarga,
                            active: activePersona == _DemoPersona.warga,
                            onTap: () => _switchTo(_DemoPersona.warga),
                          ),
                          const SizedBox(width: 6),
                          _DemoRoleChip(
                            key: const ValueKey<String>('demo_switch_satpam'),
                            label: s.demoRoleSatpam,
                            active: activePersona == _DemoPersona.satpam,
                            onTap: () => _switchTo(_DemoPersona.satpam),
                          ),
                          const SizedBox(width: 6),
                          _DemoRoleChip(
                            key: const ValueKey<String>('demo_switch_pengurus'),
                            label: s.demoRolePengurus,
                            active: activePersona == _DemoPersona.pengurus,
                            onTap: () => _switchTo(_DemoPersona.pengurus),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    button: true,
                    label: 'Ganti bahasa (${localeCtrl.language.nativeName})',
                    child: InkWell(
                      key: const ValueKey<String>('demo_cycle_language_btn'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(localeCtrl.cycleNext());
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.darkSurfaceSecondary,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.accent),
                        ),
                        child: Text(
                          localeCtrl.language.shortBadge,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    button: true,
                    label: 'Reset Data Demo',
                    child: InkWell(
                      key: const ValueKey<String>('demo_reset_btn'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: onResetDemo,
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(
                          Icons.restart_alt_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DemoRoleChip extends StatelessWidget {
  const _DemoRoleChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.darkSurfaceSecondary,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? AppColors.primary : AppColors.darkBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.textOnDarkMuted,
          ),
        ),
      ),
    );
  }
}
