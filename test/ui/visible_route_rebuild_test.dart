import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/ui/core/widgets/visible_route_listenable_builder.dart';

/// Audit #20: halaman yang tertutup halaman lain tidak ikut rebuild tiap
/// repository berubah, tapi langsung segar lagi saat kembali terlihat.
void main() {
  testWidgets('halaman tertutup tidak rebuild, segar lagi setelah pop', (
    tester,
  ) async {
    final data = ValueNotifier<int>(0);
    var bottomBuilds = 0;
    var topBuilds = 0;
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: VisibleRouteListenableBuilder(
          listenable: data,
          builder: (_) {
            bottomBuilds++;
            return Text('bawah ${data.value}');
          },
        ),
      ),
    );
    expect(find.text('bawah 0'), findsOneWidget);

    unawaited(
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => VisibleRouteListenableBuilder(
            listenable: data,
            builder: (_) {
              topBuilds++;
              return Scaffold(body: Text('atas ${data.value}'));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bottomBefore = bottomBuilds;
    final topBefore = topBuilds;
    for (var i = 1; i <= 5; i++) {
      data.value = i;
      await tester.pump();
    }

    expect(find.text('atas 5'), findsOneWidget);
    expect(topBuilds - topBefore, 5, reason: 'halaman atas tetap segar');
    expect(bottomBuilds, bottomBefore, reason: 'halaman tertutup diam');

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('bawah 5'), findsOneWidget);
    expect(bottomBuilds, greaterThan(bottomBefore));
  });
}
