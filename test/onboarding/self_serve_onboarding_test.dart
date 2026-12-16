import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

KomplekRepository _newComplex() => KomplekRepository.createNewComplex(
  complexName: 'Griya Asri',
  founderName: 'Ibu Ratna',
  founderBlock: 'b',
  founderNumber: '7',
  clock: () => WibDateTime.wib(2027, 1, 15, 9),
);

void main() {
  group('Langkah 1: buat komplek', () {
    test('hanya nama dan iuran; pendiri jadi ketua dengan rumahnya', () {
      final repo = _newComplex();
      expect(repo.config.complexName, 'Griya Asri');
      expect(repo.currentUser.committeePositions, <CommitteePosition>[
        CommitteePosition.ketua,
      ]);
      expect(repo.houses.single.displayLabel, 'B-07');
      expect(repo.currentUser.houseIds, <String>[repo.houses.single.id]);
      expect(repo.guards, isEmpty);
      expect(repo.joinCode, hasLength(6));
      // Keputusan Bams 10 Des 2026: iuran mulai bulan berjalan, warga
      // langsung membayar bulan ini.
      final months = repo.bills.map((b) => b.month).toSet();
      expect(months.contains(const BillingMonth(2027, 1)), isTrue);
      expect(months.contains(const BillingMonth(2026, 12)), isFalse);
      // Tanpa rekening di formulir, belum ada yang wajib tercentang.
      expect(repo.readiness.isDone(ReadinessItem.rekening), isFalse);
      expect(repo.readiness.requiredDoneCount, 0);
      expect(repo.readiness.isDone(ReadinessItem.satpamTerdaftar), isFalse);
    });

    test('data contoh pilot tidak memunculkan kartu mulai pakai', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(repo.readiness.allRequiredDone, isTrue);
      expect(ReadinessItem.values.every(repo.readiness.isSettled), isTrue);
    });
  });

  group('Langkah 2: undang pengurus', () {
    test('link sekali pakai menjadikan penerima pengurus', () {
      final repo = _newComplex();
      final invite = repo
          .createCommitteeInvite(CommitteePosition.bendahara)
          .valueOrNull!;
      expect(invite.link, endsWith('/gabung/${invite.code}'));
      expect(repo.findInvite('Buka ${invite.link} ya')?.code, invite.code);

      final joined = repo.acceptCommitteeInvite(
        code: invite.code.toLowerCase(),
        fullName: 'Pak Joko Bendahara',
      );
      expect(joined.isSuccess, isTrue);
      expect(repo.currentUser.committeePositions, <CommitteePosition>[
        CommitteePosition.bendahara,
      ]);
      expect(repo.readiness.isDone(ReadinessItem.pengurusBergabung), isTrue);

      final again = repo.acceptCommitteeInvite(
        code: invite.code,
        fullName: 'Orang Lain',
      );
      expect(again.errorOrNull!.code, 'INVITE_USED');
    });

    test(
      'semua pengurus eksekutif bisa mengundang pengurus; pemeriksa kas ditolak',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final rina = repo.demoAccounts.firstWhere(
          (u) => u.committeePositions.contains(CommitteePosition.bendahara),
        );
        repo.switchDemoAccount(rina, mode: AppMode.pengurus);
        expect(
          repo.createCommitteeInvite(CommitteePosition.sekretaris).isSuccess,
          isTrue,
        );

        final auditor = repo.demoAccounts.firstWhere((u) => u.isAuditorOnly);
        repo.switchDemoAccount(auditor, mode: AppMode.pengurus);
        expect(
          repo
              .createCommitteeInvite(CommitteePosition.sekretaris)
              .errorOrNull!
              .code,
          'FORBIDDEN',
        );
      },
    );

    test('link pengurus kedaluwarsa setelah 10 menit', () {
      var now = WibDateTime.wib(2027, 1, 15, 9);
      final repo = KomplekRepository.createNewComplex(
        complexName: 'Griya Asri',
        founderName: 'Ibu Ratna',
        founderBlock: 'B',
        founderNumber: '7',
        clock: () => now,
      );
      final invite = repo
          .createCommitteeInvite(CommitteePosition.sekretaris)
          .valueOrNull!;
      now = now.add(const Duration(minutes: 11));
      expect(
        repo
            .acceptCommitteeInvite(code: invite.code, fullName: 'Pak Telat')
            .errorOrNull!
            .code,
        'INVITE_EXPIRED',
      );
    });
  });

  group('Langkah 3: HP pos dan satpam', () {
    test('satpam HP pos cukup nama; PIN 6 angka dibuat otomatis', () {
      final repo = _newComplex();
      expect(repo.isGuardPostDevice, isFalse);
      expect(repo.setGuardPostDevice(true).isSuccess, isTrue);
      final res = repo.addGuardQuick(fullName: 'Slamet Riyadi').valueOrNull!;
      expect(res.initialPin, matches(RegExp(r'^\d{6}$')));
      expect(KomplekOnboarding.weakPins.contains(res.initialPin), isFalse);
      expect(res.guard.phoneMode, GuardPhoneMode.postShared);
      expect(
        repo.pinAuthService
            .verifyPin(guardId: res.guard.id, enteredPin: res.initialPin!)
            .isSuccess,
        isTrue,
      );
      // PIN tidak pernah tertulis di audit log.
      expect(
        repo.auditLogs.any((a) => a.newValue.contains(res.initialPin!)),
        isFalse,
      );
      expect(repo.readiness.isDone(ReadinessItem.satpamTerdaftar), isTrue);
      expect(
        repo.addGuardQuick(fullName: 'slamet riyadi').errorOrNull!.code,
        'DUPLICATE_GUARD',
      );
    });

    test('satpam HP pribadi membuat PIN sendiri dan HP terikat', () {
      final repo = _newComplex();
      final res = repo
          .addGuardQuick(
            fullName: 'Darto Wibowo',
            phone: '081234567890',
            phoneMode: GuardPhoneMode.personal,
          )
          .valueOrNull!;
      expect(res.initialPin, isNull);
      final code = res.invite!.code;

      expect(
        repo.acceptGuardInvite(code: code, newPin: '123456').errorOrNull!.code,
        'WEAK_PIN',
      );
      final ok = repo.acceptGuardInvite(code: code, newPin: '482915');
      expect(ok.isSuccess, isTrue);
      expect(repo.boundGuard?.id, res.guard.id);
      expect(repo.currentGuard?.id, res.guard.id);
      expect(
        repo.pinAuthService
            .verifyPin(guardId: res.guard.id, enteredPin: '482915')
            .isSuccess,
        isTrue,
      );
    });

    test(
      'jadwal bergilir dibuat otomatis sehingga satpam bisa langsung masuk shift',
      () {
        final repo = _newComplex();
        final slamet = repo
            .addGuardQuick(fullName: 'Slamet Riyadi')
            .valueOrNull!;
        // 15 Jan 2027 09.00: shift pagi hari ini sudah ada.
        expect(repo.checkInAssignmentFor(slamet.guard.id), isNotNull);
        expect(repo.readiness.isDone(ReadinessItem.jadwalShift), isTrue);

        final darto = repo.addGuardQuick(fullName: 'Darto Wibowo').valueOrNull!;
        final future = repo.shiftAssignments.where(
          (a) => a.startWib.isAfter(repo.nowWib),
        );
        expect(future.any((a) => a.guardId == darto.guard.id), isTrue);
        expect(future.any((a) => a.guardId == slamet.guard.id), isTrue);
        // Shift yang sedang berjalan tidak dipindah ke satpam lain.
        expect(repo.checkInAssignmentFor(slamet.guard.id), isNotNull);

        final started = repo.startGuardShift(
          guardId: slamet.guard.id,
          enteredPin: slamet.initialPin!,
          selfieCaptured: true,
        );
        expect(started.isSuccess, isTrue, reason: started.errorOrNull?.message);
      },
    );

    test('patroli jalan sebelum titik patroli disimpan', () {
      final repo = _newComplex();
      expect(repo.checkpoints.single.name, 'Keliling komplek');
      expect(repo.readiness.isDone(ReadinessItem.titikPatroli), isFalse);
      final saved = repo.saveCheckpointHere(
        name: 'Gang Mawar',
        latitude: -6.2,
        longitude: 106.8,
      );
      expect(saved.isSuccess, isTrue);
      expect(repo.checkpoints.single.name, 'Gang Mawar');
      expect(repo.readiness.isDone(ReadinessItem.titikPatroli), isTrue);
    });

    test('warga biasa tidak bisa menambah satpam', () {
      final repo = KomplekRepository.createPilotDemo();
      expect(
        repo.addGuardQuick(fullName: 'Satpam Baru').errorOrNull!.code,
        'FORBIDDEN',
      );
    });
  });

  group('Langkah 4: warga daftar sendiri', () {
    test('rumah baru terbentuk otomatis saat disetujui', () {
      var now = WibDateTime.wib(2027, 1, 15, 9);
      final repo = KomplekRepository.createNewComplex(
        complexName: 'Griya Asri',
        founderName: 'Ibu Ratna',
        founderBlock: 'B',
        founderNumber: '7',
        clock: () => now,
      );
      expect(repo.findInvite(repo.joinLink)?.kind, InviteKind.warga);
      final req = repo
          .submitResidentRegistrationByAddress(
            fullName: 'Pak Hendro',
            phone: '081355667788',
            block: ' c ',
            number: '012',
            memberType: HouseMemberType.owner,
          )
          .valueOrNull!;
      expect(req.isNewHouse, isTrue);
      expect(req.houseLabel, 'C-12');
      expect(repo.houses, hasLength(1));

      now = WibDateTime.wib(2027, 2, 3, 9);
      expect(
        repo
            .reviewResidentRegistration(requestId: req.id, approve: true)
            .isSuccess,
        isTrue,
      );
      final house = repo.houses.firstWhere((h) => h.displayLabel == 'C-12');
      expect(house.uniqueCode, 2);
      expect(house.residentNames, contains('Pak Hendro'));
      final months = repo.bills
          .where((b) => b.houseId == house.id)
          .map((b) => b.month)
          .toSet();
      expect(months, isNotEmpty);
      expect(
        months.every((m) => m.compareTo(const BillingMonth(2027, 2)) >= 0),
        isTrue,
      );
      expect(repo.readiness.isDone(ReadinessItem.wargaPertama), isTrue);
    });

    test('rumah yang sudah ada dikenali walau diketik "a" dan "7"', () {
      final repo = KomplekRepository.createPilotDemo();
      final req = repo
          .submitResidentRegistrationByAddress(
            fullName: 'Ibu Sari',
            phone: '081355667788',
            block: 'a',
            number: '7',
            memberType: HouseMemberType.family,
          )
          .valueOrNull!;
      expect(req.isNewHouse, isFalse);
      expect(req.houseId, 'house_A07');
    });

    test('alamat tidak valid ditolak dengan pesan jelas', () {
      final repo = _newComplex();
      expect(
        repo
            .submitResidentRegistrationByAddress(
              fullName: 'Ibu Sari',
              phone: '081355667788',
              block: '',
              number: 'dua belas',
              memberType: HouseMemberType.owner,
            )
            .errorOrNull!
            .code,
        'INVALID_ADDRESS',
      );
    });
  });

  test('impor Excel opsional menambah rumah yang belum ada', () {
    final repo = _newComplex();
    final res = repo.importHousesFromCsvSetup(
      'Blok,Nomor,Gang\nB,7,Gang Mawar\nB,8,Gang Mawar\nC,1,Gang Kenanga',
    );
    expect(res.valueOrNull, 3);
    expect(repo.houses.map((h) => h.displayLabel).toSet(), <String>{
      'B-07',
      'B-08',
      'C-01',
    });
    expect(repo.readiness.isSettled(ReadinessItem.imporExcel), isTrue);
  });

  group('Opsional: buku tamu dan rekening', () {
    test('buku tamu mati di komplek baru dan bisa dinyalakan', () {
      final repo = _newComplex();
      expect(repo.config.featureFlags.bukuTamu, isFalse);
      expect(
        KomplekRepository.createPilotDemo().config.featureFlags.bukuTamu,
        isTrue,
      );
      repo.updateFeatureFlags(
        repo.config.featureFlags.copyWith(bukuTamu: true),
      );
      expect(repo.config.featureFlags.bukuTamu, isTrue);
      expect(
        repo.config.featureFlags.hasAnyCommunityModuleEnabled,
        isFalse,
        reason: 'buku tamu bukan modul komunitas',
      );
    });

    test('satu rekening cukup untuk menerima transfer iuran', () {
      final repo = _newComplex();
      expect(
        repo
            .addBankAccount(
              bankName: 'BCA',
              accountNumber: '12',
              holderName: 'Ibu Ratna',
            )
            .errorOrNull!
            .code,
        'INVALID_ACCOUNT',
      );
      final acc = repo
          .addBankAccount(
            bankName: 'BCA',
            accountNumber: '123-456-7890',
            holderName: 'Ibu Ratna',
          )
          .valueOrNull!;
      expect(acc.accountNumberMasked, '1234567890');
      expect(
        repo
            .addBankAccount(
              bankName: 'bca',
              accountNumber: '1234567890',
              holderName: 'Ibu Ratna',
            )
            .errorOrNull!
            .code,
        'DUPLICATE_ACCOUNT',
      );
      expect(
        repo.bankAccounts.where((a) => !a.isCashRegister).single.id,
        acc.id,
      );
      expect(repo.readiness.isDone(ReadinessItem.rekening), isTrue);
    });
  });

  test('kode dari link WhatsApp dikenali', () {
    expect(
      OnboardingLinks.extractCode('Buka https://x.dev/gabung/ab12cd34 ya'),
      'AB12CD34',
    );
    expect(OnboardingLinks.extractCode(' k7mp-4qra '), 'K7MP4QRA');
    expect(OnboardingLinks.extractCode('halo'), isNull);
  });

  testWidgets(
    'pengurus membuat komplek 4 langkah, lalu persiapan pengurus, shift, satpam',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final nav = AppNavigationController(initialRoute: AppRoute.login);
      await tester.pumpWidget(JagaKomplekApp(navController: nav));
      await tester.pumpAndSettle();

      // Landing hanya punya masuk Google dan masuk satpam.
      expect(
        find.byKey(const ValueKey<String>('login_register_link')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('login_create_complex_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('login_satpam_link')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('login_google_btn')));
      await tester.pumpAndSettle();
      expect(nav.currentRoute, AppRoute.startChoice);
      await tester.tap(find.byKey(const ValueKey<String>('start_create_btn')));
      await tester.pumpAndSettle();

      Future<void> next() async {
        final btn = find.byKey(const ValueKey<String>('create_next_btn'));
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
      }

      // 1. Data komplek: tidak bisa lanjut sebelum diisi.
      await next();
      expect(
        find.byKey(const ValueKey<String>('create_step_title_0')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_name_field')),
        'Perumahan Griya Asri',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_founder_field')),
        'Ibu Ratna',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_phone_field')),
        '081234567890',
      );
      await next();
      // 2. Rumah Anda.
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_block_field')),
        'B',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_number_field')),
        '7',
      );
      await next();
      // 3. Rekening.
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_bank_name_field')),
        'BCA',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_bank_number_field')),
        '1234567890',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('create_bank_holder_field')),
        'Ratna Dewi',
      );
      await next();
      // 4. Item iuran (IPL).
      expect(
        find.byKey(const ValueKey<String>('create_step_title_3')),
        findsOneWidget,
      );
      expect(find.text('Rp200.000'), findsOneWidget);
      final submit = find.byKey(const ValueKey<String>('create_submit_btn'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      // Komplek siap, lalu langkah persiapan.
      expect(
        find.byKey(const ValueKey<String>('setup_ready_card')),
        findsOneWidget,
      );
      expect(find.textContaining('Perumahan Griya Asri'), findsWidgets);
      await tester.tap(
        find.byKey(const ValueKey<String>('setup_continue_btn')),
      );
      await tester.pumpAndSettle();

      // Undang minimal 1 pengurus.
      final nextBtn = find.byKey(const ValueKey<String>('setup_next_btn'));
      await tester.ensureVisible(nextBtn);
      expect(tester.widget<AppPrimaryButton>(nextBtn).onPressed, isNull);
      final createInvite = find.byKey(
        const ValueKey<String>('invite_create_btn'),
      );
      await tester.ensureVisible(createInvite);
      await tester.tap(createInvite);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('invite_code_text')),
        findsOneWidget,
      );
      await tester.ensureVisible(nextBtn);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Jadwal shift: 2 shift, pagi 06.00 sampai 18.00.
      await tester.tap(
        find.byKey(const ValueKey<String>('setup_shift_count_2')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('sampai 18.00'), findsOneWidget);
      final saveShift = find.byKey(
        const ValueKey<String>('setup_shift_save_btn'),
      );
      await tester.ensureVisible(saveShift);
      await tester.tap(saveShift);
      await tester.pumpAndSettle();

      // Tambah satpam (khusus tambah satpam) -> QR HP Pos (terpisah) -> Terbitkan jadwal (terpisah).
      await tester.enterText(
        find.byKey(const ValueKey<String>('guard_quick_name_field')),
        'Slamet Riyadi',
      );
      final add = find.byKey(const ValueKey<String>('guard_quick_add_btn'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('guard_new_pin_text')),
        findsOneWidget,
      );
      final toPosQr = find.byKey(
        const ValueKey<String>('setup_satpam_next_btn'),
      );
      await tester.ensureVisible(toPosQr);
      await tester.tap(toPosQr);
      await tester.pumpAndSettle();

      final toPublish = find.byKey(
        const ValueKey<String>('setup_pos_next_btn'),
      );
      await tester.ensureVisible(toPublish);
      await tester.tap(toPublish);
      await tester.pumpAndSettle();

      final finish = find.byKey(const ValueKey<String>('setup_finish_btn'));
      await tester.ensureVisible(finish);
      await tester.tap(finish);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('setup_ready_card')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('readiness_card')),
        findsOneWidget,
      );
      final share = find.byKey(
        const ValueKey<String>('readiness_open_linkWarga'),
      );
      await Scrollable.ensureVisible(tester.element(share), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('residents_qr')),
        findsOneWidget,
      );
    },
  );

  testWidgets('pengurus kedua gabung lewat link undangan', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final invite = repo
        .createCommitteeInvite(CommitteePosition.koordinatorKeamanan)
        .valueOrNull!;
    final nav = AppNavigationController(initialRoute: AppRoute.joinInvite);
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('join_code_field')),
      'Halo, buka ${invite.link}',
    );
    await tester.tap(find.byKey(const ValueKey<String>('join_next_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Koordinator Keamanan'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey<String>('join_name_field')),
      'Pak Yusuf',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('join_phone_field')),
      '081234567890',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('join_block_field')),
      'C',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('join_number_field')),
      '12',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('join_accept_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('join_accept_btn')));
    await tester.pumpAndSettle();
    expect(nav.currentRoute, AppRoute.pengurusDashboard);
    expect(repo.currentUser.canManageGuards, isTrue);
  });

  testWidgets('komplek baru tidak crash di layar warga dan pengurus', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _newComplex();
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    await tester.pumpAndSettle();
    const wargaRoutes = <AppRoute>[
      AppRoute.wargaHome,
      AppRoute.wargaTagihan,
      AppRoute.wargaBayar,
      AppRoute.wargaRiwayatBayar,
      AppRoute.wargaKas,
      AppRoute.wargaLaporan,
      AppRoute.wargaStatusRumah,
      AppRoute.wargaLapor,
      AppRoute.wargaKeluhan,
      AppRoute.wargaInfo,
      AppRoute.wargaPengumuman,
      AppRoute.wargaRating,
      AppRoute.wargaKeaktifan,
      AppRoute.wargaProfil,
      AppRoute.wargaDaftar,
      AppRoute.wargaMenunggu,
      AppRoute.satpamMasukShift,
      AppRoute.login,
      AppRoute.createComplex,
      AppRoute.joinInvite,
    ];
    for (final route in wargaRoutes) {
      nav.go(route);
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(error, isNull, reason: '${route.path}: $error');
    }
    repo.switchDemoAccount(repo.currentUser, mode: AppMode.pengurus);
    nav.go(AppRoute.pengurusDashboard);
    await tester.pumpAndSettle();
    for (final section in const <String>[
      'Perlu tindakan',
      'Rumah & warga',
      'Iuran & mutasi',
      'Jadwal & patroli',
      'Keuangan & laporan',
      'Keluhan & pengumuman',
      'Pengurus & pengaturan',
      'Sistem & setup',
    ]) {
      nav.selectAdminSection(section);
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(error, isNull, reason: '$section: $error');
    }

    // Satpam pertama di komplek baru: masuk shift lalu buka semua layar satpam.
    final guard = repo.addGuardQuick(fullName: 'Slamet Riyadi').valueOrNull!;
    expect(
      repo
          .startGuardShift(
            guardId: guard.guard.id,
            enteredPin: guard.initialPin!,
            selfieCaptured: true,
          )
          .isSuccess,
      isTrue,
    );
    for (final route in const <AppRoute>[
      AppRoute.satpamHome,
      AppRoute.satpamRiwayatPatroli,
      AppRoute.satpamRumahTitipan,
      AppRoute.satpamTugasKeluhan,
      AppRoute.satpamJadwal,
      AppRoute.satpamAktivitas,
      AppRoute.satpamIzin,
      AppRoute.satpamPoin,
      AppRoute.satpamSlip,
      AppRoute.satpamKasbon,
      AppRoute.satpamAturan,
      AppRoute.satpamPos,
      AppRoute.satpamPatroli,
      AppRoute.wargaHome,
    ]) {
      nav.go(route);
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(error, isNull, reason: '${route.path}: $error');
    }
  });
}
