import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/offline_sync_queue.dart';
import 'package:jaga_komplek/ui/features/auth/login_and_pin_views.dart';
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
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  final repository = KomplekRepository.createPilotDemo(
    offlineQueueStorage: const SharedPrefsOfflineQueueStorage(),
  );
  // Patrol photos queued offline survive an app restart.
  unawaited(repository.syncQueue.restore());
  runApp(JagaKomplekApp(repository: repository));
}

/// Root application widget with declarative `Router` (`AppRoute` + `KomplekRepository`).
class JagaKomplekApp extends StatefulWidget {
  JagaKomplekApp({
    super.key,
    KomplekRepository? repository,
    AppNavigationController? navController,
  }) : repository = repository ?? KomplekRepository.createPilotDemo(),
       navController = navController ?? AppNavigationController();

  final KomplekRepository repository;
  final AppNavigationController navController;

  @override
  State<JagaKomplekApp> createState() => _JagaKomplekAppState();
}

class _JagaKomplekAppState extends State<JagaKomplekApp> {
  late final PaymentDraftController _paymentDraft;
  late final AppRouterDelegate _routerDelegate;
  late final AppRouteInformationParser _routeInformationParser;

  @override
  void initState() {
    super.initState();
    _paymentDraft = PaymentDraftController();
    _routerDelegate = AppRouterDelegate(
      repository: widget.repository,
      nav: widget.navController,
      paymentDraft: _paymentDraft,
    );
    _routeInformationParser = AppRouteInformationParser();
  }

  @override
  void dispose() {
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
  }) {
    nav.addListener(notifyListeners);
    repository.addListener(notifyListeners);
    paymentDraft.addListener(notifyListeners);
  }

  final KomplekRepository repository;
  final AppNavigationController nav;
  final PaymentDraftController paymentDraft;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  AppRoute? get currentConfiguration => nav.currentRoute;

  @override
  void dispose() {
    nav.removeListener(notifyListeners);
    repository.removeListener(notifyListeners);
    paymentDraft.removeListener(notifyListeners);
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

  Widget _buildScreenForRoute(AppRoute route) {
    return switch (route.path) {
      '/masuk' => LoginView(repository: repository, nav: nav),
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
    final pages = nav.stack.map((route) {
      return MaterialPage<void>(
        key: ValueKey<String>(route.path),
        child: _buildScreenForRoute(route),
      );
    }).toList();

    return Navigator(
      key: navigatorKey,
      pages: pages,
      onDidRemovePage: (page) {
        if (nav.stack.length > 1) {
          nav.pop();
        }
      },
    );
  }
}
