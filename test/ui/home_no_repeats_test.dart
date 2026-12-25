import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/main.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Beranda says each thing once: a paid month, an announcement whose text
/// repeats its title, and "Seluruh warga" on a resident's own home.
void main() {
  late KomplekRepository repo;

  void actAs({required bool committee}) {
    repo.switchDemoAccount(
      repo.demoAccounts.firstWhere(
        (u) =>
            u.primaryRole != AppRole.satpam && u.hasCommitteeRole == committee,
      ),
      mode: committee ? AppMode.pengurus : AppMode.warga,
    );
  }

  setUp(() => repo = KomplekRepository.createPilotDemo());

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final nav = AppNavigationController();
    await tester.pumpWidget(
      JagaKomplekApp(repository: repo, navController: nav),
    );
    nav.go(AppRoute.wargaHome);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('iuran lunas: bulan dan status cukup sekali', (tester) async {
    actAs(committee: false);
    final house = repo.currentHouse;
    final open = repo.bills
        .where((b) => b.houseId == house.id && b.status == BillStatus.unpaid)
        .toList();
    final sent = repo.submitPayment(
      house: house,
      selectedMonths: open.map((b) => b.month).toList(),
      bankAccountId: 'acc_bca_rina',
      totalTransferIdr:
          open.fold<int>(0, (s, b) => s + b.remainingIdr) + house.uniqueCode,
      rawOcrText: null,
      proofImageBytes: null,
    );
    actAs(committee: true);
    expect(
      repo
          .verifyPayment(paymentId: sent.valueOrNull!.id, approve: true)
          .isSuccess,
      isTrue,
    );
    actAs(committee: false);

    await pumpHome(tester);

    expect(find.text('Lunas'), findsOneWidget);
    expect(find.text('Iuran bulan ini lunas'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('home_hero_amount')),
      findsNothing,
    );
  });

  testWidgets('pengumuman pendek tidak diulang di bawah judulnya', (
    tester,
  ) async {
    actAs(committee: true);
    expect(
      repo
          .publishAnnouncement(title: 'Ayo kerja bakti', body: 'Kerja bakti')
          .isSuccess,
      isTrue,
    );
    actAs(committee: false);

    await pumpHome(tester);

    expect(find.text('Ayo kerja bakti'), findsOneWidget);
    expect(find.text('Kerja bakti'), findsNothing);
    expect(find.text('Seluruh warga'), findsNothing);

    // Nothing is lost: the sheet still has the text and who it is for.
    await tester.ensureVisible(find.text('Ayo kerja bakti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ayo kerja bakti'));
    await tester.pumpAndSettle();
    expect(find.text('Kerja bakti'), findsOneWidget);
    expect(find.text('Seluruh warga'), findsOneWidget);
  });
}
