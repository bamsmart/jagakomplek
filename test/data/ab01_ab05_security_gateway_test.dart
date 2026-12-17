import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';

class _Fake implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> answers =
      <String, Map<String, dynamic>>{};
  final Map<String, List<Map<String, dynamic>>> listAnswers =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    final answer = answers[functionName];
    if (answer == null) throw StateError('Unhandled RPC: $functionName');
    return answer;
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    final answer = listAnswers[functionName];
    if (answer == null) throw StateError('Unhandled list RPC: $functionName');
    return answer;
  }
}

void main() {
  group('AB-01 undangan pengurus terikat akun', () {
    test('preview menunggu persetujuan dan ditolak dibaca', () {
      final waiting = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'pending_approval',
        'kind': 'pengurus',
        'code': 'ABCD1234',
        'complex_name': 'Griya Asri',
      });
      expect(waiting.status, RemoteInviteStatus.pendingApproval);
      expect(waiting.isActive, isFalse);
      final rejected = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'rejected',
        'kind': 'pengurus',
        'code': 'ABCD1234',
      });
      expect(rejected.status, RemoteInviteStatus.rejected);
      expect(
        inviteStatusMessage(rejected.status, rejected.kind),
        contains('ditolak'),
      );
    });

    test('jawaban terima undangan pengurus bisa menunggu persetujuan', () {
      final res = RemoteAcceptedCommitteeInvite.fromJson(<String, dynamic>{
        'status': 'pending_approval',
        'complex_id': 'cx-1',
        'role_code': 'bendahara',
      });
      expect(res.pendingApproval, isTrue);
      expect(res.complexId, 'cx-1');
    });

    test('daftar dan keputusan permintaan pengurus', () async {
      final fake = _Fake();
      final gateway = SupabaseRpcGateway(fake);
      fake.listAnswers['list_committee_join_requests'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'req-1',
          'role_code': 'bendahara',
          'role_label': 'Bendahara',
          'full_name': 'Rina',
          'email': 'rina@example.com',
          'phone': '081200000001',
          'house_label': 'A-12',
          'invited_by_name': 'Pak Ketua',
          'status': 'menunggu',
          'is_open': true,
          'requested_at': '2026-12-16T10:00:00Z',
        },
      ];
      final list = await gateway.listCommitteeJoinRequests();
      expect(list.isSuccess, isTrue);
      expect(list.valueOrNull!.single.fullName, 'Rina');
      expect(list.valueOrNull!.single.isOpen, isTrue);

      fake.answers['decide_committee_join_request'] = <String, dynamic>{
        'status': 'disetujui',
      };
      final decided = await gateway.decideCommitteeJoinRequest(
        'req-1',
        approve: true,
      );
      expect(decided.isSuccess, isTrue);
      expect(
        fake.lastParams['decide_committee_join_request']?['p_request_id'],
        'req-1',
      );
      expect(
        fake.lastParams['decide_committee_join_request']?['p_approve'],
        isTrue,
      );
    });

    test('nomor WhatsApp dinormalisasi', () {
      expect(
        AppInputValidators.toWhatsAppNumber('0812-3456-7890'),
        '6281234567890',
      );
      expect(
        AppInputValidators.toWhatsAppNumber('+62 812 3456 7890'),
        '6281234567890',
      );
      expect(AppInputValidators.toWhatsAppNumber('12345'), isNull);
    });

    test('kode error baru dipetakan ke pesan yang tepat', () {
      for (final code in <String>[
        'ANONYMOUS_NOT_ALLOWED',
        'INVALID_TARGET_PHONE',
        'INVALID_TARGET',
        'JOIN_REQUEST_CLOSED',
        'JOIN_REQUEST_EXPIRED',
        'INVITE_LIMIT',
        'TOO_NEW',
        'CHANGE_PENDING',
        'STORAGE_QUOTA',
        'EMERGENCY_NEEDS_CONFIRMATION',
      ]) {
        expect(SupabaseErrorMapper.map(Exception(code)).code, code);
      }
    });

    test('undangan pengurus berlaku 10 menit', () {
      expect(ComplexInvite.committeeValidity, const Duration(minutes: 10));
    });
  });

  group('AB-02 perubahan rekening', () {
    test(
      'hasil simpan rekening membedakan langsung berlaku dan menunggu',
      () async {
        final fake = _Fake();
        final gateway = SupabaseRpcGateway(fake);

        fake.answers['request_bank_account_change'] = <String, dynamic>{
          'status': 'menunggu',
          'change_id': 'chg-1',
        };
        final pending = await gateway.upsertBankAccount(
          bankAccountId: 'acc-1',
          bankName: 'BCA',
          accountNumber: '1234567890',
          holderName: 'Bu Rina',
        );
        expect(pending.valueOrNull!.status, BankAccountChangeStatus.pending);
        expect(
          fake.lastParams['request_bank_account_change']!['p_bank_account_id'],
          'acc-1',
        );

        fake.answers['request_bank_account_change'] = <String, dynamic>{
          'status': 'berlaku',
          'bank_account_id': 'acc-2',
        };
        final applied = await gateway.upsertBankAccount(
          bankName: 'BRI',
          accountNumber: '9876543210',
          holderName: 'Pak Ketua',
        );
        expect(applied.valueOrNull!.status, BankAccountChangeStatus.applied);
        expect(applied.valueOrNull!.bankAccountId, 'acc-2');
      },
    );

    test('daftar perubahan rekening hanya membaca baris yang valid', () async {
      final fake = _Fake();
      fake.listAnswers['list_bank_account_changes'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'chg-1',
          'status': 'menunggu',
          'new_bank_name': 'BCA',
          'new_account_number': '1234567890',
          'new_holder_name': 'Bu Rina',
          'requested_by_name': 'Bu Rina',
          'requested_by_me': false,
        },
      ];
      final rows = await SupabaseRpcGateway(fake).listBankAccountChanges();
      expect(rows.valueOrNull!.length, 1);
      expect(rows.valueOrNull!.single.isOpen, isTrue);
    });
  });

  group('AB-05 tombol darurat', () {
    test('alarm yang perlu konfirmasi tidak dianggap terkirim', () async {
      final fake = _Fake();
      fake.answers['trigger_emergency_alert'] = <String, dynamic>{
        'alert_id': 'alert-1',
        'status': 'sent',
        'needs_confirmation': true,
      };
      final res = await SupabaseRpcGateway(
        fake,
      ).triggerEmergencyAlert(houseId: 'house-1', incidentType: 'medis');
      expect(res.isFailure, isTrue);
      expect(res.errorOrNull!.code, 'EMERGENCY_NEEDS_CONFIRMATION');
    });

    test('alarm aktif yang sama dikembalikan apa adanya', () async {
      final fake = _Fake();
      fake.answers['trigger_emergency_alert'] = <String, dynamic>{
        'alert_id': 'alert-1',
        'status': 'sent',
        'already_active': true,
      };
      final res = await SupabaseRpcGateway(
        fake,
      ).triggerEmergencyAlert(houseId: 'house-1', incidentType: 'medis');
      expect(res.valueOrNull, 'alert-1');
    });
  });
}
