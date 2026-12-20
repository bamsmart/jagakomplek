import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_safety_note.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/core/widgets/hold_emergency_button.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_handover_card.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Main.dc.html: Warga Beranda with house dues hero card, live attendance-driven
/// guard card, 4 quick menu tiles, latest announcement, and 2s hold emergency button.
class WargaHomeView extends StatelessWidget {
  const WargaHomeView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  String _greetingForWib(DateTime nowWib) {
    return AppStrings.current.greetingForHour(nowWib.hour);
  }

  @override
  Widget build(BuildContext context) {
    final house = repository.currentHouse;
    final currentMonth = BillingMonth.fromWib(repository.nowWib);
    final monthBills = repository.bills
        .where((b) => b.houseId == house.id && b.month == currentMonth)
        .toList();
    final houseStatus = repository.houseStatusForMonth(house.id, currentMonth);
    final totalDueIdr = monthBills.fold<int>(0, (s, b) => s + b.remainingIdr);
    final progress = repository.collectionProgressForMonth(currentMonth);
    final guardCard = repository.currentGuardDisplayState();
    final latestAnnouncement = repository.announcements.isNotEmpty
        ? repository.announcements.first
        : null;
    final unreadCount = repository.announcements
        .where((a) => !a.readHouseIds.contains(house.id))
        .length;
    final pendingGuest = repository.config.featureFlags.bukuTamu
        ? repository.guestVisits
              .where((g) => g.targetHouseId == house.id)
              .toList()
        : const <GuestVisit>[];

    final hasGuardSchedule = repository.hasGuardSchedule;
    final guestCard = pendingGuest.isEmpty
        ? null
        : _GuestApprovalCard(
            guestName: pendingGuest.first.guestName,
            plate: pendingGuest.first.plateNormalized,
            isAllowed: pendingGuest.first.status == GuestVisitStatus.allowed,
            onAllow: () {
              HapticFeedback.lightImpact();
              repository.allowGuestVisit(pendingGuest.first.id);
            },
          );

    return WargaShell(
      nav: nav,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
        child: AppStaggeredColumn(
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Profil rumah ${house.displayLabel}',
                    child: AppPressable(
                      key: const ValueKey<String>('home_profile_avatar'),
                      borderRadius: BorderRadius.circular(
                        AppSpacing.cardRadius,
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        nav.push(AppRoute.wargaProfil);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(2, 2, 4, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _greetingForWib(repository.nowWib),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: <Widget>[
                                Text(
                                  repository.currentUser.fullName,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                HouseBadge(label: house.displayLabel),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: AppColors.textPrimary,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: <Widget>[
                                Icon(
                                  Icons.location_on_outlined,
                                  size: 14,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '${house.gang} · ${repository.config.complexName}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AppPressable(
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    nav.push(AppRoute.wargaPengumuman);
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppShadows.card,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 20,
                          color: AppColors.textPrimary,
                        ),
                        if (unreadCount > 0)
                          Positioned(
                            top: 8,
                            right: 9,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: AppColors.dangerPillText,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.surface,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _DuesHeroCard(
              houseStatus: houseStatus,
              monthLabel: currentMonth.label,
              totalDueIdr: totalDueIdr,
              paidCount: progress.paidCount,
              activeHouseCount: progress.activeHouseCount,
              onPayTap: () => nav.push(AppRoute.wargaBayar),
              onProgressTap: () => nav.push(AppRoute.wargaStatusRumah),
            ),
            const SizedBox(height: 12),
            // Tagihan and Lapor already live in the bottom bar, so the
            // shortcuts only lead where the bar does not.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _QuickTile(
                    key: const ValueKey<String>('quick_kas'),
                    icon: Icons.account_balance_wallet_outlined,
                    label: AppStrings.current.quickTileCash,
                    onTap: () => nav.push(AppRoute.wargaKas),
                  ),
                  const SizedBox(width: 8),
                  _QuickTile(
                    key: const ValueKey<String>('quick_info'),
                    icon: Icons.videocam_outlined,
                    label: AppStrings.current.quickTileInfo,
                    onTap: () => nav.push(AppRoute.wargaInfo),
                  ),
                  if (hasGuardSchedule) ...<Widget>[
                    const SizedBox(width: 8),
                    _QuickTile(
                      key: const ValueKey<String>('quick_rating'),
                      icon: Icons.star_outline_rounded,
                      label: AppStrings.current.quickTileRating,
                      onTap: () => nav.push(AppRoute.wargaRating),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            const PushOptInBanner(margin: EdgeInsets.only(bottom: 12)),
            if (repository
                .entrustedHousesForHouse(house.id)
                .any((e) => e.isActiveOn(repository.nowWib))) ...<Widget>[
              AppPressable(
                key: const ValueKey<String>('home_titip_rumah_card'),
                onTap: () => nav.push(AppRoute.wargaTitipRumah),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.home_work_outlined, color: AppColors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Rumah ${house.displayLabel} sedang dititipkan ke satpam',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            CommitteeHandoverCard(repository: repository, successorOnly: true),
            // Until the committee publishes a guard schedule there is no
            // guard on duty to show: only a waiting guest stays visible.
            if (!hasGuardSchedule && guestCard != null)
              guestCard
            else if (hasGuardSchedule)
              _CurrentGuardCard(
                state: guardCard,
                onCallTap: () {
                  HapticFeedback.lightImpact();
                  final formattedPhone =
                      AppInputValidators.formatIndonesianPhone(
                        guardCard.phoneToCall,
                      );
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          'Menghubungi $formattedPhone (${guardCard.phoneLabel})...',
                        ),
                      ),
                    );
                },
                guest: guestCard,
              ),
            if (hasGuardSchedule) ...<Widget>[
              const SizedBox(height: 12),
              _GuardScheduleTodayCard(repository: repository),
            ],
            if (latestAnnouncement != null) ...<Widget>[
              const SizedBox(height: 12),
              // One calm card: icon, title, status and a single meta line.
              // Tap opens all announcements (read / share actions live there).
              AppPressable(
                key: const ValueKey<String>('home_announcement_card'),
                borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
                onTap: () {
                  HapticFeedback.selectionClick();
                  nav.push(AppRoute.wargaPengumuman);
                },
                child: AppSurfaceCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(
                    children: <Widget>[
                      AppTintedIcon(
                        icon: Icons.campaign_rounded,
                        size: 40,
                        borderRadius: AppSpacing.r(10),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              latestAnnouncement.title,
                              style: TextStyle(
                                fontFamily: AppTypography.displayFont,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              latestAnnouncement.metaLine ??
                                  latestAnnouncement.body,
                              // The meta line shows in full; only a body
                              // preview is capped at two lines.
                              maxLines: latestAnnouncement.metaLine == null
                                  ? 2
                                  : null,
                              overflow: latestAnnouncement.metaLine == null
                                  ? TextOverflow.ellipsis
                                  : TextOverflow.visible,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            AnnouncementSafetyNote(
                              announcement: latestAnnouncement,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label:
                            latestAnnouncement.readHouseIds.contains(house.id)
                            ? AppStrings.current.announcementRead
                            : AppStrings.current.announcementNew,
                        tone: latestAnnouncement.readHouseIds.contains(house.id)
                            ? SemanticTone.neutral
                            : SemanticTone.success,
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            HoldEmergencyButton(
              key: const ValueKey<String>('home_emergency_button'),
              onTriggered: () {
                repository.triggerEmergency();
                nav.push(AppRoute.wargaDarurat);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DuesHeroCard extends StatelessWidget {
  const _DuesHeroCard({
    required this.houseStatus,
    required this.monthLabel,
    required this.totalDueIdr,
    required this.paidCount,
    required this.activeHouseCount,
    required this.onPayTap,
    required this.onProgressTap,
  });

  final BillStatus houseStatus;
  final String monthLabel;
  final int totalDueIdr;
  final int paidCount;
  final int activeHouseCount;
  final VoidCallback onPayTap;
  final VoidCallback onProgressTap;

  @override
  Widget build(BuildContext context) {
    final isPaid = houseStatus == BillStatus.paid;
    final isPending = houseStatus == BillStatus.pendingVerification;
    final heroColor = isPaid
        ? AppColors.heroPaid
        : isPending
        ? AppColors.heroPending
        : AppColors.heroUnpaid;
    final mutedColor = AppColors.heroMuted;
    final onHero = AppColors.heroOn;
    final linkColor =
        AppThemeController.instance.variant == AppThemeVariant.kawung &&
            !isPaid &&
            !isPending
        ? AppColors.accent
        : mutedColor;

    final ratio = activeHouseCount == 0
        ? 0.0
        : (paidCount / activeHouseCount).clamp(0.0, 1.0);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: heroColor,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        border: Border.all(color: AppColors.heroBorder),
        boxShadow: AppShadows.hero,
      ),
      child: Stack(
        children: <Widget>[
          const HeroMotif(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        AppStrings.current.duesForMonth(monthLabel),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: mutedColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: isPaid
                          ? AppStrings.current.statusPaid
                          : isPending
                          ? AppStrings.current.statusPendingShort
                          : AppStrings.current.statusUnpaidShort,
                      tone: isPaid
                          ? SemanticTone.success
                          : isPending
                          ? SemanticTone.warning
                          : SemanticTone.danger,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  isPaid
                      ? AppStrings.current.heroPaidTitle
                      : isPending
                      ? AppStrings.current.heroPendingTitle
                      : RupiahFormatter.format(totalDueIdr),
                  style: AppTypography.displayAmount(
                    fontSize: isPending ? 22 : 30,
                    // Kawung: the open bill reads in gold on the navy hero.
                    color:
                        !isPaid &&
                            !isPending &&
                            AppThemeController.instance.variant ==
                                AppThemeVariant.kawung
                        ? AppColors.amountOnDark
                        : null,
                  ),
                ),
                // An open bill needs no sentence: the pill and the progress
                // row below already say it.
                if (isPaid || isPending) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    isPaid
                        ? AppStrings.current.heroPaidSubtitle
                        : AppStrings.current.heroPendingSubtitle,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: mutedColor,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                InkWell(
                  key: const ValueKey<String>('home_all_houses_progress'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onProgressTap();
                  },
                  borderRadius: BorderRadius.circular(AppSpacing.r(10)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              AppStrings.current.housesPaidProgress(
                                paidCount,
                                activeHouseCount,
                              ),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: onHero,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            AppStrings.current.viewStatusLink,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: linkColor,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: linkColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        tween: Tween<double>(begin: 0, end: ratio),
                        builder: (context, animatedRatio, _) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.pill,
                            ),
                            child: LinearProgressIndicator(
                              value: animatedRatio,
                              minHeight: 6,
                              backgroundColor: onHero.withAlpha(46),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppThemeController.instance.variant ==
                                        AppThemeVariant.bukuKas
                                    ? AppColors.successBorder
                                    : AppColors.accent,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (!isPaid) ...<Widget>[
                  const SizedBox(height: 14),
                  AppPrimaryButton(
                    key: const ValueKey<String>('home_bayar_btn'),
                    label: isPending
                        ? AppStrings.current.viewBillDetails
                        : AppStrings.current.payNow,
                    trailingIcon: Icons.arrow_forward_rounded,
                    backgroundColor: AppColors.heroCta,
                    foregroundColor: AppColors.heroCtaInk,
                    height: 48,
                    onPressed: onPayTap,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentGuardCard extends StatelessWidget {
  const _CurrentGuardCard({
    required this.state,
    required this.onCallTap,
    this.guest,
  });

  final GuardCurrentDisplayState state;
  final VoidCallback onCallTap;

  /// Guest waiting at the gate, shown inside the card under the guard.
  final Widget? guest;

  @override
  Widget build(BuildContext context) {
    final isEmergencyWeb = state.kind == GuardDisplayKind.webEmergencyMode;
    final isEmptyPost =
        state.kind == GuardDisplayKind.noGuardAssigned ||
        state.kind == GuardDisplayKind.gracePeriodTransition;
    final isHolding = state.kind == GuardDisplayKind.previousGuardHolding;
    const brightRed = Color(0xFFFF1744);
    const brightRedBadge = Color(0xFFD90429);

    final Color dotColor = isEmptyPost
        ? brightRed
        : (isEmergencyWeb || isHolding)
        ? AppColors.warningBorder
        : AppColors.onlineDot;

    return AppSurfaceCard(
      backgroundColor: isEmptyPost ? AppColors.dangerSurface : null,
      borderColor: isEmptyPost ? brightRed : null,
      borderWidth: isEmptyPost ? 1.5 : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                key: const Key('current_guard_status_dot'),
                width: isEmptyPost ? 10 : 8,
                height: isEmptyPost ? 10 : 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: isEmptyPost
                      ? const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x66FF1744),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  state.headline,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isEmptyPost
                        ? AppColors.dangerText
                        : AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isEmptyPost)
                Container(
                  key: const Key('current_guard_empty_pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: brightRedBadge,
                    borderRadius: BorderRadius.circular(AppSpacing.pill),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.person_off_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Pos kosong',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                )
              else if (isHolding)
                StatusPill(
                  label: state.badgeText ?? 'Tetap berjaga',
                  tone: SemanticTone.warning,
                  icon: Icons.schedule,
                )
              else if (state.badgeText != null)
                StatusPill(
                  label: state.badgeText!,
                  tone: isEmergencyWeb
                      ? SemanticTone.warning
                      : SemanticTone.neutral,
                )
              else
                const StatusPill(
                  label: 'Aktif di pos',
                  tone: SemanticTone.success,
                  icon: Icons.shield_outlined,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              if (isEmptyPost &&
                  state.guardName == null &&
                  state.guardPhotoBytes == null &&
                  (state.guardPhotoUrl == null ||
                      state.guardPhotoUrl!.trim().isEmpty))
                Container(
                  key: const Key('current_guard_portrait'),
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.dangerBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: brightRed, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.person_off_rounded,
                    color: brightRedBadge,
                    size: 28,
                  ),
                )
              else
                GuardPortrait(
                  key: const Key('current_guard_portrait'),
                  initials: state.guardInitials ?? 'POS',
                  photoBytes: state.guardPhotoBytes,
                  photoUrl: state.guardPhotoUrl,
                  bucketName: state.guardPhotoBucket,
                  size: 52,
                  viewerTitle: state.guardName ?? 'Satpam bertugas',
                  viewerSubtitle: state.guardPhotoCaption,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      state.guardName ??
                          (isEmptyPost
                              ? 'Tidak ada orang di pos'
                              : 'Koordinator Keamanan'),
                      style: TextStyle(
                        fontFamily: AppTypography.displayFont,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: isEmptyPost ? AppColors.dangerText : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.subtitle,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isEmptyPost
                          ? 'Koordinator · ${AppInputValidators.formatIndonesianPhone(state.phoneToCall)}'
                          : AppInputValidators.formatIndonesianPhone(
                              state.phoneToCall,
                            ),
                      style: AppTypography.mono(),
                    ),
                    // Only a fresh check-in selfie gets a caption: it tells
                    // residents the face was taken at the post today.
                    if (state.guardPhotoCaption != null &&
                        state.guardPhotoCaption!.startsWith('Foto masuk') &&
                        isDecodableImageBytes(
                          state.guardPhotoBytes,
                        )) ...<Widget>[
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.verified_user_outlined,
                            size: 13,
                            color: AppColors.successText,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              state.guardPhotoCaption!,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.successText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message:
                    '${state.phoneLabel} (${AppInputValidators.formatIndonesianPhone(state.phoneToCall)})',
                child: AppPressable(
                  onTap: onCallTap,
                  borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                    ),
                    child: const Icon(
                      Icons.call_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (guest != null) ...<Widget>[const SizedBox(height: 12), guest!],
        ],
      ),
    );
  }
}

class _GuestApprovalCard extends StatelessWidget {
  const _GuestApprovalCard({
    required this.guestName,
    required this.plate,
    required this.isAllowed,
    required this.onAllow,
  });

  final String guestName;
  final String? plate;
  final bool isAllowed;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: isAllowed ? AppColors.successBg : AppColors.warningBg,
        borderRadius: BorderRadius.circular(AppSpacing.r(14)),
        // Kawung keeps the tint alone; the other themes also rule the edge.
        border: AppThemeController.instance.variant == AppThemeVariant.kawung
            ? null
            : Border.all(
                color: isAllowed
                    ? AppColors.successBorder
                    : AppColors.warningBorder,
              ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isAllowed
                ? Icons.check_circle_rounded
                : Icons.person_pin_circle_outlined,
            size: 22,
            color: isAllowed ? AppColors.successText : AppColors.warningText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  isAllowed ? 'Tamu diizinkan: $guestName' : 'Tamu: $guestName',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isAllowed
                        ? AppColors.successText
                        : AppColors.warningText,
                  ),
                ),
                if (plate != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    'Plat $plate',
                    style: AppTypography.mono(color: AppColors.textPrimary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!isAllowed)
            FilledButton(
              onPressed: onAllow,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: const Text('Izinkan'),
            ),
        ],
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppPressable(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
        child: AppSurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
          borderRadius: AppSpacing.r(12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Who guards today and tomorrow (read only), so residents know the next
/// guard without asking. Shown only once a schedule is published.
///
/// One row per shift with both days side by side, so the shift names and
/// hours are written once instead of once per day.
class _GuardScheduleTodayCard extends StatelessWidget {
  const _GuardScheduleTodayCard({required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final now = repository.nowWib;
    final today = DateTime.utc(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final shifts = GuardScheduleDays.shiftsInOrder(repository);
    final headStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: AppColors.textMuted,
    );

    Widget nameCell(DateTime day, ShiftConfig shift) {
      final slot = GuardScheduleDays.slotFor(repository, day, shift.code);
      final missing = slot == null || slot.guardId == null;
      return Text(
        slot == null
            ? 'Belum ada'
            : GuardScheduleDays.guardNameFor(repository, slot),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: missing ? FontWeight.w500 : FontWeight.w700,
          color: missing ? AppColors.warningText : AppColors.textPrimary,
        ),
      );
    }

    return AppSurfaceCard(
      key: const ValueKey<String>('home_guard_schedule_card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Jadwal satpam',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(
                width: 86,
                child: Text(AppStrings.current.scheduleToday, style: headStyle),
              ),
              SizedBox(
                width: 86,
                child: Text(
                  AppStrings.current.scheduleTomorrow,
                  style: headStyle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final s in shifts) ...<Widget>[
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: s.label,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          TextSpan(text: '  ${s.timeRangeLabel}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ),
                  SizedBox(width: 86, child: nameCell(today, s)),
                  SizedBox(width: 86, child: nameCell(tomorrow, s)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
