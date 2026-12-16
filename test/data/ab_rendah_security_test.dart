// Tes aplikasi untuk perbaikan keamanan prioritas rendah (AB-22..AB-25).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_safety_note.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRpcTransport implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> responses =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    final res = responses[functionName];
    if (res == null) throw StateError('Unhandled RPC: $functionName');
    return res;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    throw StateError('Unhandled list RPC: $functionName');
  }
}

const _profile = RemoteSessionProfile(
  hasActiveComplex: true,
  userId: 'u-1',
  complexId: 'cx-1',
  complexName: 'Komplek Test',
  fullName: 'Budi',
  phone: '081234567890',
  houseIds: <String>['h-1'],
);

RemoteComplexSnapshot _snapshot({
  List<Map<String, dynamic>> announcements = const <Map<String, dynamic>>[],
  List<Map<String, dynamic>> ratings = const <Map<String, dynamic>>[],
}) {
  return RemoteComplexSnapshot(
    complexId: 'cx-1',
    houses: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'h-1',
        'block': 'A',
        'number': '01',
        'gang': 'Melati',
        'unique_code': 1,
        'status': 'occupied',
      },
    ],
    registrationRequests: const <Map<String, dynamic>>[],
    bankAccounts: const <Map<String, dynamic>>[],
    feeComponents: const <Map<String, dynamic>>[],
    guards: const <Map<String, dynamic>>[],
    checkpoints: const <Map<String, dynamic>>[],
    announcements: announcements,
    complaints: const <Map<String, dynamic>>[],
    configurations: const <String, dynamic>{},
    ratings: ratings,
  );
}

void main() {
  group('AB-22 penilaian satpam', () {
    test('bulan yang tidak boleh dinilai diberi pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(message: 'INVALID_MONTH', code: 'P0001'),
      );
      expect(e.code, 'INVALID_MONTH');
      expect(e.message, contains('bulan berjalan'));
    });

    test('penilaian sebelum tanggal 20 diberi pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(message: 'RATING_NOT_OPEN', code: 'P0001'),
      );
      expect(e.code, 'RATING_NOT_OPEN');
      expect(e.message, contains('tanggal 20'));
    });

    for (final (day, open) in <(int, bool)>[(16, false), (25, true)]) {
      testWidgets(
        'layar penilaian tanggal $day: ${open ? 'dibuka' : 'ditutup'}',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final repo = KomplekRepository.createPilotDemo(
            clock: () => DateTime(2026, 12, day, 9),
          );
          final nav = AppNavigationController(
            initialRoute: AppRoute.wargaRating,
          );
          await tester.pumpWidget(
            JagaKomplekApp(repository: repo, navController: nav),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final pill = find.byKey(
            const ValueKey<String>('guard_rating_window_pill'),
          );
          expect(
            repo.guardsEligibleForRating(repo.guardRatingMonth),
            isNotEmpty,
          );
          expect(pill, findsOneWidget);
          final button = tester.widget<AppPrimaryButton>(
            find.byKey(const ValueKey<String>('submit_rating_btn')),
          );
          if (open) {
            expect(
              find.text('Penilaian dibuka sampai 31 Desember'),
              findsOneWidget,
            );
            expect(button.label, 'Kirim rating satpam');
          } else {
            expect(
              find.text('Penilaian dibuka tanggal 20–31 Desember'),
              findsOneWidget,
            );
            expect(button.label, 'Dibuka tanggal 20 Desember');
            expect(button.onPressed, isNull);
            expect(find.byTooltip('5 bintang').hitTestable(), findsWidgets);
            await tester.tap(find.byTooltip('5 bintang').first);
            await tester.pump();
            expect(find.byIcon(Icons.star_rounded), findsNothing);
          }
        },
      );
    }

    test('penilaian dibuka tanggal 20 sampai akhir bulan berjalan', () {
      final closed = KomplekRepository.createPilotDemo(
        clock: () => DateTime(2026, 12, 19, 23, 30),
      );
      expect(closed.guardRatingMonth, const BillingMonth(2026, 12));
      expect(closed.isGuardRatingOpen, isFalse);
      expect(closed.guardRatingLastDay, 31);
      final guardId = closed.guards.first.id;
      final res = closed.submitGuardRatings(
        starsByGuardId: <String, int>{guardId: 5},
      );
      expect(res.errorOrNull!.code, 'RATING_NOT_OPEN');
      expect(res.errorOrNull!.message, contains('20 sampai 31 Desember'));
      expect(closed.hasRatedGuardsThisPeriod, isFalse);

      final open = KomplekRepository.createPilotDemo(
        clock: () => DateTime(2026, 2, 20, 0, 30),
      );
      expect(open.isGuardRatingOpen, isTrue);
      expect(open.guardRatingLastDay, 28);
      expect(
        open
            .submitGuardRatings(
              starsByGuardId: <String, int>{open.guards.first.id: 4},
            )
            .isSuccess,
        isTrue,
      );
      expect(open.hasRatedGuardsThisPeriod, isTrue);
      expect(
        open.guardRatings.any(
          (r) =>
              r.periodMonth == const BillingMonth(2026, 2) &&
              r.citizenStars.contains(4),
        ),
        isTrue,
      );
    });

    test('penilaian yang sudah ditutup diberi pesan jelas', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(message: 'RATING_LOCKED', code: 'P0001'),
      );
      expect(e.code, 'RATING_LOCKED');
      expect(e.message, contains('ditutup'));
    });

    test('nilai dari rumah baru tidak ikut dihitung', () {
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: _profile,
        snapshot: _snapshot(
          ratings: const <Map<String, dynamic>>[
            <String, dynamic>{
              'guard_id': 'g-1',
              'period_month': '2026-11-01',
              'stars': 5,
              'is_counted': true,
            },
            <String, dynamic>{
              'guard_id': 'g-1',
              'period_month': '2026-11-01',
              'stars': 1,
              'is_counted': false,
            },
            <String, dynamic>{
              'guard_id': 'g-1',
              'period_month': '2026-11-01',
              'stars': 4,
            },
          ],
        ),
      );
      final summary = repo.guardRatings.single;
      expect(summary.citizenStars, <int>[5, 4]);
    });
  });

  group('AB-22 poin keaktifan ikut jendela tanggal 20', () {
    KomplekRepository hydrate(String createdAt) =>
        SupabaseSnapshotHydrator.buildRepository(
          profile: _profile,
          clock: () => DateTime(2026, 12, 23, 9),
          snapshot: _snapshot(
            ratings: <Map<String, dynamic>>[
              <String, dynamic>{
                'guard_id': 'g-1',
                'house_id': 'h-1',
                'period_month': '2026-12-01',
                'stars': 5,
                'created_at': createdAt,
              },
            ],
          ),
        );

    test('rumah yang sudah menilai di server terbaca sudah menilai', () {
      final repo = hydrate('2026-12-20T03:00:00Z');
      expect(repo.hasRatedGuardsThisPeriod, isTrue);
      final at = repo.guardRatingCompletedAtWib!;
      expect(<int>[at.day, at.hour], <int>[20, 10]);
      expect(repo.ratedGuardsWithinFirst24Hours, isTrue);
    });

    test('menilai setelah 24 jam pertama tidak dapat bonus +5', () {
      // 21 Desember 00.30 WIB = 20 Desember 17.30 UTC.
      final repo = hydrate('2026-12-20T17:30:00Z');
      expect(repo.hasRatedGuardsThisPeriod, isTrue);
      expect(repo.ratedGuardsWithinFirst24Hours, isFalse);
    });

    test('menilai dari HP di hari pertama dapat bonus +5', () {
      final repo = KomplekRepository.createPilotDemo(
        clock: () => DateTime(2026, 12, 20, 21),
      );
      expect(repo.ratedGuardsWithinFirst24Hours, isFalse);
      repo.submitGuardRatings(
        starsByGuardId: <String, int>{repo.guards.first.id: 5},
      );
      expect(repo.guardRatingCompletedAtWib, DateTime(2026, 12, 20, 21));
      expect(repo.ratedGuardsWithinFirst24Hours, isTrue);
    });
  });

  group('AB-23 "Bukan saya"', () {
    test('absen lama diberi pesan untuk menghubungi koordinator', () {
      final e = SupabaseErrorMapper.map(
        const PostgrestException(message: 'ATTENDANCE_TOO_OLD', code: 'P0001'),
      );
      expect(e.code, 'ATTENDANCE_TOO_OLD');
      expect(e.message, contains('12 jam'));
    });
  });

  group('AB-24 pengumuman berisi link atau nomor', () {
    test('deteksi sama dengan server', () {
      for (final text in <String>[
        'Rekening baru BCA 1234567890 a.n. Budi',
        'Hubungi 0812-3456-7890',
        'Daftar di https://bit.ly/abc',
        'Bayar lewat iuranku.com ya',
        'Gabung wa.me/628123',
      ]) {
        expect(
          AppInputValidators.hasLinkOrLongNumber(text),
          isTrue,
          reason: text,
        );
      }
      for (final text in <String>[
        'Iuran naik jadi Rp1.500.000 mulai 15-12-2026',
        'Kerja bakti Minggu jam 07.00 di lapangan',
        '',
      ]) {
        expect(
          AppInputValidators.hasLinkOrLongNumber(text),
          isFalse,
          reason: text,
        );
      }
    });

    test('tanda dari server terbaca di aplikasi', () {
      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: _profile,
        snapshot: _snapshot(
          announcements: const <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'a-1',
              'title': 'Rekening baru',
              'body': 'BCA 1234567890',
              'published_at': '2026-12-10T03:00:00Z',
              'has_sensitive_content': true,
              'is_held': true,
            },
            <String, dynamic>{
              'id': 'a-2',
              'title': 'Kerja bakti',
              'body': 'Minggu pagi',
              'published_at': '2026-12-09T03:00:00Z',
            },
          ],
        ),
      );
      final held = repo.announcements.firstWhere((a) => a.id == 'a-1');
      final plain = repo.announcements.firstWhere((a) => a.id == 'a-2');
      expect(held.hasSensitiveContent, isTrue);
      expect(held.isHeld, isTrue);
      expect(plain.hasSensitiveContent, isFalse);
      expect(plain.isHeld, isFalse);
    });

    test('gateway membaca needs_approval dari server', () async {
      final transport = _FakeRpcTransport()
        ..responses['publish_announcement'] = <String, dynamic>{
          'announcement_id': 'ann-1',
          'needs_approval': true,
        };
      final gateway = SupabaseRpcGateway(transport);
      final res = await gateway.publishAnnouncement(
        title: 'Rekening',
        body: 'BCA 1234567890',
      );
      expect(res.valueOrNull?.id, 'ann-1');
      expect(res.valueOrNull?.needsApproval, isTrue);
    });

    test(
      'pengumuman yang menunggu persetujuan ditandai di daftar pengurus',
      () async {
        final repo = KomplekRepository.createPilotDemo(
          isDemoMode: false,
          clock: () => WibDateTime.wib(2026, 12, 8, 11),
        );
        repo.switchDemoAccount(
          repo.demoAccounts.firstWhere(
            (u) => u.committeePositions.contains(CommitteePosition.ketua),
          ),
        );
        repo.attachCloudSync(
          onCloudPublishAnnouncement: (_) async =>
              const AppSuccess<PublishedAnnouncement>(
                PublishedAnnouncement(id: 'ann-server-1', needsApproval: true),
              ),
        );
        final res = repo.publishAnnouncement(
          title: 'Rekening iuran pindah',
          body: 'Transfer ke BRI 9876543210123',
          audienceLabel: 'Semua warga',
        );
        expect(res.valueOrNull!.hasSensitiveContent, isTrue);
        await Future<void>.delayed(Duration.zero);
        final saved = repo.announcements.firstWhere(
          (a) => a.id == 'ann-server-1',
        );
        expect(saved.isHeld, isTrue);
      },
    );

    testWidgets('warga melihat peringatan di bawah pengumuman bertanda', (
      tester,
    ) async {
      Announcement make({bool sensitive = false, bool held = false}) =>
          Announcement(
            id: 'a',
            complexId: 'cx',
            title: 't',
            body: 'b',
            publishedAtWib: DateTime(2026, 12, 10),
            publishedByName: 'Ketua',
            hasSensitiveContent: sensitive,
            isHeld: held,
          );
      Future<void> pump(Announcement a) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AnnouncementSafetyNote(announcement: a)),
        ),
      );

      await pump(make(sensitive: true));
      expect(find.textContaining('Hati-hati'), findsOneWidget);

      await pump(make(sensitive: true, held: true));
      expect(find.textContaining('Menunggu persetujuan'), findsOneWidget);
      expect(find.textContaining('Hati-hati'), findsNothing);

      await pump(make());
      expect(find.byType(Text), findsNothing);
    });
  });
}
