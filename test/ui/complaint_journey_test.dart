import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/features/warga/complaint_journey.dart';

/// Detail keluhan: riwayat sebagai perjalanan dengan milestone.
void main() {
  ComplaintHistoryItem event(
    ComplaintStatus status,
    int minute, {
    String actor = 'Sugik',
    String note = '',
  }) => ComplaintHistoryItem(
    status: status,
    actorName: actor,
    atWib: DateTime(2026, 12, 25, 17, minute),
    note: note,
  );

  final reported = event(
    ComplaintStatus.received,
    0,
    actor: 'Bu Pelapor',
    note: 'Laporan diterima',
  );
  final handled = event(ComplaintStatus.inProgress, 4, note: 'Dicek dulu');
  final solved = event(ComplaintStatus.resolved, 30, note: 'Lampu diganti');

  Complaint complaint(
    List<ComplaintHistoryItem> history, {
    bool isAnonymous = false,
  }) => Complaint(
    id: 'c',
    complexId: 'k',
    houseId: 'h',
    houseLabel: 'A-1',
    reporterUserId: 'u',
    category: ComplaintCategory.lampuJalan,
    description: 'Lampu mati',
    isAnonymous: isAnonymous,
    status: history.last.status,
    createdAtWib: history.first.atWib,
    history: history,
  );

  Future<void> pump(WidgetTester tester, Complaint c) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ComplaintJourney(
              complaint: c,
              before: const Text('foto sebelum'),
              after: const Text('foto sesudah'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  void expectOrder(WidgetTester tester, List<String> texts) {
    final tops = <double>[
      for (final t in texts) tester.getTopLeft(find.text(t)).dy,
    ];
    expect(tops, orderedEquals(<double>[...tops]..sort()));
  }

  testWidgets('foto dan jeda berada di milestone-nya masing-masing', (
    tester,
  ) async {
    await pump(
      tester,
      complaint(<ComplaintHistoryItem>[reported, handled, solved]),
    );
    expectOrder(tester, <String>[
      'Dilaporkan',
      'foto sebelum',
      '4 menit kemudian',
      'Dikerjakan',
      'Dicek dulu',
      '26 menit kemudian',
      'Selesai',
      'Lampu diganti',
      'foto sesudah',
    ]);
    expect(find.text('25 Des 2026 · 17.00 WIB · oleh Bu Pelapor'), findsOne);
    expect(find.text('17.30 WIB · oleh Sugik'), findsOne);
    expect(find.text('Laporan diterima'), findsNothing);
  });

  testWidgets('langkah yang belum terjadi tetap terlihat', (tester) async {
    await pump(tester, complaint(<ComplaintHistoryItem>[reported]));
    expectOrder(tester, <String>[
      'Dilaporkan',
      'Dikerjakan',
      'Menunggu pengurus menugaskan petugas.',
      'Selesai',
    ]);
  });

  testWidgets('keluhan dibuka lagi: foto hasil tetap di Selesai yang dulu', (
    tester,
  ) async {
    await pump(
      tester,
      complaint(<ComplaintHistoryItem>[
        reported,
        solved,
        event(ComplaintStatus.inProgress, 45, note: 'Mati lagi'),
      ]),
    );
    expectOrder(tester, <String>['foto sesudah', 'Dibuka lagi', 'Mati lagi']);
    expect(find.text('Selesai'), findsNWidgets(2));
  });

  testWidgets('nama pelapor keluhan anonim tidak tampil', (tester) async {
    await pump(
      tester,
      complaint(<ComplaintHistoryItem>[
        reported,
        solved,
        event(ComplaintStatus.inProgress, 45, actor: 'Bu Pelapor'),
      ], isAnonymous: true),
    );
    expect(find.textContaining('Bu Pelapor'), findsNothing);
    expect(find.textContaining('oleh Sugik'), findsOne);
  });
}
