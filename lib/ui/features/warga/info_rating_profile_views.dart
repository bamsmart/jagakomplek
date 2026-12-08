import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// W21-Info-komplek: CCTV links, WhatsApp group, social media, and emergency numbers.
class ComplexInfoView extends StatelessWidget {
  const ComplexInfoView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final cctv = repository.links.where((l) => l.category == 'cctv').toList();
    final numbers = repository.links
        .where((l) => l.category == 'emergency_number')
        .toList();
    final community = repository.links
        .where((l) => l.category == 'whatsapp' || l.category == 'sosmed')
        .toList();

    return WargaShell(
      nav: nav,
      title: 'Info & CCTV komplek',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Kamera CCTV komplek',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final link in cctv)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSurfaceCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.videocam_outlined,
                      color: AppColors.primary,
                    ),
                    title: Text(
                      link.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(link.subtitle ?? link.targetValue),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Membuka CCTV: ${link.title}')),
                      );
                    },
                  ),
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Nomor penting & darurat',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final numLink in numbers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSurfaceCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.call_outlined,
                      color: AppColors.dangerText,
                    ),
                    title: Text(
                      numLink.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      AppInputValidators.formatIndonesianPhone(
                        numLink.subtitle ?? numLink.targetValue,
                      ),
                      style: const TextStyle(
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    trailing: const Icon(Icons.phone_forwarded, size: 18),
                    onTap: () {
                      final formatted =
                          AppInputValidators.formatIndonesianPhone(
                            numLink.targetValue,
                          );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Menghubungi $formatted...')),
                      );
                    },
                  ),
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Grup warga & informasi',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final comm in community)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSurfaceCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      comm.category == 'whatsapp'
                          ? Icons.forum_outlined
                          : Icons.public,
                      color: AppColors.whatsAppGreen,
                    ),
                    title: Text(
                      comm.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(comm.targetValue),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Membuka ${comm.title}')),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// W23-Rating-satpam: Citizen monthly rating (1–5 stars per active guard).
class GuardRatingView extends StatefulWidget {
  const GuardRatingView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GuardRatingView> createState() => _GuardRatingViewState();
}

class _GuardRatingViewState extends State<GuardRatingView> {
  /// Starts empty: residents pick the stars themselves (no pre-filled votes).
  final Map<String, int> _stars = <String, int>{};
  final TextEditingController _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  /// The shift a guard works most often in the schedule, so residents can
  /// tell who they are rating ("Shift pagi · 06.00–14.00").
  ShiftConfig? _usualShiftOf(String guardId) {
    final counts = <String, (ShiftConfig, int)>{};
    for (final a in widget.repository.shiftAssignments) {
      if (a.guardId != guardId || a.isWeeklyOffSlot) continue;
      final key = a.shiftConfig.label;
      final prev = counts[key];
      counts[key] = (a.shiftConfig, (prev?.$2 ?? 0) + 1);
    }
    if (counts.isEmpty) return null;
    return counts.values.reduce((x, y) => y.$2 > x.$2 ? y : x).$1;
  }

  @override
  Widget build(BuildContext context) {
    final permanentGuards = widget.repository.guards
        .where((g) => g.guardType == GuardType.permanent)
        .toList();

    return WargaShell(
      nav: widget.nav,
      title: 'Rating satpam November',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Penilaian warga memengaruhi bonus bulanan satpam. Nilai hanya berlaku untuk satpam yang benar-benar bertugas.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            for (final guard in permanentGuards) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          GuardPortrait(
                            initials: guard.initials,
                            photoBytes: guard.photoBytes,
                            size: 44,
                            viewerTitle: guard.fullName,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  guard.fullName,
                                  style: TextStyle(
                                    fontFamily: AppTypography.displayFont,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (_usualShiftOf(guard.id)
                                    case final shift?) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Shift ${shift.label.toLowerCase()} · ${shift.timeRangeLabel}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: List<Widget>.generate(5, (i) {
                          final starVal = i + 1;
                          final current = _stars[guard.id] ?? 0;
                          return IconButton(
                            onPressed: () {
                              setState(() => _stars[guard.id] = starVal);
                            },
                            icon: Icon(
                              starVal <= current
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: AppColors.rating,
                              size: 30,
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            TextField(
              controller: _commentController,
              inputFormatters: AppInputFormatters.note,
              decoration: const InputDecoration(
                labelText: 'Masukan atau apresiasi (opsional)',
              ),
            ),
            const SizedBox(height: 16),
            AppPrimaryButton(
              key: const ValueKey<String>('submit_rating_btn'),
              label: 'Kirim rating satpam',
              icon: Icons.check_circle_outline,
              onPressed: _stars.isEmpty
                  ? null
                  : () {
                      final res = widget.repository.submitGuardRatings(
                        starsByGuardId: _stars,
                        comment: _commentController.text,
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res.isSuccess
                                ? 'Terima kasih! Penilaian satpam sudah tercatat.'
                                : res.errorOrNull!.message,
                          ),
                        ),
                      );
                      if (res.isSuccess) widget.nav.go(AppRoute.wargaHome);
                    },
            ),
          ],
        ),
      ),
    );
  }
}

/// W04-Profil-rumah + Lainnya hub: house details, members, citizen activeness score,
/// WhatsApp reminder toggle, and `Mode pengurus` switcher when eligible.
class HouseProfileView extends StatelessWidget {
  const HouseProfileView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final user = repository.currentUser;
    final house = repository.currentHouse;
    final activeness = repository.financeEngine.calculateCitizenActiveness(
      house: house,
      periodMonth: BillingMonth.fromDateTime(repository.nowWib),
      ratedAllGuardsInWindow: true,
      ratedWithinFirst24Hours: true,
      ratingCompletedAtWib: WibDateTime.wib(2026, 12, 1, 10),
      houseComplaintsInMonth: repository.complaints
          .where((c) => c.houseId == house.id)
          .toList(),
      paidDuesByTenth: false,
      attendedEventsCount: 1,
      isCommitteeHouse: user.hasCommitteeRole,
      recentWonMonths: const <BillingMonth>[],
      config: repository.config,
    );

    return WargaShell(
      nav: nav,
      title: 'Profil & menu lainnya',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Rumah ${house.displayLabel}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: 'Kode unik ${house.uniqueCodeFormatted}',
                        tone: SemanticTone.success,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${house.gang} · Penghuni: ${house.residentNames.join(', ')}',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'WhatsApp: ${AppInputValidators.formatIndonesianPhone(user.phone)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontFeatures: <FontFeature>[
                        const FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  AppPressable(
                    key: const ValueKey<String>('profile_activeness_pill'),
                    onTap: () => nav.push(AppRoute.wargaKeaktifan),
                    borderRadius: BorderRadius.circular(AppSpacing.pill),
                    child: StatusPill(
                      label:
                          'Skor Warga Aktif: ${activeness.totalPoints} / 45 poin · Lihat →',
                      tone: SemanticTone.neutral,
                      icon: Icons.emoji_events_outlined,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: repository.vehicles
                        .where((v) => v.houseId == house.id)
                        .map(
                          (v) => Chip(
                            label: Text(
                              '${v.plateNormalized} · ${v.label}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        )
                        .toList(),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      final formKey = GlobalKey<FormState>();
                      final plateCtrl = TextEditingController();
                      final labelCtrl = TextEditingController();
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Tambah kendaraan rumah'),
                          content: Form(
                            key: formKey,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                TextFormField(
                                  controller: plateCtrl,
                                  inputFormatters: AppInputFormatters.plate,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  validator:
                                      AppInputValidators.validateLicensePlate,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Nomor polisi (misal B 1234 ABC)',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: labelCtrl,
                                  inputFormatters: AppInputFormatters.shortText,
                                  validator: (v) =>
                                      AppInputValidators.validateRequiredText(
                                        v,
                                        fieldName: 'Jenis & warna kendaraan',
                                        minLength: 2,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Jenis & warna (misal Vario Hitam)',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Batal'),
                            ),
                            FilledButton(
                              onPressed: () {
                                if (!formKey.currentState!.validate()) return;
                                final res = repository.addVehicle(
                                  plate: plateCtrl.text,
                                  vehicleType: 'Kendaraan',
                                  label: labelCtrl.text,
                                );
                                Navigator.of(ctx).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      res.isFailure
                                          ? res.errorOrNull!.message
                                          : 'Kendaraan ditambahkan.',
                                    ),
                                  ),
                                );
                              },
                              child: const Text('Simpan'),
                            ),
                          ],
                        ),
                      );
                    },
                    icon: const Icon(Icons.directions_car_outlined, size: 16),
                    label: const Text('Tambah kendaraan'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (user.hasCommitteeRole) ...<Widget>[
              AppPrimaryButton(
                key: const ValueKey<String>('switch_to_pengurus_btn'),
                label: 'Beralih ke Mode Pengurus',
                icon: Icons.admin_panel_settings_outlined,
                onPressed: () {
                  repository.setAppMode(AppMode.pengurus);
                  nav.go(AppRoute.pengurusDashboard);
                },
              ),
              const SizedBox(height: 12),
            ],
            AppSurfaceCard(
              child: Column(
                children: <Widget>[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Kas & laporan keuangan komplek'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaKas),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: const Text('Riwayat bayar & kuitansi'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaRiwayatBayar),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.grid_on_outlined),
                    title: const Text('Status iuran 40 rumah'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaStatusRumah),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.campaign_outlined),
                    title: const Text('Semua pengumuman komplek'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaPengumuman),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline),
                    title: const Text('CCTV, grup WA & nomor penting'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaInfo),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.star_outline),
                    title: const Text('Rating satpam bulanan'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaRating),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_add_outlined),
                    title: const Text('Daftarkan penyewa rumah'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaSewa),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Pengaturan notifikasi'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaNotifikasi),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.groups_outlined),
                    title: Text(
                      repository
                              .config
                              .featureFlags
                              .hasAnyCommunityModuleEnabled
                          ? 'Modul komunitas warga (Aktif)'
                          : 'Modul komunitas warga (Pilot)',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaKomunitas),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.feedback_outlined),
                    title: const Text('Laporkan masalah & saran'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaSaran),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.install_mobile_outlined),
                    title: const Text('Panduan pasang aplikasi ke layar utama'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => nav.push(AppRoute.wargaPasang),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppSurfaceCard(
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: user.whatsappReminderEnabled,
                onChanged: repository.toggleWhatsappReminder,
                title: const Text(
                  'Pengingat iuran bulanan',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Kirim pengingat saat awal bulan & mendekati tanggal 10',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const ThemePickerCard(),
            const SizedBox(height: 16),
            AppDangerButton(
              key: const ValueKey<String>('switch_account_btn'),
              label: 'Ganti akun / keluar',
              icon: Icons.logout_rounded,
              onPressed: () => nav.push(AppRoute.login),
            ),
          ],
        ),
      ),
    );
  }
}
