import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

/// Tahap 6.1: the whole start-up story on one phone in demo mode, from an
/// empty complex to a ready complex with a resident on the home screen.
void main() {
  test('komplek baru sampai siap: semua item wajib tercentang', () {
    var now = WibDateTime.wib(2026, 12, 10, 9);
    final repo = KomplekRepository.createNewComplex(
      complexName: 'Griya Asri',
      founderName: 'Ibu Ratna',
      founderPhone: '081211112222',
      founderBlock: 'B',
      founderNumber: '7',
      clock: () => now,
    );
    final ketua = repo.currentUser;
    expect(ketua.committeePositions, contains(CommitteePosition.ketua));
    expect(repo.readiness.allRequiredDone, isFalse);

    // Keuangan: rekening dan saldo awal.
    final acc = repo
        .addBankAccount(
          bankName: 'BCA',
          accountNumber: '1234567890',
          holderName: 'Ibu Ratna',
        )
        .valueOrNull!;
    expect(
      repo
          .setOpeningBalanceLocally(bankAccountId: acc.id, amountIdr: 2500000)
          .isSuccess,
      isTrue,
    );

    // Satpam: HP pos, satpam, titik patroli; jadwal bergilir ikut terbit.
    expect(repo.setGuardPostDevice(true).isSuccess, isTrue);
    final slamet = repo.addGuardQuick(fullName: 'Slamet Riyadi').valueOrNull!;
    expect(
      repo
          .saveCheckpointHere(
            name: 'Gang Mawar',
            latitude: -6.2,
            longitude: 106.8,
          )
          .isSuccess,
      isTrue,
    );
    expect(repo.readiness.isDone(ReadinessItem.jadwalShift), isTrue);
    final started = repo.startGuardShift(
      guardId: slamet.guard.id,
      enteredPin: slamet.initialPin!,
      selfieCaptured: true,
    );
    expect(started.isSuccess, isTrue, reason: started.errorOrNull?.message);
    expect(repo.readiness.isDone(ReadinessItem.masukShiftPertama), isTrue);

    // Warga: link dibagikan, satu warga daftar dan disetujui.
    repo.markResidentLinkSharedLocally();
    final reg = repo
        .submitResidentRegistrationByAddress(
          fullName: 'Pak Hendro',
          phone: '081234567890',
          block: 'C',
          number: '12',
          memberType: HouseMemberType.owner,
        )
        .valueOrNull!;
    repo.switchDemoAccount(ketua, mode: AppMode.pengurus);
    expect(
      repo
          .reviewResidentRegistration(requestId: reg.id, approve: true)
          .isSuccess,
      isTrue,
    );
    final house = repo.houses.firstWhere((h) => h.displayLabel == 'C-12');
    expect(
      repo.bills.any(
        (b) =>
            b.houseId == house.id &&
            b.month.year == 2026 &&
            b.month.month == 12,
      ),
      isTrue,
      reason: 'tagihan bulan berjalan langsung terbit',
    );

    // Tim: bendahara bergabung lewat link (terakhir, karena akun berpindah).
    final invite = repo
        .createCommitteeInvite(CommitteePosition.bendahara)
        .valueOrNull!;
    now = now.add(const Duration(minutes: 5));
    expect(
      repo
          .acceptCommitteeInvite(code: invite.code, fullName: 'Bu Sari')
          .isSuccess,
      isTrue,
    );
    repo.switchDemoAccount(ketua, mode: AppMode.pengurus);

    final readiness = repo.readiness;
    expect(
      ReadinessItem.required.where((i) => !readiness.isDone(i)).toList(),
      isEmpty,
    );
    expect(readiness.allRequiredDone, isTrue);

    // Opsional bisa dilewati; kode komplek bisa diganti ketua.
    for (final item in ReadinessItem.values.where((i) => i.isOptional)) {
      if (!readiness.isSettled(item)) {
        expect(repo.dismissReadinessItemLocally(item).isSuccess, isTrue);
      }
    }
    expect(ReadinessItem.values.every(repo.readiness.isSettled), isTrue);
    final oldCode = repo.joinCode;
    expect(repo.rotateJoinCodeLocally().valueOrNull, isNot(oldCode));
    expect(repo.findInvite(oldCode), isNull);
  });
}
