import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/content_safety_backend.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/features/warga/complaints_and_emergency_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void _as(KomplekRepository repo, String id) =>
    repo.switchDemoAccount(repo.demoAccounts.firstWhere((u) => u.id == id));

Complaint _send(KomplekRepository repo, {bool anonymous = false}) => repo
    .submitComplaint(
      category: ComplaintCategory.sampah,
      description: 'Sampah menumpuk di depan rumah M1',
      isAnonymous: anonymous,
      beforePhotoBytes: _png,
    )
    .valueOrNull!;

/// Akun demo tanpa jabatan pengurus, sebagai orang lain yang melihat keluhan Budi.
void _asNeighbour(KomplekRepository repo) => _as(repo, 'user_darto');

Future<void> _pump(
  WidgetTester tester,
  KomplekRepository repo,
  Widget Function() build,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: ListenableBuilder(listenable: repo, builder: (_, _) => build()),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _detail(KomplekRepository repo) => ComplaintDetailView(
  repository: repo,
  nav: AppNavigationController(initialRoute: AppRoute.wargaKeluhanDetail),
);

Widget _admin(KomplekRepository repo) => Scaffold(
  body: SingleChildScrollView(
    child: Builder(
      builder: (_) => AdminComplaintsAnnouncementsSection(repository: repo),
    ),
  ),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

class _FakeBackend extends Fake implements ContentSafetyBackend {
  _FakeBackend(this.acceptResult);

  AppResult<void> acceptResult;
  int accepts = 0;

  @override
  Future<AppResult<void>> load() async => acceptResult;

  @override
  Future<AppResult<void>> acceptTerms() async {
    accepts++;
    return acceptResult;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('foto warga menunggu, foto pengurus dan keluhan anonim tidak', () {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    expect(c.beforePhotoModeration, PhotoModeration.pending);
    expect(repo.isComplaintPhotoHeld(c), isFalse, reason: 'pengirim');
    expect(
      _send(repo, anonymous: true).beforePhotoModeration,
      PhotoModeration.approved,
    );
    _as(repo, 'user_hendra');
    expect(repo.isComplaintPhotoHeld(c), isFalse, reason: 'pengurus');
    expect(_send(repo).beforePhotoModeration, PhotoModeration.approved);
  });

  testWidgets('warga lain melihat keluhan dengan foto ditutup', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    repo.selectedComplaintId = c.id;

    await _pump(tester, repo, () => _detail(repo));
    expect(find.byType(AppPhotoThumbnail), findsOneWidget);
    expect(find.textContaining('Foto Anda menunggu'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('complaint_safety_menu')),
      findsNothing,
    );

    _asNeighbour(repo);
    expect(repo.currentUser.hasCommitteeRole, isFalse);
    repo.selectedComplaintId = c.id;
    await _pump(tester, repo, () => _detail(repo));
    expect(find.textContaining('Sampah menumpuk'), findsOneWidget);
    expect(find.text('Foto menunggu moderasi pengurus'), findsOneWidget);
    expect(find.byType(AppPhotoThumbnail), findsNothing);
  });

  testWidgets('pengurus menampilkan lalu menolak foto', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    Complaint now() => repo.complaints.firstWhere((x) => x.id == c.id);
    _as(repo, 'user_hendra');
    await _pump(tester, repo, () => _admin(repo));

    await _tapKey(tester, 'photo_review_filter');
    // Saringan status tetap berlaku bersama saringan foto.
    final approve = find.byKey(ValueKey<String>('photo_approve_${c.id}'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Selesai'));
    await tester.pumpAndSettle();
    expect(approve, findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Diterima'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'photo_approve_${c.id}');
    expect(now().beforePhotoModeration, PhotoModeration.approved);

    // Salah tekan: foto yang sudah tampil masih bisa ditolak.
    await _tapKey(tester, 'photo_reject_${c.id}');
    await tester.tap(find.text('Tolak foto').last);
    await tester.pumpAndSettle();
    expect(now().beforePhotoModeration, PhotoModeration.rejected);
    expect(now().beforePhotoBytes, isNull);
    expect(now().hasBeforePhoto, isFalse);
  });

  testWidgets('auditor tidak bisa memutuskan foto', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    _as(repo, 'user_pemeriksa');
    await _pump(tester, repo, () => _admin(repo));
    expect(find.byKey(ValueKey<String>('photo_approve_${c.id}')), findsNothing);
  });

  testWidgets('laporan warga sampai ke pengurus, bisa dibatalkan', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    _asNeighbour(repo);
    repo.selectedComplaintId = c.id;
    await _pump(tester, repo, () => _detail(repo));
    await _tapKey(tester, 'complaint_safety_menu');
    await tester.tap(find.text('Laporkan keluhan ini'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'report_reason_pornografi');
    await _tapKey(tester, 'report_send_btn');
    expect(find.textContaining('Laporan terkirim'), findsOneWidget);

    _as(repo, 'user_hendra');
    await _pump(tester, repo, () => _admin(repo));
    expect(find.text('Kiriman yang dilaporkan (1)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Sembunyikan keluhan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sembunyikan keluhan').last);
    await tester.pumpAndSettle();
    expect(find.text('Kiriman yang dilaporkan (1)'), findsNothing);

    _asNeighbour(repo);
    expect(repo.residentComplaints.any((x) => x.id == c.id), isFalse);
    _as(repo, 'user_budi');
    expect(repo.residentComplaints.any((x) => x.id == c.id), isTrue);

    _as(repo, 'user_hendra');
    await _pump(tester, repo, () => _admin(repo));
    await _tapKey(tester, 'complaint_restore_${c.id}');
    _asNeighbour(repo);
    expect(repo.residentComplaints.any((x) => x.id == c.id), isTrue);
  });

  testWidgets('blokir menyembunyikan keluhan hanya untuk pemblokir', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final c = _send(repo);
    _asNeighbour(repo);
    repo.selectedComplaintId = c.id;
    await _pump(tester, repo, () => _detail(repo));
    await _tapKey(tester, 'complaint_safety_menu');
    await tester.tap(find.text('Blokir pengirim'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blokir').last);
    await tester.pumpAndSettle();
    expect(repo.residentComplaints.any((x) => x.id == c.id), isFalse);
    // Detail keluhan yang hilang tidak diganti keluhan lain.
    expect(find.textContaining('Sampah menumpuk'), findsNothing);

    await _pump(
      tester,
      repo,
      () => Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showBlockedUsers(ctx, repo),
          child: const Text('buka'),
        ),
      ),
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka blokir'));
    await tester.pumpAndSettle();
    expect(repo.residentComplaints.any((x) => x.id == c.id), isTrue);
  });

  testWidgets('keluhan baru terkirim setelah syarat disetujui', (tester) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final before = repo.complaints.length;
    await _pump(
      tester,
      repo,
      () => ReportComplaintView(
        repository: repo,
        nav: AppNavigationController(initialRoute: AppRoute.wargaLapor),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('complaint_desc_field')),
      'Lampu taman blok A mati sejak semalam.',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'complaint_submit_btn');
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(repo.complaints.length, before);

    await _tapKey(tester, 'complaint_submit_btn');
    await _tapKey(tester, 'terms_accept_btn');
    expect(repo.complaints.length, before + 1);
    expect(repo.contentSafety.hasAcceptedCurrentTerms, isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('keluhan asal ketik menampilkan pesan dan tidak bisa dikirim', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo();
    _as(repo, 'user_budi');
    final before = repo.complaints.length;
    await _pump(
      tester,
      repo,
      () => ReportComplaintView(
        repository: repo,
        nav: AppNavigationController(initialRoute: AppRoute.wargaLapor),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('complaint_desc_field')),
      'Uugghjjyh vvgvvh',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('belum bisa dipahami'), findsOneWidget);
    await _tapKey(tester, 'complaint_submit_btn');
    expect(find.text('Batal'), findsNothing);
    expect(repo.complaints.length, before);
  });

  testWidgets('tanpa sinyal, persetujuan disimpan lalu dikirim ulang', (
    tester,
  ) async {
    final repo = KomplekRepository.createPilotDemo(isDemoMode: false);
    final backend = _FakeBackend(
      const AppFailure<void>(
        AppException(code: 'NETWORK_OFFLINE', message: 'Tidak ada sinyal'),
      ),
    );
    final results = <bool>[];
    await _pump(
      tester,
      repo,
      () => Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => results.add(
              await ensureTermsAccepted(ctx, repo, backend: backend),
            ),
            child: const Text('kirim'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('kirim'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'terms_accept_btn');
    expect(results, <bool>[true]);

    backend.acceptResult = const AppSuccess<void>(null);
    await tester.tap(find.text('kirim'));
    await tester.pumpAndSettle();
    expect(results, <bool>[true, true]);
    expect(backend.accepts, 2, reason: 'dikirim ulang ke server');

    await tester.tap(find.text('kirim'));
    await tester.pumpAndSettle();
    expect(results, <bool>[true, true, true]);
    expect(backend.accepts, 2, reason: 'sudah tercatat di server');
  });

  test('halaman syarat ada dan tanggalnya sama dengan versi di aplikasi', () {
    final page = Uri.parse(OnboardingLinks.terms).pathSegments.last;
    final html = File('web/$page.html').readAsStringSync();
    final d = DateTime.parse(currentTermsVersion);
    expect(html, contains('Effective ${d.day} December ${d.year}'));
    expect(html, contains('pornografi'));
  });
}
