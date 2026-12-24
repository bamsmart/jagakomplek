import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_onboarding_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/pos_device_list_card.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Dedicated page for **Tambah Satpam** only (no QR HP Pos, no schedule publishing).
class AdminAddGuardView extends StatelessWidget {
  const AdminAddGuardView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.adminAddGuardTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!nav.pop()) nav.go(AppRoute.pengurusDashboard);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: ListenableBuilder(
          listenable: repository,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  key: const ValueKey<String>('add_guard_only_card'),
                  padding: const EdgeInsets.all(18),
                  child: GuardSetupPanel(
                    repository,
                    showTitle: false,
                    showGuardList: false,
                    onOpenPublishSchedule: () =>
                        nav.push(AppRoute.pengurusTerbitkanJadwal),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dedicated page for **Buat QR HP Pos** only (separate from Tambah Satpam and
/// schedule publishing).
class AdminPosQrView extends StatelessWidget {
  const AdminPosQrView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.adminPosQrTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!nav.pop()) nav.go(AppRoute.pengurusDashboard);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: ListenableBuilder(
          listenable: repository,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  key: const ValueKey<String>('pos_qr_guide_card'),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'Cara memasangkan HP pos dalam 3 langkah',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '1. Buka Jaga Komplek di HP yang ditaruh di pos.\n'
                        '2. Ketuk "Masuk shift satpam".\n'
                        '3. Pindai QR atau ketik kode 6 huruf di bawah.',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppSurfaceCard(
                  key: const ValueKey<String>('pos_qr_only_card'),
                  padding: const EdgeInsets.all(18),
                  child: PosDeviceQrPanel(repository, showTitle: false),
                ),
                const SizedBox(height: 12),
                PosDeviceListCard(repository: repository),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dedicated page for **Terbitkan Jadwal Shift** only (separate from Tambah
/// Satpam and Buat QR HP Pos).
class AdminPublishScheduleView extends StatelessWidget {
  const AdminPublishScheduleView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final shifts = List<ShiftConfig>.of(repository.shiftConfigs)
      ..sort((a, b) => a.code.index.compareTo(b.code.index));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.adminPublishScheduleTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!nav.pop()) nav.go(AppRoute.pengurusDashboard);
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: ListenableBuilder(
          listenable: repository,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  key: const ValueKey<String>('publish_schedule_shift_summary'),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Expanded(
                            child: Text(
                              'Jam shift aktif',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey<String>(
                              'publish_schedule_edit_shift_btn',
                            ),
                            onPressed: () =>
                                showShiftSetupSheet(context, repository),
                            child: const Text('Ubah jam shift'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (shifts.isEmpty)
                        Text(
                          'Jam shift belum diatur. Ketuk "Ubah jam shift" dulu.',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.warningText,
                          ),
                        )
                      else
                        Text(
                          shifts
                              .map(
                                (s) =>
                                    '${s.label} (${_hour(s.startHour)}–${_hour(s.endHour)})',
                              )
                              .join(' · '),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GuardScheduleCard(
                  key: const ValueKey<String>('publish_schedule_only_card'),
                  repository: repository,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _hour(int h) => '${h.toString().padLeft(2, '0')}.00';
}
