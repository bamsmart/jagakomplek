import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';

void main() {
  group('F-09 aturan PIN satpam (sama dengan app.is_weak_pin)', () {
    test('menolak pola mudah ditebak', () {
      for (final pin in <String>[
        '000000',
        '234567',
        '987654',
        '454545',
        '739739',
        '112233',
        '12345',
        '12a456',
      ]) {
        expect(KomplekOnboarding.isWeakPin(pin), isTrue, reason: pin);
      }
    });

    test('menolak 6 angka terakhir nomor HP satpam', () {
      expect(
        KomplekOnboarding.isWeakPin('556677', phone: '0812-3355-6677'),
        isTrue,
      );
      expect(
        KomplekOnboarding.validateCustomGuardPin(
          '556677',
          phone: '081233556677',
        ),
        isNotNull,
      );
    });

    test('menerima PIN biasa dan PIN acak tidak pernah lemah', () {
      expect(KomplekOnboarding.isWeakPin('739204'), isFalse);
      expect(KomplekOnboarding.validateCustomGuardPin('739204'), isNull);
      for (var i = 0; i < 200; i++) {
        expect(
          KomplekOnboarding.isWeakPin(KomplekOnboarding.generatePin()),
          isFalse,
        );
      }
    });

    test('dua satpam tidak boleh memakai PIN yang sama', () {
      final repo = KomplekRepository.createPilotDemo();
      final ketua = repo.demoAccounts.firstWhere((u) => u.canManageGuards);
      repo.switchDemoAccount(ketua);
      final guards = repo.guards.where((g) => g.isActive).toList();
      expect(guards.length, greaterThanOrEqualTo(2));
      final first = repo.regenerateGuardPin(guards[0].id, customPin: '739204');
      expect(first.isSuccess, isTrue, reason: first.errorOrNull?.message);
      final second = repo.regenerateGuardPin(guards[1].id, customPin: '739204');
      expect(second.errorOrNull?.code, 'PIN_IN_USE');
      // Mengatur ulang satpam yang sama ke PIN-nya sendiri boleh.
      expect(
        repo.regenerateGuardPin(guards[0].id, customPin: '739204').isSuccess,
        isTrue,
      );
    });
  });
}
