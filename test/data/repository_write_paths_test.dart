import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Audit putaran 3 (A6): penjaga jalur tulis repository.
///
/// Setiap fungsi publik di `KomplekRepository` yang mengubah data lalu
/// memanggil `notifyListeners()` harus salah satu dari:
///   1. memanggil hook cloud (`_onCloud...`), memakai antrean offline
///      (`syncQueue` / `_cloudOfflineFlusher`), atau dibatasi ke mode demo
///      (`isDemoMode`); atau
///   2. tercatat di [_localOnlyWriters] di bawah, beserta alasannya.
///
/// Tujuannya: aksi baru yang hanya mengubah data di HP (seperti temuan A1:
/// ubah/nonaktifkan satpam) tidak bisa lolos diam-diam. Kalau tes ini gagal
/// karena fungsi baru, sambungkan fungsi itu ke server dulu. Hanya tambahkan
/// ke daftar di bawah kalau fungsi itu memang cermin lokal yang dipanggil
/// layar SETELAH RPC berhasil, atau hanya dipakai di mode demo dan layarnya
/// menolak dengan `serverNotReadyMessage` di mode produksi.
const Map<String, String> _localOnlyWriters = <String, String>{
  // Menerapkan data dari server ke HP.
  'applyRemoteHydration': 'menerapkan muat ulang penuh dari server',
  'applySlicePatch': 'menerapkan patch realtime/delta dari server',
  'replaceInvitesFromServer': 'menerapkan daftar undangan dari server',
  'applyServerReadiness': 'menerapkan status kesiapan dari server',
  // Status sesi atau perangkat ini saja.
  'switchDemoAccount': 'ganti akun demo',
  'setAppMode': 'mode tampilan di HP ini',
  'setGuardPostDevice': 'penanda HP pos, hanya di luar mode cloud',
  // Cermin lokal: layar memanggil RPC dulu, lalu fungsi ini (atau memuat
  // ulang). Di produksi tanpa server, layar menolak dengan
  // serverNotReadyMessage.
  'updateHouseAddress': 'admin_residents_billing_views: RPC dulu',
  'setMyHouse': 'my_house_card: RPC dulu',
  'setDuesPeriod': 'dues_rate_dialogs/onboarding: RPC dulu',
  'applyRateChangeProposal': 'dues_rate_dialogs: RPC dulu',
  'renameComplex': 'complex_name_card: RPC dulu',
  'updateOwnProfile': 'my_profile_sheet: RPC dulu',
  'startGuardShift': 'login_and_pin_views: guard_check_in dulu',
  'endGuardShift': 'guard_readiness_actions: RPC dulu',
  'setGuardRates': 'guard_readiness_actions: RPC dulu',
  'updateGuardProfile': 'guard_readiness_actions: RPC dulu',
  'deleteGuard': 'guard_readiness_actions: RPC dulu',
  'deactivateGuard': 'guard_readiness_actions: RPC dulu',
  'reactivateGuard': 'guard_readiness_actions: RPC dulu',
  'assignShiftGuard': 'guard_readiness_actions: RPC dulu',
  'regenerateGuardPin': 'guard_readiness_actions: RPC dulu',
  'publishScheduleLocally': 'guard_readiness_actions: RPC dulu',
  'setShiftConfigsLocally': 'complex_setup_view/admin_onboarding: RPC dulu',
  'rotateJoinCodeLocally': 'admin_onboarding_views: RPC dulu',
  'dismissReadinessItemLocally': 'admin_onboarding_views: RPC dulu',
  'markResidentLinkSharedLocally': 'admin_onboarding_views: RPC dulu',
  'setOpeningBalanceLocally': 'admin_onboarding_views: RPC dulu',
  'addComplexLinkLocally': 'admin_onboarding_views: RPC dulu',
  'removeComplexLinkLocally': 'admin_onboarding_views: RPC dulu',
  'removeCheckpointLocally': 'admin_onboarding_views: RPC dulu',
  'deactivateBankAccountLocally': 'admin_onboarding_views: RPC dulu',
  'saveCheckpointHere': 'admin_onboarding_views: RPC dulu',
  'addBankAccount': 'admin_onboarding_views: RPC dulu',
  'updateBankAccount': 'admin_onboarding_views: RPC dulu',
  'addGuardQuick': 'admin_onboarding_views: RPC dulu',
  'createCommitteeInvite': 'admin_onboarding_views: hanya mode demo',
  'revokeInvite': 'admin_onboarding_views: RPC dulu',
  'acceptCommitteeInvite': 'onboarding_views: RPC dulu',
  'acceptGuardInvite': 'onboarding_views: RPC dulu',
  'submitResidentRegistrationByAddress': 'warga_onboarding_views: RPC dulu',
  'submitResidentRegistration': 'hanya mode demo dan tes',
  'generateAndPublishMonthlySchedule': 'hanya mode demo dan tes',
  'addGuardProfile': 'hanya mode demo dan tes',
  // Moderasi (0134): LiveContentSafetyBackend memanggil RPC dulu.
  'contentSafety': 'content_safety_backend: RPC dulu',
  'updateComplaintModeration': 'content_safety_backend: RPC dulu',
  'removeAnnouncement': 'content_safety_backend: RPC dulu',
  // Migrasi tunggakan lama: LiveLegacyMigrationBackend memanggil RPC dulu.
  'localSetCutoffMonth': 'legacy_migration_backend: RPC dulu',
  'localConfirmNoLegacyArrears': 'legacy_migration_backend: RPC dulu',
  'localAdjustLegacyBill': 'legacy_migration_backend: RPC dulu',
  'localSubmitLegacyDispute': 'legacy_migration_backend: RPC dulu',
  'localDecideLegacyDispute': 'legacy_migration_backend: RPC dulu',
};

const List<String> _cloudMarkers = <String>[
  '_onCloud',
  'syncQueue',
  '_cloudOfflineFlusher',
  'isDemoMode',
];

const List<String> _sources = <String>[
  'lib/data/repositories/komplek_repository.dart',
  'lib/data/repositories/komplek_repository_legacy.dart',
  'lib/data/repositories/komplek_repository_onboarding.dart',
];

const Set<String> _keywords = <String>{
  'if',
  'for',
  'while',
  'switch',
  'return',
  'get',
  'set',
  'catch',
};

/// Public methods (two-space indent, name without `_`) whose body notifies
/// listeners, mapped to whether the body touches a cloud marker.
Map<String, bool> _notifyingPublicMethods(String src) {
  final header = RegExp(
    r'^  (?=[A-Za-z])(?!return\b|final\b|const\b|static const\b)'
    r'[A-Za-z_<>?,\s\[\]()]+?\s+([a-z]\w*)\s*(?:<[^>]*>)?\(',
    multiLine: true,
  );
  final out = <String, bool>{};
  for (final m in header.allMatches(src)) {
    final name = m.group(1)!;
    if (_keywords.contains(name)) continue;
    var i = m.end;
    var depth = 1;
    while (depth > 0 && i < src.length) {
      final c = src[i];
      if (c == '(') depth++;
      if (c == ')') depth--;
      i++;
    }
    while (i < src.length && !'{;='.contains(src[i])) {
      i++;
    }
    if (i >= src.length || src[i] != '{') continue;
    var braces = 0;
    var k = i;
    for (; k < src.length; k++) {
      if (src[k] == '{') braces++;
      if (src[k] == '}') {
        braces--;
        if (braces == 0) break;
      }
    }
    final body = src.substring(i, k);
    if (!body.contains('notifyListeners') && !body.contains('_notify()')) {
      continue;
    }
    final cloud = _cloudMarkers.any(body.contains);
    out[name] = (out[name] ?? false) || cloud;
  }
  return out;
}

void main() {
  test('A6: setiap penulisan repository lewat server, antrean, atau '
      'tercatat sebagai cermin lokal', () {
    final src = _sources.map((p) => File(p).readAsStringSync()).join('\n');
    final methods = _notifyingPublicMethods(src);
    expect(
      methods.length,
      greaterThan(60),
      reason: 'pemindai harus menemukan fungsi publik repository',
    );

    final unguarded =
        methods.entries
            .where((e) => !e.value && !_localOnlyWriters.containsKey(e.key))
            .map((e) => e.key)
            .toList()
          ..sort();
    expect(
      unguarded,
      isEmpty,
      reason:
          'Fungsi ini mengubah data di HP tanpa hook cloud, antrean, atau '
          'batas mode demo. Sambungkan ke server, atau catat di '
          '_localOnlyWriters kalau layar memanggil RPC dulu.',
    );

    final stale =
        _localOnlyWriters.keys
            .where((n) => !methods.containsKey(n) || methods[n]!)
            .toList()
          ..sort();
    expect(
      stale,
      isEmpty,
      reason:
          'Nama di _localOnlyWriters sudah tidak ada atau sudah tersambung '
          'ke server; hapus dari daftar supaya daftar tetap jujur.',
    );
  });
}
