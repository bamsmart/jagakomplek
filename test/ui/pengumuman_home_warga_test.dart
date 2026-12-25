import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

class _FakeTransport implements SupabaseRpcTransport {
  String? lastFunction;
  Map<String, dynamic>? lastParams;

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastFunction = functionName;
    lastParams = params;
    return <String, dynamic>{'announcement_id': 'ann-1'};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

final _now = WibDateTime.wib(2026, 12, 24, 10);

Announcement _ann(
  String id, {
  int day = 20,
  DateTime? eventAt,
  List<String> blocks = const <String>[],
  bool read = false,
  bool held = false,
  int version = 1,
}) => Announcement(
  id: id,
  complexId: 'cx',
  title: 'Judul $id',
  body: 'Isi $id',
  publishedAtWib: WibDateTime.wib(2026, 12, day, 8),
  publishedByName: 'Ketua',
  eventAtWib: eventAt,
  targetBlocks: blocks,
  isHeld: held,
  version: version,
  readHouseIds: read ? const <String>{'house_A12'} : const <String>{},
);

/// Demo resident of house A-12.
KomplekRepository _repo(List<Announcement> items, {DateTime Function()? now}) {
  final repo = KomplekRepository.createPilotDemo(clock: now ?? () => _now);
  for (final a in repo.announcements.toList()) {
    repo.removeAnnouncement(a.id);
  }
  repo.applySlicePatch(announcements: items);
  return repo;
}

void _asKetua(KomplekRepository repo) => repo.switchDemoAccount(
  repo.demoAccounts.firstWhere(
    (u) => u.committeePositions.contains(CommitteePosition.ketua),
  ),
);

List<String> _home(KomplekRepository repo) =>
    repo.homeAnnouncements.map((a) => a.id).toList();

Widget _wrap(Widget child, {double textScale = 1}) => MaterialApp(
  theme: AppTheme.buildTheme(),
  locale: const Locale('id'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: child,
);

/// The test font is much wider than the real ones, so layout on a small phone
/// is checked with the fonts the app ships.
Future<void> _loadAppFonts() async {
  final loaders = <String, FontLoader>{};
  String? family;
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    final name = RegExp(r'^    - family: (.+)$').firstMatch(line);
    if (name != null) family = name[1];
    final asset = RegExp(r'- asset: (assets/fonts/.+)$').firstMatch(line);
    if (asset == null || family == null) continue;
    final bytes = File(asset[1]!).readAsBytesSync();
    loaders
        .putIfAbsent(family, () => FontLoader(family!))
        .addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await Future.wait(loaders.values.map((l) => l.load()));
}

void main() {
  setUpAll(_loadAppFonts);
  tearDown(
    () => AppThemeController.instance.debugSet(AppThemeVariant.fallback),
  );

  group('Pengumuman mana yang tampil di beranda warga', () {
    test('semua yang belum dibaca tampil, terbaru dulu', () {
      final repo = _repo(<Announcement>[
        _ann('lama', day: 18),
        _ann('dibaca', day: 21, read: true),
        _ann('baru', day: 22),
      ]);
      expect(_home(repo), <String>['baru', 'lama']);
    });

    test('semua sudah dibaca: tampil satu yang terbaru', () {
      final repo = _repo(<Announcement>[
        _ann('a', day: 18, read: true),
        _ann('b', day: 22, read: true),
      ]);
      expect(_home(repo), <String>['b']);
    });

    test('acara yang sudah lewat tidak tampil, dibaca atau belum', () {
      var now = _now;
      final repo = _repo(<Announcement>[
        _ann('acara', day: 22, eventAt: WibDateTime.wib(2026, 12, 27, 7, 30)),
        _ann('biasa', day: 1, read: true),
      ], now: () => now);
      expect(_home(repo), <String>['acara']);
      now = WibDateTime.wib(2026, 12, 27, 7, 30);
      expect(_home(repo), <String>['biasa']);
      expect(repo.residentAnnouncements, hasLength(2));
    });

    test('blok lain dan yang menunggu persetujuan tidak tampil', () {
      final repo = _repo(<Announcement>[
        _ann('blokB', blocks: const <String>['B']),
        _ann('ditahan', held: true),
        _ann('blokA', blocks: const <String>['A', 'B']),
      ]);
      expect(_home(repo), <String>['blokA']);
    });

    test('tanda dibaca tidak hilang saat data server datang terlambat', () {
      final repo = _repo(<Announcement>[_ann('a')]);
      repo.markAnnouncementRead('a');
      repo.applySlicePatch(announcements: <Announcement>[_ann('a')]);
      expect(repo.announcements.single.readHouseIds, contains('house_A12'));
    });
  });

  group('Edit dan hapus oleh pengurus', () {
    KomplekRepository ketua(List<Announcement> items) {
      final repo = _repo(items);
      _asKetua(repo);
      return repo;
    }

    test('edit diam-diam tidak mengubah status dibaca', () async {
      final repo = ketua(<Announcement>[_ann('a', read: true)]);
      bool? notify;
      repo.attachCloudSync(
        onCloudUpdateAnnouncement: (a, {required notifyAgain}) async {
          notify = notifyAgain;
          return const AppSuccess(AnnouncementUpdateResult());
        },
      );
      final res = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Judul baru',
        body: 'Isi baru',
      );
      expect(res.isSuccess, isTrue);
      expect(notify, isFalse);
      final a = repo.announcements.single;
      expect((a.title, a.body), ('Judul baru', 'Isi baru'));
      expect(a.readHouseIds, contains('house_A12'));
      expect(a.publishedAtWib, WibDateTime.wib(2026, 12, 20, 8));
    });

    test('dikirim lagi: kembali belum dibaca dan tetap begitu saat data '
        'server datang', () async {
      final repo = ketua(<Announcement>[_ann('a', read: true)]);
      await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Judul a',
        body: 'Isi a',
        notifyAgain: true,
      );
      expect(repo.announcements.single.readHouseIds, isEmpty);

      final warga = _repo(<Announcement>[_ann('a', read: true)]);
      warga.applySlicePatch(
        announcements: <Announcement>[_ann('a', version: 2)],
      );
      expect(warga.announcements.single.readHouseIds, isEmpty);
    });

    test('perlu persetujuan: teks lama tetap', () async {
      final repo = ketua(<Announcement>[_ann('a')]);
      repo.attachCloudSync(
        onCloudUpdateAnnouncement: (a, {required notifyAgain}) async =>
            const AppSuccess(AnnouncementUpdateResult(needsApproval: true)),
      );
      final res = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Judul a',
        body: 'Transfer ke 9876543210123',
      );
      expect(res.valueOrNull!.needsApproval, isTrue);
      expect(repo.announcements.single.body, 'Isi a');
      expect(repo.announcements.single.isHeld, isFalse);
    });

    test('server menolak: tidak ada yang berubah', () async {
      final repo = ketua(<Announcement>[_ann('a')]);
      const gagal = AppException(code: 'X', message: 'Gagal');
      repo.attachCloudSync(
        onCloudUpdateAnnouncement: (a, {required notifyAgain}) async =>
            const AppFailure(gagal),
        onCloudDeleteAnnouncement: (_) async => const AppFailure(gagal),
      );
      final edit = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Lain',
        body: 'Lain',
      );
      final hapus = await repo.deleteAnnouncement('a');
      expect(edit.isFailure && hapus.isFailure, isTrue);
      expect(repo.announcements.single.title, 'Judul a');
    });

    test('warga tidak bisa mengubah atau menghapus', () async {
      final repo = _repo(<Announcement>[_ann('a')]);
      final edit = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Lain',
        body: 'Lain',
      );
      final hapus = await repo.deleteAnnouncement('a');
      expect(edit.isFailure && hapus.isFailure, isTrue);
      expect(repo.announcements, hasLength(1));
    });

    test('acara yang sudah lewat tetap bisa diperbaiki teksnya', () async {
      final past = WibDateTime.wib(2026, 12, 21, 7);
      final repo = ketua(<Announcement>[_ann('a', eventAt: past)]);
      final sama = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Judul a',
        body: 'Terima kasih',
        eventAtWib: past,
      );
      expect(sama.isSuccess, isTrue);
      final mundur = await repo.updateAnnouncement(
        announcementId: 'a',
        title: 'Judul a',
        body: 'Terima kasih',
        eventAtWib: WibDateTime.wib(2026, 12, 22, 7),
      );
      expect(mundur.errorOrNull!.code, 'ANNOUNCEMENT_TIME_PAST');
    });
  });

  group('Server', () {
    test('edit dan hapus memanggil fungsi server yang benar', () async {
      final transport = _FakeTransport();
      final gateway = SupabaseRpcGateway(transport);
      await gateway.updateAnnouncement(
        announcementId: 'a',
        title: 't',
        body: 'b',
        eventAtWib: WibDateTime.wib(2026, 12, 27, 7, 30),
        notifyAgain: true,
      );
      expect(transport.lastFunction, 'update_announcement');
      expect(transport.lastParams, <String, dynamic>{
        'p_announcement_id': 'a',
        'p_title': 't',
        'p_body': 'b',
        'p_is_important': false,
        'p_event_at': '2026-12-27T00:30:00.000Z',
        'p_notify': true,
      });
      await gateway.deleteAnnouncement(announcementId: 'a');
      expect(transport.lastFunction, 'delete_announcement');
      expect(transport.lastParams, <String, dynamic>{'p_announcement_id': 'a'});
    });

    test('status dibaca digabung ke baris pengumuman', () {
      final rows = SupabaseDataGateway.mergeAnnouncementReads(
        <Map<String, dynamic>>[
          <String, dynamic>{'id': 'a'},
          <String, dynamic>{'id': 'b'},
        ],
        <Map<String, dynamic>>[
          <String, dynamic>{
            'announcement_id': 'a',
            'house_ids': <String>['h1'],
          },
        ],
      );
      expect(rows.first['read_house_ids'], <String>['h1']);
      expect(rows.last['read_house_ids'], isNull);
    });

    test('waktu dikirim sebagai UTC, isian kosong tidak dikirim', () async {
      final transport = _FakeTransport();
      final gateway = SupabaseRpcGateway(transport);
      await gateway.publishAnnouncement(title: 't', body: 'b');
      expect(transport.lastParams!.keys, <String>[
        'p_title',
        'p_body',
        'p_is_important',
      ]);
      await gateway.publishAnnouncement(
        title: 't',
        body: 'b',
        eventAtWib: WibDateTime.wib(2026, 12, 27, 7, 30),
        targetBlocks: const <String>['B'],
      );
      expect(transport.lastParams!['p_event_at'], '2026-12-27T00:30:00.000Z');
      expect(transport.lastParams!['p_target_blocks'], <String>['B']);
    });
  });

  for (final theme in AppThemeVariant.values) {
    testWidgets('kartu beranda muat di HP kecil, tema ${theme.id}', (
      tester,
    ) async {
      AppThemeController.instance.debugSet(theme);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _repo(<Announcement>[
        for (var i = 1; i <= 5; i++)
          _ann(
            'n$i',
            day: i,
            eventAt: WibDateTime.wib(2026, 12, 27, 7, 30),
            blocks: const <String>['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'],
          ),
      ]);
      await tester.pumpWidget(
        _wrap(
          WargaHomeView(repository: repo, nav: AppNavigationController()),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('home_announcement_n5')),
        findsOneWidget,
      );
      expect(find.text('2 lainnya belum dibaca'), findsOneWidget);
    });
  }

  testWidgets('membuka pengumuman menandainya sudah dibaca', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _repo(<Announcement>[_ann('a')]);
    await tester.pumpWidget(
      _wrap(WargaHomeView(repository: repo, nav: AppNavigationController())),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey<String>('home_announcement_a'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('announcement_sheet')),
      findsOneWidget,
    );
    expect(repo.announcements.single.readHouseIds, contains('house_A12'));
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    // Tetap tampil karena ini yang terbaru, tanpa label "Baru" lagi.
    expect(row, findsOneWidget);
    expect(find.text('Baru'), findsNothing);
  });

  testWidgets('pengurus memilih blok yang ada di data rumah', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _repo(const <Announcement>[]);
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) => u.committeePositions.contains(CommitteePosition.ketua),
      ),
    );
    Announcement? sent;
    repo.attachCloudSync(
      onCloudPublishAnnouncement: (a) async {
        sent = a;
        return const AppSuccess<PublishedAnnouncement>(
          PublishedAnnouncement(id: 'server-1'),
        );
      },
    );
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: AdminComplaintsAnnouncementsSection(repository: repo),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pengumuman'));
    await tester.pumpAndSettle();
    for (final block in repo.houseBlocks) {
      expect(find.text('Blok $block'), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField).at(0), 'Kerja bakti');
    await tester.enterText(find.byType(TextField).at(1), 'Bawa sapu.');
    await tester.tap(find.text('Blok ${repo.houseBlocks.last}'));
    await tester.tap(
      find.byKey(const ValueKey<String>('announcement_time_btn')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('27'));
    await tester.tap(find.text('OKE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OKE'));
    await tester.pumpAndSettle();
    expect(find.text('Minggu, 27 Des · 07.00 WIB'), findsOneWidget);
    await tester.tap(find.text('Terbitkan pengumuman'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('terms_accept_btn')));
    await tester.pumpAndSettle();
    expect(sent?.targetBlocks, <String>[repo.houseBlocks.last]);
    expect(sent?.eventAtWib, WibDateTime.wib(2026, 12, 27, 7));
  });

  for (final (name, size) in <(String, Size)>[
    ('HP', const Size(390, 844)),
    ('desktop', const Size(1280, 900)),
  ]) {
    testWidgets('dari menu pengurus sampai beranda warga, $name', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _repo(const <Announcement>[]);
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.ketua),
        ),
      );
      final nav = AppNavigationController(
        initialRoute: AppRoute.pengurusDashboard,
      );
      await tester.pumpWidget(
        JagaKomplekApp(repository: repo, navController: nav),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> publish(String title, String block) async {
        final fields = find.descendant(
          of: find.byType(AdminComplaintsAnnouncementsSection),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(fields.at(0));
        await tester.enterText(fields.at(0), title);
        await tester.enterText(fields.at(1), 'Isi $title');
        await tap(find.byKey(ValueKey<String>('announcement_audience_$block')));
        await tap(find.text('Terbitkan pengumuman'));
        final terms = find.byKey(const ValueKey<String>('terms_accept_btn'));
        if (terms.evaluate().isNotEmpty) await tap(terms);
      }

      await tap(find.text('Keluhan & pengumuman').first);
      await tap(find.text('Pengumuman').first);

      // Tanpa isi: ditolak dengan pesan, tidak terbit.
      await tap(find.text('Terbitkan pengumuman'));
      final terms = find.byKey(const ValueKey<String>('terms_accept_btn'));
      if (terms.evaluate().isNotEmpty) await tap(terms);
      expect(
        find.text('Judul dan isi pengumuman wajib diisi.'),
        findsOneWidget,
      );
      expect(repo.announcements, isEmpty);

      await publish('Untuk blok B', 'Blok B');
      await publish('Untuk blok A', 'Blok A');
      await publish('Untuk semua', 'Seluruh warga');
      expect(repo.announcements, hasLength(3));

      // Warga rumah A-12.
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
        mode: AppMode.warga,
      );
      nav.go(AppRoute.wargaHome);
      await tester.pumpAndSettle();
      expect(find.text('Untuk semua'), findsOneWidget);
      expect(find.text('Untuk blok A'), findsOneWidget);
      expect(find.text('Untuk blok B'), findsNothing);

      // Pengurus mengubah satu dan menghapus satu.
      _asKetua(repo);
      nav.go(AppRoute.pengurusDashboard);
      await tester.pumpAndSettle();
      await tap(find.text('Keluhan & pengumuman').first);
      if (find.text('Terbitkan pengumuman').evaluate().isEmpty) {
        await tap(find.text('Pengumuman').first);
      }
      String idOf(String title) =>
          repo.announcements.firstWhere((a) => a.title == title).id;
      final semua = idOf('Untuk semua');
      final blokA = idOf('Untuk blok A');

      await tap(find.byKey(ValueKey<String>('announcement_edit_$semua')));
      final sheet = find.byKey(
        const ValueKey<String>('announcement_edit_sheet'),
      );
      final fields = find.descendant(
        of: sheet,
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(fields.at(0)).controller!.text,
        'Untuk semua',
      );
      final save = find.byKey(const ValueKey<String>('announcement_edit_save'));
      await tester.enterText(fields.at(0), ' ');
      await tap(save);
      expect(
        find.byKey(const ValueKey<String>('announcement_edit_error')),
        findsOneWidget,
      );
      await tester.enterText(fields.at(0), 'Judul diperbaiki');
      await tap(save);
      expect(sheet, findsNothing);
      expect(find.text('Perubahan disimpan.'), findsOneWidget);

      final hapus = find.byKey(ValueKey<String>('announcement_delete_$blokA'));
      await tap(hapus);
      await tap(find.text('Batal'));
      expect(repo.announcements, hasLength(3));
      await tap(hapus);
      await tap(find.text('Hapus').last);
      expect(repo.announcements, hasLength(2));

      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
        mode: AppMode.warga,
      );
      nav.go(AppRoute.wargaHome);
      await tester.pumpAndSettle();
      expect(find.text('Judul diperbaiki'), findsOneWidget);
      expect(find.text('Untuk semua'), findsNothing);
      expect(find.text('Untuk blok A'), findsNothing);
    });
  }
}
