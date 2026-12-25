import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/announcement_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/hold_emergency_button.dart';
import 'package:jaga_komplek/ui/core/widgets/home_street_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/house_scene.dart';
import 'package:jaga_komplek/ui/core/widgets/house_street_meter.dart';
import 'package:jaga_komplek/ui/core/widgets/page_parts.dart';
import 'package:jaga_komplek/ui/core/widgets/push_activation_card.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/features/pengurus/committee_handover_card.dart';
import 'package:jaga_komplek/ui/features/warga/guard_on_duty_section.dart';
import 'package:jaga_komplek/ui/features/warga/my_house_card.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Main.dc.html: Warga Beranda, ordered by urgency. First what waits for this
/// resident (a guest at the gate, the bill), then security with the 2s hold
/// emergency button, then news, and last the shortcuts to look things up.
class WargaHomeView extends StatelessWidget {
  const WargaHomeView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  String _greetingForWib(DateTime nowWib) {
    return AppStrings.current.greetingForHour(
      WibDateTime.hourToDisplay(nowWib.hour),
    );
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
    final guests = repository.config.featureFlags.bukuTamu
        ? repository.guestVisits.where((g) => g.targetHouseId == house.id)
        : const <GuestVisit>[];
    final waitingGuest = guests
        .where(
          (g) =>
              g.status == GuestVisitStatus.pendingGuard ||
              g.status == GuestVisitStatus.pendingResident,
        )
        .firstOrNull;
    // Confirms the tap on "Izinkan"; it no longer needs the resident.
    final allowedGuest = guests
        .where((g) => g.status == GuestVisitStatus.allowed)
        .firstOrNull;

    final hasGuardSchedule = repository.hasGuardSchedule;
    Widget guestCard(GuestVisit guest) => _GuestApprovalCard(
      guestName: guest.guestName,
      plate: guest.plateNormalized,
      isAllowed: guest.status == GuestVisitStatus.allowed,
      onAllow: () {
        HapticFeedback.lightImpact();
        repository.allowGuestVisit(guest.id);
      },
    );

    final onBand = HeaderBand.isActive(context);
    final headerInk = onBand ? AppColors.onPanel : AppColors.textPrimary;
    final headerMuted = onBand
        ? AppColors.textOnDarkMuted
        : AppColors.textSecondary;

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
                style: TextStyle(fontSize: 14, color: headerMuted),
              ),
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      repository.currentUser.fullName,
                      style: AppTypography.title(24, color: headerInk),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 24,
                    color: headerMuted,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: onBand ? AppColors.accent : AppColors.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${house.displayLabel} · ${repository.config.complexName}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: headerInk,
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
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: onBand ? AppColors.panelChip : AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            border: onBand ? null : Border.all(color: AppColors.cardBorder),
            boxShadow: onBand ? null : AppShadows.card,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Icon(
                Icons.notifications_none_rounded,
                size: 24,
                color: headerInk,
              ),
              if (unreadCount > 0)
                Positioned(
                  top: 10,
                  right: 11,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      // Red would sink into the dark band.
                      color: onBand ? AppColors.accent : AppColors.dangerBorder,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: onBand ? AppColors.panel : AppColors.surface,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final header = Row(
      children: <Widget>[
        Expanded(child: profile),
        const SizedBox(width: 8),
        bell,
      ],
    );
    final legacyBanner = _LegacyReviewBanner(
      deadline: repository.legacySettings.disputeDeadline,
      onTap: () => nav.push(AppRoute.wargaTagihan),
    );
    final duesCard = ResidentHouseStatusCard.isNeeded(repository)
        ? ResidentHouseStatusCard(repository: repository, nav: nav)
        : _DuesHeroCard(
            houseStatus: houseStatus,
            isFeeExempt:
                (house.status == HouseStatus.vacant &&
                    house.vacantFeeMode == VacantFeeMode.exempt) ||
                monthBills.any((b) => b.status == BillStatus.exempt),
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
          );
    final ownAlarm = repository.ownEmergencyAlert;
    // Most urgent first; the first one overlaps the header band.
    final topCards = <Widget>[
      if (ownAlarm != null)
        _OwnAlarmCard(
          failed: ownAlarm.status == EmergencyStatus.failed,
          onTap: () => nav.push(AppRoute.wargaDarurat),
        ),
      if (showReviewBanner) legacyBanner,
      if (waitingGuest != null) guestCard(waitingGuest),
      duesCard,
    ];

    return WargaShell(
      nav: nav,
      // Always within thumb reach, however far the page is scrolled.
      floatingActionButton: HoldEmergencyButton(
        key: const ValueKey<String>('home_emergency_button'),
        onTriggered: () {
          repository.triggerEmergency();
          nav.push(AppRoute.wargaDarurat);
        },
      ),
      body: SingleChildScrollView(
        // Lets the last card scroll clear of the alarm button.
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            HeaderBandOverlap(
              header: header,
              child: AppFadeSlideIn(child: topCards.first),
            ),
            AppStaggeredColumn(
              children: <Widget>[
                for (final card in topCards.skip(1)) ...<Widget>[
                  const SizedBox(height: 12),
                  card,
                ],
                const SizedBox(height: 12),
                // Tagihan and Lapor already live in the bottom bar, so the
                // shortcuts only lead where the bar does not.
                _ShortcutBoard(
                  cashIdr: repository.bankAccounts.isEmpty
                      ? null
                      : repository.bankAccounts.fold<int>(
                          0,
                          (s, a) => s + a.balanceIdr,
                        ),
                  onCashTap: () => nav.push(AppRoute.wargaKas),
                  onInfoTap: () => nav.push(AppRoute.wargaInfo),
                  onRatingTap: hasGuardSchedule
                      ? () => nav.push(AppRoute.wargaRating)
                      : null,
                ),
                const SizedBox(height: 12),
                // Always here, whoever is on duty.
                if (hasGuardSchedule) ...<Widget>[
                  GuardOnDutyCard(repository: repository),
                  const SizedBox(height: 12),
                ],
                if (allowedGuest != null) ...<Widget>[
                  guestCard(allowedGuest),
                  const SizedBox(height: 12),
                ],
                CommitteeHandoverCard(
                  repository: repository,
                  successorOnly: true,
                ),
                HomeAnnouncementsCard(
                  repository: repository,
                  onSeeAll: () => nav.push(AppRoute.wargaPengumuman),
                ),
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
                          Icon(
                            Icons.home_work_outlined,
                            color: AppColors.primary,
                          ),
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
              ],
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
    this.isFeeExempt = false,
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

  /// [BillStatus.exempt] also stands for a month without any bill yet.
  final BillStatus houseStatus;

  /// This house does not have to pay this month.
  final bool isFeeExempt;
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
    // Nothing to pay: no bill issued yet, or a house without dues.
    final nothingDue = houseStatus == BillStatus.exempt && !hasPrior;
    final heroColor = isPaid || nothingDue
        ? AppColors.heroPaid
        : isPending
        ? AppColors.heroPending
        : AppColors.heroUnpaid;
    final onHero = AppColors.heroOn;
    final variant = AppThemeController.instance.variant;
    final isKawungFamily = variant.isKawungFamily;
    final isBukuKas = variant == AppThemeVariant.bukuKas;
    final mutedColor = AppColors.heroMuted;
    // White card in the Kawung family, so links and lit houses take the action
    // colour there.
    final linkColor = isKawungFamily ? AppColors.primary : mutedColor;

    // Money is the headline only while something is owed. Paid and pending
    // cards already say it in the heading and the status pill.
    final amountIdr = isPaid || nothingDue || (isPending && !hasPrior)
        ? null
        : paidButPrior || isPending
        ? priorArrearsIdr
        : totalDueIdr + priorArrearsIdr;
    final note = isPaid
        ? AppStrings.current.heroPaidSubtitle
        : nothingDue
        ? isFeeExempt
              ? context.l10n.duesExemptNote
              : context.l10n.duesNotIssuedNote
        : paidButPrior
        ? context.l10n.lmHomePaidButPrior(monthLabel, priorArrearsCount)
        : isPending && !hasPrior
        ? AppStrings.current.heroPendingSubtitle
        : hasPrior
        ? context.l10n.homeArrearsTotalNote(
            priorArrearsCount + (!isPending && totalDueIdr > 0 ? 1 : 0),
          )
        : totalPaidIdr > 0
        ? context.l10n.cpPartialPaidSubtitle(
            RupiahFormatter.format(totalPaidIdr),
          )
        : AppStrings.current.heroUnpaidSubtitle(unpaidCount);
    // The status pill and the count of paid houses already say it. Ceria keeps
    // the thanks, which fills the room beside its drawn houses.
    final repeatsStatus =
        isPaid ||
        (!monthPaid &&
            !nothingDue &&
            !isPending &&
            !hasPrior &&
            totalPaidIdr <= 0);
    final showNote = !repeatsStatus || (isPaid && HouseScene.isEnabled);

    final title = Text(
      AppStrings.current.duesForMonth(monthLabel),
      style: amountIdr == null
          ? AppTypography.title(nothingDue ? 17 : 20, color: onHero)
          : TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: mutedColor,
            ),
    );
    final statusPill = StatusPill(
      key: const ValueKey<String>('home_month_status_pill'),
      label: monthPaid
          ? AppStrings.current.statusPaid
          : nothingDue
          ? isFeeExempt
                ? context.l10n.duesExemptShort
                : context.l10n.duesNotIssuedShort
          : isPending
          ? AppStrings.current.statusPendingShort
          : AppStrings.current.statusUnpaidShort,
      tone: monthPaid
          ? SemanticTone.success
          : nothingDue
          ? SemanticTone.neutral
          : isPending
          ? SemanticTone.warning
          : SemanticTone.danger,
    );
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;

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
          if (!isKawungFamily && !HouseScene.isEnabled) const HeroMotif(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Enlarged text puts the status on its own line, so the month
                // is never broken in the middle of a word.
                if (largeText) ...<Widget>[
                  title,
                  const SizedBox(height: 6),
                  statusPill,
                ] else
                  Row(
                    children: <Widget>[
                      Expanded(child: title),
                      const SizedBox(width: 8),
                      statusPill,
                    ],
                  ),
                const SizedBox(height: 6),
                _HeroSummary(
                  sky: heroColor,
                  lights: isPaid || nothingDue
                      ? HouseLights.all
                      : isPending
                      ? HouseLights.door
                      : HouseLights.lampOnly,
                  progressLabel: AppStrings.current.housesPaidProgress(
                    paidCount,
                    activeHouseCount,
                  ),
                  linkColor: linkColor,
                  onProgressTap: onProgressTap,
                  houseCount: activeHouseCount,
                  // Ceria already draws its houses beside the amount.
                  meter: HouseScene.isEnabled
                      ? AppCellMeter(
                          count: paidCount,
                          total: activeHouseCount,
                          trackColor: onHero.withAlpha(46),
                          color: onHero,
                        )
                      : HouseStreetMeter(
                          key: const ValueKey<String>('home_house_street'),
                          count: paidCount,
                          total: activeHouseCount,
                          color: isBukuKas
                              ? AppColors.successBorder
                              : isKawungFamily
                              ? AppColors.primary
                              : AppColors.accent,
                          trackColor: isKawungFamily
                              ? AppColors.primaryTint
                              : onHero.withAlpha(46),
                          windowColor: heroColor,
                        ),
                  children: <Widget>[
                    if (amountIdr != null)
                      // Digits shrink to fit rather than break over two lines.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          RupiahFormatter.format(amountIdr),
                          key: const ValueKey<String>('home_hero_amount'),
                          style: AppTypography.displayAmount(fontSize: 36),
                        ),
                      ),
                    if (showNote)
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
                if (!isPaid && !nothingDue) ...<Widget>[
                  const SizedBox(height: 14),
                  AppPrimaryButton(
                    key: const ValueKey<String>('home_bayar_btn'),
                    label: isPending && !hasPrior
                        ? AppStrings.current.viewBillDetails
                        : AppStrings.current.payNow,
                    trailingIcon: Icons.arrow_forward_rounded,
                    backgroundColor: AppColors.heroCta,
                    foregroundColor: AppColors.heroCtaInk,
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

/// Amount and paid houses of the dues card, with the own house beside them on
/// the same ground, so the drawing never sits behind text. Without an amount
/// or a note the drawing gets the whole width.
class _HeroSummary extends StatelessWidget {
  const _HeroSummary({
    required this.sky,
    required this.lights,
    required this.progressLabel,
    required this.linkColor,
    required this.onProgressTap,
    required this.houseCount,
    required this.meter,
    required this.children,
  });

  /// Narrowest text column, at normal text size, that still reads well.
  static const double _minTextWidth = 150;

  /// Width of one house in a short street, and the narrowest it can be.
  static const double _plot = 26;
  static const double _minPlot = 16;

  final Color sky;
  final HouseLights lights;
  final String progressLabel;
  final Color linkColor;
  final VoidCallback onProgressTap;

  /// Houses drawn by [meter].
  final int houseCount;
  final Widget meter;
  final List<Widget> children;

  void _openProgress() {
    HapticFeedback.selectionClick();
    onProgressTap();
  }

  @override
  Widget build(BuildContext context) {
    final drawn = HouseScene.isEnabled;
    final ground = BoxDecoration(
      border: Border(
        bottom: BorderSide(
          color: drawn ? AppColors.heroBorder : AppColors.heroOn.withAlpha(40),
          width: AppSpacing.cardBorderWidth,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

        if (children.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              DecoratedBox(
                decoration: ground,
                child: DuesHouseScene(sky: sky, lights: lights, height: 104),
              ),
              const SizedBox(height: 4),
              if (width - _plot * houseCount >= 180 * textScale)
                Row(
                  children: <Widget>[
                    Expanded(child: _progress()),
                    _street(width),
                  ],
                )
              else ...<Widget>[_progress(), _streetBelow(width)],
            ],
          );
        }

        final sceneWidth = (width * 0.4).clamp(0.0, 176.0);
        final textWidth = width - sceneWidth - 8;
        // Small phone or enlarged text: the words get the full width.
        if (textWidth < _minTextWidth * textScale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[_text(_progress()), _streetBelow(width)],
          );
        }
        final sceneHeight =
            sceneWidth * (drawn ? HouseScene.aspect : DuesHouseScene.aspect);
        // A small complex stands beside the own house, on the same ground.
        final sameGround = _minPlot * houseCount <= textWidth;
        final summary = Container(
          decoration: ground,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Container(
                  // The amount stays close to the month it belongs to.
                  alignment: Alignment.topLeft,
                  constraints: BoxConstraints(minHeight: sceneHeight),
                  child: _text(
                    _progress(street: sameGround ? _street(textWidth) : null),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: sceneWidth,
                child: drawn
                    ? HouseScene(height: sceneHeight)
                    : DuesHouseScene(
                        sky: sky,
                        lights: lights,
                        height: sceneHeight,
                      ),
              ),
            ],
          ),
        );
        if (sameGround) return summary;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            summary,
            const SizedBox(height: 10),
            _streetBelow(width),
          ],
        );
      },
    );
  }

  Widget _text(Widget progress) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[...children, if (houseCount > 0) progress],
  );

  Widget _street(double maxWidth) =>
      SizedBox(width: math.min(maxWidth, _plot * houseCount), child: meter);

  /// The label above it already opens the list for a screen reader.
  Widget _streetBelow(double width) => GestureDetector(
    excludeFromSemantics: true,
    onTap: _openProgress,
    child: Align(alignment: Alignment.centerLeft, child: _street(width)),
  );

  /// How many houses paid; opens the list of all houses.
  Widget _progress({Widget? street}) => InkWell(
    key: const ValueKey<String>('home_all_houses_progress'),
    onTap: _openProgress,
    borderRadius: BorderRadius.circular(AppSpacing.r(10)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: street == null ? 10 : 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  progressLabel,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: linkColor,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 18, color: linkColor),
            ],
          ),
        ),
        ?street,
      ],
    ),
  );
}

/// This house's alarm is still open: the way back to its status, or to cancel
/// it, after the alarm page was closed.
class _OwnAlarmCard extends StatelessWidget {
  const _OwnAlarmCard({required this.failed, required this.onTap});

  final bool failed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      key: const ValueKey<String>('home_own_alarm_card'),
      borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AppSurfaceCard(
        backgroundColor: AppColors.dangerSurface,
        borderColor: AppColors.dangerBorder,
        borderWidth: 1.5,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Icon(Icons.sos_rounded, size: 28, color: AppColors.dangerText),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    failed
                        ? context.l10n.sosHomeFailedTitle
                        : context.l10n.sosHomeActiveTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dangerText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    failed
                        ? context.l10n.sosHomeFailedHint
                        : context.l10n.sosHomeActiveHint,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.dangerText),
          ],
        ),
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

/// Shortcuts in one row: the complex's cash with its balance, then Info and
/// Rating as small tiles. Enlarged text gets one per row.
class _ShortcutBoard extends StatelessWidget {
  const _ShortcutBoard({
    required this.cashIdr,
    required this.onCashTap,
    required this.onInfoTap,
    required this.onRatingTap,
  });

  /// Null while no account is known: the tile then carries only its name.
  final int? cashIdr;
  final VoidCallback onCashTap;
  final VoidCallback onInfoTap;

  /// Null hides Rating: without a guard schedule there is nobody to rate.
  final VoidCallback? onRatingTap;

  static const double _gap = 8;
  static const double _smallTile = 72;

  @override
  Widget build(BuildContext context) {
    final balance = cashIdr;
    final rating = onRatingTap;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final oneRow = constraints.maxWidth / textScale >= 310;
        final cash = _ShortcutTile(
          key: const ValueKey<String>('quick_kas'),
          icon: Icons.account_balance_wallet_outlined,
          label: balance == null
              ? AppStrings.current.quickTileCash
              : context.l10n.cashBalanceLabel,
          value: balance == null ? null : RupiahFormatter.format(balance),
          onTap: onCashTap,
        );
        final small = <Widget>[
          _ShortcutTile(
            key: const ValueKey<String>('quick_info'),
            icon: Icons.info_outline_rounded,
            label: AppStrings.current.quickTileInfo,
            stacked: oneRow,
            onTap: onInfoTap,
          ),
          if (rating != null)
            _ShortcutTile(
              key: const ValueKey<String>('quick_rating'),
              icon: Icons.star_outline_rounded,
              label: AppStrings.current.quickTileRating,
              stacked: oneRow,
              onTap: rating,
            ),
        ];
        if (!oneRow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: <Widget>[cash, ...small],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: <Widget>[
              Expanded(child: cash),
              for (final tile in small)
                SizedBox(width: _smallTile * textScale, child: tile),
            ],
          ),
        );
      },
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.stacked = false,
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;

  /// Icon above the name, for the small square tiles.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final amount = value;
    final name = Text(
      label,
      maxLines: stacked ? 1 : null,
      style: TextStyle(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: amount == null ? AppColors.textPrimary : AppColors.textSecondary,
      ),
    );
    return AppSurfaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: stacked ? 4 : 12,
            vertical: 10,
          ),
          child: stacked
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(icon, size: 24, color: AppColors.primary),
                    const SizedBox(height: 2),
                    FittedBox(fit: BoxFit.scaleDown, child: name),
                  ],
                )
              : Row(
                  children: <Widget>[
                    AppTintedIcon(icon: icon, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          name,
                          if (amount != null)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                amount,
                                style: AppTypography.amount(
                                  fontSize: 18,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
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
