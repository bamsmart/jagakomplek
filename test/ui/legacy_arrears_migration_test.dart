import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/warga/bills_and_payment_views.dart';
import 'package:jaga_komplek/ui/features/warga/kas_and_status_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_home_view.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

Widget _wrap(Widget home, {double textScale = 1.0}) {
  return MaterialApp(
    locale: const Locale('id'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: home),
  );
}

/// Demo complex on 10 Des 2026 with pengurus Rina signed in.
KomplekRepository _pengurusRepo() {
  final repo = KomplekRepository.createPilotDemo(
    clock: () => WibDateTime.wib(2026, 12, 10, 9),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere((u) => u.id == 'user_rina'),
    mode: AppMode.pengurus,
  );
  return repo;
}

House _house(KomplekRepository repo, String label) =>
    repo.houses.firstWhere((h) => h.displayLabel == label);

/// Rina records old arrears for A-12 (Budi), then Budi signs in as warga.
KomplekRepository _wargaWithLegacy({List<BillingMonth>? months}) {
  final repo = _pengurusRepo();
  final a12 = _house(repo, 'A-12');
  final res = repo.localSaveHouseLegacy(
    houseId: a12.id,
    items: <LegacyBillInput>[
      for (final m
          in months ??
              const <BillingMonth>[
                BillingMonth(2025, 10),
                BillingMonth(2025, 11),
              ])
        LegacyBillInput(
          origin: BillOrigin.legacyArrears,
          month: m,
          amountIdr: 150000,
        ),
    ],
  );
  expect(res.isSuccess, isTrue, reason: '${res.errorOrNull?.code}');
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
    mode: AppMode.warga,
  );
  return repo;
}

Future<void> _setPhone(WidgetTester tester, {double width = 360}) async {
  await tester.binding.setSurfaceSize(Size(width, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  group('ML-25 Tunggakan lama: UI warga', () {
    testWidgets('W01: bulan ini lunas tapi masih ada tunggakan lama, '
        'tombol Bayar tetap ada + banner masa review', (tester) async {
      await _setPhone(tester);
      final repo = _pengurusRepo();
      final a12 = _house(repo, 'A-12');
      expect(
        repo
            .localSaveHouseLegacy(
              houseId: a12.id,
              items: const <LegacyBillInput>[
                LegacyBillInput(
                  origin: BillOrigin.legacyArrears,
                  month: BillingMonth(2025, 11),
                  amountIdr: 150000,
                ),
              ],
            )
            .isSuccess,
        isTrue,
      );
      // Lunasi semua tagihan 2026 yang sudah jatuh tempo lewat kas pengurus.
      final open2026 = repo
          .arrearsForHouse(a12.id)
          .openMonths
          .where((m) => m.year == 2026)
          .toList();
      final paid = await repo.recordCommitteePayment(
        houseId: a12.id,
        billingMonths: open2026,
        method: CommitteePaymentMethod.cash,
      );
      expect(paid.isSuccess, isTrue, reason: '${paid.errorOrNull?.code}');
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == 'user_budi'),
        mode: AppMode.warga,
      );
      expect(
        repo.houseStatusForMonth(a12.id, const BillingMonth(2026, 12)),
        BillStatus.paid,
      );

      await tester.pumpWidget(
        _wrap(
          WargaHomeView(repository: repo, nav: AppNavigationController()),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Desember 2026 lunas · Masih ada 1 bln tunggakan sebelumnya'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('home_bayar_btn')), findsOne);
      expect(
        find.byKey(const ValueKey<String>('home_legacy_review_banner')),
        findsOneWidget,
      );
    });

    testWidgets('W02: tab tahun dinamis, lencana Pra-aplikasi, '
        'dan sanggahan warga', (tester) async {
      await _setPhone(tester);
      final repo = _wargaWithLegacy();
      final nav = AppNavigationController();
      final draft = PaymentDraftController.forRepository(repo);
      await tester.pumpWidget(
        _wrap(BillsCalendarView(repository: repo, nav: nav, draft: draft)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('tagihan_year_2025')), findsOne);
      expect(find.byKey(const ValueKey<String>('tagihan_year_2026')), findsOne);
      expect(
        find.byKey(const ValueKey<String>('tagihan_year_badge_2025')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('w02_all_years_total')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('tagihan_year_2025')));
      await tester.pumpAndSettle();
      // Bulan bolong pertama (Okt 2025) langsung terpilih.
      final bill = repo
          .legacyBillsForHouse(_house(repo, 'A-12').id)
          .firstWhere((b) => b.month == const BillingMonth(2025, 10));
      expect(
        find.byKey(ValueKey<String>('w02_legacy_badge_${bill.id}')),
        findsOneWidget,
      );
      expect(find.text('Pra-aplikasi'), findsWidgets);

      final disputeBtn = find.byKey(
        ValueKey<String>('w02_dispute_btn_${bill.id}'),
      );
      await tester.ensureVisible(disputeBtn);
      await tester.tap(disputeBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('legacy_dispute_dialog')),
        findsOne,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('legacy_dispute_reason_field')),
        'Sudah bayar tunai ke Pak RT bulan Oktober',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('legacy_dispute_send_btn')),
      );
      await tester.pumpAndSettle();
      expect(repo.pendingLegacyDisputeForBill(bill.id), isNotNull);
      expect(
        find.byKey(ValueKey<String>('w02_dispute_pending_${bill.id}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('W03: bulan dari kalender dihormati, peringatan lompat, '
        'chip cepat tunggakan, dan batas 24 bulan', (tester) async {
      await _setPhone(tester);
      final months = <BillingMonth>[
        for (var i = 0; i < 30; i++) const BillingMonth(2023, 7).addMonths(i),
      ];
      final repo = _wargaWithLegacy(months: months);
      final nav = AppNavigationController();
      final draft = PaymentDraftController.forRepository(repo)
        ..pickMonths(const <BillingMonth>[BillingMonth(2026, 12)]);
      await tester.pumpWidget(
        _wrap(
          PayDuesView(repository: repo, nav: nav, draft: draft),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('pay_skip_warning')),
        findsOneWidget,
      );

      final quick = find.byKey(const ValueKey<String>('pay_quick_legacy'));
      expect(quick, findsOneWidget);
      await tester.tap(quick);
      await tester.pumpAndSettle();
      expect(draft.customMonths, isNotNull);
      expect(
        find.byKey(const ValueKey<String>('pay_split_info')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('pay_skip_warning')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('W11: Matriks Tahunan read-only tanpa nominal Rupiah '
        'di 360 dp & teks 1.3x', (tester) async {
      await _setPhone(tester);
      final repo = _wargaWithLegacy();
      await tester.pumpWidget(
        _wrap(
          AllHousesStatusView(repository: repo, nav: AppNavigationController()),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('status_tab_matrix')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('matrix_list')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('matrix_legend')), findsOne);
      expect(find.textContaining('Rp'), findsNothing);
      expect(tester.takeException(), isNull);

      // Pindah ke 2025: baris A-12 punya bulan belum bayar.
      await tester.tap(
        find.byKey(const ValueKey<String>('matrix_year_picker')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025').last);
      await tester.pumpAndSettle();
      final a12 = _house(repo, 'A-12');
      await tester.enterText(
        find.byKey(const ValueKey<String>('matrix_search_field')),
        'A12',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey<String>('matrix_row_${a12.id}')),
        findsOneWidget,
      );
      final cell = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(ValueKey<String>('matrix_cell_${a12.id}_10')),
          matching: find.byType(Icon),
        ),
      );
      expect(cell.icon, Icons.cancel);
      expect(find.textContaining('Rp'), findsNothing);
    });
  });

  group('ML-25 Tunggakan lama: UI pengurus', () {
    testWidgets('Grid isi cepat + tempel WA menyorot baris yang perlu dicek', (
      tester,
    ) async {
      await _setPhone(tester, width: 400);
      final repo = _pengurusRepo();
      await tester.pumpWidget(
        _wrap(AdminLegacyMigrationView(repository: repo)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final b02 = _house(repo, 'B-02');
      await tester.enterText(
        find.byKey(const ValueKey<String>('legacy_search_field')),
        'B-02',
      );
      await tester.pumpAndSettle();
      final cell = find.byKey(
        ValueKey<String>('legacy_cell_${b02.id}_2025-11'),
      );
      await tester.ensureVisible(cell);
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey<String>('legacy_migration_list')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(cell);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('legacy_draft_summary')),
        findsOneWidget,
      );

      final paste = find.byKey(const ValueKey<String>('legacy_paste_wa_btn'));
      await tester.ensureVisible(paste);
      await tester.pumpAndSettle();
      await tester.tap(paste);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('legacy_paste_field')),
        'B-05 ❌ Agu Sep\nZ-99 ❌ Okt',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('legacy_paste_parse_btn')),
      );
      await tester.pumpAndSettle();
      final matched = tester.widget<Container>(
        find.byKey(const ValueKey<String>('legacy_paste_line_1')),
      );
      final unmatched = tester.widget<Container>(
        find.byKey(const ValueKey<String>('legacy_paste_line_2')),
      );
      // Baris yang perlu dicek berwarna kuning, beda dari baris cocok.
      expect(
        (unmatched.decoration! as BoxDecoration).color,
        isNot((matched.decoration! as BoxDecoration).color),
      );
      expect(find.textContaining('Rumah tidak dikenal'), findsOneWidget);
      expect(find.textContaining('Cocok: B-05'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('P04: koreksi tunggakan lama setelah data awal dikunci', (
      tester,
    ) async {
      await _setPhone(tester);
      final repo = _pengurusRepo();
      expect(repo.lockInitialSetupAndOpen().isSuccess, isTrue);
      expect(repo.legacySettings.isLocked, isTrue);
      final c09 = _house(repo, 'C-09');
      final bill = repo
          .legacyBillsForHouse(c09.id)
          .firstWhere((b) => b.month == const BillingMonth(2025, 8));
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: HouseLegacyHistorySection(repository: repo, house: c09),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('house_legacy_menu_${bill.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bebaskan').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('legacy_adjust_dialog')),
        findsOne,
      );
      expect(find.textContaining('persetujuan pengurus kedua'), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey<String>('legacy_adjust_reason_field')),
        'Warga pindah, disepakati rapat',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('legacy_adjust_confirm_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        repo.bills.firstWhere((b) => b.id == bill.id).status,
        BillStatus.exempt,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Salin Rekap WA tanpa nominal Rupiah', (tester) async {
      final repo = _pengurusRepo();
      final recap = buildWhatsAppArrearsRecap(
        repo,
        title: 'Rekap',
        allPaidLine: 'Semua lunas',
      );
      expect(recap, contains('C-09'));
      expect(recap.contains('Rp'), isFalse);
    });
  });
}
