import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';

void main() {
  test(
    'K-06: triggerEmergency starts sending, moves to failed on error, and dedupes active alerts',
    () async {
      final repo = KomplekRepository.createPilotDemo(
        isDemoMode: false,
        clock: () => WibDateTime.wib(2026, 12, 14, 10),
      );
      var callCount = 0;
      repo.attachCloudSync(
        onCloudTriggerEmergency: (_) async {
          callCount++;
          return const AppFailure<String>(
            AppException(code: 'NETWORK_OFFLINE', message: 'Koneksi terputus.'),
          );
        },
      );

      final first = repo.triggerEmergency(type: EmergencyType.maling);
      expect(first.status, EmergencyStatus.sending);
      expect(first.respondingGuardName, isNull);

      // Second trigger while active is deduped.
      final second = repo.triggerEmergency(type: EmergencyType.medis);
      expect(second.id, first.id);

      await Future<void>.delayed(Duration.zero);
      expect(callCount, 1);
      expect(repo.activeEmergencyAlert?.status, EmergencyStatus.failed);
      expect(
        repo.activeEmergencyAlert?.status,
        isNot(EmergencyStatus.guardResponding),
      );
    },
  );

  test(
    'K-07: SupabaseSnapshotHydrator prefers server accountBalances over truncated transactions',
    () {
      const snapshot = RemoteComplexSnapshot(
        complexId: 'cx-1',
        houses: <Map<String, dynamic>>[],
        registrationRequests: <Map<String, dynamic>>[],
        bankAccounts: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'acc-1',
            'holder_user_id': 'u-1',
            'bank_name': 'BCA',
            'account_number_masked': '****1234',
            'holder_name': 'Bendahara',
            'holder_role_label': 'Bendahara',
          },
        ],
        feeComponents: <Map<String, dynamic>>[],
        guards: <Map<String, dynamic>>[],
        checkpoints: <Map<String, dynamic>>[],
        announcements: <Map<String, dynamic>>[],
        complaints: <Map<String, dynamic>>[],
        configurations: <String, dynamic>{},
        transactions: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'tx-1',
            'bank_account_id': 'acc-1',
            'tx_type': 'income',
            'category': 'Iuran',
            'amount_idr': 1000,
            'tx_date': '2026-12-14',
            'description': 'Baris terbaru saja',
            'input_by': 'u-1',
          },
        ],
        accountBalances: <Map<String, dynamic>>[
          <String, dynamic>{'bank_account_id': 'acc-1', 'balance_idr': 600000},
        ],
      );

      final repo = SupabaseSnapshotHydrator.buildRepository(
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'cx-1',
          userId: 'u-1',
          isApproved: true,
        ),
        snapshot: snapshot,
        clock: () => WibDateTime.wib(2026, 12, 14, 10),
      );

      expect(repo.bankAccounts.single.balanceIdr, 600000);
    },
  );
}
