import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/hold_emergency_button.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// Main.dc.html: Warga Beranda with house dues hero card, live attendance-driven
/// guard card, 4 quick menu tiles, latest announcement, and 2s hold emergency button.
class WargaHomeView extends StatelessWidget {
  const WargaHomeView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  String _greetingForWib(DateTime nowWib) {
    final hour = nowWib.hour;
    if (hour < 11) return 'Selamat pagi,';
    if (hour < 15) return 'Selamat siang,';
    if (hour < 18) return 'Selamat sore,';
    return 'Selamat malam,';
  }

  @override
  Widget build(BuildContext context) {
    final house = repository.currentHouse;
    final currentMonth = BillingMonth.fromDateTime(repository.nowWib);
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
    final pendingGuest = repository.guestVisits
        .where((g) => g.targetHouseId == house.id)
        .toList();

    return WargaShell(
      nav: nav,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
        child: AppStaggeredColumn(
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _greetingForWib(repository.nowWib),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${repository.currentUser.fullName} · Rumah ${house.displayLabel}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${house.gang} · ${repository.config.complexName}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppPressable(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    nav.push(AppRoute.wargaPengumuman);
                  },
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppShadows.card,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.notifications_none_rounded,
                          size: 20,
                          color: AppColors.darkInk,
                        ),
                        if (unreadCount > 0)
                          Positioned(
                            top: 9,
                            right: 10,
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
                const SizedBox(width: 8),
                AppPressable(
                  key: const ValueKey<String>('home_profile_avatar'),
                  borderRadius: BorderRadius.circular(22),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    nav.push(AppRoute.wargaProfil);
                  },
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.brandGreenSoft,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.brandGreenTint),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      house.displayLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.brandGreen,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _DuesHeroCard(
              houseStatus: houseStatus,
              monthLabel: currentMonth.label,
              totalDueIdr: totalDueIdr,
              paidCount: progress.paidCount,
              activeHouseCount: progress.activeHouseCount,
              unpaidCount: progress.unpaidCount,
              onPayTap: () => nav.push(AppRoute.wargaBayar),
              onProgressTap: () => nav.push(AppRoute.wargaStatusRumah),
            ),
            const SizedBox(height: 14),
            _CurrentGuardCard(
              state: guardCard,
              onCallTap: () {
                HapticFeedback.lightImpact();
                final formattedPhone = AppInputValidators.formatIndonesianPhone(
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
              onInfoTap: () => nav.push(AppRoute.wargaInfo),
            ),
            if (pendingGuest.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              _GuestApprovalCard(
                guestName: pendingGuest.first.guestName,
                plate: pendingGuest.first.plateNormalized,
                isAllowed:
                    pendingGuest.first.status == GuestVisitStatus.allowed,
                onAllow: () {
                  HapticFeedback.lightImpact();
                  repository.allowGuestVisit(pendingGuest.first.id);
                },
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                _QuickTile(
                  key: const ValueKey<String>('quick_tagihan'),
                  icon: Icons.calendar_month_rounded,
                  label: 'Tagihan',
                  onTap: () => nav.push(AppRoute.wargaTagihan),
                ),
                const SizedBox(width: 8),
                _QuickTile(
                  key: const ValueKey<String>('quick_lapor'),
                  icon: Icons.photo_camera_outlined,
                  label: 'Lapor',
                  onTap: () => nav.push(AppRoute.wargaLapor),
                ),
                const SizedBox(width: 8),
                _QuickTile(
                  key: const ValueKey<String>('quick_kas'),
                  icon: Icons.trending_up_rounded,
                  label: 'Kas',
                  onTap: () => nav.push(AppRoute.wargaKas),
                ),
                const SizedBox(width: 8),
                _QuickTile(
                  key: const ValueKey<String>('quick_rating'),
                  icon: Icons.star_outline_rounded,
                  label: 'Rating',
                  onTap: () => nav.push(AppRoute.wargaRating),
                ),
              ],
            ),
            if (latestAnnouncement != null) ...<Widget>[
              const SizedBox(height: 14),
              AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const AppTintedIcon(
                          icon: Icons.campaign_rounded,
                          size: 32,
                          iconSize: 17,
                          borderRadius: 10,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            latestAnnouncement.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label:
                              latestAnnouncement.readHouseIds.contains(house.id)
                              ? 'Dibaca'
                              : 'Baru',
                          tone:
                              latestAnnouncement.readHouseIds.contains(house.id)
                              ? SemanticTone.neutral
                              : SemanticTone.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      latestAnnouncement.metaLine ?? latestAnnouncement.body,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Divider(),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: <Widget>[
                        TextButton(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            repository.markAnnouncementRead(
                              latestAnnouncement.id,
                            );
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Pengumuman ditandai sudah dibaca.',
                                  ),
                                ),
                              );
                          },
                          child: const Text('Tandai dibaca'),
                        ),
                        TextButton(
                          onPressed: () => nav.push(AppRoute.wargaPengumuman),
                          child: const Text('Semua pengumuman'),
                        ),
                        TextButton(
                          onPressed: () => nav.push(AppRoute.wargaInfo),
                          child: const Text('Info komplek →'),
                        ),
                      ],
                    ),
                  ],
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
    required this.unpaidCount,
    required this.onPayTap,
    required this.onProgressTap,
  });

  final BillStatus houseStatus;
  final String monthLabel;
  final int totalDueIdr;
  final int paidCount;
  final int activeHouseCount;
  final int unpaidCount;
  final VoidCallback onPayTap;
  final VoidCallback onProgressTap;

  @override
  Widget build(BuildContext context) {
    final isPaid = houseStatus == BillStatus.paid;
    final isPending = houseStatus == BillStatus.pendingVerification;
    final gradientColors = isPaid
        ? const <Color>[AppColors.brandGreen, AppColors.brandGreenDeep]
        : isPending
        ? const <Color>[Color(0xFFB7791F), Color(0xFF8C5A12)]
        : const <Color>[AppColors.dangerCard, AppColors.dangerCardDeep];
    final shadows = isPaid
        ? AppShadows.heroGreen
        : isPending
        ? AppShadows.heroAmber
        : AppShadows.heroCrimson;
    final mutedColor = isPaid
        ? AppColors.brandGreenTint
        : AppColors.dangerOnCardMuted;

    final ratio = activeHouseCount == 0
        ? 0.0
        : (paidCount / activeHouseCount).clamp(0.0, 1.0);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        boxShadow: shadows,
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -36,
            top: -36,
            child: IgnorePointer(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withAlpha(18),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Iuran $monthLabel',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: mutedColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: isPaid
                          ? 'Lunas'
                          : isPending
                          ? 'Menunggu'
                          : 'Belum bayar',
                      tone: isPaid
                          ? SemanticTone.success
                          : isPending
                          ? SemanticTone.warning
                          : SemanticTone.danger,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  isPaid
                      ? 'Iuran bulan ini lunas'
                      : isPending
                      ? 'Menunggu verifikasi bendahara'
                      : RupiahFormatter.format(totalDueIdr),
                  style: AppTypography.displayAmount(
                    fontSize: isPending ? 22 : 32,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isPaid
                      ? 'Terima kasih sudah menjaga komplek tetap aman & bersih.'
                      : isPending
                      ? 'Bukti transfer Anda sedang dicocokkan dengan mutasi rekening.'
                      : 'Rumah Anda termasuk $unpaidCount rumah yang belum bayar bulan ini.',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: mutedColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 16),
                InkWell(
                  key: const ValueKey<String>('home_all_houses_progress'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onProgressTap();
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '$paidCount dari $activeHouseCount rumah sudah lunas',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Lihat status',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: mutedColor,
                              decoration: TextDecoration.underline,
                              decorationColor: mutedColor,
                            ),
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
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: animatedRatio,
                              minHeight: 8,
                              backgroundColor: Colors.white.withAlpha(56),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (!isPaid) ...<Widget>[
                  const SizedBox(height: 16),
                  AppPrimaryButton(
                    key: const ValueKey<String>('home_bayar_btn'),
                    label: isPending
                        ? 'Lihat rincian tagihan'
                        : 'Bayar sekarang',
                    trailingIcon: Icons.arrow_forward_rounded,
                    backgroundColor: AppColors.accentGold,
                    foregroundColor: AppColors.accentGoldInk,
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
    required this.onInfoTap,
  });

  final GuardCurrentDisplayState state;
  final VoidCallback onCallTap;
  final VoidCallback onInfoTap;

  @override
  Widget build(BuildContext context) {
    final isEmergencyWeb = state.kind == GuardDisplayKind.webEmergencyMode;

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (!isEmergencyWeb) ...<Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.onlineDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  state.headline,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (state.badgeText != null)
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
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.brandGreenSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.brandGreenTint),
                ),
                alignment: Alignment.center,
                child: Text(
                  state.guardInitials ?? 'POS',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppColors.brandGreen,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      state.guardName ?? 'Koordinator Keamanan',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${state.subtitle} · ${AppInputValidators.formatIndonesianPhone(state.phoneToCall)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onInfoTap,
                tooltip: 'CCTV & Nomor Penting',
                icon: const Icon(
                  Icons.videocam_outlined,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message:
                    '${state.phoneLabel} (${AppInputValidators.formatIndonesianPhone(state.phoneToCall)})',
                child: AppPressable(
                  onTap: onCallTap,
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: AppColors.brandGreen,
                      shape: BoxShape.circle,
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
    return AppSurfaceCard(
      borderColor: isAllowed
          ? AppColors.successBorder
          : AppColors.warningBorder,
      backgroundColor: isAllowed ? AppColors.successBg : AppColors.warningBg,
      child: Row(
        children: <Widget>[
          Icon(
            isAllowed
                ? Icons.check_circle_rounded
                : Icons.person_pin_circle_outlined,
            color: isAllowed ? AppColors.successText : AppColors.warningText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  isAllowed ? 'Tamu diizinkan masuk' : 'Tamu di pos gerbang',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  plate != null ? '$guestName · Plat $plate' : guestName,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          if (!isAllowed)
            FilledButton(
              onPressed: onAllow,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.brandGreen,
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
        borderRadius: BorderRadius.circular(16),
        child: AppSurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          borderRadius: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppTintedIcon(icon: icon, size: 36, iconSize: 19),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.darkInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
