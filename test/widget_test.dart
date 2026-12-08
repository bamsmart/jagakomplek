import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/main.dart';

void main() {
  testWidgets('JagaKomplekApp boots cleanly into Warga Beranda', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(JagaKomplekApp());
    await tester.pumpAndSettle();

    expect(find.text('Keluarga Budi · Rumah A-12'), findsOneWidget);
    expect(find.text('32 dari 40 rumah sudah lunas'), findsOneWidget);
    expect(find.text('DARURAT · tahan 2 detik'), findsOneWidget);
  });
}
