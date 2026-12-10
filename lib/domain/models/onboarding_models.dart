import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Links shared over WhatsApp during the self-serve start.
///
/// One shared server serves every complex, so a link only has to carry a code:
/// `/gabung/<kode>`. Change [webBase] to the real hosting address (Cloudflare
/// Pages / Firebase Hosting) before release.
abstract final class OnboardingLinks {
  static const String webBase = 'https://jagakomplek.pages.dev';

  static String join(String code) => '$webBase/gabung/$code';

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
  });

  /// Invites for pengurus and personal-phone guards expire after a week.
  static const Duration validity = Duration(days: 7);

  final String code;
  final InviteKind kind;
  final DateTime createdAtWib;
  final DateTime expiresAtWib;
  final String createdByName;
  final CommitteePosition? position;
  final String? guardId;
  final String? usedByName;
  final bool isRevoked;

  String get link => OnboardingLinks.join(code);
  bool get isUsed => usedByName != null;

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

/// The four steps that make a new complex usable.
enum OnboardingStep {
  buatKomplek('Komplek dibuat', 'Nama dan iuran sudah tersimpan.'),
  ajakPengurus(
    'Ajak pengurus',
    'Kirim link ke bendahara dan koordinator keamanan.',
  ),
  siapkanSatpam(
    'Siapkan HP pos & satpam',
    'Jadikan HP pos, lalu tambah nama satpam.',
  ),
  undangWarga('Undang warga', 'Bagikan satu link ke grup WhatsApp warga.');

  const OnboardingStep(this.title, this.hint);

  final String title;
  final String hint;
}

/// Optional set-up that used to block the start. Shown on the committee home
/// as "Lengkapi nanti"; none of it stops residents or guards from using the app.
enum SetupTaskId {
  rekening(
    'Rekening tujuan transfer',
    'Cukup satu rekening. Sebelum diisi, iuran dibayar tunai.',
    'Keuangan & laporan',
  ),
  jadwalShift(
    'Jadwal shift satpam',
    'Pakai jadwal bergilir otomatis atau atur sendiri.',
    'Jadwal & patroli',
  ),
  titikPatroli(
    'Titik patroli',
    'Berdiri di tiap gang lalu ketuk "Simpan lokasi gang ini".',
    'Jadwal & patroli',
  ),
  saldoAwal(
    'Saldo awal kas',
    'Isi saldo kas saat ini. Bisa perkiraan dulu.',
    'Keuangan & laporan',
  ),
  tunggakanLama(
    'Tunggakan lama',
    'Lewati kalau mulai dari nol.',
    'Iuran & mutasi',
  ),
  aturanPoin(
    'Aturan poin & gaji satpam',
    'Sudah memakai nilai bawaan; ubah kalau perlu.',
    'Jadwal & patroli',
  ),
  infoKomplek(
    'Info komplek',
    'Link CCTV, grup WhatsApp, dan nomor penting.',
    'Pengurus & pengaturan',
  ),
  imporExcel(
    'Impor data rumah dari Excel',
    'Opsional. Rumah juga terbentuk sendiri dari warga yang mendaftar.',
    'Sistem & setup',
  );

  const SetupTaskId(this.title, this.hint, this.adminSection);

  final String title;
  final String hint;

  /// Committee dashboard section that opens the task.
  final String adminSection;
}

@immutable
class SetupTask {
  const SetupTask({required this.id, required this.isDone});

  final SetupTaskId id;
  final bool isDone;
}
