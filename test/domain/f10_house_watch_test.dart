import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/l10n/app_localizations.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

EntrustedHouseEntry _submit(KomplekRepository repo) {
  final today = repo.nowWib;
  final res = repo.submitEntrustedHouse(
    houseId: repo.currentHouse.id,
    startDateWib: today,
    endDateWib: today.add(const Duration(days: 4)),
    emergencyContact: '081200009999',
  );
  expect(res.isSuccess, isTrue, reason: res.errorOrNull?.message);
  return res.valueOrNull!;
}

void main() {
  group('F-10 titip rumah', () {
    test(
      'aturan tanggal: paling lama 60 hari, berangkat paling awal kemarin',
      () {
        final repo = KomplekRepository.createPilotDemo();
        final today = repo.nowWib;
        final tooLong = repo.submitEntrustedHouse(
          houseId: repo.currentHouse.id,
          startDateWib: today,
          endDateWib: today.add(const Duration(days: 61)),
        );
        expect(tooLong.errorOrNull?.code, 'DURATION_TOO_LONG');
        final tooEarly = repo.submitEntrustedHouse(
          houseId: repo.currentHouse.id,
          startDateWib: today.subtract(const Duration(days: 3)),
          endDateWib: today.add(const Duration(days: 2)),
        );
        expect(tooEarly.errorOrNull?.code, 'INVALID_DATES');
        final yesterday = repo.submitEntrustedHouse(
          houseId: repo.currentHouse.id,
          startDateWib: today.subtract(const Duration(days: 1)),
          endDateWib: today.add(const Duration(days: 60 - 1)),
        );
        expect(
          yesterday.isSuccess,
          isTrue,
          reason: yesterday.errorOrNull?.message,
        );
      },
    );

    test('cek aman berulang dalam 30 menit tidak menambah hitungan, '
        'kejanggalan wajib catatan dan selalu tercatat', () async {
      final repo = KomplekRepository.createPilotDemo();
      final watch = _submit(repo);
      EntrustedHouseEntry current() =>
          repo.entrustedHouses.firstWhere((e) => e.id == watch.id);

      expect(
        (await repo.markEntrustedHouseChecked(
          entryId: watch.id,
          guardName: 'Pak Joko',
        )).isSuccess,
        isTrue,
      );
      await repo.markEntrustedHouseChecked(
        entryId: watch.id,
        guardName: 'Pak Joko',
      );
      expect(current().checkCount, 1);

      final noNote = await repo.markEntrustedHouseChecked(
        entryId: watch.id,
        guardName: 'Pak Joko',
        suspicious: true,
        notes: 'x',
      );
      expect(noNote.errorOrNull?.code, 'NOTE_REQUIRED');

      await repo.markEntrustedHouseChecked(
        entryId: watch.id,
        guardName: 'Pak Joko',
        suspicious: true,
        notes: 'Pintu samping terbuka',
      );
      expect(current().checkCount, 2);
      expect(current().lastCheckSuspicious, isTrue);
      expect(current().lastCheckNote, 'Pintu samping terbuka');
      // Catatan penghuni untuk satpam tidak tertimpa catatan cek.
      expect(current().notes, watch.notes);
    });

    test('daftar satpam dari RPC digabung tanpa menggandakan baris tabel', () {
      final merged = SupabaseDataGateway.mergeHouseWatchRows(
        <Map<String, dynamic>>[
          <String, dynamic>{'id': 'a', 'emergency_contact': '0812'},
        ],
        <Map<String, dynamic>>[
          <String, dynamic>{'id': 'a', 'emergency_contact': ''},
          <String, dynamic>{'id': 'b', 'emergency_contact': ''},
        ],
      );
      expect(merged.map((r) => r['id']), <String>['a', 'b']);
      expect(merged.first['emergency_contact'], '0812');
    });

    testWidgets('satpam menandai kejanggalan lalu melihat kontak darurat', (
      tester,
    ) async {
      final repo = KomplekRepository.createPilotDemo();
      final watch = _submit(repo);
      await tester.binding.setSurfaceSize(const Size(480, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: EntrustedHousesView(
            repository: repo,
            nav: AppNavigationController(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catat cek rumah').first);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(ValueKey<String>('entrusted_issue_${watch.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('entrusted_save_${watch.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis apa yang janggal, minimal 5 huruf.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(ValueKey<String>('entrusted_note_${watch.id}')),
        'Pintu samping terbuka',
      );
      await tester.tap(
        find.byKey(ValueKey<String>('entrusted_save_${watch.id}')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Hubungi 081200009999 kalau perlu bantuan penghuni.'),
        findsOneWidget,
      );
    });
  });
}
