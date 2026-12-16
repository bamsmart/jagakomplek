import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/services/local_snapshot_cache.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'T-05: LocalSnapshotCache binds cache to Firebase authUid and rejects other users',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const cache = LocalSnapshotCache();

      await cache.save(
        authUid: 'uid-user-a',
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'cx-a',
          userId: 'u-a',
          isApproved: true,
        ),
        snapshot: const RemoteComplexSnapshot(
          complexId: 'cx-a',
          houses: <Map<String, dynamic>>[],
          registrationRequests: <Map<String, dynamic>>[],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[],
          configurations: <String, dynamic>{},
        ),
      );

      final loadedForA = await cache.load(expectedAuthUid: 'uid-user-a');
      expect(loadedForA, isNotNull);
      expect(loadedForA!.snapshot.complexId, 'cx-a');

      final loadedForB = await cache.load(expectedAuthUid: 'uid-user-b');
      expect(loadedForB, isNull);
    },
  );

  test(
    'T-19: RupiahFormatter and RupiahInputFormatter handle decimals and reject negatives',
    () {
      expect(RupiahFormatter.tryParseDigits('150.000,00'), 150000);
      expect(RupiahFormatter.tryParseDigits('Rp 1.500.000,00'), 1500000);
      expect(RupiahFormatter.tryParseDigits('-50.000'), isNull);
      expect(RupiahFormatter.tryParseDigits('1,5 jt'), isNull);

      const formatter = RupiahInputFormatter();
      final pasted = formatter.formatEditUpdate(
        const TextEditingValue(),
        const TextEditingValue(text: 'Rp 150.000,00'),
      );
      expect(pasted.text, '150.000');

      final negative = formatter.formatEditUpdate(
        const TextEditingValue(text: '50.000'),
        const TextEditingValue(text: '-50.000'),
      );
      expect(negative.text, '50.000');
    },
  );
}
