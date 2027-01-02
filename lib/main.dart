import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/client_error_reporter.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/sos_alarm.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/firebase_options.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/app_update_gate.dart';
import 'package:jaga_komplek/ui/core/widgets/visible_route_listenable_builder.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/intro_splash_view.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/onboarding/session_loading_view.dart';
import 'package:jaga_komplek/ui/features/onboarding/start_choice_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/complex_setup_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_management_pages.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/features/warga/complaints_and_emergency_views.dart';
import 'package:jaga_komplek/ui/features/warga/info_rating_profile_views.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/titip_rumah_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/features/warga/warga_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Top-level FCM background handler (Android) so background/terminated pushes
/// wake the isolate cleanly and initialize Firebase when needed.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (kIsWeb) return;
  if (Firebase.apps.isEmpty &&
      DefaultFirebaseOptions.isCurrentPlatformConfigured) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (_) {
      // Safe if Firebase was already initialized by the main isolate.
    }
  }
  await SosAlarm.handleInBackground(
    message.data,
    body: message.notification?.body,
  );
}

Future<void> main() async {
  // Links shared over WhatsApp are plain paths (`/gabung/KODE`, `/pos/KODE`).
  // The default hash strategy only reads `#/...`, so an opened invite link
  // would land on the home screen with its code lost.
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  // Keep decoded image cache bounded for 2–3 GB RAM Android phones.
  // The web build shares one browser tab's memory with CanvasKit, so it gets
  // a tighter cap than the Android app.
  PaintingBinding.instance.imageCache
    ..maximumSize = kIsWeb ? 50 : 80
    ..maximumSizeBytes = (kIsWeb ? 20 : 32) << 20;
  // Edge-to-edge on every Android version (enforced from Android 15).
  await AppSystemBars.init();
  // Commercial-grade zero-crash boundary: never show Flutter's raw red/gray
  // error box to residents or guards in release builds.
  if (kReleaseMode) {
    ErrorWidget.builder = buildFriendlyErrorWidget;
  }

  final backendEnv = BackendEnvironment.fromDartDefines();
  FirebaseSupabaseSessionService? cloudAuth;
  if (backendEnv.isConfigured &&
      DefaultFirebaseOptions.isCurrentPlatformConfigured) {
    try {
      final ready = await FirebaseSupabaseSessionService.initialize(
        environment: backendEnv,
        firebaseOptions: DefaultFirebaseOptions.currentPlatform,
      );
      if (ready) {
        cloudAuth = FirebaseSupabaseSessionService(environment: backendEnv);
      }
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Firebase/Supabase bootstrap dilewati: $safe');
    }
  }

  final isProdMode = !backendEnv.demoModeFlag;
  final isProdSession =
      backendEnv.isProductionBackendReady && cloudAuth != null;
  // NEVER fall back to Komplek Melati Asri pilot demo data when DEMO_MODE=false,
  // even if Firebase/Supabase init threw while booting offline.
  final repository = isProdMode
      ? SupabaseSnapshotHydrator.createAwaitingAuthRepository(
          offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
        )
      : KomplekRepository.createPilotDemo(
          offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
        );
  // Patrol & payment photos queued offline survive an app restart.
  unawaited(repository.syncQueue.restore());
  // The household's chosen theme (Hijau until they pick one) & display
  // language (ID, EN, JV, SU) are restored from the device.
  unawaited(AppThemeController.instance.restore());
  unawaited(AppLocaleController.instance.restore());

  // Production never paints a role home before the session profile is known:
  // signed out -> Masuk; a saved session -> Memuat until restore decides.
  final restoredUser = cloudAuth == null
      ? null
      : await cloudAuth.waitForRestoredUser();
  final initialRoute = !isProdMode
      ? AppRoute.wargaHome
      : restoredUser == null
      ? AppRoute.login
      : AppRoute.loading;
  final navController = AppNavigationController(initialRoute: initialRoute);
  KomplekRepository Function() activeRepoGetter = () => repository;
  AppNavigationController Function() activeNavGetter = () => navController;
  AppSession? activeSession;
  AppRoute? pendingPushRoute;

  void handlePushRoute(AppRoute route) {
    final nav = activeNavGetter();
    final repo = activeRepoGetter();
    if (nav.currentRoute == AppRoute.login ||
        nav.currentRoute == AppRoute.loading) {
      final session = activeSession;
      if (session != null) {
        session.postLoginIntent = route;
      } else {
        pendingPushRoute = route;
      }
      return;
    }
    final session = activeSession;
    if (session != null &&
        !repo.isDemoMode &&
        !repo.isGuardPostDevice &&
        session.isSignedIn &&
        !session.hasActiveCloudComplex) {
      // The committee/guard waiting screen reacts to its own pushes.
      if (nav.currentRoute == AppRoute.joinInvite &&
          route != AppRoute.wargaHome &&
          route != AppRoute.wargaMenunggu) {
        return;
      }
      // Still the empty placeholder complex: pushing a home onto it would show
      // a blank home. Load the real one, or show the registration status.
      unawaited(
        session.resolvePushWithoutComplex(route).then((target) {
          if (target != null) activeNavGetter().go(target);
        }),
      );
      return;
    }
    final target = PushRouteResolver.resolveForUser(
      route,
      user: repo.currentUser,
      isDemoMode: repo.isDemoMode,
      hasActiveGuard: repo.currentGuard != null,
    );
    nav.push(target);
  }

  if (isProdSession) {
    if (!kIsWeb) {
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );
    }
    ClientErrorReporter(rpcGateway: cloudAuth.rpcGateway).installGlobalHandlers(
      currentRoute: () => activeNavGetter().currentRoute.path,
    );
    cloudAuth.pushService.foregroundMessages.listen(
      (data) => unawaited(activeSession?.onPushMessage(data)),
    );
    unawaited(
      cloudAuth.pushService.initialize(
        hasSignedInUser: restoredUser != null,
        onNotificationRoute: handlePushRoute,
        onUnauthorizedShiftReported: (attendanceId) async {
          // Update local state without double-firing the cloud RPC; send exactly
          // one authoritative RPC call to lock the guard's PIN on the server.
          activeRepoGetter().reportUnauthorizedShiftCheckIn(
            attendanceId: attendanceId,
            notifyCloud: false,
          );
          await cloudAuth!.rpcGateway.reportUnauthorizedShiftCheckIn(
            attendanceId: attendanceId,
          );
        },
      ),
    );
  }

  var introSeen = true;
  try {
    introSeen = await IntroSplashView.hasBeenSeen();
  } catch (err) {
    final safe = SensitiveRedactor.redact('$err', singleLine: true);
    debugPrint('IntroSplashView.hasBeenSeen skipped: $safe');
  }

  runApp(
    JagaKomplekApp(
      repository: repository,
      navController: navController,
      environment: backendEnv,
      cloudAuth: cloudAuth,
      updateController: isProdSession
          ? AppUpdateController(
              fetchMinBuild: () async =>
                  (await cloudAuth!.rpcGateway.getMinAppBuild(
                    'android',
                  )).valueOrNull,
            )
          : null,
      showIntroOnFirstLaunch: !introSeen,
      onActiveRepositoryChanged: (repo) {
        activeRepoGetter = () => repo;
      },
      onActiveNavChanged: (nav) {
        activeNavGetter = () => nav;
      },
      onSessionCreated: (session) {
        activeSession = session;
        if (pendingPushRoute != null) {
          session.postLoginIntent ??= pendingPushRoute;
          pendingPushRoute = null;
        }
      },
    ),
  );
}

/// Calm, zero-crash fallback widget used by [ErrorWidget.builder] in release
/// builds so a single widget exception never breaks the screen with a raw box.
Widget buildFriendlyErrorWidget(FlutterErrorDetails details) {
  return Material(
    color: const Color(0xFFF1F5F2),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.info_outline_rounded,
                size: 40,
                color: Color(0xFF07472F),
              ),
              SizedBox(height: 12),
              Text(
                'Tampilan mengalami kendala sementara',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF07472F),
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Silakan kembali ke halaman sebelumnya atau muat ulang aplikasi.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: Color(0xFF44554C),
                ),
              ),
            ],
          ),
        ),
      ),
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
    this.showIntroOnFirstLaunch = false,
    this.onActiveRepositoryChanged,
    this.onActiveNavChanged,
    this.onSessionCreated,
    this.demoBannerBuilder,
    this.updateController,
  }) : repository = repository ?? KomplekRepository.createPilotDemo(),
       navController = navController ?? AppNavigationController();

  final KomplekRepository repository;
  final AppNavigationController navController;
  final BackendEnvironment? environment;
  final FirebaseSupabaseSessionService? cloudAuth;

  /// Shows the 3-slide product highlight splash (`#6`) before entering the app.
  final bool showIntroOnFirstLaunch;
  final ValueChanged<KomplekRepository>? onActiveRepositoryChanged;
  final ValueChanged<AppNavigationController>? onActiveNavChanged;
  final ValueChanged<AppSession>? onSessionCreated;

  /// Optional top overlay builder used by the dedicated demo app (`lib/main_demo.dart`).
  final Widget Function(
    BuildContext context,
    KomplekRepository repository,
    AppNavigationController nav,
  )?
  demoBannerBuilder;

  /// Asks an outdated Android install to update; null in demo mode.
  final AppUpdateController? updateController;

  @override
  State<JagaKomplekApp> createState() => _JagaKomplekAppState();
}

class _JagaKomplekAppState extends State<JagaKomplekApp>
    with WidgetsBindingObserver {
  late final AppSession _session = AppSession(
    widget.repository,
    environment: widget.environment,
    cloudAuth: widget.cloudAuth,
  );
  late KomplekRepository _activeRepository = widget.repository;
  late AppNavigationController _nav = widget.navController;

  /// Codes in the address the app was opened with. Read before the intro
  /// slides show: their plain Navigator rewrites the browser address to `/`,
  /// so the router would never see `/gabung/KODE` of a first-time visitor,
  /// who is exactly the person opening an invite link.
  late final ({String? invite, String? pos}) _openedWithCodes =
      AppRouteInformationParser.codesFromPath(
        Uri.tryParse(
              WidgetsBinding.instance.platformDispatcher.defaultRouteName,
            )?.path ??
            '',
      );

  /// Someone opening an invite or pairing link goes straight to it; the
  /// product slides can wait for a later, plain launch.
  late bool _showingIntro =
      widget.showIntroOnFirstLaunch &&
      _openedWithCodes.invite == null &&
      _openedWithCodes.pos == null;
  bool _ownsNav = false;

  @override
  void initState() {
    super.initState();
    final codes = _openedWithCodes;
    if (codes.invite != null) _session.pendingInviteCode = codes.invite;
    if (codes.pos != null) _session.pendingPosPairCode = codes.pos;
    widget.onSessionCreated?.call(_session);
    widget.onActiveRepositoryChanged?.call(_activeRepository);
    widget.onActiveNavChanged?.call(_nav);
    _session.addListener(_onSessionChanged);
    AppLocaleController.instance.addListener(_onLocaleChanged);
    WidgetsBinding.instance.addObserver(this);
    _watchNav(_nav);
    if (!widget.repository.isDemoMode && widget.cloudAuth != null) {
      unawaited(_session.restoreCloudSession());
    }
    unawaited(widget.updateController?.check());
  }

  // Fresh data on every page: opening a screen (or bringing the app back to
  // the front) loads the newest server data; Realtime fills the gaps.
  AppNavigationController? _watchedNav;
  String? _lastScreenKey;

  void _watchNav(AppNavigationController nav) {
    _watchedNav?.removeListener(_onNavChanged);
    _watchedNav = nav;
    _lastScreenKey = _screenKey(nav);
    nav.addListener(_onNavChanged);
  }

  static String _screenKey(AppNavigationController nav) =>
      '${nav.currentRoute.path}#${nav.currentAdminSection}';

  void _onNavChanged() {
    final nav = _watchedNav;
    if (nav == null) return;
    final key = _screenKey(nav);
    if (key == _lastScreenKey) return;
    _lastScreenKey = key;
    _session.refreshOnScreenOpen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _session.setAppInForeground(true);
        _session.refreshOnScreenOpen(minInterval: Duration.zero);
        unawaited(_session.checkAcceptanceOnResume());
        unawaited(widget.updateController?.check());
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _session.setAppInForeground(false);
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _onLocaleChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (identical(_activeRepository, _session.repository)) {
      setState(() {});
      return;
    }
    _activeRepository = _session.repository;
    widget.onActiveRepositoryChanged?.call(_activeRepository);
    final previousOwnedNav = _ownsNav ? _nav : null;
    setState(() {
      _nav = AppNavigationController(initialRoute: _session.initialRoute);
      _ownsNav = true;
    });
    widget.onActiveNavChanged?.call(_nav);
    _watchNav(_nav);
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
    WidgetsBinding.instance.removeObserver(this);
    _watchedNav?.removeListener(_onNavChanged);
    _watchedNav = null;
    AppLocaleController.instance.removeListener(_onLocaleChanged);
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    if (_ownsNav) {
      _nav.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_showingIntro) {
      return MaterialApp(
        onGenerateTitle: (context) => context.l10n.appTitle,
        locale: AppLocaleController.instance.locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        localeResolutionCallback: appLocaleResolutionCallback,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.buildTheme(),
        home: IntroSplashView(
          isDemoMode: _session.repository.isDemoMode,
          onFinished: () {
            if (mounted) {
              setState(() => _showingIntro = false);
            }
          },
        ),
      );
    }
    return AppSessionScope(
      session: _session,
      child: _ComplexApp(
        key: ObjectKey(_session.repository),
        repository: _session.repository,
        navController: _nav,
        session: _session,
        demoBannerBuilder: widget.demoBannerBuilder,
        updateController: widget.updateController,
      ),
    );
  }
}

/// Clamps system text scaling to `[0.9, 1.35]` using a concrete linear scaler
/// instead of [MediaQuery.withClampedTextScaling] (`_ClampedTextScaler`).
///
/// Material `showDatePicker` calls `MediaQuery.textScalerOf(context).clamp(...)`
/// with a small `maxScaleFactor`; wrapping a `_ClampedTextScaler` with a lower
/// bound of `0.9` throws `'maxScale > minScale'` on devices whose system font
/// scale is `<= 0.9`. Returning `TextScaler.linear(...)` keeps every downstream
/// `.clamp(...)` safe.
TextScaler clampAppTextScaler(TextScaler scaler) {
  final effective = scaler.scale(14.0) / 14.0;
  final clamped = effective.clamp(0.9, 1.35).toDouble();
  return clamped == 1.0 ? TextScaler.noScaling : TextScaler.linear(clamped);
}

/// The app for one complex (`AppRoute` + `KomplekRepository`).
class _ComplexApp extends StatefulWidget {
  const _ComplexApp({
    super.key,
    required this.repository,
    required this.navController,
    required this.session,
    this.demoBannerBuilder,
    this.updateController,
  });

  final KomplekRepository repository;
  final AppNavigationController navController;
  final AppSession session;
  final Widget Function(
    BuildContext context,
    KomplekRepository repository,
    AppNavigationController nav,
  )?
  demoBannerBuilder;
  final AppUpdateController? updateController;

  @override
  State<_ComplexApp> createState() => _ComplexAppState();
}

class _ComplexAppState extends State<_ComplexApp> {
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  late final PaymentDraftController _paymentDraft;
  late final AppRouterDelegate _routerDelegate;
  late final AppRouteInformationParser _routeInformationParser;

  /// Built once and only rebuilt when the household switches theme, so a
  /// data refresh never hands MaterialApp a fresh ThemeData (deep compare and
  /// theme-wide rebuild on every Realtime update).
  ThemeData _theme = AppTheme.buildTheme();

  @override
  void initState() {
    super.initState();
    _paymentDraft = PaymentDraftController.forRepository(widget.repository);
    _routerDelegate = AppRouterDelegate(
      session: widget.session,
      repository: widget.repository,
      nav: widget.navController,
      paymentDraft: _paymentDraft,
    );
    _routeInformationParser = AppRouteInformationParser(
      onInviteCode: (code) => widget.session.pendingInviteCode = code,
      onPosPairCode: (code) => widget.session.pendingPosPairCode = code,
    );
    AppThemeController.instance.addListener(_onThemeChanged);
    AppLocaleController.instance.addListener(_onThemeChanged);
    widget.session.addListener(_onCloudFeedbackChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _flushPendingCloudErrorToast();
    });
  }

  void _onCloudFeedbackChanged() {
    if (!mounted) return;
    _flushPendingCloudErrorToast();
  }

  void _flushPendingCloudErrorToast() {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    // Only once the complex is open; the old screen is about to be replaced.
    if (messenger != null && widget.session.hasActiveCloudComplex) {
      final notice = widget.session.consumePendingNotice();
      if (notice != null) {
        messenger.showSnackBar(
          SnackBar(
            key: const ValueKey<String>('session_notice_snackbar'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.primary,
            content: Text(notice, style: const TextStyle(color: Colors.white)),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
    final err = widget.session.consumePendingCloudError();
    if (err == null) return;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: err.code == SupabaseRpcGateway.sentForApprovalCode
              ? AppColors.primary
              : AppColors.dangerCard,
          content: Text(
            err.message,
            style: const TextStyle(color: Colors.white),
          ),
          duration: const Duration(seconds: 5),
        ),
      );
  }

  /// Theme tokens and localized strings are read statically, so every element
  /// is rebuilt when the household switches theme or language. Navigation and
  /// form state are preserved.
  void _onThemeChanged() {
    if (!mounted) return;
    setState(() => _theme = AppTheme.buildTheme());
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onCloudFeedbackChanged);
    AppLocaleController.instance.removeListener(_onThemeChanged);
    AppThemeController.instance.removeListener(_onThemeChanged);
    _paymentDraft.dispose();
    _routerDelegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      locale: AppLocaleController.instance.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      localeResolutionCallback: appLocaleResolutionCallback,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: _theme,
      // Default system bar style + tap-outside keyboard dismiss + bounded text
      // scaling so lansia large-font settings stay legible without clipping.
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        final textScaler = clampAppTextScaler(mediaQuery.textScaler);
        final theme = Theme.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(textScaler: textScaler),
          // Taller app bars at large text so a long title can wrap onto a
          // second line instead of being cut off.
          child: Theme(
            data: theme.copyWith(
              appBarTheme: theme.appBarTheme.copyWith(
                toolbarHeight: adaptiveToolbarHeight(textScaler),
              ),
            ),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppSystemBars.overlayStyle(),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: AppUpdateGate(
                  controller: widget.updateController,
                  child: _CloudResilienceHost(
                    session: widget.session,
                    repository: widget.repository,
                    scaffoldMessengerKey: _scaffoldMessengerKey,
                    navigatorKey: _routerDelegate.navigatorKey,
                    demoBanner: widget.demoBannerBuilder?.call(
                      context,
                      widget.repository,
                      widget.navController,
                    ),
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      routerDelegate: _routerDelegate,
      routeInformationParser: _routeInformationParser,
    );
  }
}

class _CloudResilienceHost extends StatefulWidget {
  const _CloudResilienceHost({
    required this.session,
    required this.repository,
    required this.scaffoldMessengerKey,
    required this.navigatorKey,
    required this.child,
    this.demoBanner,
  });

  final AppSession session;
  final KomplekRepository repository;
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final Widget? demoBanner;

  @override
  State<_CloudResilienceHost> createState() => _CloudResilienceHostState();
}

class _CloudResilienceHostState extends State<_CloudResilienceHost> {
  bool _retrying = false;

  static String _syncTypeLabel(SyncOperationType type) => switch (type) {
    SyncOperationType.patrolPhoto => 'Foto patroli',
    SyncOperationType.extraActivity => 'Aktivitas tambahan',
    SyncOperationType.complaintResolve => 'Penyelesaian keluhan',
    SyncOperationType.guestVisit => 'Kunjungan tamu',
    SyncOperationType.logbook => 'Catatan pos',
    SyncOperationType.paymentProof => 'Bukti pembayaran',
  };

  void _showFeedbackSnackBar(
    String message, {
    required bool isError,
    bool showDetailAction = false,
  }) {
    final messenger =
        widget.scaffoldMessengerKey.currentState ??
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError
              ? AppColors.dangerCard
              : AppColors.successBorder,
          content: Text(message, style: const TextStyle(color: Colors.white)),
          duration: const Duration(seconds: 5),
          action: showDetailAction
              ? SnackBarAction(
                  label: 'Detail',
                  textColor: Colors.white,
                  onPressed: _showFailedQueueSheet,
                )
              : null,
        ),
      );
  }

  Future<void> _retryFailedQueue() async {
    if (_retrying || widget.repository.syncQueue.isSyncing) return;
    setState(() => _retrying = true);
    try {
      final moved = widget.repository.syncQueue.retryFailedItems();
      if (moved == 0) return;
      final res = await widget.session.flushOfflineQueueWithBackoff(
        forceOnline: true,
      );
      if (!mounted) return;
      final remainingFailed = widget.repository.syncQueue.failedItems;
      if (res.isFailure) {
        _showFeedbackSnackBar(res.errorOrNull!.message, isError: true);
      } else if (remainingFailed.isNotEmpty) {
        final sent = res.valueOrNull ?? 0;
        final first = remainingFailed.first;
        final reason =
            (first.lastErrorMessage != null &&
                first.lastErrorMessage!.trim().isNotEmpty)
            ? first.lastErrorMessage!.trim()
            : (first.lastErrorCode ?? 'Gagal mengirim ke server.');
        final prefix = sent > 0
            ? '$sent terkirim, ${remainingFailed.length} masih gagal: '
            : 'Masih gagal: ';
        _showFeedbackSnackBar(
          '$prefix$reason',
          isError: true,
          showDetailAction: true,
        );
      } else {
        final sent = res.valueOrNull ?? moved;
        _showFeedbackSnackBar(
          '$sent kiriman offline berhasil dikirim.',
          isError: false,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _retrying = false);
      }
    }
  }

  void _showFailedQueueSheet() {
    final navContext = widget.navigatorKey.currentContext;
    if (navContext == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: navContext,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetCtx) => AnimatedBuilder(
          animation: widget.repository.syncQueue,
          builder: (sheetCtx, _) {
            final items = widget.repository.syncQueue.failedItems;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Kiriman offline gagal (${items.length})',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Ketuk Coba Ulang untuk mengirim kembali, atau hapus bila kiriman sudah tidak diperlukan.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'Semua kiriman gagal sudah dibersihkan.',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const Divider(height: 12),
                          itemBuilder: (_, i) {
                            final item = items[i];
                            final reason =
                                (item.lastErrorMessage != null &&
                                    item.lastErrorMessage!.trim().isNotEmpty)
                                ? item.lastErrorMessage!.trim()
                                : (item.lastErrorCode ??
                                      'Gagal mengirim ke server.');
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Icon(
                                  Icons.sync_problem_rounded,
                                  size: 18,
                                  color: AppColors.dangerText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '${_syncTypeLabel(item.type)} · ${WibDateTime.formatClockZone(item.clientCapturedAtWib)}',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        reason,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: AppColors.dangerText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Hapus kiriman ini',
                                  onPressed: () => unawaited(
                                    widget.repository.discardFailedSyncItem(
                                      item.clientOperationId,
                                    ),
                                  ),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: items.isEmpty
                                ? null
                                : () async {
                                    await widget.repository
                                        .discardAllFailedSyncItems();
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                  },
                            child: const Text('Hapus Semua'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: items.isEmpty
                                ? null
                                : () {
                                    Navigator.of(sheetCtx).pop();
                                    unawaited(_retryFailedQueue());
                                  },
                            child: Text(AppStrings.current.retry),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.session,
        widget.repository,
        widget.repository.syncQueue,
      ]),
      builder: (context, _) {
        final revokedReason = widget.session.posRevokedReason;
        final isOfflineCache = widget.session.isUsingCachedOfflineSnapshot;
        final failedCount = widget.repository.syncQueue.failedItems.length;
        final isSyncing = _retrying || widget.repository.syncQueue.isSyncing;
        final hasCloudBanner =
            revokedReason != null || isOfflineCache || failedCount > 0;
        if (!hasCloudBanner && widget.demoBanner == null) {
          return widget.child;
        }

        final isDanger = revokedReason != null || failedCount > 0;
        final bg = isDanger ? AppColors.dangerBg : AppColors.warningBg;
        final border = isDanger
            ? AppColors.dangerBorderSoft
            : AppColors.warningBorder;
        final fg = isDanger ? AppColors.dangerText : AppColors.warningText;
        final icon = revokedReason != null
            ? Icons.phonelink_erase_rounded
            : failedCount > 0
            ? Icons.sync_problem_rounded
            : Icons.cloud_off_rounded;
        final s = AppStrings.current;
        final text =
            revokedReason ??
            (failedCount > 0
                ? s.failedQueueBanner(failedCount)
                : s.offlineModeBanner);

        return Column(
          children: <Widget>[
            if (widget.demoBanner != null) widget.demoBanner!,
            if (hasCloudBanner)
              Material(
                color: bg,
                child: SafeArea(
                  top: widget.demoBanner == null,
                  bottom: false,
                  child: Container(
                    key: const ValueKey<String>('cloud_resilience_banner'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: border)),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(icon, size: 18, color: fg),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: revokedReason == null && failedCount > 0
                                ? _showFailedQueueSheet
                                : null,
                            child: Text(
                              text,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: fg,
                              ),
                            ),
                          ),
                        ),
                        if (revokedReason != null)
                          TextButton(
                            onPressed: widget.session.clearPosRevokedNotice,
                            style: TextButton.styleFrom(
                              foregroundColor: fg,
                              minimumSize: const Size(44, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: Text(s.close),
                          )
                        else if (failedCount > 0)
                          TextButton(
                            key: const ValueKey<String>(
                              'cloud_resilience_retry_btn',
                            ),
                            onPressed: isSyncing
                                ? null
                                : () => unawaited(_retryFailedQueue()),
                            style: TextButton.styleFrom(
                              foregroundColor: fg,
                              minimumSize: const Size(44, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: isSyncing
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: fg,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Text('Mengirim...'),
                                    ],
                                  )
                                : Text(s.retry),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(child: widget.child),
          ],
        );
      },
    );
  }
}

class AppRouterDelegate extends RouterDelegate<AppRoute>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<AppRoute> {
  AppRouterDelegate({
    this.session,
    required this.repository,
    required this.nav,
    required this.paymentDraft,
  }) : _screenListenable = Listenable.merge(<Listenable>[
         repository,
         paymentDraft,
       ]) {
    nav.addListener(notifyListeners);
  }

  final AppSession? session;
  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController paymentDraft;
  final Listenable _screenListenable;

  /// Production builds require a Google account for everything except the
  /// public routes ([AppRoute.isPublicRoute]). Guard routes (`/satpam*`)
  /// also do not require a Google sign-in when an active shift is checked in
  /// or when operating on a guard post device / bound guard phone.
  bool _needsSignIn(AppRoute route) {
    final s = session;
    if (s == null || repository.isDemoMode || !s.isCloudAuthAvailable) {
      return false;
    }
    if (route.path.startsWith('/satpam')) {
      if (repository.currentGuard != null ||
          repository.isGuardPostDevice ||
          repository.boundGuard != null) {
        return false;
      }
    }
    return !AppRoute.isPublicRoute(route) && !s.isSignedIn;
  }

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
    // While a saved session is restoring, the session decides the first
    // screen (an opened /gabung link is already kept as pendingInviteCode).
    if (nav.currentRoute == AppRoute.loading) return;
    if (_needsSignIn(configuration)) {
      if (configuration != AppRoute.joinInvite) {
        session?.postLoginIntent = configuration;
      }
      nav.go(AppRoute.login);
      return;
    }
    final s = session;
    if (configuration == AppRoute.joinInvite &&
        s != null &&
        !repository.isDemoMode &&
        s.isSignedIn &&
        (s.hasActiveCloudComplex || s.pendingOrRejectedRegistration != null)) {
      nav.push(configuration);
      return;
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
      final s = session;
      final fallback =
          (s != null &&
              !repository.isDemoMode &&
              s.isSignedIn &&
              (s.hasActiveCloudComplex ||
                  s.pendingOrRejectedRegistration != null))
          ? s.currentHomeRoute
          : nav.fallbackHomeRoute;
      nav.go(fallback);
      return;
    }

    if (_isExitDialogOpen) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;

    _isExitDialogOpen = true;
    try {
      final s = AppStrings.current;
      final shouldExit = await showDialog<bool>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          key: const ValueKey<String>('exit_app_dialog'),
          icon: Icon(
            Icons.exit_to_app_rounded,
            color: AppColors.dangerBorder,
            size: 32,
          ),
          title: AppDialogTitle(title: s.exitAppTitle, closeResult: false),
          content: Text(s.exitAppMessage),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('exit_cancel_btn'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              key: const ValueKey<String>('exit_confirm_btn'),
              style: AppButtonStyles.destructiveFilled(),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(s.exitAppConfirm),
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
    if (_needsSignIn(route)) {
      return LoginView(repository: repository, nav: nav);
    }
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
      '/memuat' => SessionLoadingView(nav: nav),
      '/awal' => StartChoiceView(nav: nav),
      '/mulai' => CreateComplexView(repository: repository, nav: nav),
      '/gabung' => JoinWithCodeView(repository: repository, nav: nav),
      '/warga' => WargaHomeView(repository: repository, nav: nav),
      '/warga/daftar' => RegisterHouseView(repository: repository, nav: nav),
      '/warga/menunggu' => PendingApprovalView(
        repository: repository,
        nav: nav,
      ),
      '/warga/data-diri' => ProfileCompletionView(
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
      '/warga/titip-rumah' => WargaTitipRumahView(
        repository: repository,
        nav: nav,
      ),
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
      '/pengurus/persiapan' => ComplexSetupView(
        repository: repository,
        nav: nav,
      ),
      '/pengurus/satpam/tambah' => AdminAddGuardView(
        repository: repository,
        nav: nav,
      ),
      '/pengurus/satpam/qr-pos' => AdminPosQrView(
        repository: repository,
        nav: nav,
      ),
      '/pengurus/satpam/terbitkan-jadwal' => AdminPublishScheduleView(
        repository: repository,
        nav: nav,
      ),
      '/pengurus/audit' => AuditLogView(repository: repository, nav: nav),
      _ => WargaHomeView(repository: repository, nav: nav),
    };
  }

  @override
  Widget build(BuildContext context) {
    final stack = nav.stack;
    final startsWithWargaShell =
        stack.isNotEmpty &&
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
          child: VisibleRouteListenableBuilder(
            listenable: _screenListenable,
            builder: (_) => _buildScreenForRoute(route),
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
    Widget child = VisibleRouteListenableBuilder(
      listenable: _screenListenable,
      builder: (_) => _buildScreenForRoute(route),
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
                label: isGuardRoute
                    ? 'Masuk shift satpam'
                    : 'Kembali ke beranda',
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
