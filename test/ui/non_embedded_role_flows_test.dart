import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_governance_setup_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

class _MetricsRpcTransport implements SupabaseRpcTransport {
  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    if (functionName == 'get_system_capacity_metrics') {
      return <String, dynamic>{
        'db_size_bytes':
            430 * 1024 * 1024, // 86% of 500 MB -> triggers >80% alert
        'db_free_limit_bytes': 500 * 1024 * 1024,
        'complex_count': 4,
        'active_users_count': 312,
        'pending_notifications': 2,
        'patrol_photos_unarchived': 1850,
      };
    }
    return const <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

Uint8List _uniqueJpegLikeBytes(int salt) => Uint8List.fromList(
  List<int>.generate(
    512,
    (index) =>
        ((index * (17 + salt * 13)) +
            ((index * index) * (salt + 3)) +
            (salt * 97)) &
        0xff,
  ),
);

void main() {
  group('F10.2 / P2.6: Alur lengkap semua peran tanpa data embedded', () {
    test(
      'Mulai Pakai -> Warga daftar & bayar -> Bendahara verifikasi -> Satpam masuk shift & patroli -> Slip gaji',
      () {
        var now = WibDateTime.wib(2027, 2, 10, 5, 45);
        // 1. Ketua mendirikan komplek baru dari nol (isDemoMode: false, nol data Komplek Melati Asri).
        final repo = KomplekRepository.createNewComplex(
          complexName: 'Taman Cendana',
          founderName: 'Pak Arman',
          founderPhone: '081233334444',
          founderBlock: 'A',
          founderNumber: '1',
          securityFeeIdr: 120000,
          cleaningFeeIdr: 80000,
          isDemoMode: false,
          clock: () => now,
        );

        expect(repo.isDemoMode, isFalse);
        expect(repo.houses.length, 1);
        expect(repo.guards, isEmpty);

        // Ketua menambahkan rekening BCA komplek & 2 titik gang patroli.
        final ketuaAccount = repo.currentUser;
        final bankRes = repo.addBankAccount(
          bankName: 'BCA',
          accountNumber: '8820192831',
          holderName: 'Bendahara Taman Cendana',
        );
        expect(bankRes.isSuccess, isTrue);

        expect(
          repo
              .saveCheckpointHere(
                name: 'Gang Cendana 1',
                latitude: -6.2100,
                longitude: 106.8200,
              )
              .isSuccess,
          isTrue,
        );
        expect(
          repo
              .saveCheckpointHere(
                name: 'Gang Cendana 2',
                latitude: -6.2105,
                longitude: 106.8205,
              )
              .isSuccess,
          isTrue,
        );
        expect(repo.checkpoints.length, 2);

        // Ketua mendaftarkan HP pos, menambahkan satpam tetap, dan menerbitkan jadwal bulanan.
        expect(repo.setGuardPostDevice(true).isSuccess, isTrue);
        final hendro = repo
            .addGuardProfile(
              fullName: 'Pak Hendro',
              phone: '081290001111',
              guardType: GuardType.permanent,
              baseSalaryIdr: 2400000,
              reserveShiftRateIdr: 100000,
            )
            .valueOrNull!;
        repo.addGuardProfile(
          fullName: 'Pak Wahyu',
          phone: '081290001112',
          guardType: GuardType.permanent,
          baseSalaryIdr: 2400000,
          reserveShiftRateIdr: 100000,
        );
        repo.addGuardProfile(
          fullName: 'Pak Rudi',
          phone: '081290001113',
          guardType: GuardType.permanent,
          baseSalaryIdr: 2400000,
          reserveShiftRateIdr: 100000,
        );
        repo.addGuardProfile(
          fullName: 'Pak Dedi Cadangan',
          phone: '081290001114',
          guardType: GuardType.reserve,
          baseSalaryIdr: 0,
          reserveShiftRateIdr: 100000,
        );
        final guardPin = repo.regenerateGuardPin(hendro.id).valueOrNull!;
        expect(
          repo
              .generateAndPublishMonthlySchedule(
                month: const BillingMonth(2027, 3),
              )
              .isSuccess,
          isTrue,
        );

        // Ketua mengundang Bendahara lewat link sekali pakai.
        final bendaharaInvite = repo
            .createCommitteeInvite(CommitteePosition.bendahara)
            .valueOrNull!;

        // 2. Warga baru mendaftarkan rumah C-03 (belum ada di daftar rumah).
        final regRes = repo.submitResidentRegistrationByAddress(
          fullName: 'Keluarga Dimas',
          phone: '081255556666',
          block: 'C',
          number: '3',
          memberType: HouseMemberType.owner,
        );
        expect(regRes.isSuccess, isTrue);

        // Ketua menyetujui pendaftaran warga C-03 -> rumah C-03 & tagihan bulan depan otomatis dibuat.
        final approveRes = repo.reviewResidentRegistration(
          requestId: regRes.valueOrNull!.id,
          approve: true,
        );
        expect(approveRes.isSuccess, isTrue);
        final houseC03 = repo.houses.firstWhere(
          (h) => h.displayLabel == 'C-03',
        );

        const firstBillingMonth = BillingMonth(2027, 3);
        final c03Bills = repo.bills
            .where(
              (b) => b.houseId == houseC03.id && b.month == firstBillingMonth,
            )
            .toList();
        expect(c03Bills, isNotEmpty);
        final dueAmount = c03Bills.fold<int>(0, (s, b) => s + b.amountIdr);
        expect(dueAmount, 200000);

        // Warga mengirim bukti transfer iuran + kode unik rumah.
        final bcaAccount = repo.bankAccounts.firstWhere(
          (a) => !a.isCashRegister,
        );
        final payRes = repo.submitPayment(
          house: houseC03,
          selectedMonths: const <BillingMonth>[firstBillingMonth],
          bankAccountId: bcaAccount.id,
          totalTransferIdr: dueAmount + houseC03.uniqueCode,
          rawOcrText:
              'BCA Berhasil Rp ${dueAmount + houseC03.uniqueCode} Ref 9918273',
          proofImageBytes: _uniqueJpegLikeBytes(10),
        );
        expect(payRes.isSuccess, isTrue);

        // 3. Bendahara menerima undangan & memverifikasi pembayaran warga (bukan persetujuan diri sendiri).
        final joinBendahara = repo.acceptCommitteeInvite(
          code: bendaharaInvite.code,
          fullName: 'Ibu Nita Bendahara',
          phone: '081266667777',
        );
        expect(joinBendahara.isSuccess, isTrue);

        final verifyRes = repo.verifyPayment(
          paymentId: payRes.valueOrNull!.id,
          approve: true,
        );
        expect(verifyRes.isSuccess, isTrue);
        expect(verifyRes.valueOrNull!.status, PaymentStatus.approved);
        expect(verifyRes.valueOrNull!.receiptNumber, isNotNull);
        expect(
          repo.bills
              .where(
                (b) => b.houseId == houseC03.id && b.month == firstBillingMonth,
              )
              .every((b) => b.status == BillStatus.paid),
          isTrue,
        );

        // 4. Satpam masuk shift dengan PIN + selfie pada jadwal shift pertamanya di Maret 2027.
        final hendroAssignments =
            repo.shiftAssignments
                .where((a) => a.guardId == hendro.id && !a.isWeeklyOffSlot)
                .toList()
              ..sort((a, b) => a.startWib.compareTo(b.startWib));
        expect(hendroAssignments, isNotEmpty);
        final targetShift = hendroAssignments.first;
        now = targetShift.startWib.add(const Duration(minutes: 5));

        final checkInRes = repo.startGuardShift(
          guardId: hendro.id,
          enteredPin: guardPin,
          selfieCaptured: true,
          selfieBytes: _uniqueJpegLikeBytes(20),
        );
        expect(checkInRes.isSuccess, isTrue);

        // Ronde pertama dibuka otomatis saat masuk jendela patroli; foto 3x tiap titik gang.
        final activeRound = repo.activeRoundFor(hendro.id);
        expect(activeRound, isNotNull);

        var photoSeed = 100;
        for (final cp in repo.checkpoints) {
          for (var i = 0; i < repo.config.patrolMinPhotosPerCheckpoint; i++) {
            now = now.add(const Duration(seconds: 7));
            final capRes = repo.capturePatrolPhoto(
              roundId: activeRound!.id,
              checkpoint: cp,
              guardId: hendro.id,
              imageBytes: _uniqueJpegLikeBytes(photoSeed++),
              latitude: cp.latitude,
              longitude: cp.longitude,
              gpsAccuracyMeters: 7.5,
              capturedAtWib: now,
            );
            expect(capRes.isSuccess, isTrue);
          }
        }

        // Ronde patroli menjadi valid dan dihitung ke kehadiran & slip gaji Pak Hendro.
        final completedRound = repo.patrolRounds.firstWhere(
          (r) => r.id == activeRound!.id,
        );
        expect(completedRound.status, PatrolRoundStatus.valid);

        final shiftMonth = BillingMonth.fromWib(targetShift.shiftDateWib);
        final recap = repo.attendanceRecapFor(hendro.id, shiftMonth);
        expect(recap.attendedShifts, greaterThanOrEqualTo(1.0));
        expect(recap.validPatrolRounds, 1);

        final payslip = repo.payslipFor(hendro.id, shiftMonth);
        expect(payslip.guardId, hendro.id);
        expect(payslip.attendedShifts, greaterThanOrEqualTo(1.0));
        expect(payslip.netPayIdr, greaterThan(0));

        // Kembalikan ke akun ketua dan pastikan log audit lengkap.
        repo.switchDemoAccount(ketuaAccount, mode: AppMode.pengurus);
        expect(repo.auditLogs, isNotEmpty);
      },
    );
  });

  group('F3.7 & F5.7 UI: Tombol Bukan saya & Proyeksi Kapasitas P29', () {
    testWidgets(
      'Satpam dapat menekan Bukan saya (Kunci PIN) pada layar Jadwal Shift dan mengunci PIN',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo(
          isDemoMode: false,
          clock: () => WibDateTime.wib(2026, 12, 7, 15, 38),
        );
        final darto = repo.guards.firstWhere((g) => g.id == 'guard_darto');
        final dartoUser = repo.demoAccounts.firstWhere(
          (u) => u.id == darto.userId,
        );
        repo.switchDemoAccount(dartoUser);

        final nav = AppNavigationController(
          initialRoute: AppRoute.satpamJadwal,
        );
        await tester.pumpWidget(
          JagaKomplekApp(repository: repo, navController: nav),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('satpam_not_me_card')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('satpam_not_me_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bukan Anda yang masuk shift?'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('confirm_not_me_btn')),
        );
        await tester.pumpAndSettle();

        expect(repo.pinAuthService.recordFor(darto.id)!.isLocked, isTrue);
        expect(repo.activeAttendanceFor(darto.id), isNull);
        expect(nav.currentRoute, AppRoute.satpamMasukShift);
      },
    );

    testWidgets(
      'P29 menampilkan metrik kapasitas live (>80% peringatan) & proyeksi retensi foto 30 hari (F5.7)',
      (tester) async {
        final repo = KomplekRepository.createPilotDemo(isDemoMode: false);
        final session = AppSession(
          repo,
          rpcGatewayOverride: SupabaseRpcGateway(_MetricsRpcTransport()),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AppSessionScope(
              session: session,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: AdminSystemAndSetupSection(repository: repo),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('p29_system_capacity_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('f57_photo_capacity_projection')),
          findsOneWidget,
        );
        expect(find.textContaining('86.0%'), findsOneWidget);
        expect(find.textContaining('melebihi 80%'), findsOneWidget);
        expect(find.textContaining('1850 foto aktif'), findsOneWidget);
        expect(find.textContaining('70 KB/foto'), findsOneWidget);
        expect(find.textContaining('4 komplek'), findsOneWidget);

        session.dispose();
      },
    );
  });
}
