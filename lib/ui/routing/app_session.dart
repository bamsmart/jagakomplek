import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/widgets.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// The complex and cloud auth session this phone is working with. Creating or
/// switching a complex swaps the repository and rebuilds the router cleanly
/// (F2.4).
class AppSession extends ChangeNotifier {
  AppSession(
    this._repository, {
    BackendEnvironment? environment,
    this.cloudAuth,
  }) : environment = environment ?? BackendEnvironment.fromDartDefines() {
    if (cloudAuth != null && !_repository.isDemoMode) {
      _authSubscription = cloudAuth!.authStateChanges.listen(
        _onFirebaseAuthChanged,
      );
    }
  }

  KomplekRepository _repository;
  AppRoute _initialRoute = AppRoute.wargaHome;
  final BackendEnvironment environment;
  final FirebaseSupabaseSessionService? cloudAuth;
  StreamSubscription<fb_auth.User?>? _authSubscription;

  List<RemoteComplexMembership> _cloudMemberships =
      const <RemoteComplexMembership>[];
  String? _activeCloudComplexId;
  bool _restoringCloudSession = false;

  /// Code from a `/gabung/KODE` link opened before the join screen showed.
  String? pendingInviteCode;

  /// Resident complex code passed from `JoinWithCodeView` to `RegisterHouseView`.
  String? activeJoinCode;

  KomplekRepository get repository => _repository;
  AppRoute get initialRoute => _initialRoute;
  bool get isCloudAuthAvailable => cloudAuth != null;
  bool get isRestoringCloudSession => _restoringCloudSession;
  List<RemoteComplexMembership> get cloudMemberships =>
      List<RemoteComplexMembership>.unmodifiable(_cloudMemberships);
  String? get activeCloudComplexId => _activeCloudComplexId;

  RemoteComplexMembership? get activeCloudMembership {
    if (_cloudMemberships.isEmpty) return null;
    for (final membership in _cloudMemberships) {
      if (membership.complexId == _activeCloudComplexId ||
          membership.isActiveChoice) {
        return membership;
      }
    }
    return _cloudMemberships.first;
  }

  void _onFirebaseAuthChanged(fb_auth.User? user) {
    if (user == null) {
      final hadMemberships =
          _cloudMemberships.isNotEmpty || _activeCloudComplexId != null;
      _cloudMemberships = const <RemoteComplexMembership>[];
      _activeCloudComplexId = null;
      if (hadMemberships) {
        notifyListeners();
      }
      return;
    }
    unawaited(restoreCloudSession());
  }

  /// Syncs custom claims (`role=authenticated`) and loads `my_complexes` for
  /// an already signed-in Firebase user (F2.4).
  Future<AppResult<List<RemoteComplexMembership>>> restoreCloudSession() async {
    final auth = cloudAuth;
    if (auth == null || auth.currentFirebaseUser == null) {
      return const AppSuccess<List<RemoteComplexMembership>>(
        <RemoteComplexMembership>[],
      );
    }
    _restoringCloudSession = true;
    try {
      final claimRes = await auth.ensureSupabaseClaims();
      if (claimRes.isFailure) {
        return AppFailure<List<RemoteComplexMembership>>(claimRes.errorOrNull!);
      }
      return await refreshCloudMemberships();
    } finally {
      _restoringCloudSession = false;
    }
  }

  Future<AppResult<List<RemoteComplexMembership>>>
  refreshCloudMemberships() async {
    final auth = cloudAuth;
    if (auth == null || auth.currentFirebaseUser == null) {
      _cloudMemberships = const <RemoteComplexMembership>[];
      _activeCloudComplexId = null;
      notifyListeners();
      return const AppSuccess<List<RemoteComplexMembership>>(
        <RemoteComplexMembership>[],
      );
    }
    final res = await auth.rpcGateway.myComplexes();
    if (res.isSuccess) {
      _cloudMemberships = res.valueOrNull!;
      final active = _cloudMemberships
          .where((m) => m.isActiveChoice)
          .firstOrNull;
      _activeCloudComplexId =
          active?.complexId ??
          (_cloudMemberships.isNotEmpty
              ? _cloudMemberships.first.complexId
              : null);
      notifyListeners();
    }
    return res;
  }

  Future<AppResult<void>> switchCloudComplex(String complexId) async {
    final auth = cloudAuth;
    if (auth == null) {
      return const AppFailure<void>(
        AppException(
          code: 'CLOUD_UNAVAILABLE',
          message: 'Sesi cloud belum aktif.',
        ),
      );
    }
    final res = await auth.rpcGateway.switchActiveComplex(complexId);
    if (res.isSuccess) {
      _activeCloudComplexId = complexId;
      await refreshCloudMemberships();
    }
    return res;
  }

  Future<void> signOutCloud({String? fcmToken}) async {
    final auth = cloudAuth;
    _cloudMemberships = const <RemoteComplexMembership>[];
    _activeCloudComplexId = null;
    activeJoinCode = null;
    if (auth != null) {
      await auth.signOut(fcmToken: fcmToken);
    }
    notifyListeners();
  }

  void openComplex(
    KomplekRepository repository, {
    AppRoute initialRoute = AppRoute.pengurusDashboard,
  }) {
    if (identical(repository, _repository)) return;
    _repository = repository;
    _initialRoute = initialRoute;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }
}

class AppSessionScope extends InheritedWidget {
  const AppSessionScope({
    super.key,
    required this.session,
    required super.child,
  });

  final AppSession session;

  static AppSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSessionScope>()?.session;

  @override
  bool updateShouldNotify(AppSessionScope oldWidget) =>
      session != oldWidget.session;
}
