import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/hold_emergency_button.dart';
import 'package:jaga_komplek/ui/core/widgets/house_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_handover_card.dart';
import 'package:jaga_komplek/ui/features/warga/guard_on_duty_section.dart';
import 'package:jaga_komplek/ui/features/warga/my_house_card.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Main.dc.html: Warga Beranda with house dues hero card, a strip of
/// shortcuts, cards that only appear when needed, and the 2s hold emergency button.
class WargaHomeView extends StatelessWidget {
  const WargaHomeView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  String _greetingForWib(DateTime nowWib) {
    return AppStrings.current.greetingForHour(nowWib.hour);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) => _buildHome(context),
    );
  }

  Widget _buildHome(BuildContext context) {
    final house = repository.currentHouse;
    final currentMonth = BillingMonth.fromWib(repository.nowWib);
    final monthBills = repository.bills
        .where((b) => b.houseId == house.id && b.month == currentMonth)
        .toList();
    final houseStatus = repository.houseStatusForMonth(house.id, currentMonth);
    final totalDueIdr = monthBills.fold<int>(0, (s, b) => s + b.remainingIdr);
    final totalPaidIdr = monthBills.fold<int>(0, (s, b) => s + b.paidAmountIdr);
    final progress = repository.collectionProgressForMonth(currentMonth);
    // ML-20: earlier months (other years, pre-app) still owed.
    final arrears = repository.arrearsForHouse(house.id);
    final showReviewBanner =
        repository.legacyReviewOpen &&
        repository
            .legacyBillsForHouse(house.id)
            .any((b) => b.origin.isLegacyDebt);
    final unreadCount = repository.residentAnnouncements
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

    final guardState = repository.currentGuardDisplayState();
    // A normal day shows only the bill, three shortcuts and the alarm.
    // Announcements show while unread (or the newest
    // one); other cards appear only when something needs the resident now.
    final showGuardAlert =
        hasGuardSchedule && GuardOnDutyCard.needsAttention(guardState);

    final profile = Semantics(
      button: true,
      label: 'Profil rumah ${house.displayLabel}',
      child: AppPressable(
        key: const ValueKey<String>('home_profile_avatar'),
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        onTap: () {
          HapticFeedback.selectionClick();
          nav.push(AppRoute.wargaProfil);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _greetingForWib(repository.nowWib),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      repository.currentUser.fullName,
                      style: AppTypography.title(18),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${house.displayLabel} · ${repository.config.complexName}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final bell = Tooltip(
      message: context.l10n.menuAllAnnouncements,
      child: AppPressable(
        key: const ValueKey<String>('home_announcement_bell'),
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
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            border: Border.all(color: AppColors.cardBorder),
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
                      color: AppColors.dangerBorder,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.surface, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return WargaShell(
      nav: nav,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: AppStaggeredColumn(
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: profile),
                const SizedBox(width: 8),
                bell,
              ],
            ),
            const SizedBox(height: 14),
            if (showReviewBanner) ...<Widget>[
              _LegacyReviewBanner(
                deadline: repository.legacySettings.disputeDeadline,
                onTap: () => nav.push(AppRoute.wargaTagihan),
              ),
              const SizedBox(height: 10),
            ],
            if (ResidentHouseStatusCard.isNeeded(repository))
              ResidentHouseStatusCard(repository: repository, nav: nav)
            else
              _DuesHeroCard(
                houseStatus: houseStatus,
                monthLabel: currentMonth.label,
                priorArrearsCount: arrears.priorMonths.length,
                priorArrearsIdr: arrears.priorIdr,
                totalDueIdr: totalDueIdr,
                totalPaidIdr: totalPaidIdr,
                paidCount: progress.paidCount,
                activeHouseCount: progress.activeHouseCount,
                unpaidCount: progress.unpaidCount,
                onPayTap: () => nav.push(AppRoute.wargaBayar),
                onProgressTap: () => nav.push(AppRoute.wargaStatusRumah),
              ),
            const SizedBox(height: 10),
            // Tagihan and Lapor already live in the bottom bar, so the
            // shortcuts only lead where the bar does not.
            AppSurfaceCard(
              padding: EdgeInsets.zero,
              child: Row(
                children: <Widget>[
                  _QuickTile(
                    key: const ValueKey<String>('quick_kas'),
                    icon: Icons.account_balance_wallet_outlined,
                    label: AppStrings.current.quickTileCash,
                    onTap: () => nav.push(AppRoute.wargaKas),
                  ),
                  _QuickTile(
                    key: const ValueKey<String>('quick_info'),
                    icon: Icons.info_outline_rounded,
                    label: AppStrings.current.quickTileInfo,
                    onTap: () => nav.push(AppRoute.wargaInfo),
                  ),
                  if (hasGuardSchedule)
                    _QuickTile(
                      key: const ValueKey<String>('quick_rating'),
                      icon: Icons.star_outline_rounded,
                      label: AppStrings.current.quickTileRating,
                      onTap: () => nav.push(AppRoute.wargaRating),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            HomeAnnouncementsCard(
              repository: repository,
              onSeeAll: () => nav.push(AppRoute.wargaPengumuman),
            ),
            const PushOptInBanner(margin: EdgeInsets.only(bottom: 10)),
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
              const SizedBox(height: 10),
            ],
            CommitteeHandoverCard(repository: repository, successorOnly: true),
            // Nobody at the post: the guard card comes back as an alert,
            // with a waiting guest inside it.
            if (showGuardAlert) ...<Widget>[
              GuardOnDutyCard(repository: repository, guest: guestCard),
              const SizedBox(height: 10),
            ] else if (guestCard != null) ...<Widget>[
              guestCard,
              const SizedBox(height: 10),
            ],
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
    this.priorArrearsCount = 0,
    this.priorArrearsIdr = 0,
    required this.totalDueIdr,
    this.totalPaidIdr = 0,
    required this.paidCount,
    required this.activeHouseCount,
    required this.unpaidCount,
    required this.onPayTap,
    required this.onProgressTap,
  });

  final BillStatus houseStatus;
  final String monthLabel;

  /// Open months before this one (earlier years included).
  final int priorArrearsCount;
  final int priorArrearsIdr;
  final int totalDueIdr;
  final int totalPaidIdr;
  final int paidCount;
  final int activeHouseCount;
  final int unpaidCount;
  final VoidCallback onPayTap;
  final VoidCallback onProgressTap;

  @override
  Widget build(BuildContext context) {
    final monthPaid = houseStatus == BillStatus.paid;
    final hasPrior = priorArrearsCount > 0;
    // A paid month never shows green while earlier months are still owed.
    final isPaid = monthPaid && !hasPrior;
    final paidButPrior = monthPaid && hasPrior;
    final isPending = houseStatus == BillStatus.pendingVerification;
    final heroColor = isPaid
        ? AppColors.heroPaid
        : isPending
        ? AppColors.heroPending
        : AppColors.heroUnpaid;
    final onHero = AppColors.heroOn;
    final isKawungFamily = AppThemeController.instance.variant.isKawungFamily;
    // The muted ink of the Kawung themes is tinted for their own panel; on
    // the green (paid) and brown (pending) panels it clashes.
    final mutedColor = isKawungFamily && (isPaid || isPending)
        ? Color.alphaBlend(onHero.withAlpha(210), heroColor)
        : AppColors.heroMuted;
    final linkColor = isKawungFamily && !isPaid && !isPending
        ? AppColors.accent
        : mutedColor;

    // Money is the headline only while something is owed. Paid and pending
    // cards already say it in the heading and the status pill.
    final amountIdr = isPaid || (isPending && !paidButPrior)
        ? null
        : paidButPrior
        ? priorArrearsIdr
        : totalDueIdr + priorArrearsIdr;
    final note = isPaid
        ? AppStrings.current.heroPaidSubtitle
        : paidButPrior
        ? context.l10n.lmHomePaidButPrior(monthLabel, priorArrearsCount)
        : isPending
        ? AppStrings.current.heroPendingSubtitle
        : hasPrior
        ? context.l10n.homeArrearsTotalNote(
            priorArrearsCount + (totalDueIdr > 0 ? 1 : 0),
          )
        : totalPaidIdr > 0
        ? context.l10n.cpPartialPaidSubtitle(
            RupiahFormatter.format(totalPaidIdr),
          )
        : AppStrings.current.heroUnpaidSubtitle(unpaidCount);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: heroColor,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        border: Border.all(
          color: AppColors.heroBorder,
          width: AppSpacing.cardBorderWidth,
        ),
        boxShadow: AppShadows.hero,
      ),
      child: Stack(
        children: <Widget>[
          if (!HouseScene.isEnabled) const HeroMotif(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        AppStrings.current.duesForMonth(monthLabel),
                        style: amountIdr == null
                            ? AppTypography.title(18, color: onHero)
                            : TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: mutedColor,
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      key: const ValueKey<String>('home_month_status_pill'),
                      label: monthPaid
                          ? AppStrings.current.statusPaid
                          : isPending
                          ? AppStrings.current.statusPendingShort
                          : AppStrings.current.statusUnpaidShort,
                      tone: monthPaid
                          ? SemanticTone.success
                          : isPending
                          ? SemanticTone.warning
                          : SemanticTone.danger,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _HeroSummary(
                  children: <Widget>[
                    if (amountIdr != null)
                      // Digits shrink to fit rather than break over two lines.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          RupiahFormatter.format(amountIdr),
                          key: const ValueKey<String>('home_hero_amount'),
                          style: AppTypography.displayAmount(fontSize: 28),
                        ),
                      ),
                    Text(
                      note,
                      key: const ValueKey<String>('home_hero_subtitle'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: mutedColor,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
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
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  AppStrings.current.viewStatusLink,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: linkColor,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: linkColor,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      AppCellMeter(
                        count: paidCount,
                        total: activeHouseCount,
                        trackColor: onHero.withAlpha(46),
                        color: switch (AppThemeController.instance.variant) {
                          AppThemeVariant.bukuKas => AppColors.successBorder,
                          AppThemeVariant.ceria => onHero,
                          _ => AppColors.accent,
                        },
                      ),
                    ],
                  ),
                ),
                if (!isPaid) ...<Widget>[
                  const SizedBox(height: 14),
                  AppPrimaryButton(
                    key: const ValueKey<String>('home_bayar_btn'),
                    label: isPending && !hasPrior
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

/// Amount and explanation of the dues card. Ceria stands its drawn houses
/// beside them, between the status pill and the progress row, so the drawing
/// never sits behind text.
class _HeroSummary extends StatelessWidget {
  const _HeroSummary({required this.children});

  /// Narrowest text column, at normal text size, that still reads well.
  static const double _minTextWidth = 150;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: children,
    );
    if (!HouseScene.isEnabled) return text;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sceneWidth = (constraints.maxWidth * 0.4).clamp(0.0, 176.0);
        final textWidth = constraints.maxWidth - sceneWidth - 8;
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        // Small phone or enlarged text: the words get the full width.
        if (textWidth < _minTextWidth * textScale) return text;
        return Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: AppColors.heroBorder,
                width: AppSpacing.cardBorderWidth,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: text,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: sceneWidth,
                child: HouseScene(height: sceneWidth * HouseScene.aspect),
              ),
            ],
          ),
        );
      },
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
        border: AppSpacing.inkOutline,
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
                backgroundColor: AppColors.action,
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
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 22, color: AppColors.iconPlateInk),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ML-20: the committee recorded pre-app arrears for this house and the
/// review window is still open, so the resident can check and dispute them.
class _LegacyReviewBanner extends StatelessWidget {
  const _LegacyReviewBanner({required this.deadline, required this.onTap});

  final DateTime? deadline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final d = deadline;
    return AppSurfaceCard(
      key: const ValueKey<String>('home_legacy_review_banner'),
      backgroundColor: AppColors.warningBg,
      borderColor: AppColors.warningBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.fact_check_outlined, color: AppColors.warningText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.lmReviewBanner,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: AppColors.warningText,
                  ),
                ),
              ),
            ],
          ),
          if (d != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              l10n.lmReviewBannerDeadline(WibDateTime.formatDayMonthYear(d)),
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey<String>('home_legacy_review_btn'),
              onPressed: onTap,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(l10n.lmReviewBannerAction),
            ),
          ),
        ],
      ),
    );
  }
}
