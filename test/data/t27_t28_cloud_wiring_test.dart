import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';

void main() {
  test(
    'SupabaseSnapshotHydrator hydrates vehicles, extraActivities, pointLedger, and complaintHistory',
    () {
      const profile = RemoteSessionProfile(
        hasActiveComplex: true,
        userId: 'u_warga_1',
        complexId: 'cx_1',
        complexName: 'Komplek Uji',
        joinCode: 'UJI123',
        fullName: 'Budi Warga',
        phone: '081234567890',
        houseIds: <String>['h_1'],
      );

      const snapshot = RemoteComplexSnapshot(
        complexId: 'cx_1',
        houses: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'h_1',
            'complex_id': 'cx_1',
            'block': 'A',
            'number': '1',
            'gang': 'Gang 1',
            'unique_code': 11,
            'status': 'occupied',
            'is_merged': false,
            'dues_exempt': false,
            'security_only': false,
            'credit_balance_idr': 0,
          },
        ],
        registrationRequests: <Map<String, dynamic>>[],
        bankAccounts: <Map<String, dynamic>>[],
        feeComponents: <Map<String, dynamic>>[],
        guards: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'g_1',
            'complex_id': 'cx_1',
            'user_id': 'u_guard_1',
            'guard_type': 'permanent',
            'phone_mode': 'post_shared',
            'is_active': true,
          },
        ],
        checkpoints: <Map<String, dynamic>>[],
        announcements: <Map<String, dynamic>>[],
        complaints: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'cmp_1',
            'complex_id': 'cx_1',
            'house_id': 'h_1',
            'reporter_user_id': 'u_warga_1',
            'category': 'lampu',
            'description': 'Lampu gang mati',
            'is_anonymous': false,
            'status': 'in_progress',
            'created_at': '2026-12-10T10:00:00Z',
          },
        ],
        configurations: <String, dynamic>{},
        users: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'u_warga_1',
            'full_name': 'Budi Warga',
            'phone': '081234567890',
            'primary_role': 'warga',
            'is_approved': true,
            'is_active': true,
          },
          <String, dynamic>{
            'id': 'u_guard_1',
            'full_name': 'Pak Slamet',
            'phone': '0813000011',
            'primary_role': 'satpam',
            'is_approved': true,
            'is_active': true,
          },
        ],
        vehicles: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'veh_1',
            'complex_id': 'cx_1',
            'house_id': 'h_1',
            'plate_normalized': 'B1234ABC',
            'vehicle_type': 'Motor',
            'color': 'Honda Beat Hitam',
          },
        ],
        extraActivities: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'act_1',
            'complex_id': 'cx_1',
            'guard_id': 'g_1',
            'activity_type': 'Bersihkan selokan',
            'notes': 'Depan blok A',
            'before_photo_url': 'cx_1/activity/before.jpg',
            'after_photo_url': 'cx_1/activity/after.jpg',
            'points_awarded': 5,
            'status': 'pending',
            'activity_date': '2026-12-14',
          },
        ],
        pointLedger: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'pt_1',
            'complex_id': 'cx_1',
            'guard_id': 'g_1',
            'period_month': '2026-12-01',
            'entry_type': 'extra_activity',
            'points_delta': 5,
            'deduction_idr': 0,
            'notes': 'Bersihkan selokan',
            'created_at': '2026-12-14T08:00:00Z',
          },
        ],
        complaintHistory: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'ch_1',
            'complaint_id': 'cmp_1',
            'new_status': 'in_progress',
            'note': 'Ditugaskan ke Pak Slamet',
            'changed_by': 'u_warga_1',
            'changed_at': '2026-12-10T11:00:00Z',
          },
        ],
      );

      final repo = SupabaseSnapshotHydrator.buildRepository(
        snapshot: snapshot,
        profile: profile,
      );

      expect(repo.vehicles, hasLength(1));
      expect(repo.vehicles.first.plateNormalized, 'B1234ABC');
      expect(repo.vehicles.first.label, 'Honda Beat Hitam');

      expect(repo.extraActivities, hasLength(1));
      expect(repo.extraActivities.first.activityType, 'Bersihkan selokan');
      expect(
        repo.extraActivities.first.beforePhotoPath,
        'cx_1/activity/before.jpg',
      );

      expect(repo.pointLedger, hasLength(1));
      expect(repo.pointLedger.first.pointsDelta, 5);
      expect(repo.pointLedger.first.entryType, PointEntryType.extraActivity);

      expect(repo.complaints, hasLength(1));
      expect(repo.complaints.first.history, hasLength(1));
      expect(repo.complaints.first.history.first.actorName, 'Budi Warga');
    },
  );

  test(
    'KomplekRepository calls cloud callbacks for addVehicle, removeVehicle, reopenComplaint, and decideExtraActivity with rollback on failure',
    () async {
      const profile = RemoteSessionProfile(
        hasActiveComplex: true,
        userId: 'u_ketua',
        complexId: 'cx_1',
        complexName: 'Komplek Uji',
        joinCode: 'UJI123',
        fullName: 'Ketua Uji',
        phone: '0811111111',
        primaryRole: 'ketua',
        committeeRoles: <String>['ketua'],
        houseIds: <String>['h_1'],
      );
      final cloudRepo = SupabaseSnapshotHydrator.buildRepository(
        snapshot: const RemoteComplexSnapshot(
          complexId: 'cx_1',
          houses: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'h_1',
              'complex_id': 'cx_1',
              'block': 'A',
              'number': '1',
              'gang': 'Gang 1',
              'unique_code': 11,
              'status': 'occupied',
              'is_merged': false,
              'dues_exempt': false,
              'security_only': false,
              'credit_balance_idr': 0,
            },
          ],
          registrationRequests: <Map<String, dynamic>>[],
          bankAccounts: <Map<String, dynamic>>[],
          feeComponents: <Map<String, dynamic>>[],
          guards: <Map<String, dynamic>>[],
          checkpoints: <Map<String, dynamic>>[],
          announcements: <Map<String, dynamic>>[],
          complaints: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'cmp_1',
              'complex_id': 'cx_1',
              'house_id': 'h_1',
              'reporter_user_id': 'u_ketua',
              'category': 'lampu',
              'description': 'Lampu mati',
              'is_anonymous': false,
              'status': 'resolved',
              'created_at': '2026-12-10T10:00:00Z',
            },
          ],
          configurations: <String, dynamic>{},
          users: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'u_ketua',
              'full_name': 'Ketua Uji',
              'phone': '0811111111',
              'primary_role': 'ketua',
              'is_approved': true,
              'is_active': true,
            },
          ],
          extraActivities: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'act_1',
              'complex_id': 'cx_1',
              'guard_id': 'g_1',
              'activity_type': 'Rapikan pos',
              'notes': 'Sore',
              'before_photo_url': 'b.jpg',
              'after_photo_url': 'a.jpg',
              'points_awarded': 5,
              'status': 'pending',
              'activity_date': '2026-12-14',
            },
          ],
        ),
        profile: profile,
      );

      var addVehicleCalls = 0;
      var removeVehicleCalls = 0;
      var reopenCalls = 0;
      var decideExtraCalls = 0;

      cloudRepo.attachCloudSync(
        onCloudAddVehicle: (houseId, plate, type, label) async {
          addVehicleCalls++;
          return const AppSuccess<String>('veh_server_1');
        },
        onCloudRemoveVehicle: (vehicleId) async {
          removeVehicleCalls++;
          return const AppSuccess<void>(null);
        },
        onCloudReopenComplaint: (complaintId, reason) async {
          reopenCalls++;
          return const AppSuccess<void>(null);
        },
        onCloudDecideExtraActivity: (activityId, approve, note) async {
          decideExtraCalls++;
          return const AppFailure<void>(
            AppException(code: 'ERR', message: 'Simulasi gagal'),
          );
        },
      );

      final addRes = cloudRepo.addVehicle(
        plate: 'B 4444 XYZ',
        vehicleType: 'Motor',
        label: 'Vario Putih',
      );
      expect(addRes.isSuccess, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(addVehicleCalls, 1);
      expect(cloudRepo.vehicles.first.id, 'veh_server_1');

      final rmRes = cloudRepo.removeVehicle('veh_server_1');
      expect(rmRes.isSuccess, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(removeVehicleCalls, 1);
      expect(cloudRepo.vehicles, isEmpty);

      cloudRepo.reopenComplaint('cmp_1', 'Masih mati');
      await Future<void>.delayed(Duration.zero);
      expect(reopenCalls, 1);
      expect(cloudRepo.complaints.first.status, ComplaintStatus.inProgress);

      final decRes = cloudRepo.decideExtraActivity(
        activityId: 'act_1',
        approve: true,
      );
      expect(decRes.isSuccess, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(decideExtraCalls, 1);
      // Rolled back on failure
      expect(cloudRepo.extraActivities.first.status, ApprovalStatus.pending);
      expect(cloudRepo.pointLedger, isEmpty);
    },
  );
}
