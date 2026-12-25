import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_snapshot_hydrator.dart';
import 'package:jaga_komplek/ui/features/warga/guard_on_duty_section.dart';

typedef _Row = Map<String, dynamic>;

/// Baris server (bentuk PostgREST, terbaru dulu) sampai ke kartu satpam.
/// Joko pagi 06-14, Darto siang 14-22, Slamet malam 22-06.
void main() {
  _Row slot(String id, String date, String shift, String? guard) => _Row.of({
    'id': id,
    'shift_date': date,
    'shift_id': shift,
    'guard_id': guard,
    'is_weekly_off_slot': false,
    'is_published': true,
  });

  final slots = <_Row>[
    slot('a9p', '2026-12-09', 'pagi', 'joko'),
    slot('a8m', '2026-12-08', 'malam', 'slamet'),
    slot('a8s', '2026-12-08', 'siang', 'darto'),
    slot('a8p', '2026-12-08', 'pagi', 'joko'),
    slot('a7m', '2026-12-07', 'malam', 'slamet'),
    slot('a7s', '2026-12-07', 'siang', 'darto'),
  ];

  _Row att(
    String slotId,
    String guard,
    String login, {
    String? logout,
    String? hijacked,
  }) => _Row.of({
    'id': 'att_$slotId$guard',
    'assignment_id': slotId,
    'guard_id': guard,
    'login_at': login,
    'logout_at': logout,
    'hijack_reported_at': hijacked,
    'selfie_url': 'cx/x.jpg',
    'shift_fraction': 1.0,
  });

  late DateTime now;

  KomplekRepository build(List<_Row> attendances, {List<_Row>? schedule}) =>
      SupabaseSnapshotHydrator.buildRepository(
        clock: () => now,
        profile: const RemoteSessionProfile(
          hasActiveComplex: true,
          complexId: 'cx',
          userId: 'w1',
          fullName: 'Bu Warga',
        ),
        snapshot: RemoteComplexSnapshot(
          complexId: 'cx',
          houses: const <_Row>[],
          registrationRequests: const <_Row>[],
          bankAccounts: const <_Row>[],
          feeComponents: const <_Row>[],
          checkpoints: const <_Row>[],
          announcements: const <_Row>[],
          complaints: const <_Row>[],
          configurations: const <String, dynamic>{},
          users: <_Row>[
            for (final g in <String>['joko', 'darto', 'slamet'])
              <String, dynamic>{'id': 'u_$g', 'full_name': 'Pak $g'},
          ],
          guards: <_Row>[
            for (final g in <String>['joko', 'darto', 'slamet'])
              <String, dynamic>{
                'id': g,
                'user_id': 'u_$g',
                'is_active': true,
                'photo_url': 'cx/$g.jpg',
              },
          ],
          shifts: const <_Row>[
            <String, dynamic>{
              'id': 'pagi',
              'code': 'pagi',
              'label': 'Pagi',
              'start_hour': 6,
              'end_hour': 14,
            },
            <String, dynamic>{
              'id': 'siang',
              'code': 'siang',
              'label': 'Siang',
              'start_hour': 14,
              'end_hour': 22,
            },
            <String, dynamic>{
              'id': 'malam',
              'code': 'malam',
              'label': 'Malam',
              'start_hour': 22,
              'end_hour': 6,
            },
          ],
          shiftAssignments: schedule ?? slots,
          attendances: attendances,
        ),
      );

  void expectTurns(
    KomplekRepository repo,
    String? previous,
    String? expected,
    String? next,
  ) {
    final o = repo.guardDutyOutlook();
    expect(
      (o.previous?.id, o.expected?.id, o.next?.id),
      (previous, expected, next),
    );
  }

  test('shift malam lewat tengah malam, absen dalam UTC', () {
    now = WibDateTime.wib(2026, 12, 8, 2);
    final repo = build(<_Row>[
      att(
        'a7s',
        'darto',
        '2026-12-07T06:55:00+00:00',
        logout: '2026-12-07T15:02:00+00:00',
      ),
    ]);
    expectTurns(repo, 'darto', 'slamet', 'joko');
    final o = repo.guardDutyOutlook();
    expect(o.expected!.fullName, 'Pak slamet');
    expect(o.expected!.photoUrl, 'cx/slamet.jpg');
    expect(o.expectedSlot!.shiftConfig.timeRangeLabel, '22.00–06.00 WIB');
  });

  test('pengganti yang absen disebut, bukan nama di jadwal', () {
    now = WibDateTime.wib(2026, 12, 8, 15);
    final repo = build(<_Row>[
      att(
        'a8p',
        'slamet',
        '2026-12-07T23:00:00+00:00',
        logout: '2026-12-08T07:00:00+00:00',
      ),
      att(
        'a7s',
        'darto',
        '2026-12-07T06:55:00+00:00',
        logout: '2026-12-07T15:02:00+00:00',
      ),
    ]);
    expectTurns(repo, 'slamet', 'darto', 'slamet');
  });

  test('absen lama tidak menutupi shift terakhir yang tanpa absen', () {
    now = WibDateTime.wib(2026, 12, 8, 15);
    final repo = build(<_Row>[
      att(
        'a7s',
        'darto',
        '2026-12-07T06:55:00+00:00',
        logout: '2026-12-07T15:02:00+00:00',
      ),
    ]);
    expectTurns(repo, 'joko', 'darto', 'slamet');
  });

  test('absen yang dilaporkan "Bukan saya" tidak dihitung', () {
    now = WibDateTime.wib(2026, 12, 8, 15);
    final repo = build(<_Row>[
      att(
        'a8p',
        'slamet',
        '2026-12-07T23:00:00+00:00',
        hijacked: '2026-12-07T23:10:00+00:00',
      ),
    ]);
    expectTurns(repo, 'joko', 'darto', 'slamet');
  });

  test('slot kosong dan jadwal habis tidak mengarang nama', () {
    now = WibDateTime.wib(2026, 12, 8, 15);
    expectTurns(
      build(
        const <_Row>[],
        schedule: <_Row>[slot('a8s', '2026-12-08', 'siang', null)],
      ),
      null,
      null,
      null,
    );
  });

  testWidgets('kartu berganti sendiri saat jam shift berganti', (tester) async {
    now = WibDateTime.wib(2026, 12, 8, 21, 59);
    final repo = build(const <_Row>[]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GuardOnDutyCard(repository: repo)),
      ),
    );
    Finder expected(String name) => find.descendant(
      of: find.byKey(const ValueKey<String>('guard_expected_now')),
      matching: find.textContaining('Seharusnya $name'),
    );
    expect(expected('Pak darto'), findsOne);
    now = WibDateTime.wib(2026, 12, 8, 22);
    await tester.pump(const Duration(minutes: 1));
    expect(expected('Pak slamet'), findsOne);
  });
}
