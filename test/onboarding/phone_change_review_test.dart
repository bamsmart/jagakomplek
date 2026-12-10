import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/regional_localizations_delegates.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRpc implements SupabaseRpcTransport {
  final Map<String, Map<String, dynamic>> lastParams =
      <String, Map<String, dynamic>>{};
  List<Map<String, dynamic>> pending = <Map<String, dynamic>>[
    <String, dynamic>{
      'user_id': 'u-1',
      'full_name': 'Bu Sari',
      'house_label': 'C-3',
      'current_phone': '081299992424',
      'pending_phone': '081377772424',
    },
  ];

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    if (functionName == 'review_phone_change') {
      pending = <Map<String, dynamic>>[];
      return const <String, dynamic>{};
    }
    throw StateError('Missing RPC handler for $functionName');
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    lastParams[functionName] = params;
    return pending;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('pengurus melihat dan menolak permintaan ganti nomor WA', (
    WidgetTester tester,
  ) async {
    final rpc = _FakeRpc();
    final session = AppSession(
      SupabaseSnapshotHydrator.createAwaitingAuthRepository(),
      rpcGatewayOverride: SupabaseRpcGateway(rpc),
      realtimeDebounceDuration: Duration.zero,
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: AppSessionScope(
          session: session,
          child: Scaffold(
            body: SingleChildScrollView(
              child: PhoneChangeRequestsCard(repository: session.repository),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('phone_change_card')),
      findsOneWidget,
    );
    expect(find.textContaining('Bu Sari'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('phone_change_reject_u-1')),
    );
    await tester.pumpAndSettle();
    expect(rpc.lastParams['review_phone_change'], <String, dynamic>{
      'p_user_id': 'u-1',
      'p_approve': false,
    });
    expect(
      find.byKey(const ValueKey<String>('phone_change_card')),
      findsNothing,
    );
  });
}
