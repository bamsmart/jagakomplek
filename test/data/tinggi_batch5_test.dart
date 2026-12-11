import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';

class _RecordingRpcTransport implements SupabaseRpcTransport {
  final List<({String fn, Map<String, dynamic> params})> calls =
      <({String fn, Map<String, dynamic> params})>[];
  bool throwTimeoutOnce = false;

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    calls.add((fn: functionName, params: Map<String, dynamic>.from(params)));
    if (throwTimeoutOnce) {
      throwTimeoutOnce = false;
      throw TimeoutException('Simulated timeout');
    }
    return <String, dynamic>{
      'value': '00000000-0000-0000-0000-000000000099',
      'alert_id': '00000000-0000-0000-0000-000000000099',
      'complaint_id': '00000000-0000-0000-0000-000000000099',
    };
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async => const <Map<String, dynamic>>[];
}

void main() {
  test(
    'T-11: Financial and incident RPCs include p_client_operation_id and preserve it across timeout retries',
    () async {
      final transport = _RecordingRpcTransport();
      final gateway = SupabaseRpcGateway(transport);

      // 1. Default auto-generated p_client_operation_id on all 5 RPCs
      await gateway.recordOtherIncome(
        bankAccountId: 'acc-1',
        category: 'Donasi',
        amountIdr: 100000,
        description: 'Donasi',
      );
      await gateway.createAccountTransfer(
        fromAccountId: 'acc-1',
        toAccountId: 'acc-2',
        amountIdr: 50000,
        note: 'Transfer',
      );
      await gateway.requestCashAdvance(
        guardId: 'g-1',
        amountIdr: 200000,
        reason: 'Darurat',
      );
      await gateway.submitComplaint(
        houseId: 'h-1',
        category: 'Keamanan',
        description: 'Lampu jalan mati di depan blok A',
      );
      await gateway.triggerEmergencyAlert(
        houseId: 'h-1',
        incidentType: 'medis',
      );

      expect(transport.calls.length, 5);
      for (final call in transport.calls) {
        final opId = call.params['p_client_operation_id'];
        expect(opId, isA<String>());
        expect((opId as String).length, 36);
      }

      // 2. Explicit clientOperationId preserved on timeout retry
      transport.calls.clear();
      transport.throwTimeoutOnce = true;
      const retryOpId = '11111111-1111-4111-8111-111111111111';

      final firstAttempt = await gateway.recordOtherIncome(
        bankAccountId: 'acc-1',
        category: 'Donasi',
        amountIdr: 100000,
        description: 'Donasi',
        clientOperationId: retryOpId,
      );
      expect(firstAttempt.isFailure, isTrue);
      expect(firstAttempt.errorOrNull?.code, 'NETWORK_OFFLINE');

      final retryAttempt = await gateway.recordOtherIncome(
        bankAccountId: 'acc-1',
        category: 'Donasi',
        amountIdr: 100000,
        description: 'Donasi',
        clientOperationId: retryOpId,
      );
      expect(retryAttempt.isSuccess, isTrue);
      expect(transport.calls.length, 2);
      expect(transport.calls[0].params['p_client_operation_id'], retryOpId);
      expect(transport.calls[1].params['p_client_operation_id'], retryOpId);
    },
  );
}
