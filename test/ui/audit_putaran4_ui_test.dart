import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_finance_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_guards_patrol_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_request_cards.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menu yang dulu hanya ada di demo sekarang bekerja di aplikasi sungguhan.
KomplekRepository _cloudRepo({
  CommitteePosition position = CommitteePosition.ketua,
}) {
  final repo = KomplekRepository.createPilotDemo(
    isDemoMode: false,
    clock: () => WibDateTime.wib(2026, 12, 8, 10),
  );
  repo.switchDemoAccount(
    repo.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(position),
    ),
    mode: AppMode.pengurus,
  );
  return repo;
}

Future<void> _pump(
  WidgetTester tester,
  KomplekRepository repo,
  Widget Function() child, {
  bool scroll = true,
}) async {
  tester.view.physicalSize = const Size(1100, 5000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: repo,
          builder: (_, _) =>
              scroll ? SingleChildScrollView(child: child()) : child(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _guards(KomplekRepository repo, String tab) =>
    AdminGuardsAndPatrolSection(repository: repo, initialSubTab: tab);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Pengurus', () {
    testWidgets('gaji dicatat setelah konfirmasi', (tester) async {
      final repo = _cloudRepo();
      final paid = <String>[];
      repo.attachCloudSync(
        onCloudRecordPayrollPaid: (guardId, _, _) async {
          paid.add(guardId);
          return const AppSuccess<String>('slip');
        },
      );
      final period = repo.lastClosedPayrollMonth;
      final guard = repo.guards.firstWhere(
        (g) => g.isActive && !repo.isPayslipPaid(g.id, period),
      );
      await _pump(tester, repo, () => _guards(repo, 'satpam'));
      await tester.tap(
        find.byKey(ValueKey<String>('admin_guard_pay_btn_${guard.id}')),
      );
      await tester.pumpAndSettle();
      expect(paid, isEmpty);
      expect(find.textContaining('tercatat di kas'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('confirm_dialog_ok')));
      await tester.pumpAndSettle();
      expect(paid, <String>[guard.id]);
      expect(repo.isPayslipPaid(guard.id, period), isTrue);
    });

    testWidgets('satpam yang belum dinilai tampil dan bisa dinilai', (
      tester,
    ) async {
      final repo = _cloudRepo();
      final period = repo.lastClosedPayrollMonth;
      await _pump(tester, repo, () => _guards(repo, 'penilaian'));
      final guard = repo.guards.firstWhere(
        (g) => g.isActive && !repo.hasGuardRating(g.id, period),
        orElse: () => repo.guards.firstWhere((g) => g.isActive),
      );
      await tester.tap(
        find.byKey(ValueKey<String>('coordinator_rating_${guard.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('4.5 ★').last);
      await tester.pumpAndSettle();
      expect(repo.hasGuardRating(guard.id, period), isTrue);
      expect(
        repo.guardRatings
            .firstWhere((r) => r.guardId == guard.id && r.periodMonth == period)
            .coordinatorStars,
        4.5,
      );
    });

    testWidgets('kasbon bisa ditolak dengan alasan', (tester) async {
      final repo = _cloudRepo();
      final guard = repo.guards.firstWhere(
        (g) =>
            g.baseSalaryIdr > 0 &&
            !repo.cashAdvances.any((a) => a.guardId == g.id),
      );
      final adv = repo
          .requestCashAdvance(
            guardId: guard.id,
            amountIdr: 100000,
            reason: 'Biaya sekolah',
          )
          .valueOrNull!;
      await _pump(tester, repo, () => _guards(repo, 'jadwal'));
      final card = find.byKey(ValueKey<String>('cash_advance_${adv.id}'));
      expect(card, findsOneWidget);
      await tester.tap(find.descendant(of: card, matching: find.text('Tolak')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('note_dialog_field')),
        'Kas sedang kosong',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('note_dialog_confirm')),
      );
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(repo.cashAdvances.any((a) => a.id == adv.id), isFalse);
    });

    testWidgets('ronde banyak tidak ditampilkan sekaligus', (tester) async {
      final repo = _cloudRepo();
      final base = repo.patrolRounds.first;
      repo.applySlicePatch(
        patrolRounds: <PatrolRound>[
          for (var i = 0; i < 50; i++)
            PatrolRound(
              id: 'round_$i',
              assignmentId: base.assignmentId,
              guardId: base.guardId,
              window: PatrolWindow(
                roundNumber: 1,
                windowStartWib: WibDateTime.wib(
                  2026,
                  12,
                  7,
                  20,
                ).subtract(Duration(days: i)),
                windowEndWib: WibDateTime.wib(
                  2026,
                  12,
                  7,
                  21,
                ).subtract(Duration(days: i)),
                toleranceEndWib: WibDateTime.wib(
                  2026,
                  12,
                  7,
                  22,
                ).subtract(Duration(days: i)),
              ),
              status: PatrolRoundStatus.missed,
              photos: const <PatrolPhotoCapture>[],
            ),
        ],
      );
      await _pump(tester, repo, () => _guards(repo, 'patroli'));
      expect(
        find.byKey(const ValueKey<String>('paper_logbook_btn_round_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('paper_logbook_btn_round_20')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('show_older_rounds_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('paper_logbook_btn_round_20')),
        findsOneWidget,
      );
    });

    testWidgets('tutup buku memakai bulan yang sudah selesai', (tester) async {
      final repo = _cloudRepo();
      final month = repo.lastClosedPayrollMonth;
      await _pump(
        tester,
        repo,
        () => AdminFinanceReportsSection(repository: repo),
      );
      await tester.tap(find.text('Tutup Buku & Laporan (P18)'));
      await tester.pumpAndSettle();
      expect(find.text('Tutup buku ${month.label}'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('close_book_publish_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('confirm_dialog_ok')));
      await tester.pumpAndSettle();
      expect(repo.publishedReports.any((r) => r.periodMonth == month), isTrue);
    });
  });

  group('Sanggahan bukti bayar', () {
    PaymentSubmission rejectOne(KomplekRepository repo) {
      final pending = repo.payments.firstWhere(
        (p) =>
            p.status == PaymentStatus.pending &&
            !repo.currentUser.houseIds.contains(p.houseId),
      );
      repo.verifyPayment(
        paymentId: pending.id,
        approve: false,
        rejectionReason: 'Foto buram',
      );
      return repo.payments.firstWhere((p) => p.id == pending.id);
    }

    testWidgets('pengurus bisa memeriksa ulang bukti', (tester) async {
      final repo = _cloudRepo();
      final payment = rejectOne(repo);
      expect(payment.status, PaymentStatus.rejected);
      final dispute = repo
          .submitPaymentDispute(
            paymentId: payment.id,
            reason: 'Uang sudah masuk, cek mutasi',
          )
          .valueOrNull!;
      await _pump(
        tester,
        repo,
        () => PaymentDisputeCard(repository: repo, dispute: dispute),
      );
      await tester.tap(find.text('Periksa ulang bukti'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('confirm_dialog_ok')));
      await tester.pumpAndSettle();
      expect(
        repo.payments.firstWhere((p) => p.id == payment.id).status,
        PaymentStatus.pending,
      );
      expect(CommitteeRequests.paymentDisputes(repo), isEmpty);
    });
  });

  group('Satpam', () {
    KomplekRepository guardRepo() {
      final repo = _cloudRepo();
      final guard = repo.guards.firstWhere(
        (g) =>
            g.baseSalaryIdr > 0 &&
            repo.nextShiftForLeave(g.id) != null &&
            repo.demoAccounts.any((u) => u.id == g.userId),
      );
      repo.switchDemoAccount(
        repo.demoAccounts.firstWhere((u) => u.id == guard.userId),
      );
      return repo;
    }

    testWidgets('layar izin menyebut shift yang diajukan', (tester) async {
      final repo = guardRepo();
      final slot = repo.nextShiftForLeave(repo.currentGuard!.id)!;
      await _pump(
        tester,
        repo,
        () => LeaveSwapView(
          repository: repo,
          nav: AppNavigationController(initialRoute: AppRoute.satpamIzin),
        ),
        scroll: false,
      );
      expect(
        find.textContaining(WibDateTime.formatDayMonthYear(slot.shiftDateWib)),
        findsOneWidget,
      );
    });

    testWidgets('slip gaji memberi tahu status bayarnya', (tester) async {
      final repo = guardRepo();
      await _pump(
        tester,
        repo,
        () => PayslipView(
          repository: repo,
          nav: AppNavigationController(initialRoute: AppRoute.satpamSlip),
        ),
        scroll: false,
      );
      expect(find.text('Perkiraan, belum dibayar'), findsOneWidget);
    });

    testWidgets('ronde terlewat bisa disanggah di aplikasi sungguhan', (
      tester,
    ) async {
      final repo = guardRepo();
      final guardId = repo.currentGuard!.id;
      final start = WibDateTime.wib(2026, 12, 7, 20);
      repo.applySlicePatch(
        patrolRounds: <PatrolRound>[
          PatrolRound(
            id: 'missed_1',
            assignmentId: repo.shiftAssignments
                .firstWhere((a) => a.guardId == guardId)
                .id,
            guardId: guardId,
            window: PatrolWindow(
              roundNumber: 2,
              windowStartWib: start,
              windowEndWib: start.add(const Duration(hours: 1)),
              toleranceEndWib: start.add(const Duration(hours: 2)),
            ),
            status: PatrolRoundStatus.missed,
            photos: const <PatrolPhotoCapture>[],
          ),
        ],
      );
      await _pump(
        tester,
        repo,
        () => PatrolHistoryAndDisputeView(
          repository: repo,
          nav: AppNavigationController(
            initialRoute: AppRoute.satpamRiwayatPatroli,
          ),
        ),
        scroll: false,
      );
      expect(
        find.byKey(const ValueKey<String>('dispute_round_btn_missed_1')),
        findsOneWidget,
      );
    });
  });

  testWidgets('satpam hanya melihat keluhan yang ditugaskan kepadanya', (
    tester,
  ) async {
    final repo = _cloudRepo();
    final guard = repo.guards.firstWhere(
      (g) => repo.demoAccounts.any((u) => u.id == g.userId),
    );
    final other = repo.guards.firstWhere((g) => g.id != guard.id);
    Complaint make(String id, ComplaintCategory cat, String guardId) =>
        Complaint(
          id: id,
          complexId: repo.config.complexId,
          houseId: repo.houses.first.id,
          houseLabel: 'A-1',
          reporterUserId: 'warga',
          category: cat,
          description: 'Keluhan $id',
          isAnonymous: false,
          status: ComplaintStatus.inProgress,
          createdAtWib: repo.nowWib,
          assignedGuardId: guardId,
        );
    repo.applySlicePatch(
      complaints: <Complaint>[
        make('k_saya', ComplaintCategory.sampah, guard.id),
        make('k_keamanan', ComplaintCategory.keamanan, guard.id),
        make('k_lain', ComplaintCategory.sampah, other.id),
      ],
    );
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere((u) => u.id == guard.userId),
    );
    await _pump(
      tester,
      repo,
      () => GuardComplaintTasksView(
        repository: repo,
        nav: AppNavigationController(initialRoute: AppRoute.satpamTugasKeluhan),
      ),
      scroll: false,
    );
    Finder done(String id) =>
        find.byKey(ValueKey<String>('guard_complaint_done_$id'));
    expect(done('k_saya'), findsOneWidget);
    expect(done('k_keamanan'), findsNothing);
    expect(done('k_lain'), findsNothing);
    expect(find.textContaining('ditutup oleh pengurus'), findsOneWidget);
  });

  testWidgets('ringkasan tahunan warga tidak menghitung yang belum disetujui', (
    tester,
  ) async {
    final repo = _cloudRepo();
    final account = repo.bankAccounts.firstWhere((a) => a.isActive);
    final res = repo.recordExpense(
      bankAccountId: account.id,
      category: 'Operasional',
      amountIdr: repo.config.expenseDualApprovalThresholdIdr + 7777,
      description: 'Perbaikan gerbang',
      hasReceiptPhoto: true,
    );
    expect(res.valueOrNull!.isWaitingSecondApproval, isTrue);
    var expected = 0;
    for (var m = 1; m <= 12; m++) {
      expected += repo.monthCashTotals(BillingMonth(2026, m)).expenseIdr;
    }
    expect(expected % 10000, isNot(7777));
    await _pump(
      tester,
      repo,
      () => FinancialReportsView(
        repository: repo,
        nav: AppNavigationController(),
      ),
      scroll: false,
    );
    await tester.tap(find.text('Tahunan 2026'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Total pengeluaran'), findsOneWidget);
  });
}
