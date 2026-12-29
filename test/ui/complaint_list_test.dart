import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/warga/complaint_list_parts.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Daftar keluhan warga: tiap informasi tampil sekali.
void main() {
  final created = DateTime(2026, 12, 25, 17);

  Complaint complaint({
    ComplaintStatus status = ComplaintStatus.resolved,
    String? location = 'G',
    bool before = false,
    bool after = false,
    bool isAnonymous = false,
  }) => Complaint(
    id: 'c',
    complexId: 'k',
    houseId: 'h',
    houseLabel: 'G-3',
    reporterUserId: 'u',
    category: ComplaintCategory.lampuJalan,
    description: 'Lampu depan mati',
    isAnonymous: isAnonymous,
    status: status,
    createdAtWib: created,
    locationLabel: location,
    hasBeforePhoto: before,
    hasAfterPhoto: after,
    history: <ComplaintHistoryItem>[
      ComplaintHistoryItem(
        status: status,
        actorName: 'Sugik',
        atWib: created.add(const Duration(minutes: 30)),
        note: '',
      ),
    ],
  );

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Widget card(Complaint c, {bool held = false}) => ComplaintCard(
    complaint: c,
    photoHeld: held,
    nowWib: created.add(const Duration(hours: 3)),
    onTap: () {},
  );

  testWidgets('laporan terbaru tampil paling atas', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Data contoh tersimpan dari yang lama (6 Des) ke yang baru (7 Des).
    final repo = KomplekRepository.createPilotDemo();
    await tester.pumpWidget(
      JagaKomplekApp(
        repository: repo,
        navController: AppNavigationController(
          initialRoute: AppRoute.wargaKeluhan,
        ),
      ),
    );
    await tester.pumpAndSettle();
    double top(String id) => tester
        .getTopLeft(find.byKey(ValueKey<String>('complaint_card_$id')))
        .dy;
    expect(top('comp_2'), lessThan(top('comp_1')));
  });

  test('gang yang hanya mengulang blok tidak ditampilkan', () {
    expect(gangBesideHouse('G', 'G-3'), isNull);
    expect(gangBesideHouse(' blok g ', 'G-3'), isNull);
    expect(gangBesideHouse('-', 'G-3'), isNull);
    expect(gangBesideHouse(null, 'G-3'), isNull);
    expect(gangBesideHouse('Gang Melati', 'G-3'), 'Gang Melati');
    expect(gangBesideHouse('A', 'G-3'), 'A');
  });

  testWidgets('kartu: rumah tanpa inisial blok, status hanya sekali', (
    tester,
  ) async {
    await pump(tester, card(complaint()));
    expect(find.text('G-3 · 25 Des 2026 · 17.00 WIB'), findsOne);
    expect(find.text('Tuntas dalam 30 menit'), findsOne);
    expect(find.text('Selesai'), findsNothing);
    expect(find.text('Sebelum'), findsNothing);
    expect(find.text('Sesudah'), findsNothing);
  });

  testWidgets('jam mengikuti zona HP: WITA dan WIT', (tester) async {
    addTearDown(() => WibDateTime.debugDeviceOffset = null);
    for (final (hours, text) in <(int, String)>[
      (8, 'G-3 · 25 Des 2026 · 18.00 WITA'),
      (9, 'G-3 · 25 Des 2026 · 19.00 WIT'),
    ]) {
      WibDateTime.debugDeviceOffset = Duration(hours: hours);
      await pump(tester, card(complaint()));
      expect(find.text(text), findsOne);
    }
  });

  testWidgets('nama gang asli tetap tampil, kecuali laporan anonim', (
    tester,
  ) async {
    await pump(tester, card(complaint(location: 'Gang Melati')));
    expect(find.text('G-3 · Gang Melati\n25 Des 2026 · 17.00 WIB'), findsOne);
    await pump(
      tester,
      card(complaint(location: 'Gang Melati', isAnonymous: true)),
    );
    expect(find.text('Anonim · 25 Des 2026 · 17.00 WIB'), findsOne);
  });

  testWidgets('foto yang belum diperiksa pengurus tetap tertutup', (
    tester,
  ) async {
    await pump(tester, card(complaint(before: true, after: true)));
    expect(find.text('Sebelum'), findsOne);
    expect(find.text('Sesudah'), findsOne);
    await pump(tester, card(complaint(before: true, after: true), held: true));
    expect(find.text('Sebelum'), findsNothing);
    expect(find.byKey(const ValueKey<String>('held_photo_tile')), findsOne);
  });

  testWidgets('laporan terbuka memberi tahu sudah berapa lama', (tester) async {
    await pump(tester, card(complaint(status: ComplaintStatus.received)));
    expect(find.text('Menunggu ditangani, sudah 3 jam'), findsOne);
    await pump(tester, card(complaint(status: ComplaintStatus.inProgress)));
    expect(find.text('Sedang dikerjakan, sudah 3 jam'), findsOne);
  });

  testWidgets('papan tahap menyaring, ketuk lagi menampilkan semua', (
    tester,
  ) async {
    ComplaintStatus? selected;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ComplaintStageBoard(
          complaints: <Complaint>[complaint(), complaint()],
          selected: selected,
          onSelected: (s) => setState(() => selected = s),
        ),
      ),
    );
    Finder stage(ComplaintStatus s) =>
        find.byKey(ValueKey<String>('complaint_stage_${s.name}'));
    expect(stage(ComplaintStatus.rejected), findsNothing);

    // Tahap kosong tidak bisa dipilih.
    await tester.tap(stage(ComplaintStatus.received));
    await tester.pumpAndSettle();
    expect(selected, isNull);

    await tester.tap(stage(ComplaintStatus.resolved));
    await tester.pumpAndSettle();
    expect(selected, ComplaintStatus.resolved);
    await tester.tap(stage(ComplaintStatus.resolved));
    await tester.pumpAndSettle();
    expect(selected, isNull);
  });
}
