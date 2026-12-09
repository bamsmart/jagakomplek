import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/firebase_options.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/features/warga/complaints_and_emergency_views.dart';
import 'package:jaga_komplek/ui/features/warga/info_rating_profile_views.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep decoded image cache bounded for 2–3 GB RAM Android phones.
  PaintingBinding.instance.imageCache
    ..maximumSize = 80
    ..maximumSizeBytes = 32 << 20;
  // Edge-to-edge on every Android version (enforced from Android 15).
  await AppSystemBars.init();

  final backendEnv = BackendEnvironment.fromDartDefines();
  FirebaseSupabaseSessionService? cloudAuth;
  if (backendEnv.isConfigured) {
    try {
      final ready = await FirebaseSupabaseSessionService.initialize(
        environment: backendEnv,
        firebaseOptions: DefaultFirebaseOptions.currentPlatform,
      );
      if (ready) {
        cloudAuth = FirebaseSupabaseSessionService(environment: backendEnv);
      }
    } catch (err) {
      debugPrint('Firebase/Supabase bootstrap dilewati: $err');
    }
  }

  final isProdSession =
      backendEnv.isProductionBackendReady && cloudAuth != null;
  final repository = KomplekRepository.createPilotDemo(
    offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
    isDemoMode: !isProdSession,
  );
  // Patrol photos queued offline survive an app restart.
  unawaited(repository.syncQueue.restore());
  // The household's chosen theme (Kawung, Buku Kas, Papan Pos) is restored
  // from the device; until it loads the default Kawung theme is shown.
  unawaited(AppThemeController.instance.restore());

  final initialRoute = isProdSession && cloudAuth.currentFirebaseUser == null
      ? AppRoute.login
      : AppRoute.wargaHome;
  final navController = AppNavigationController(initialRoute: initialRoute);

  if (isProdSession) {
    ClientErrorReporter(rpcGateway: cloudAuth.rpcGateway).installGlobalHandlers(
      currentRoute: () => navController.currentRoute.path,
    );
    unawaited(
      cloudAuth.pushService.initialize(
        onNotificationRoute: navController.push,
      ),
    );
  }

  runApp(
    JagaKomplekApp(
      repository: repository,
      navController: navController,
      environment: backendEnv,
      cloudAuth: cloudAuth,
    ),
  );
}

/// Root application widget. Holds the [AppSession] and rebuilds the router
/// whenever a new complex is created or joined on this phone.
class JagaKomplekApp extends StatefulWidget {
  JagaKomplekApp({
    super.key,
    KomplekRepository? repository,
    AppNavigationController? navController,
    this.environment,
    this.cloudAuth,
  })  : repository = repository ?? KomplekRepository.createPilotDemo(),
        navController = navController ?? AppNavigationController();

  final KomplekRepository repository;
  final AppNavigationController navController;
  final BackendEnvironment? environment;
  final FirebaseSupabaseSessionService? cloudAuth;

  @override
  State<JagaKomplekApp> createState() => _JagaKomplekAppState();
}

class _JagaKomplekAppState extends State<JagaKomplekApp> {
  late final AppSession _session = AppSession(
    widget.repository,
    environment: widget.environment,
    cloudAuth: widget.cloudAuth,
  );
  late KomplekRepository _activeRepository = widget.repository;
  late AppNavigationController _nav = widget.navController;
  bool _ownsNav = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSessionChanged);
    if (!widget.repository.isDemoMode && widget.cloudAuth != null) {
      unawaited(_session.restoreCloudSession());
    }
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (identical(_activeRepository, _session.repository)) {
      setState(() {});
      return;
    }
    _activeRepository = _session.repository;
    final previousOwnedNav = _ownsNav ? _nav : null;
    setState(() {
      _nav = AppNavigationController(initialRoute: _session.initialRoute);
      _ownsNav = true;
    });
    // Dispose the previous internally-owned controller after the frame so
    // the old _ComplexApp has unsubscribed cleanly.
    if (previousOwnedNav != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previousOwnedNav.dispose();
      });
    }
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    if (_ownsNav) {
      _nav.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSessionScope(
      session: _session,
      child: _ComplexApp(
        key: ObjectKey(_session.repository),
        repository: _session.repository,
        navController: _nav,
        session: _session,
      ),
    );
  }
}

/// The app for one complex (`AppRoute` + `KomplekRepository`).
class _ComplexApp extends StatefulWidget {
  const _ComplexApp({
    super.key,
    required this.repository,
    required this.navController,
    required this.session,
  });

  final KomplekRepository repository;
  final AppNavigationController navController;
  final AppSession session;

  @override
  State<_ComplexApp> createState() => _ComplexAppState();
}

class _ComplexAppState extends State<_ComplexApp> {
  late final PaymentDraftController _paymentDraft;
  late final AppRouterDelegate _routerDelegate;
  late final AppRouteInformationParser _routeInformationParser;

  @override
  void initState() {
    super.initState();
    _paymentDraft = PaymentDraftController.forRepository(widget.repository);
    _routerDelegate = AppRouterDelegate(
      repository: widget.repository,
      nav: widget.navController,
      paymentDraft: _paymentDraft,
    );
    _routeInformationParser = AppRouteInformationParser(
      onInviteCode: (code) => widget.session.pendingInviteCode = code,
    );
    AppThemeController.instance.addListener(_onThemeChanged);
  }

  /// Theme tokens are read statically, so every element is rebuilt when the
  /// household switches theme. Navigation and form state are preserved.
  void _onThemeChanged() {
    if (!mounted) return;
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void dispose() {
    AppThemeController.instance.removeListener(_onThemeChanged);
    _paymentDraft.dispose();
    _routerDelegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Jaga Komplek',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(),
      // Default system bar style + tap-outside keyboard dismiss + bounded text
      // scaling so lansia large-font settings stay legible without clipping.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: 0.9,
        maxScaleFactor: 1.35,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppSystemBars.overlayStyle(),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
      routerDelegate: _routerDelegate,
      routeInformationParser: _routeInformationParser,
    );
  }
}

class AppRouterDelegate extends RouterDelegate<AppRoute>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<AppRoute> {
  AppRouterDelegate({
    required this.repository,
    required this.nav,
    required this.paymentDraft,
  }) : _screenListenable = Listenable.merge(<Listenable>[
          repository,
          paymentDraft,
        ]) {
    nav.addListener(notifyListeners);
  }

  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController paymentDraft;
  final Listenable _screenListenable;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  final GlobalKey<NavigatorState> _wargaShellNavigatorKey =
      GlobalKey<NavigatorState>();

  final _ModalRouteObserver _rootModalObserver = _ModalRouteObserver();
  final _ModalRouteObserver _wargaModalObserver = _ModalRouteObserver();

  bool _isExitDialogOpen = false;

  @override
  AppRoute? get currentConfiguration => nav.currentRoute;

  @override
  void dispose() {
    nav.removeListener(notifyListeners);
    super.dispose();
  }

  bool _handledInitialRoute = false;

  @override
  Future<void> setNewRoutePath(AppRoute configuration) async {
    if (!_handledInitialRoute) {
      _handledInitialRoute = true;
      if (nav.hasCustomInitialRoute && configuration == AppRoute.wargaHome) {
        return;
      }
    }
    nav.go(configuration);
  }

  @override
  Future<bool> popRoute() async {
    final rootNavigator = navigatorKey.currentState;
    if (rootNavigator == null) return false;

    // 1. If an imperative modal (Dialog, BottomSheet, PhotoViewer) is open on
    // the root Navigator or inside the Warga shell Navigator, dismiss it first.
    if (_rootModalObserver.hasImperativeModal && rootNavigator.canPop()) {
      final didPop = await rootNavigator.maybePop();
      if (didPop) return true;
    }
    final shellNavigator = _wargaShellNavigatorKey.currentState;
    if (shellNavigator != null &&
        _wargaModalObserver.hasImperativeModal &&
        shellNavigator.canPop()) {
      final didPop = await shellNavigator.maybePop();
      if (didPop) return true;
    }

    // 2. Otherwise use the EXACT same declarative pop as the top-left AppBar
    // back button (`nav.pop()`), so `nav.stack` and `Navigator.pages` stay
    // 100% synchronized with zero mid-transition re-push or glitch.
    if (nav.pop()) {
      return true;
    }

    // 3. Otherwise we are on a root screen: handle section backstack / home
    // fallback or exit confirmation without blocking popRoute().
    unawaited(_handleRootBackRequest());
    return true;
  }

  Future<void> _handleRootBackRequest() async {
    // 1. Inside Pengurus dashboard, pop visited sections back to Home section first.
    if (nav.popAdminSection()) {
      return;
    }

    // 2. Exit confirmation dialog is ONLY shown on role Home screens (or root login).
    // If on a non-home screen with depth 1 (e.g. deep link), return to its Home route.
    if (!nav.isHomeRoute) {
      nav.go(nav.fallbackHomeRoute);
      return;
    }

    if (_isExitDialogOpen) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;

    _isExitDialogOpen = true;
    try {
      final shouldExit = await showDialog<bool>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          key: const ValueKey<String>('exit_app_dialog'),
          icon: Icon(
            Icons.exit_to_app_rounded,
            color: AppColors.dangerBorder,
            size: 32,
          ),
          title: const Text('Keluar dari aplikasi?'),
          content: const Text('Yakin mau keluar dari aplikasi Jaga Komplek?'),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('exit_cancel_btn'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              key: const ValueKey<String>('exit_confirm_btn'),
              style: AppButtonStyles.destructiveFilled(),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Ya, keluar'),
            ),
          ],
        ),
      );
      if (shouldExit == true) {
        await SystemNavigator.pop();
      }
    } finally {
      _isExitDialogOpen = false;
    }
  }

  Widget _buildScreenForRoute(AppRoute route) {
    if (!AppRouteGuard.canAccess(
      route,
      user: repository.currentUser,
      isDemoMode: repository.isDemoMode,
      hasActiveGuard: repository.currentGuard != null,
    )) {
      return _UnauthorizedRouteView(route: route, nav: nav);
    }
    return switch (route.path) {
      '/masuk' => LoginView(repository: repository, nav: nav),
      '/mulai' => CreateComplexView(repository: repository, nav: nav),
      '/gabung' => JoinWithCodeView(repository: repository, nav: nav),
      '/warga' => WargaHomeView(repository: repository, nav: nav),
      '/warga/daftar' => RegisterHouseView(repository: repository, nav: nav),
      '/warga/menunggu' => PendingApprovalView(
          repository: repository,
          nav: nav,
        ),
      '/warga/sewa' => RegisterTenantView(repository: repository, nav: nav),
      '/warga/notifikasi' => NotificationSettingsView(
          repository: repository,
          nav: nav,
        ),
      '/warga/tagihan' => BillsCalendarView(
          repository: repository,
          nav: nav,
          draft: paymentDraft,
        ),
      '/warga/bayar' => PayDuesView(
          repository: repository,
          nav: nav,
          draft: paymentDraft,
        ),
      '/warga/upload-bukti' => UploadProofView(
          repository: repository,
          nav: nav,
          draft: paymentDraft,
        ),
      '/warga/riwayat-bayar' => PaymentHistoryView(
          repository: repository,
          nav: nav,
        ),
      '/warga/kas' => ComplexCashView(repository: repository, nav: nav),
      '/warga/laporan' => FinancialReportsView(
          repository: repository,
          nav: nav,
        ),
      '/warga/status-rumah' => AllHousesStatusView(
          repository: repository,
          nav: nav,
        ),
      '/warga/lapor' => ReportComplaintView(repository: repository, nav: nav),
      '/warga/keluhan' => ComplaintListView(repository: repository, nav: nav),
      '/warga/keluhan/detail' => ComplaintDetailView(
          repository: repository,
          nav: nav,
        ),
      '/warga/darurat' => EmergencyActiveView(repository: repository, nav: nav),
      '/warga/info' => ComplexInfoView(repository: repository, nav: nav),
      '/warga/pengumuman' => AnnouncementsView(
          repository: repository,
          nav: nav,
        ),
      '/warga/rating' => GuardRatingView(repository: repository, nav: nav),
      '/warga/keaktifan' => CitizenActivenessView(
          repository: repository,
          nav: nav,
        ),
      '/warga/profil' => HouseProfileView(repository: repository, nav: nav),
      '/warga/saran' => AppFeedbackView(repository: repository, nav: nav),
      '/warga/pasang' => InstallAppGuideView(nav: nav),
      '/warga/komunitas' => WargaCommunityHubView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/masuk-shift' => GuardShiftCheckInView(
          repository: repository,
          nav: nav,
        ),
      '/satpam' => SatpamHomeView(repository: repository, nav: nav),
      '/satpam/patroli' => PatrolCameraView(repository: repository, nav: nav),
      '/satpam/riwayat-patroli' => PatrolHistoryAndDisputeView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/rumah-titipan' => EntrustedHousesView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/tugas-keluhan' => GuardComplaintTasksView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/darurat' => GuardEmergencyView(repository: repository, nav: nav),
      '/satpam/jadwal' => GuardScheduleAndOffersView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/aktivitas' => ExtraActivityView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/izin' => LeaveSwapView(repository: repository, nav: nav),
      '/satpam/poin' => GuardPointsAndRatingView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/slip' => PayslipView(repository: repository, nav: nav),
      '/satpam/kasbon' => GuardCashAdvanceView(
          repository: repository,
          nav: nav,
        ),
      '/satpam/aturan' => GuardRulesView(repository: repository, nav: nav),
      '/satpam/pos' => GateOperationsView(repository: repository, nav: nav),
      '/pengurus' => AdminDashboardView(repository: repository, nav: nav),
      '/pengurus/audit' => AuditLogView(repository: repository, nav: nav),
      _ => WargaHomeView(repository: repository, nav: nav),
    };
  }

  @override
  Widget build(BuildContext context) {
    final stack = nav.stack;
    final startsWithWargaShell = stack.isNotEmpty &&
        AppNavigationController.isWargaShellRoute(stack.first);

    var wargaShellPrefixLength = 0;
    if (startsWithWargaShell) {
      while (wargaShellPrefixLength < stack.length &&
          AppNavigationController.isWargaShellRoute(
            stack[wargaShellPrefixLength],
          )) {
        wargaShellPrefixLength++;
      }
    }

    final pages = <Page<void>>[];
    if (startsWithWargaShell) {
      final innerRoutes = stack.sublist(0, wargaShellPrefixLength);
      pages.add(_buildWargaShellPage(innerRoutes: innerRoutes));
      for (var i = wargaShellPrefixLength; i < stack.length; i++) {
        pages.add(_buildPage(route: stack[i], isRoot: false));
      }
    } else {
      for (var i = 0; i < stack.length; i++) {
        pages.add(_buildPage(route: stack[i], isRoot: i == 0));
      }
    }

    return Navigator(
      key: navigatorKey,
      pages: pages,
      observers: <NavigatorObserver>[_rootModalObserver],
      onDidRemovePage: (page) {
        final key = page.key;
        if (key is ValueKey<String>) {
          nav.syncRemovedPath(key.value);
        }
      },
    );
  }

  Page<void> _buildWargaShellPage({required List<AppRoute> innerRoutes}) {
    final innerPages = <Page<void>>[
      for (final route in innerRoutes)
        MaterialPage<void>(
          key: ValueKey<String>(route.path),
          child: ListenableBuilder(
            listenable: _screenListenable,
            builder: (_, _) => _buildScreenForRoute(route),
          ),
        ),
    ];

    final shellWidget = PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !nav.pop()) {
          unawaited(_handleRootBackRequest());
        }
      },
      child: WargaPersistentShell(
        nav: nav,
        child: ClipRect(
          child: Navigator(
            key: _wargaShellNavigatorKey,
            pages: innerPages,
            observers: <NavigatorObserver>[_wargaModalObserver],
            onDidRemovePage: (page) {
              final key = page.key;
              if (key is ValueKey<String>) {
                nav.syncRemovedPath(key.value);
              }
            },
          ),
        ),
      ),
    );

    return MaterialPage<void>(
      key: const ValueKey<String>('warga_persistent_shell'),
      child: shellWidget,
    );
  }

  Page<void> _buildPage({required AppRoute route, required bool isRoot}) {
    Widget child = ListenableBuilder(
      listenable: _screenListenable,
      builder: (_, _) => _buildScreenForRoute(route),
    );
    if (isRoot) {
      child = PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            unawaited(_handleRootBackRequest());
          }
        },
        child: child,
      );
    }

    return MaterialPage<void>(key: ValueKey<String>(route.path), child: child);
  }
}

/// Tracks imperative modal routes (AlertDialog, ModalBottomSheet, PopupMenu)
/// pushed on top of declarative [Page] routes so hardware Back closes open
/// modals first and otherwise runs the exact same declarative `nav.pop()` as
/// the top-left AppBar back button.
class _ModalRouteObserver extends NavigatorObserver {
  final Set<Route<dynamic>> _imperativeRoutes = <Route<dynamic>>{};

  bool get hasImperativeModal => _imperativeRoutes.isNotEmpty;

  bool _isImperative(Route<dynamic> route) => route.settings is! Page<dynamic>;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_isImperative(route)) {
      _imperativeRoutes.add(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _imperativeRoutes.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _imperativeRoutes.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _imperativeRoutes.remove(oldRoute);
    if (newRoute != null && _isImperative(newRoute)) {
      _imperativeRoutes.add(newRoute);
    }
  }
}

class _UnauthorizedRouteView extends StatelessWidget {
  const _UnauthorizedRouteView({required this.route, required this.nav});

  final AppRoute route;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final isGuardRoute = route.path.startsWith('/satpam');
    return Scaffold(
      backgroundColor: AppColors.background,
      body: MobileResponsiveFrame(
        safeAreaTop: true,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppEmptyState(
              icon: Icons.lock_outline_rounded,
              title: isGuardRoute
                  ? 'Khusus petugas jaga'
                  : 'Khusus pengurus komplek',
              message: isGuardRoute
                  ? 'Masuk shift terlebih dahulu dengan PIN satpam untuk membuka halaman patroli.'
                  : 'Akun Anda tidak memiliki akses pengurus untuk membuka halaman ini.',
              action: AppPrimaryButton(
                label:
                    isGuardRoute ? 'Masuk shift satpam' : 'Kembali ke beranda',
                icon: isGuardRoute ? Icons.badge_outlined : Icons.home_outlined,
                onPressed: () => nav.go(
                  isGuardRoute ? AppRoute.satpamMasukShift : AppRoute.wargaHome,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
