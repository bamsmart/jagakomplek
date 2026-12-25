import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_link_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_schedule_days.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// The guard on duty right now, with a call button, read from attendance.
///
/// Lives on the Info komplek page; Beranda shows it only when the post needs
/// attention (nobody at the post), so the home stays short on a normal day.
class GuardOnDutyCard extends StatelessWidget {
  const GuardOnDutyCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final state = repository.currentGuardDisplayState();
    return CurrentGuardCard(
      state: state,
      outlook: repository.guardDutyOutlook(),
      nowWib: repository.nowWib,
      onCallTap: () {
        HapticFeedback.lightImpact();
        unawaited(
          dialPhoneNumber(
            context,
            state.phoneToCall,
            state.guardName ?? context.l10n.securityCoordinator,
          ),
        );
      },
    );
  }
}

class CurrentGuardCard extends StatelessWidget {
  const CurrentGuardCard({
    super.key,
    required this.state,
    required this.outlook,
    required this.nowWib,
    required this.onCallTap,
  });

  final GuardCurrentDisplayState state;
  final GuardDutyOutlook outlook;
  final DateTime nowWib;
  final VoidCallback onCallTap;

  @override
  Widget build(BuildContext context) {
    final isEmergencyWeb = state.kind == GuardDisplayKind.webEmergencyMode;
    final isEmptyPost =
        state.kind == GuardDisplayKind.noGuardAssigned ||
        state.kind == GuardDisplayKind.gracePeriodTransition;
    final isHolding = state.kind == GuardDisplayKind.previousGuardHolding;
    final nobodyAssigned = state.kind == GuardDisplayKind.noGuardAssigned;
    final hasPhone = state.phoneToCall.trim().isNotEmpty;

    // An empty post must catch the eye: tinted card with a red outline.
    return AppSurfaceCard(
      backgroundColor: isEmptyPost ? AppColors.dangerSurface : null,
      borderColor: isEmptyPost ? AppColors.dangerBorder : null,
      borderWidth: isEmptyPost ? 1.5 : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // An empty post says so once, in the heading beside the icon.
          if (!isEmptyPost) ...<Widget>[
            Row(
              children: <Widget>[
                Container(
                  key: const Key('current_guard_status_dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isEmergencyWeb || isHolding
                        ? AppColors.warningBorder
                        : AppColors.onlineDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    state.headline,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isHolding)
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
          ],
          Row(
            children: <Widget>[
              if (isEmptyPost &&
                  state.guardName == null &&
                  state.guardPhotoBytes == null &&
                  (state.guardPhotoUrl == null ||
                      state.guardPhotoUrl!.trim().isEmpty))
                Container(
                  key: const Key('current_guard_portrait'),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.dangerCard,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.person_off_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                )
              else
                GuardPortrait(
                  key: const Key('current_guard_portrait'),
                  initials: state.guardInitials ?? 'POS',
                  photoBytes: state.guardPhotoBytes,
                  photoUrl: state.guardPhotoUrl,
                  bucketName: state.guardPhotoBucket,
                  fallbackBytes: state.guardProfilePhotoBytes,
                  fallbackUrl: state.guardProfilePhotoUrl,
                  size: 68,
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
                              ? state.headline
                              : 'Koordinator Keamanan'),
                      style: TextStyle(
                        fontFamily: AppTypography.displayFont,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: isEmptyPost ? AppColors.dangerText : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.kind == GuardDisplayKind.gracePeriodTransition
                          ? 'Pos kosong · ${state.subtitle}'
                          : nobodyAssigned
                          ? context.l10n.securityCoordinator
                          : state.subtitle,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    if (hasPhone)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppInputValidators.formatIndonesianPhone(
                            state.phoneToCall,
                          ),
                          style: AppTypography.mono(),
                        ),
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
              if (hasPhone) ...<Widget>[
                const SizedBox(width: 8),
                Tooltip(
                  message:
                      '${state.phoneLabel} (${AppInputValidators.formatIndonesianPhone(state.phoneToCall)})',
                  child: AppPressable(
                    key: const ValueKey<String>('guard_call_btn'),
                    onTap: onCallTap,
                    borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isEmptyPost
                            ? AppColors.dangerCard
                            : AppColors.action,
                        borderRadius: BorderRadius.circular(AppSpacing.r(12)),
                        border: AppSpacing.inkOutline,
                      ),
                      child: Icon(
                        Icons.call_rounded,
                        color: isEmptyPost ? Colors.white : AppColors.onAction,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (isEmptyPost && outlook.expected != null) ...<Widget>[
            const SizedBox(height: 14),
            _ExpectedGuard(turn: outlook.expected!),
          ],
          if (outlook.previous != null || outlook.next != null) ...<Widget>[
            const SizedBox(height: 14),
            Divider(
              height: 1,
              color: isEmptyPost
                  ? AppColors.dangerBorder.withAlpha(70)
                  : AppColors.border,
            ),
            const SizedBox(height: 12),
            _TurnsBeforeAndAfter(outlook: outlook, nowWib: nowWib),
          ],
        ],
      ),
    );
  }
}

/// The guard the schedule names for this moment, while the post is empty.
class _ExpectedGuard extends StatelessWidget {
  const _ExpectedGuard({required this.turn});

  final GuardDutyTurn turn;

  @override
  Widget build(BuildContext context) {
    final shift = turn.slot!.shiftConfig;
    return Container(
      key: const ValueKey<String>('guard_expected_now'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.r(14)),
        border: AppSpacing.inkOutline,
      ),
      child: Row(
        children: <Widget>[
          _TurnPortrait(turn.guard, size: 56),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.l10n.gdExpected,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dangerText,
                  ),
                ),
                Text(
                  turn.guard.fullName,
                  style: AppTypography.title(17, weight: FontWeight.w700),
                ),
                Text(
                  'Shift ${shift.label.toLowerCase()} · ${shift.timeRangeLabel}',
                  style: _quietStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Side by side; below each other when enlarged text needs the width.
class _TurnsBeforeAndAfter extends StatelessWidget {
  const _TurnsBeforeAndAfter({required this.outlook, required this.nowWib});

  final GuardDutyOutlook outlook;
  final DateTime nowWib;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final turns = <Widget>[
      if (outlook.previous case final turn?)
        _Turn(
          key: const ValueKey<String>('guard_previous'),
          label: l10n.gdPrevious,
          turn: turn,
          time: switch (turn) {
            GuardDutyTurn(:final endedAtWib?) => _onDay(
              context,
              endedAtWib,
              l10n.gdUntil(WibDateTime.formatClock(endedAtWib)),
            ),
            GuardDutyTurn(:final slot?, attended: true) => _slotTime(
              context,
              slot,
            ),
            GuardDutyTurn(:final slot?) => <String>[
              l10n.gdPlanned,
              ..._slotTime(context, slot),
            ],
            _ => const <String>[],
          },
        ),
      if (outlook.next case final turn?)
        _Turn(
          key: const ValueKey<String>('guard_next'),
          label: l10n.gdNext,
          turn: turn,
          time: _slotTime(context, turn.slot!),
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (turns.length == 1 || constraints.maxWidth / textScale < 280) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: turns,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: <Widget>[for (final t in turns) Expanded(child: t)],
        );
      },
    );
  }

  List<String> _slotTime(BuildContext context, ShiftAssignment slot) =>
      _onDay(context, slot.shiftDateWib, slot.shiftConfig.timeRangeLabel);

  /// [time], after the day it belongs to when that is not today.
  List<String> _onDay(BuildContext context, DateTime day, String time) {
    final days = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(nowWib.year, nowWib.month, nowWib.day)).inDays;
    return switch (days) {
      0 => <String>[time],
      -1 => <String>['${context.l10n.gdYesterday} ·', time],
      1 => <String>['${AppStrings.current.scheduleTomorrow} ·', time],
      _ => <String>['${GuardScheduleDays.formatDay(day)} ·', time],
    };
  }
}

class _Turn extends StatelessWidget {
  const _Turn({
    super.key,
    required this.label,
    required this.turn,
    required this.time,
  });

  final String label;
  final GuardDutyTurn turn;

  /// Pieces that stay whole when the line is too narrow for all of them.
  final List<String> time;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _TurnPortrait(turn.guard, size: 36),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: _quietStyle),
              Text(
                turn.guard.fullName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Wrap(
                spacing: 4,
                children: <Widget>[
                  for (final part in time) Text(part, style: _quietStyle),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TurnPortrait extends StatelessWidget {
  const _TurnPortrait(this.guard, {required this.size});

  final GuardProfile guard;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GuardPortrait(
      initials: guard.initials,
      photoBytes: guard.photoBytes,
      photoUrl: guard.photoUrl,
      bucketName: 'avatars',
      size: size,
      viewerTitle: guard.fullName,
    );
  }
}

TextStyle get _quietStyle => TextStyle(
  fontSize: 14,
  height: 1.35,
  color: AppColors.textSecondary,
  fontFeatures: AppTypography.tabular,
);

/// Who guards today and tomorrow (read only), so residents know the next
/// guard without asking. Shown only once a schedule is published.
///
/// One row per shift with both days side by side, so the shift names and
/// hours are written once instead of once per day.
class GuardScheduleTodayCard extends StatelessWidget {
  const GuardScheduleTodayCard({super.key, required this.repository});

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
