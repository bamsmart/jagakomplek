import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_link_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/home_street_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:jaga_komplek/ui/core/widgets/menu_group.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/privacy_policy_link.dart';
import 'package:jaga_komplek/ui/core/widgets/sign_out_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_picker.dart';
import 'package:jaga_komplek/ui/features/warga/guard_on_duty_section.dart';
import 'package:jaga_komplek/ui/features/warga/my_house_card.dart';
import 'package:jaga_komplek/ui/features/warga/my_profile_sheet.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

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
      title: context.l10n.infoCctvTitle,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Who guards now and the next two days: moved here from Beranda
            // so the home stays short. Beranda still shows the card when
            // nobody is at the post.
            if (repository.hasGuardSchedule) ...<Widget>[
              GuardOnDutyCard(repository: repository),
              const SizedBox(height: 10),
              GuardScheduleTodayCard(repository: repository),
              const SizedBox(height: 16),
            ],
            if (repository.links.isEmpty)
              const AppEmptyState(
                icon: Icons.info_outline_rounded,
                title: 'Info komplek belum diisi',
                message:
                    'CCTV, nomor penting, dan grup warga tampil di sini setelah diisi pengurus.',
              ),
            if (cctv.isNotEmpty) ...<Widget>[
              const Text(
                'Kamera CCTV komplek',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              AppMenuGroup(
                children: <Widget>[
                  for (final link in cctv)
                    ListTile(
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
                      onTap: () => unawaited(openComplexLink(context, link)),
                    ),
                ],
              ),
            ],
            if (numbers.isNotEmpty) ...<Widget>[
              const Text(
                'Nomor penting & darurat',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              AppMenuGroup(
                children: <Widget>[
                  for (final numLink in numbers)
                    ListTile(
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
                      onTap: () => unawaited(
                        dialPhoneNumber(
                          context,
                          numLink.targetValue,
                          numLink.title,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (community.isNotEmpty) ...<Widget>[
              const Text(
                'Grup warga & informasi',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              AppMenuGroup(
                children: <Widget>[
                  for (final comm in community)
                    ListTile(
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
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => unawaited(openComplexLink(context, comm)),
                    ),
                ],
              ),
            ],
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

  /// One optional note per guard, so praise or feedback reaches the right
  /// person.
  final Map<String, TextEditingController> _comments =
      <String, TextEditingController>{};

  TextEditingController _commentFor(String guardId) =>
      _comments.putIfAbsent(guardId, TextEditingController.new);

  @override
  void dispose() {
    for (final c in _comments.values) {
      c.dispose();
    }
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

  String _buildAttendanceSubtitle(
    GuardProfile guard,
    GuardAttendanceRecap recap,
    BillingMonth period,
  ) {
    final totalShifts = recap.attendedShifts + recap.extraShifts;
    final shiftCountText = totalShifts == totalShifts.roundToDouble()
        ? '${totalShifts.toInt()} shift'
        : '${totalShifts.toStringAsFixed(1)} shift';
    final usual = _usualShiftOf(guard.id);
    if (guard.guardType == GuardType.reserve) {
      return 'Pengganti · $shiftCountText di ${period.shortName}';
    }
    if (usual != null) {
      return 'Shift ${usual.label.toLowerCase()} · $shiftCountText di ${period.shortName}';
    }
    return '$shiftCountText di ${period.shortName}';
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final period = repo.guardRatingMonth;
    final alreadyRated = repo.hasRatedGuardsThisPeriod;
    // AB-22: penilaian hanya tanggal 20 sampai akhir bulan berjalan (WIB).
    final isOpen = repo.isGuardRatingOpen;
    final canRate = isOpen && !alreadyRated;
    final eligibleGuards = repo.guardsEligibleForRating(period);
    const openDay = '${KomplekRepository.guardRatingOpenDay}';
    final lastDay = '${repo.guardRatingLastDay}';

    final l10n = context.l10n;
    return WargaShell(
      nav: widget.nav,
      title: l10n.guardRatingTitle(period.fullName),
      showBackButton: true,
      bottomAction: eligibleGuards.isEmpty
          ? null
          : AppPrimaryButton(
              key: const ValueKey<String>('submit_rating_btn'),
              label: alreadyRated
                  ? 'Penilaian sudah terkirim'
                  : !isOpen
                  ? l10n.guardRatingOpensButton(openDay, period.fullName)
                  : 'Kirim rating satpam',
              icon: isOpen
                  ? Icons.check_circle_outline
                  : Icons.event_available_outlined,
              onPressed: !canRate || _stars.isEmpty
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final agreed = await ensureTermsAccepted(
                        context,
                        widget.repository,
                      );
                      if (!agreed || !mounted) return;
                      final res = widget.repository.submitGuardRatings(
                        starsByGuardId: _stars,
                        commentsByGuardId: <String, String>{
                          for (final e in _comments.entries)
                            if (e.value.text.trim().isNotEmpty)
                              e.key: e.value.text.trim(),
                        },
                      );
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            res.isSuccess
                                ? 'Terima kasih! Penilaian satpam sudah tercatat.'
                                : res.errorOrNull!.message,
                          ),
                        ),
                      );
                      if (res.isSuccess) {
                        widget.nav.go(AppRoute.wargaHome);
                      }
                    },
            ),
      body: eligibleGuards.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: AppEmptyState(
                  icon: Icons.shield_outlined,
                  title: l10n.noGuardsOnDutyTitle(period.shortLabel),
                  message:
                      'Daftar penilaian hanya menampilkan satpam yang benar-benar mencatat kehadiran pada ${period.label}.',
                ),
              ),
            )
          : SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (alreadyRated) ...<Widget>[
                    StatusPill(
                      label: l10n.alreadyRatedNotice,
                      tone: SemanticTone.success,
                      icon: Icons.check_circle_outline,
                    ),
                    const SizedBox(height: 12),
                  ] else ...<Widget>[
                    StatusPill(
                      key: const ValueKey<String>('guard_rating_window_pill'),
                      label: isOpen
                          ? l10n.guardRatingOpenUntil(lastDay, period.fullName)
                          : l10n.guardRatingClosedNotice(
                              openDay,
                              lastDay,
                              period.fullName,
                            ),
                      tone: isOpen
                          ? SemanticTone.neutral
                          : SemanticTone.warning,
                      icon: Icons.event_available_outlined,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Penilaian warga memengaruhi bonus bulanan satpam. Hanya satpam yang benar-benar bertugas pada ${period.label} yang ditampilkan.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final entry in eligibleGuards) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppSurfaceCard(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                GuardPortrait(
                                  initials: entry.guard.initials,
                                  photoBytes: entry.guard.photoBytes,
                                  size: 52,
                                  viewerTitle: entry.guard.fullName,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        entry.guard.fullName,
                                        style: AppTypography.title(
                                          17,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _buildAttendanceSubtitle(
                                          entry.guard,
                                          entry.recap,
                                          period,
                                        ),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: AppColors.textSecondary,
                                          fontFeatures: AppTypography.tabular,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: List<Widget>.generate(5, (i) {
                                final starVal = i + 1;
                                final current = _stars[entry.guard.id] ?? 0;
                                return IconButton(
                                  tooltip: '$starVal bintang',
                                  onPressed: !canRate
                                      ? null
                                      : () {
                                          setState(
                                            () => _stars[entry.guard.id] =
                                                starVal,
                                          );
                                        },
                                  icon: Icon(
                                    starVal <= current
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: AppColors.rating,
                                    size: 32,
                                  ),
                                );
                              }),
                            ),
                            const SizedBox(height: 4),
                            // Label above the field (not a floating label),
                            // so a long name wraps instead of being cut off.
                            Text(
                              l10n.guardCommentLabel(entry.guard.fullName),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              key: ValueKey<String>(
                                'rating_comment_${entry.guard.id}',
                              ),
                              controller: _commentFor(entry.guard.id),
                              enabled: canRate,
                              inputFormatters: AppInputFormatters.note,
                              minLines: 1,
                              maxLines: 3,
                              textCapitalization: TextCapitalization.sentences,
                              style: const TextStyle(fontSize: 14),
                              decoration: InputDecoration(
                                isDense: true,
                                hintMaxLines: 3,
                                hintText: l10n.guardCommentHint,
                                prefixIcon: const Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 18,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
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
    final activeness = repository.currentHouseActiveness;

    final ownHouse = repository.ownHouse;
    final pendingHouse = ownHouse == null
        ? repository.ownPendingHouseRequest
        : null;
    final needsHouseSetup = user.hasCommitteeRole && ownHouse == null;
    final houseVehicles = repository.vehicles
        .where((v) => v.houseId == house.id)
        .toList();

    final l10n = context.l10n;
    final onBand = HeaderBand.isActive(context);
    return WargaShell(
      nav: nav,
      title: l10n.profileMoreTitle,
      overlapsHeader: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (needsHouseSetup)
              HeaderBandOverlap(
                child: AppSurfaceCard(
                  key: const ValueKey<String>('profile_header_card'),
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: _buildUnassignedCommitteeHeader(
                    context,
                    user: user,
                    pending: pendingHouse,
                  ),
                ),
              )
            else ...<Widget>[
              // On the header band the street stands on the card; without a
              // band it becomes the top of the card.
              HeaderBandOverlap(
                standsOnCard: true,
                header: onBand
                    ? _HouseStreetHeader(house: house, onBand: true)
                    : null,
                child: AppSummaryCard(
                  key: const ValueKey<String>('profile_header_card'),
                  padding: EdgeInsets.zero,
                  motif: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (!onBand)
                        ColoredBox(
                          color: AppColors.panel,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: _HouseStreetHeader(house: house),
                          ),
                        ),
                      _buildResidentDetails(
                        context,
                        user: user,
                        house: house,
                        activenessPoints: activeness.totalPoints,
                        // The street needs a ground line on a dark card.
                        groundLine: !onBand,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (user.hasCommitteeRole) ...<Widget>[
              _AdminModeCard(
                key: const ValueKey<String>('switch_to_pengurus_btn'),
                onTap: () {
                  repository.setAppMode(AppMode.pengurus);
                  nav.go(AppRoute.pengurusDashboard);
                },
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 4),
            // Grouped by subject, most needed first: money, the own house,
            // the complex, and settings last.
            AppMenuGroup(
              title: l10n.menuGroupDues,
              children: <Widget>[
                AppMenuRow(
                  icon: Icons.receipt_long_outlined,
                  label: l10n.menuPaymentHistory,
                  onTap: () => nav.push(AppRoute.wargaRiwayatBayar),
                ),
                AppMenuRow(
                  icon: Icons.grid_view_outlined,
                  label: l10n.menuAllHousesCount(repository.houses.length),
                  onTap: () => nav.push(AppRoute.wargaStatusRumah),
                ),
                AppMenuRow(
                  icon: Icons.account_balance_wallet_outlined,
                  label: l10n.menuCashAndReports,
                  onTap: () => nav.push(AppRoute.wargaKas),
                ),
              ],
            ),
            AppMenuGroup(
              title: l10n.menuGroupHome,
              children: <Widget>[
                if (!needsHouseSetup)
                  _VehiclesRow(
                    vehicles: houseVehicles,
                    onAdd: () => _openAddVehicleDialog(context),
                    onRemove: (v) => _confirmRemoveVehicle(context, v),
                  ),
                AppMenuRow(
                  key: const ValueKey<String>('profile_titip_rumah_row'),
                  icon: Icons.home_work_outlined,
                  label: 'Titip rumah (rumah kosong)',
                  onTap: () => nav.push(AppRoute.wargaTitipRumah),
                ),
                if (repository.canRegisterTenant)
                  AppMenuRow(
                    key: const ValueKey<String>('profile_register_tenant_row'),
                    icon: Icons.person_add_outlined,
                    label: l10n.menuRegisterTenant,
                    onTap: () => nav.push(AppRoute.wargaSewa),
                  ),
              ],
            ),
            AppMenuGroup(
              title: l10n.menuGroupComplex,
              children: <Widget>[
                AppMenuRow(
                  icon: Icons.call_outlined,
                  label: l10n.menuCctvAndContacts,
                  onTap: () => nav.push(AppRoute.wargaInfo),
                ),
                AppMenuRow(
                  icon: Icons.campaign_outlined,
                  label: l10n.menuAllAnnouncements,
                  onTap: () => nav.push(AppRoute.wargaPengumuman),
                ),
                AppMenuRow(
                  icon: Icons.star_outline_rounded,
                  label: l10n.menuMonthlyGuardRating,
                  onTap: () => nav.push(AppRoute.wargaRating),
                ),
                // Without an active module the page has nothing to open.
                if (repository.config.featureFlags.hasAnyCommunityModuleEnabled)
                  AppMenuRow(
                    icon: Icons.groups_outlined,
                    label: l10n.communityModulesTitle,
                    onTap: () => nav.push(AppRoute.wargaKomunitas),
                  ),
              ],
            ),
            AppMenuGroup(
              title: l10n.menuGroupApp,
              children: <Widget>[
                // The monthly dues reminder is switched on that page.
                AppMenuRow(
                  icon: Icons.notifications_outlined,
                  label: l10n.menuNotificationSettings,
                  onTap: () => nav.push(AppRoute.wargaNotifikasi),
                ),
                const ThemePickerRow(),
                const LanguagePickerRow(),
                // Whoever runs the Android app has already installed it.
                if (kIsWeb)
                  AppMenuRow(
                    icon: Icons.install_mobile_outlined,
                    label: l10n.menuInstallGuide,
                    onTap: () => nav.push(AppRoute.wargaPasang),
                  ),
                AppMenuRow(
                  icon: Icons.feedback_outlined,
                  label: l10n.menuReportIssue,
                  onTap: () => nav.push(AppRoute.wargaSaran),
                ),
                AppMenuRow(
                  key: const ValueKey<String>('profile_blocked_row'),
                  icon: Icons.block,
                  label: l10n.blockedUsersTitle,
                  onTap: () => showBlockedUsers(context, repository),
                ),
                AppMenuRow(
                  key: const ValueKey<String>('profile_privacy_row'),
                  icon: Icons.privacy_tip_outlined,
                  label: l10n.menuPrivacyPolicy,
                  onTap: () => openPrivacyPolicy(context),
                ),
                AppMenuRow(
                  key: const ValueKey<String>('profile_terms_row'),
                  icon: Icons.gavel_outlined,
                  label: l10n.termsTitle,
                  onTap: () => openTerms(context),
                ),
              ],
            ),
            if (!repository.isDemoMode &&
                AppSessionScope.maybeOf(context)?.cloudAuth != null)
              _CloudComplexSwitcherCard(
                session: AppSessionScope.maybeOf(context)!,
              ),
            OutlinedButton.icon(
              key: const ValueKey<String>('switch_account_btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.dangerText,
                backgroundColor: AppColors.surface,
                side: BorderSide(color: AppColors.border, width: 1.2),
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
                ),
                textStyle: AppButtonStyles.buttonText(fontSize: 15),
              ),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: Text(context.l10n.menuSwitchAccount),
              onPressed: () =>
                  confirmAndSignOut(context, nav: nav, repository: repository),
            ),
            if (!repository.isDemoMode &&
                AppSessionScope.maybeOf(context)?.cloudAuth !=
                    null) ...<Widget>[
              const SizedBox(height: 10),
              TextButton.icon(
                key: const ValueKey<String>('delete_account_btn'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.dangerText,
                ),
                onPressed: () => _confirmAccountDeletion(context),
                icon: const Icon(Icons.delete_forever_outlined, size: 18),
                label: const Text('Hapus akun & data pribadi saya'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAccountDeletion(BuildContext context) async {
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if (cloudAuth == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(
          title: dialogContext.l10n.dialogDeleteAccountTitle,
          closeResult: false,
        ),
        content: const Text(
          'Nama, nomor telepon, email, dan token notifikasi Anda akan dihapus dari akun ini. '
          'Catatan iuran & pembukuan kas komplek tetap disimpan secara anonim untuk transparansi audit warga. '
          'Pengurus perlu menyerahkan jabatannya dulu.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, hapus akun'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final res = await cloudAuth.rpcGateway.requestAccountDeletion();
    if (!context.mounted) return;
    if (res.isFailure) {
      final error = res.errorOrNull!;
      // AB-29: pengurus harus menyerahkan jabatan dulu.
      final message = switch (error.code) {
        'LAST_KETUA' =>
          'Akun belum bisa dihapus. Serahkan jabatan ketua dulu lewat serah terima.',
        'LAST_COMMITTEE' =>
          'Akun belum bisa dihapus. Anda pengurus terakhir, undang pengurus lain dulu.',
        'HANDOVER_IN_PROGRESS' =>
          'Akun belum bisa dihapus. Selesaikan atau batalkan serah terima jabatan dulu.',
        _ => error.message,
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    // The account is gone, so its unsent offline data can never be sent.
    await session!.signOutCloud(keepUnsentOfflineData: false);
    nav.go(AppRoute.login);
  }

  Widget _buildUnassignedCommitteeHeader(
    BuildContext context, {
    required UserAccount user,
    required ResidentRegistrationRequest? pending,
  }) {
    final title = pending != null
        ? 'Rumah ${pending.houseLabel} menunggu persetujuan'
        : 'Rumah Anda belum tercatat';
    final subtitle = pending != null
        ? 'Pengurus lain perlu menyetujui rumah Anda di menu Pendaftaran warga. Masih bisa diubah sebelum disetujui.'
        : 'Pengurus juga warga dan ikut bayar iuran. Isi blok dan nomor rumah Anda supaya tagihan dan profil rumah muncul.';
    final buttonLabel = pending != null
        ? 'Ubah pengajuan rumah'
        : 'Isi rumah saya';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: AppTypography.title(20, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        _CompactEditPill(
          key: const ValueKey<String>('my_house_edit_btn'),
          label: buttonLabel,
          onTap: () => unawaited(showMyHouseSheet(context, repository)),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        if (user.phone.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            'WhatsApp: ${AppInputValidators.formatIndonesianPhone(user.phone)}',
            style: AppTypography.mono(color: AppColors.textPrimary),
          ),
        ],
      ],
    );
  }

  /// Who lives in the house and how to reach them, then the activeness score.
  Widget _buildResidentDetails(
    BuildContext context, {
    required UserAccount user,
    required House house,
    required int activenessPoints,
    required bool groundLine,
  }) {
    final names = house.residentNames.isEmpty
        ? user.fullName.trim()
        : house.residentNames.length == 2
        ? '${house.residentLabels[0]} & ${house.residentLabels[1]}'
        : house.residentLabels.join(', ');
    final phone = user.phone.trim();
    const inset = EdgeInsets.symmetric(horizontal: 18);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (groundLine) Divider(height: 1, color: AppColors.summaryLine),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (names.isNotEmpty)
                      Text(
                        names,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: AppColors.summaryInk,
                        ),
                      ),
                    if (phone.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      // The number moves to its own line rather than breaking.
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          Text(
                            'WhatsApp:',
                            style: AppTypography.mono(
                              color: AppColors.summaryMuted,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              AppInputValidators.formatIndonesianPhone(phone),
                              style: AppTypography.mono(
                                color: AppColors.summaryInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _CompactEditPill(
                key: const ValueKey<String>('my_profile_edit_btn'),
                label: context.l10n.editShortLabel,
                onSummary: true,
                onTap: () => unawaited(showMyProfileSheet(context, repository)),
              ),
            ],
          ),
        ),
        Padding(
          padding: inset,
          child: Divider(height: 1, color: AppColors.summaryLine),
        ),
        _ActivenessRow(
          key: const ValueKey<String>('profile_activeness_pill'),
          points: activenessPoints,
          onTap: () => nav.push(AppRoute.wargaKeaktifan),
        ),
      ],
    );
  }

  void _openAddVehicleDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final plateCtrl = TextEditingController();
    final modelCtrl = TextEditingController();
    var selectedType = 'Mobil';

    showDialog<void>(
      context: context,
      builder: (ctx) => DisposeOnUnmount(
        notifiers: <ChangeNotifier>[plateCtrl, modelCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final l10n = ctx.l10n;
            final canSave =
                AppInputValidators.validateLicensePlate(plateCtrl.text) ==
                    null &&
                AppInputValidators.validateRequiredText(
                      modelCtrl.text,
                      fieldName: l10n.fieldVehicleBrandModel,
                      minLength: 2,
                    ) ==
                    null;
            return AlertDialog(
              scrollable: true,
              title: AppDialogTitle(title: l10n.dialogAddVehicleTitle),
              content: Form(
                key: formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.fieldVehicleType,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        ChoiceChip(
                          key: const ValueKey<String>(
                            'vehicle_type_mobil_chip',
                          ),
                          avatar: const Icon(
                            Icons.directions_car_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.vehicleTypeCar),
                          selected: selectedType == 'Mobil',
                          onSelected: (_) =>
                              setModalState(() => selectedType = 'Mobil'),
                        ),
                        ChoiceChip(
                          key: const ValueKey<String>(
                            'vehicle_type_motor_chip',
                          ),
                          avatar: const Icon(
                            Icons.two_wheeler_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.vehicleTypeMotorcycle),
                          selected: selectedType == 'Motor',
                          onSelected: (_) =>
                              setModalState(() => selectedType = 'Motor'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const ValueKey<String>('vehicle_plate_field'),
                      controller: plateCtrl,
                      inputFormatters: AppInputFormatters.plate,
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setModalState(() {}),
                      validator: AppInputValidators.validateLicensePlate,
                      decoration: InputDecoration(
                        labelText: l10n.fieldLicensePlate,
                        hintMaxLines: 2,
                        hintText: l10n.hintLicensePlate,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const ValueKey<String>('vehicle_model_field'),
                      controller: modelCtrl,
                      inputFormatters: AppInputFormatters.shortText,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setModalState(() {}),
                      validator: (v) => AppInputValidators.validateRequiredText(
                        v,
                        fieldName: l10n.fieldVehicleBrandModel,
                        minLength: 2,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.fieldVehicleBrandModel,
                        hintMaxLines: 2,
                        hintText: l10n.hintVehicleBrandModel,
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey<String>('vehicle_save_btn'),
                  onPressed: canSave
                      ? () {
                          if (!formKey.currentState!.validate()) {
                            return;
                          }
                          final res = repository.addVehicle(
                            plate: plateCtrl.text,
                            vehicleType: selectedType,
                            label: modelCtrl.text,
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
                        }
                      : null,
                  child: Text(l10n.saveShortLabel),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmRemoveVehicle(
    BuildContext context,
    VehicleInfo vehicle,
  ) async {
    final l10n = context.l10n;
    final modelText = vehicle.label.trim().isNotEmpty
        ? vehicle.label.trim()
        : vehicle.vehicleType;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(
          title: dCtx.l10n.dialogRemoveVehicleTitle,
          closeResult: false,
        ),
        content: Text(
          dCtx.l10n.dialogRemoveVehicleBody(vehicle.plateNormalized, modelText),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: Text(dCtx.l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('vehicle_remove_confirm_btn'),
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: Text(dCtx.l10n.deleteShortLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final res = repository.removeVehicle(vehicle.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.isFailure ? res.errorOrNull!.message : l10n.vehicleRemovedSuccess,
        ),
      ),
    );
  }
}

class _CloudComplexSwitcherCard extends StatelessWidget {
  const _CloudComplexSwitcherCard({required this.session});

  final AppSession session;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final memberships = session.cloudMemberships;
        if (memberships.length < 2) {
          return const SizedBox.shrink();
        }
        final activeId = session.activeCloudComplexId;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Pindah komplek',
                  style: AppTypography.title(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Akun Google Anda terdaftar di lebih dari satu komplek.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: memberships.map((membership) {
                    final selected = membership.complexId == activeId;
                    return ChoiceChip(
                      label: Text(membership.complexName),
                      selected: selected,
                      onSelected: selected
                          ? null
                          : (_) async {
                              final res = await session.switchCloudComplex(
                                membership.complexId,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res.isSuccess
                                        ? 'Komplek aktif pindah ke ${membership.complexName}.'
                                        : res.errorOrNull!.message,
                                  ),
                                ),
                              );
                            },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The house's transfer code at the far right of the header. Plain text in the
/// accent colour: a filled plate looked like a button.
/// The house on its street at night: address on the left, unique code at the
/// far right, the lit house below. Always on [AppColors.panel].
class _HouseStreetHeader extends StatelessWidget {
  const _HouseStreetHeader({required this.house, this.onBand = false});

  final House house;

  /// On the page header instead of inside the card.
  final bool onBand;

  @override
  Widget build(BuildContext context) {
    final gang = house.gang.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          // In line with the page title above, or with the rest of the card.
          padding: EdgeInsets.symmetric(horizontal: onBand ? 0 : 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // The code keeps its size; a long house label shrinks.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Rumah ${house.displayLabel}',
                        maxLines: 1,
                        style: AppTypography.title(
                          30,
                          color: AppColors.onPanel,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      <String>[
                        house.status.label,
                        if (gang.isNotEmpty && gang != '-') gang,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.panelMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _UniqueCodeLabel(code: house.uniqueCodeFormatted),
            ],
          ),
        ),
        HomeStreetScene(bleed: onBand ? 16 : 0),
      ],
    );
  }
}

class _UniqueCodeLabel extends StatelessWidget {
  const _UniqueCodeLabel({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        key: const ValueKey<String>('profile_unique_code'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            context.l10n.uniqueCodeLabel,
            style: TextStyle(
              fontSize: 14,
              height: 1.2,
              color: AppColors.panelMuted,
            ),
          ),
          Text(
            code,
            style: AppTypography.mono(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              color: AppColors.panelAccent,
            ).copyWith(height: 1.2),
          ),
        ],
      ),
    );
  }
}

/// Activeness score at the foot of the header: points and how far they reach.
class _ActivenessRow extends StatelessWidget {
  const _ActivenessRow({super.key, required this.points, required this.onTap});

  static const int _maxPoints = 45;

  final int points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = points / _maxPoints;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 14, 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: <Widget>[
                        Text(
                          context.l10n.activeResidentScoreTitle,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.summaryInk,
                          ),
                        ),
                        Text(
                          context.l10n.pointsOutOfMax(points, _maxPoints),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.summaryAccent,
                            fontFeatures: AppTypography.tabular,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Fills once when the page opens.
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: AppMotion.reduced(context) ? value : 0,
                        end: value,
                      ),
                      duration: AppMotion.reduced(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 700),
                      curve: Curves.easeOutQuart,
                      builder: (_, v, _) => AppProgressBar(
                        value: v,
                        color: AppColors.summaryAccent,
                        trackColor: AppColors.summaryTrack,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: AppColors.summaryInk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Switches a committee member to the admin side of the app.
class _AdminModeCard extends StatelessWidget {
  const _AdminModeCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: EdgeInsets.zero,
      backgroundColor: AppColors.action,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.admin_panel_settings_outlined,
                size: 24,
                color: AppColors.onAction,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  context.l10n.switchToAdminMode,
                  style: AppButtonStyles.buttonText(
                    fontSize: 16,
                  ).copyWith(color: AppColors.onAction),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_rounded,
                size: 22,
                color: AppColors.onAction,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact pill button for inline "Ubah" / edit actions inside the profile card.
class _CompactEditPill extends StatelessWidget {
  const _CompactEditPill({
    super.key,
    required this.label,
    required this.onTap,
    this.onSummary = false,
  });

  final String label;
  final VoidCallback onTap;

  /// Set on the header card, which is a dark panel in some themes.
  final bool onSummary;

  @override
  Widget build(BuildContext context) {
    final dark =
        onSummary && !AppThemeController.instance.variant.isKawungFamily;
    final ink = dark ? AppColors.onPanel : AppColors.primary;
    final radius = BorderRadius.circular(AppSpacing.pill);
    return Material(
      color: dark ? AppColors.panelChip : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: dark
              ? AppColors.onPanel.withAlpha(110)
              : AppColors.controlBorder,
        ),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.edit_rounded, size: 16, color: ink),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The house's vehicles with an add button, and one chip per vehicle below.
class _VehiclesRow extends StatelessWidget {
  const _VehiclesRow({
    required this.vehicles,
    required this.onAdd,
    required this.onRemove,
  });

  final List<VehicleInfo> vehicles;
  final VoidCallback onAdd;
  final ValueChanged<VehicleInfo> onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AppTintedIcon(
                icon: Icons.garage_outlined,
                size: 32,
                iconSize: 18,
                borderRadius: AppSpacing.r(8),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.registeredVehiclesCount(vehicles.length),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                key: const ValueKey<String>('add_vehicle_btn'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(l10n.addShortLabel),
              ),
            ],
          ),
          if (vehicles.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(44, 0, 6, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final v in vehicles)
                    _VehiclePillChip(vehicle: v, onTap: () => onRemove(v)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Registered vehicle: type icon, plate, brand/model, and a cross because a
/// tap asks to remove it.
class _VehiclePillChip extends StatelessWidget {
  const _VehiclePillChip({required this.vehicle, required this.onTap});

  final VehicleInfo vehicle;
  final VoidCallback onTap;

  IconData _iconForType(String type) {
    final normalized = type.trim().toLowerCase();
    if (normalized.contains('motor') || normalized.contains('sepeda')) {
      return Icons.two_wheeler_outlined;
    }
    return Icons.directions_car_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppSpacing.pill);
    final model = vehicle.label.trim();
    final text = model.isNotEmpty
        ? '${vehicle.plateNormalized} · $model'
        : vehicle.plateNormalized;
    return Material(
      key: ValueKey<String>('vehicle_chip_${vehicle.plateNormalized}'),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: AppColors.controlBorder),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                _iconForType(vehicle.vehicleType),
                size: 17,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  text,
                  style: AppTypography.mono(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.close_rounded,
                size: 16,
                color: AppColors.textMuted,
                semanticLabel: context.l10n.dialogRemoveVehicleTitle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
