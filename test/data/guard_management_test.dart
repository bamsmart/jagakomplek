import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';

void main() {
  late KomplekRepository repository;

  setUp(() {
    repository = KomplekRepository.createPilotDemo();
    final chairman = repository.demoAccounts.firstWhere(
      (u) => u.committeePositions.contains(CommitteePosition.ketua),
    );
    repository.switchDemoAccount(chairman, mode: AppMode.pengurus);
  });

  group('Satpam Management - Edit, Delete, Deactivate', () {
    test('updateGuardProfile updates satpam profile successfully', () {
      final initialGuard = repository.guards.first;
      const newName = 'Pak Joko Baru';

      final res = repository.updateGuardProfile(
        guardId: initialGuard.id,
        fullName: newName,
        phone: '081234567890',
        phoneMode: GuardPhoneMode.personal,
        guardType: GuardType.permanent,
        baseSalaryIdr: 3000000,
        reserveShiftRateIdr: 100000,
      );

      expect(res.isSuccess, isTrue);
      final updated = repository.guards.firstWhere(
        (g) => g.id == initialGuard.id,
      );
      expect(updated.fullName, equals(newName));
      expect(updated.phone, equals('081234567890'));
      expect(updated.phoneMode, equals(GuardPhoneMode.personal));
      expect(updated.baseSalaryIdr, equals(3000000));
    });

    test('deactivateGuard sets satpam to inactive', () {
      final guard = repository.guards.first;
      expect(guard.isActive, isTrue);

      final res = repository.deactivateGuard(guard.id);

      expect(res.isSuccess, isTrue);
      final updated = repository.guards.firstWhere((g) => g.id == guard.id);
      expect(updated.isActive, isFalse);
      expect(updated.endDateWib, isNotNull);
    });

    test('reactivateGuard restores satpam to active', () {
      final guard = repository.guards.first;
      repository.deactivateGuard(guard.id);

      final res = repository.reactivateGuard(guard.id);

      expect(res.isSuccess, isTrue);
      final updated = repository.guards.firstWhere((g) => g.id == guard.id);
      expect(updated.isActive, isTrue);
      expect(updated.endDateWib, isNull);
    });

    test('deleteGuard fails if satpam has active schedule', () {
      final guard = repository.guards.first;
      // In demo mode, initial guards have scheduled shift assignments
      final hasSchedule = repository.hasActiveGuardSchedule(guard.id);
      expect(hasSchedule, isTrue);

      final res = repository.deleteGuard(guard.id);

      expect(res.isFailure, isTrue);
      expect(res.errorOrNull?.code, equals('ACTIVE_SCHEDULE'));
    });

    test('deleteGuard succeeds if satpam has no active schedule', () {
      // Add a fresh guard who has no schedule
      final addRes = repository.addGuardQuick(
        fullName: 'Satpam Tanpa Jadwal',
        phone: '089876543210',
        guardType: GuardType.reserve,
      );
      expect(addRes.isSuccess, isTrue);
      final newGuardId = addRes.valueOrNull!.guard.id;

      expect(repository.hasActiveGuardSchedule(newGuardId), isFalse);

      final delRes = repository.deleteGuard(newGuardId);

      expect(delRes.isSuccess, isTrue);
      expect(repository.guards.any((g) => g.id == newGuardId), isFalse);
    });
  });
}
