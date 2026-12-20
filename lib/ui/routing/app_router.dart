import 'package:flutter/material.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Declarative route definitions matching clean Web URLs (`/warga/...`, `/satpam/...`, `/pengurus/...`).
@immutable
class AppRoute {
  const AppRoute._(this.path);

  static const AppRoute login = AppRoute._('/masuk');

  /// Shown while a saved Google session is being restored, so no role home
  /// screen is ever painted before the session profile decides the target.
  static const AppRoute loading = AppRoute._('/memuat');

  /// After Google sign-in, for an account without a complex yet: "Baru
  /// pertama kali?" with Buat komplek baru or Gabung lewat undangan.
  static const AppRoute startChoice = AppRoute._('/awal');

  /// Langkah 1: buat komplek baru (pengurus), 4 langkah singkat.
  static const AppRoute createComplex = AppRoute._('/mulai');

  /// Buka link undangan: pengurus, satpam HP pribadi, atau warga.
  static const AppRoute joinInvite = AppRoute._('/gabung');
  static const AppRoute wargaHome = AppRoute._('/warga');
  static const AppRoute wargaDaftar = AppRoute._('/warga/daftar');
  static const AppRoute wargaMenunggu = AppRoute._('/warga/menunggu');

  /// Tahap 5.6: "Lengkapi data diri", once after approval.
  static const AppRoute wargaDataDiri = AppRoute._('/warga/data-diri');
  static const AppRoute wargaSewa = AppRoute._('/warga/sewa');
  static const AppRoute wargaNotifikasi = AppRoute._('/warga/notifikasi');
  static const AppRoute wargaTagihan = AppRoute._('/warga/tagihan');
  static const AppRoute wargaBayar = AppRoute._('/warga/bayar');
  static const AppRoute wargaUploadBukti = AppRoute._('/warga/upload-bukti');
  static const AppRoute wargaRiwayatBayar = AppRoute._('/warga/riwayat-bayar');
  static const AppRoute wargaKas = AppRoute._('/warga/kas');
  static const AppRoute wargaLaporan = AppRoute._('/warga/laporan');
  static const AppRoute wargaStatusRumah = AppRoute._('/warga/status-rumah');
  static const AppRoute wargaLapor = AppRoute._('/warga/lapor');
  static const AppRoute wargaKeluhan = AppRoute._('/warga/keluhan');
  static const AppRoute wargaKeluhanDetail = AppRoute._(
    '/warga/keluhan/detail',
  );
  static const AppRoute wargaDarurat = AppRoute._('/warga/darurat');
  static const AppRoute wargaInfo = AppRoute._('/warga/info');
  static const AppRoute wargaPengumuman = AppRoute._('/warga/pengumuman');
  static const AppRoute wargaRating = AppRoute._('/warga/rating');
  static const AppRoute wargaKeaktifan = AppRoute._('/warga/keaktifan');
  static const AppRoute wargaProfil = AppRoute._('/warga/profil');
  static const AppRoute wargaTitipRumah = AppRoute._('/warga/titip-rumah');
  static const AppRoute wargaSaran = AppRoute._('/warga/saran');
  static const AppRoute wargaPasang = AppRoute._('/warga/pasang');
  static const AppRoute wargaKomunitas = AppRoute._('/warga/komunitas');

  static const AppRoute satpamMasukShift = AppRoute._('/satpam/masuk-shift');
  static const AppRoute satpamHome = AppRoute._('/satpam');
  static const AppRoute satpamPatroli = AppRoute._('/satpam/patroli');
  static const AppRoute satpamRiwayatPatroli = AppRoute._(
    '/satpam/riwayat-patroli',
  );
  static const AppRoute satpamRumahTitipan = AppRoute._(
    '/satpam/rumah-titipan',
  );
  static const AppRoute satpamTugasKeluhan = AppRoute._(
    '/satpam/tugas-keluhan',
  );
  static const AppRoute satpamDarurat = AppRoute._('/satpam/darurat');
  static const AppRoute satpamJadwal = AppRoute._('/satpam/jadwal');
  static const AppRoute satpamAktivitas = AppRoute._('/satpam/aktivitas');
  static const AppRoute satpamIzin = AppRoute._('/satpam/izin');
  static const AppRoute satpamPoin = AppRoute._('/satpam/poin');
  static const AppRoute satpamSlip = AppRoute._('/satpam/slip');
  static const AppRoute satpamKasbon = AppRoute._('/satpam/kasbon');
  static const AppRoute satpamAturan = AppRoute._('/satpam/aturan');
  static const AppRoute satpamPos = AppRoute._('/satpam/pos');

  static const AppRoute pengurusDashboard = AppRoute._('/pengurus');

  /// Right after the complex is made: "Komplek siap", then invite at least
  /// one pengurus, set the guard shifts, and add the active guards.
  static const AppRoute pengurusPersiapan = AppRoute._('/pengurus/persiapan');
  static const AppRoute pengurusTambahSatpam = AppRoute._(
    '/pengurus/satpam/tambah',
  );
  static const AppRoute pengurusQrHpPos = AppRoute._('/pengurus/satpam/qr-pos');
  static const AppRoute pengurusTerbitkanJadwal = AppRoute._(
    '/pengurus/satpam/terbitkan-jadwal',
  );
  static const AppRoute pengurusAudit = AppRoute._('/pengurus/audit');

  final String path;

  static AppRoute fromPath(String path) {
    return allRoutes.firstWhere((r) => r.path == path, orElse: () => wargaHome);
  }

  static const List<AppRoute> allRoutes = <AppRoute>[
    login,
    loading,
    startChoice,
    createComplex,
    joinInvite,
    wargaHome,
    wargaDaftar,
    wargaMenunggu,
    wargaDataDiri,
    wargaSewa,
    wargaNotifikasi,
    wargaTagihan,
    wargaBayar,
    wargaUploadBukti,
    wargaRiwayatBayar,
    wargaKas,
    wargaLaporan,
    wargaStatusRumah,
    wargaLapor,
    wargaKeluhan,
    wargaKeluhanDetail,
    wargaDarurat,
    wargaInfo,
    wargaPengumuman,
    wargaRating,
    wargaKeaktifan,
    wargaProfil,
    wargaTitipRumah,
    wargaSaran,
    wargaPasang,
    wargaKomunitas,
    satpamMasukShift,
    satpamHome,
    satpamPatroli,
    satpamRiwayatPatroli,
    satpamRumahTitipan,
    satpamTugasKeluhan,
    satpamDarurat,
    satpamJadwal,
    satpamAktivitas,
    satpamIzin,
    satpamPoin,
    satpamSlip,
    satpamKasbon,
    satpamAturan,
    satpamPos,
    pengurusDashboard,
    pengurusPersiapan,
    pengurusTambahSatpam,
    pengurusQrHpPos,
    pengurusTerbitkanJadwal,
    pengurusAudit,
  ];

  /// Routes reachable without a signed-in Google account in production:
  /// the sign-in screen, the session loader, the install guide, and the guard
  /// post phone (paired with a code, no Google account).
  static bool isPublicRoute(AppRoute route) =>
      route == login ||
      route == loading ||
      route == wargaPasang ||
      route == satpamMasukShift;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AppRoute && path == other.path;

  @override
  int get hashCode => path.hashCode;
}

/// Centralized declarative navigation state supporting back stack & web history.
class AppNavigationController extends ChangeNotifier {
  AppNavigationController({AppRoute initialRoute = AppRoute.wargaHome})
    : _stack = <AppRoute>[initialRoute],
      hasCustomInitialRoute = initialRoute != AppRoute.wargaHome;

  static const String defaultAdminSection = 'Perlu tindakan';

  final bool hasCustomInitialRoute;
  final List<AppRoute> _stack;
  final List<String> _adminSectionStack = <String>[defaultAdminSection];
  String? _selectedPatrolCheckpointId;
  String? _adminGuardSubTab;

  List<AppRoute> get stack => List<AppRoute>.unmodifiable(_stack);
  AppRoute get currentRoute => _stack.last;
  String get currentAdminSection => _adminSectionStack.last;
  String? get selectedPatrolCheckpointId => _selectedPatrolCheckpointId;
  String? get adminGuardSubTab => _adminGuardSubTab;

  /// Top-level Warga tab index (max 4 bottom nav items per UX rules).
  int get wargaTabIndex {
    return switch (currentRoute.path) {
      '/warga/tagihan' ||
      '/warga/bayar' ||
      '/warga/upload-bukti' ||
      '/warga/riwayat-bayar' => 1,
      '/warga/lapor' || '/warga/keluhan' || '/warga/keluhan/detail' => 2,
      '/warga/profil' ||
      '/warga/titip-rumah' ||
      '/warga/sewa' ||
      '/warga/notifikasi' ||
      '/warga/keaktifan' ||
      '/warga/saran' ||
      '/warga/pasang' ||
      '/warga/komunitas' => 3,
      _ => 0,
    };
  }

  /// True for Warga routes hosted inside the persistent bottom-navigation shell.
  /// Standalone full-screen flows (`wargaDaftar`, `wargaMenunggu`, `wargaDarurat`)
  /// sit outside the shell on the root [Navigator].
  static bool isWargaShellRoute(AppRoute route) {
    final path = route.path;
    if (!path.startsWith('/warga')) return false;
    return route != AppRoute.wargaDaftar &&
        route != AppRoute.wargaMenunggu &&
        route != AppRoute.wargaDataDiri &&
        route != AppRoute.wargaDarurat;
  }

  /// True ONLY on a role's Home screen (or unauthenticated root Login) where
  /// pressing Back with no remaining backstack should prompt to exit the app.
  bool get isHomeRoute {
    return currentRoute == AppRoute.wargaHome ||
        currentRoute == AppRoute.satpamHome ||
        currentRoute == AppRoute.pengurusDashboard ||
        currentRoute == AppRoute.login ||
        currentRoute == AppRoute.startChoice ||
        currentRoute == AppRoute.loading;
  }

  /// Fallback Home route when the stack has only 1 entry and it is NOT a home
  /// route (e.g. opened directly via deep link).
  AppRoute get fallbackHomeRoute {
    final path = currentRoute.path;
    if (path == '/mulai' || path == '/gabung') return AppRoute.startChoice;
    if (path == '/satpam/masuk-shift' ||
        path == '/memuat' ||
        path == '/warga/daftar' ||
        path == '/warga/menunggu') {
      return AppRoute.login;
    }
    if (path.startsWith('/satpam')) return AppRoute.satpamHome;
    if (path.startsWith('/pengurus')) return AppRoute.pengurusDashboard;
    return AppRoute.wargaHome;
  }

  void go(AppRoute route) {
    if (route == AppRoute.pengurusDashboard) {
      _adminSectionStack
        ..clear()
        ..add(defaultAdminSection);
    }
    if (_stack.length == 1 && _stack.first == route) {
      notifyListeners();
      return;
    }
    _stack
      ..clear()
      ..add(route);
    notifyListeners();
  }

  void push(AppRoute route) {
    if (_stack.isNotEmpty && _stack.last == route) return;
    // Keep every page key unique inside Navigator.pages by promoting an
    // existing route instead of creating duplicate ValueKey(route.path) entries.
    _stack.remove(route);
    _stack.add(route);
    notifyListeners();
  }

  /// Replaces only the top route while preserving the backstack underneath
  /// (e.g. submitting a form replaces the form with the resulting list).
  void replaceTop(AppRoute route) {
    if (_stack.isEmpty) {
      _stack.add(route);
    } else if (_stack.length == 1) {
      _stack[0] = route;
    } else {
      _stack.removeLast();
      _stack.remove(route);
      _stack.add(route);
    }
    notifyListeners();
  }

  /// Opens the patrol camera screen optionally pre-selecting a specific gang.
  void openPatrolCamera({String? checkpointId}) {
    _selectedPatrolCheckpointId = checkpointId;
    if (_stack.isNotEmpty && _stack.last == AppRoute.satpamPatroli) {
      notifyListeners();
      return;
    }
    push(AppRoute.satpamPatroli);
  }

  void clearSelectedPatrolCheckpoint() {
    _selectedPatrolCheckpointId = null;
  }

  bool pop() {
    if (_stack.length <= 1) return false;
    _stack.removeLast();
    notifyListeners();
    return true;
  }

  /// Reconciles Navigator's `onDidRemovePage` without double-popping when
  /// [pop] or [go] already mutated [_stack].
  void syncRemovedPath(String path) {
    if (_stack.length > 1 && _stack.last.path == path) {
      _stack.removeLast();
      notifyListeners();
    }
  }

  /// Switches Warga bottom-navigation tabs while preserving the backstack so
  /// pressing Back returns to the last visited screen before reaching Beranda.
  void selectWargaTab(int index) {
    final target = switch (index) {
      0 => AppRoute.wargaHome,
      1 => AppRoute.wargaTagihan,
      2 => AppRoute.wargaKeluhan,
      3 => AppRoute.wargaProfil,
      _ => AppRoute.wargaHome,
    };
    if (target == AppRoute.wargaHome) {
      go(AppRoute.wargaHome);
      return;
    }
    if (_stack.isNotEmpty && _stack.last == target) return;
    if (_stack.isEmpty || _stack.first != AppRoute.wargaHome) {
      _stack.insert(0, AppRoute.wargaHome);
    }
    _stack.remove(target);
    _stack.add(target);
    notifyListeners();
  }

  /// Tracks Pengurus dashboard section history so Back navigates through
  /// visited sections before prompting to exit on the Home section.
  void selectAdminSection(String section, {String? subTab}) {
    _adminGuardSubTab = subTab;
    if (section == defaultAdminSection) {
      if (_adminSectionStack.length == 1 &&
          _adminSectionStack.first == defaultAdminSection) {
        if (subTab != null) notifyListeners();
        return;
      }
      _adminSectionStack
        ..clear()
        ..add(defaultAdminSection);
      notifyListeners();
      return;
    }
    if (_adminSectionStack.isNotEmpty && _adminSectionStack.last == section) {
      notifyListeners();
      return;
    }
    _adminSectionStack.remove(section);
    _adminSectionStack.add(section);
    notifyListeners();
  }

  bool popAdminSection() {
    if (currentRoute != AppRoute.pengurusDashboard ||
        _adminSectionStack.length <= 1) {
      return false;
    }
    _adminSectionStack.removeLast();
    notifyListeners();
    return true;
  }
}

class AppRouteInformationParser extends RouteInformationParser<AppRoute> {
  AppRouteInformationParser({this.onInviteCode, this.onPosPairCode});

  /// Receives the code of an opened `/gabung/KODE` link.
  final ValueChanged<String>? onInviteCode;

  /// Receives the code of an opened `/pos/KODE` link (post phone pairing QR).
  final ValueChanged<String>? onPosPairCode;

  @override
  Future<AppRoute> parseRouteInformation(
    RouteInformation routeInformation,
  ) async {
    final path = routeInformation.uri.path;
    if (path.isEmpty || path == '/') return AppRoute.wargaHome;
    final codes = codesFromPath(path);
    if (codes.invite != null) {
      onInviteCode?.call(codes.invite!);
      return AppRoute.joinInvite;
    }
    if (codes.pos != null) {
      onPosPairCode?.call(codes.pos!);
      return AppRoute.satpamMasukShift;
    }
    return AppRoute.fromPath(path);
  }

  /// The invite code of a `/gabung/KODE` path, or the pairing code of a
  /// `/pos/KODE` path. Also read once at start-up, before the intro slides
  /// replace the browser address with `/`.
  static ({String? invite, String? pos}) codesFromPath(String path) {
    final invite = RegExp(r'^/gabung/([A-Za-z0-9]{4,12})/?$').firstMatch(path);
    if (invite != null) {
      return (invite: invite.group(1)!.toUpperCase(), pos: null);
    }
    final pos = RegExp(r'^/pos/([A-Za-z0-9]{6,12})/?$').firstMatch(path);
    if (pos != null) return (invite: null, pos: pos.group(1)!.toUpperCase());
    return (invite: null, pos: null);
  }

  @override
  RouteInformation restoreRouteInformation(AppRoute configuration) {
    return RouteInformation(uri: Uri.parse(configuration.path));
  }
}

/// Client-side role guard for Web/PWA URLs and deep links (paired with backend
/// RLS when connected to Supabase/Firebase).
///
/// In pilot demo mode (`isDemoMode: true`), role exploration stays open for
/// demos and automated visual audits; in production mode (`isDemoMode: false`),
/// committee and guard routes strictly require matching credentials.
final class AppRouteGuard {
  const AppRouteGuard._();

  static bool canAccess(
    AppRoute route, {
    required UserAccount user,
    required bool isDemoMode,
    bool hasActiveGuard = false,
  }) {
    if (isDemoMode) return true;
    final path = route.path;
    if (route == AppRoute.pengurusPersiapan ||
        route == AppRoute.pengurusTambahSatpam ||
        route == AppRoute.pengurusQrHpPos ||
        route == AppRoute.pengurusTerbitkanJadwal) {
      return user.canManageCommitteeFeatures;
    }
    if (path.startsWith('/pengurus')) {
      return user.hasCommitteeRole;
    }
    if (path.startsWith('/satpam') && path != AppRoute.satpamMasukShift.path) {
      return user.primaryRole == AppRole.satpam || hasActiveGuard;
    }
    return true;
  }

  /// Seluruh pengurus eksekutif berhak mengakses layar gaji/kasbon satpam
  /// (Pemeriksa Kas tetap baca-saja).
  static bool canAccessPayroll(UserAccount user, {required bool isDemoMode}) {
    if (isDemoMode) return true;
    return user.canManageCommitteeFeatures;
  }
}
