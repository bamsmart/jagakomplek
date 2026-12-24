import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Links shared over WhatsApp during the self-serve start.
///
/// One shared server serves every complex, so a link only has to carry a code:
/// `/gabung/<kode>`. The address is the one the PWA is actually served from:
/// in the browser that is the page's own origin, so a link always opens the
/// same deployment that made it; in the Android app it is the
/// `PUBLIC_WEB_URL` build setting, else [defaultWebBase].
abstract final class OnboardingLinks {
  /// Where the release PWA is deployed (Cloudflare Workers, deploy.yml).
  static const String defaultWebBase =
      'https://jaga-komplek-pwa.bamsmart-id.workers.dev';

  static const String _fromBuild = String.fromEnvironment('PUBLIC_WEB_URL');

  static String get webBase => resolveWebBase(
    isWeb: kIsWeb,
    pageOrigin: kIsWeb ? Uri.base.origin : null,
    // Set per build with --dart-define; the analyzer only sees the empty
    // default.
    // ignore: avoid_redundant_argument_values
    fromBuild: _fromBuild,
  );

  /// Picks the link address; split out so tests can cover every case.
  @visibleForTesting
  static String resolveWebBase({
    required bool isWeb,
    String? pageOrigin,
    String fromBuild = '',
  }) {
    if (isWeb && pageOrigin != null && pageOrigin.startsWith('http')) {
      return pageOrigin;
    }
    final configured = fromBuild.trim();
    if (configured.startsWith('https://')) {
      return configured.endsWith('/')
          ? configured.substring(0, configured.length - 1)
          : configured;
    }
    return defaultWebBase;
  }

  static String join(String code) => '$webBase/gabung/$code';

  /// Halaman statis `web/kebijakan-privasi.html`; alamat yang sama diisi di
  /// Play Console.
  static String get privacyPolicy => '$webBase/kebijakan-privasi';

  /// Halaman statis `web/syarat-penggunaan.html`.
  static String get terms => '$webBase/syarat-penggunaan';

  /// Post-phone pairing link put in the QR. Any camera app opens it, so no
  /// in-app scanner is needed (Tahap 3.1).
  static String posPairing(String code) => '$webBase/pos/$code';

  /// Accepts a bare pairing code, `.../pos/KODE`, or `jagakomplek://pos/KODE`.
  static String? extractPosCode(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final fromLink = RegExp(
      r'pos/([A-Za-z0-9]{6,12})',
      caseSensitive: false,
    ).firstMatch(text);
    if (fromLink != null) return fromLink.group(1)!.toUpperCase();
    final bare = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^[A-Za-z0-9]{6,12}$').hasMatch(bare)) {
      return bare.toUpperCase();
    }
    return null;
  }

  /// Accepts a bare code, `.../gabung/KODE`, or text pasted from WhatsApp that
  /// contains such a link. Returns the upper-cased code, or null.
  static String? extractCode(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final fromLink = RegExp(
      r'gabung/([A-Za-z0-9]{4,12})',
      caseSensitive: false,
    ).firstMatch(text);
    if (fromLink != null) return fromLink.group(1)!.toUpperCase();
    final bare = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^[A-Za-z0-9]{6,12}$').hasMatch(bare)) {
      return bare.toUpperCase();
    }
    return null;
  }
}

/// What a join code opens.
enum InviteKind {
  /// Invitation to become a committee member with a given position.
  pengurus,

  /// Personal-phone guard: the guard opens the link and sets their own PIN.
  satpam,

  /// The complex's public code: residents register their house with it.
  warga,
}

@immutable
class ComplexInvite {
  const ComplexInvite({
    required this.code,
    required this.kind,
    required this.createdAtWib,
    required this.expiresAtWib,
    required this.createdByName,
    this.position,
    this.guardId,
    this.usedByName,
    this.isRevoked = false,
    this.joinRequestId,
    this.joinRequestStatus,
    this.joinRequestName,
    this.guardPhonePending = false,
  });

  /// Personal-phone guard invites expire after a week.
  static const Duration validity = Duration(days: 7);

  /// Committee invites last 10 minutes and work once; the server checks
  /// the time (AB-01).
  static const Duration committeeValidity = Duration(minutes: 10);

  final String code;
  final InviteKind kind;
  final DateTime createdAtWib;
  final DateTime expiresAtWib;
  final String createdByName;
  final CommitteePosition? position;
  final String? guardId;
  final String? usedByName;
  final bool isRevoked;

  /// 0118: the committee request made when someone opened this link.
  final String? joinRequestId;

  /// `menunggu`, `disetujui`, `ditolak`, `kedaluwarsa` or `dibatalkan`.
  final String? joinRequestStatus;

  /// Name the person typed when opening the link.
  final String? joinRequestName;

  /// AB-14: a guard's own phone opened this link and waits for a committee
  /// member to confirm it.
  final bool guardPhonePending;

  String get link => OnboardingLinks.join(code);
  bool get isUsed => usedByName != null;

  /// Someone opened this committee link and waits for Setujui or Tolak.
  bool get waitsForCommitteeApproval =>
      kind == InviteKind.pengurus && joinRequestStatus == 'menunggu';

  /// A guard's phone waits for confirmation and the link still counts.
  bool waitsForGuardConfirmationAt(DateTime nowWib) =>
      kind == InviteKind.satpam &&
      guardPhonePending &&
      !isRevoked &&
      !isUsed &&
      nowWib.isBefore(expiresAtWib);

  bool isUsableAt(DateTime nowWib) =>
      !isRevoked && !isUsed && nowWib.isBefore(expiresAtWib);

  ComplexInvite copyWith({String? usedByName, bool? isRevoked}) {
    return ComplexInvite(
      code: code,
      kind: kind,
      createdAtWib: createdAtWib,
      expiresAtWib: expiresAtWib,
      createdByName: createdByName,
      position: position,
      guardId: guardId,
      usedByName: usedByName ?? this.usedByName,
      isRevoked: isRevoked ?? this.isRevoked,
      joinRequestId: joinRequestId,
      joinRequestStatus: joinRequestStatus,
      joinRequestName: joinRequestName,
      guardPhonePending: guardPhonePending,
    );
  }
}

/// Result of adding a guard by name: the PIN to hand over (post phone), or the
/// link to send to the guard's own phone.
@immutable
class GuardEnrollment {
  const GuardEnrollment({required this.guard, this.initialPin, this.invite});

  final GuardProfile guard;
  final String? initialPin;
  final ComplexInvite? invite;
}

/// Groups of the "Kesiapan komplek" card (Tahap 4).
enum ReadinessSection {
  tim('Tim pengurus'),
  satpam('Satpam'),
  keuangan('Keuangan'),
  warga('Warga'),
  opsional('Opsional');

  const ReadinessSection(this.title);

  final String title;
}

/// One item of the "Kesiapan komplek" card. Required items are done when the
/// data exists on the server; optional items can also be skipped ("Lewati"),
/// and the skip is stored on the server (0020). [serverKey] is the key in
/// `get_complex_readiness()` and in `complexes.setup_dismissed`.
enum ReadinessItem {
  pengurusBergabung(
    ReadinessSection.tim,
    'pengurus_bergabung',
    'Pengurus lain bergabung',
    'Kirim link ke bendahara dan koordinator keamanan.',
  ),
  satpamTerdaftar(
    ReadinessSection.satpam,
    'satpam_terdaftar',
    'Satpam terdaftar',
    'Tambah satpam cukup dengan nama.',
  ),
  hpSatpamAktif(
    ReadinessSection.satpam,
    'hp_satpam_aktif',
    'HP pos atau HP pribadi satpam aktif',
    'Pindai QR dengan HP pos, atau satpam membuka link di HP-nya.',
  ),
  titikPatroli(
    ReadinessSection.satpam,
    'titik_patroli',
    'Titik patroli',
    'Berdiri di tiap gang lalu simpan lokasinya.',
  ),
  jadwalShift(
    ReadinessSection.satpam,
    'jadwal_shift',
    'Jadwal shift',
    'Atur jumlah shift dan jamnya, lalu terbitkan setelah ada satpam.',
  ),
  masukShiftPertama(
    ReadinessSection.satpam,
    'masuk_shift_pertama',
    'Satpam masuk shift pertama',
    'Dari HP pos: pilih nama, PIN, lalu selfie.',
  ),
  rekening(
    ReadinessSection.keuangan,
    'rekening',
    'Rekening tujuan transfer',
    'Sudah diisi saat komplek dibuat. Bisa diubah atau ditambah.',
  ),
  saldoAwal(
    ReadinessSection.keuangan,
    'saldo_awal',
    'Saldo awal kas',
    'Isi saldo rekening saat ini. Boleh perkiraan dulu.',
  ),
  linkWarga(
    ReadinessSection.warga,
    'link_warga_dibagikan',
    'Link warga dibagikan',
    'Bagikan link atau QR ke grup WhatsApp warga.',
  ),
  wargaPertama(
    ReadinessSection.warga,
    'warga_pertama_disetujui',
    'Warga pertama disetujui',
    'Pendaftaran warga muncul di Perlu tindakan.',
  ),
  titikAbsen(
    ReadinessSection.opsional,
    'titik_absen',
    'Titik absen satpam',
    'Kalau diatur, satpam hanya bisa masuk shift di titik ini.',
  ),
  tunggakanLama(
    ReadinessSection.opsional,
    'tunggakan_lama',
    'Tunggakan lama',
    'Lewati kalau mulai dari nol.',
  ),
  infoKomplek(
    ReadinessSection.opsional,
    'info_komplek',
    'Info komplek',
    'Link CCTV, grup WhatsApp, dan nomor penting.',
  ),
  aturanPoin(
    ReadinessSection.opsional,
    'aturan_poin',
    'Aturan poin & gaji satpam',
    'Sudah memakai nilai bawaan; ubah kalau perlu.',
  ),
  imporExcel(
    ReadinessSection.opsional,
    'impor_excel',
    'Impor data rumah dari Excel',
    'Rumah juga terbentuk sendiri dari warga yang mendaftar.',
  );

  const ReadinessItem(this.section, this.serverKey, this.title, this.hint);

  final ReadinessSection section;
  final String serverKey;
  final String title;
  final String hint;

  bool get isOptional => section == ReadinessSection.opsional;

  static List<ReadinessItem> get required =>
      values.where((i) => !i.isOptional).toList();

  static ReadinessItem? fromServerKey(String key) {
    for (final i in values) {
      if (i.serverKey == key) return i;
    }
    return null;
  }
}

/// Status of every readiness item: from `get_complex_readiness()` in
/// production, or computed on this phone in demo mode.
@immutable
class ComplexReadiness {
  const ComplexReadiness({required this.done, this.dismissed = const {}});

  factory ComplexReadiness.fromJson(Map<String, dynamic> json) {
    final done = <ReadinessItem>{
      for (final item in ReadinessItem.values)
        if (json[item.serverKey] == true) item,
    };
    final rawDismissed = json['dismissed'];
    final dismissed = <ReadinessItem>{
      if (rawDismissed is List)
        for (final item
            in rawDismissed
                .whereType<String>()
                .map(ReadinessItem.fromServerKey)
                .whereType<ReadinessItem>())
          item,
    };
    return ComplexReadiness(done: done, dismissed: dismissed);
  }

  final Set<ReadinessItem> done;
  final Set<ReadinessItem> dismissed;

  bool isDone(ReadinessItem item) => done.contains(item);
  bool isSkipped(ReadinessItem item) =>
      item.isOptional && dismissed.contains(item) && !done.contains(item);
  bool isSettled(ReadinessItem item) => isDone(item) || isSkipped(item);

  int get requiredDoneCount => ReadinessItem.required.where(isDone).length;
  int get requiredTotal => ReadinessItem.required.length;
  bool get allRequiredDone => requiredDoneCount == requiredTotal;
}
