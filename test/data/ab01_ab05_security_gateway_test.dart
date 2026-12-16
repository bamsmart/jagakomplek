import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';

class _Fake implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> answers =
      <String, Map<String, dynamic>>{};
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
  ) async => throw StateError('Unhandled list RPC: $functionName');
}

void main() {
  group('AB-01 undangan pengurus terikat akun', () {
    test('preview not_for_you dibaca dan diberi pesan sendiri', () {
      final preview = RemoteInvitePreview.fromJson(<String, dynamic>{
        'status': 'not_for_you',
        'kind': 'pengurus',
        'code': 'ABCD1234',
        'target_email_hint': 'ri***@example.com',
      });
      expect(preview.status, RemoteInviteStatus.notForYou);
      expect(preview.isActive, isFalse);
      expect(preview.complexName, isNull);
      expect(
        inviteStatusMessage(
          preview.status,
          preview.kind,
          targetEmailHint: preview.targetEmailHint,
        ),
        contains('ri***@example.com'),
      );
      expect(
        inviteStatusMessage(
          RemoteInviteStatus.notForYou,
          InviteKind.pengurus,
          emailUnverified: true,
        ),
        contains('belum terverifikasi'),
      );
    });

    test('kode error baru dipetakan ke pesan yang tepat', () {
      for (final code in <String>[
        'ANONYMOUS_NOT_ALLOWED',
        'EMAIL_NOT_VERIFIED',
        'INVITE_NOT_FOR_YOU',
        'INVITE_TARGET_REQUIRED',
        'INVALID_TARGET_EMAIL',
        'INVALID_TARGET',
        'INVITE_LIMIT',
        'TOO_NEW',
        'CHANGE_PENDING',
        'STORAGE_QUOTA',
        'EMERGENCY_NEEDS_CONFIRMATION',
      ]) {
        expect(SupabaseErrorMapper.map(Exception(code)).code, code);
      }
    });

    test('undangan pengurus berlaku 24 jam', () {
      expect(ComplexInvite.committeeValidity, const Duration(hours: 24));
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
      fake.answers['list_bank_account_changes'] = <String, dynamic>{
        'value': <dynamic>[
          <String, dynamic>{
            'id': 'chg-1',
            'status': 'menunggu',
            'new_bank_name': 'BCA',
            'new_account_number': '1234567890',
            'new_holder_name': 'Bu Rina',
            'requested_by_name': 'Bu Rina',
            'requested_by_me': false,
          },
          'bukan baris',
        ],
      };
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
