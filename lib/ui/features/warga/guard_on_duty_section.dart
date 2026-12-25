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
class GuardOnDutyCard extends StatefulWidget {
  const GuardOnDutyCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<GuardOnDutyCard> createState() => _GuardOnDutyCardState();
}

class _GuardOnDutyCardState extends State<GuardOnDutyCard> {
  /// Shifts change by the clock, without any new data arriving.
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final state = repository.currentGuardDisplayState();
    return CurrentGuardCard(
      state: state,
      outlook: repository.guardDutyOutlook(),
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
    required this.onCallTap,
  });

  final GuardCurrentDisplayState state;
  final GuardDutyOutlook outlook;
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
    final missing = nobodyAssigned ? outlook.expected : null;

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
          if (missing != null)
            _MissingGuard(
              headline: state.headline,
              guard: missing,
              shift: outlook.expectedSlot!.shiftConfig,
              onCallTap: hasPhone ? onCallTap : null,
            )
          else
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
                          color: isEmptyPost
                              ? Colors.white
                              : AppColors.onAction,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          if (outlook.previous != null || outlook.next != null) ...<Widget>[
            SizedBox(height: missing == null ? 12 : 4),
            Divider(
              height: 1,
              color: isEmptyPost
                  ? AppColors.dangerBorder.withAlpha(70)
                  : AppColors.border,
            ),
            const SizedBox(height: 10),
            _BeforeAndAfter(outlook),
          ],
        ],
      ),
    );
  }
}

/// Nobody at the post, though the schedule names a guard: who it should be,
/// and whom to call about it.
class _MissingGuard extends StatelessWidget {
  const _MissingGuard({
    required this.headline,
    required this.guard,
    required this.shift,
    required this.onCallTap,
  });

  final String headline;
  final GuardProfile guard;
  final ShiftConfig shift;

  /// Null while the complex has no coordinator number.
  final VoidCallback? onCallTap;

  @override
  Widget build(BuildContext context) {
    final onCall = onCallTap;
    return Row(
      key: const ValueKey<String>('guard_expected_now'),
      children: <Widget>[
        GuardPortrait(
          key: const Key('current_guard_portrait'),
          initials: guard.initials,
          photoBytes: guard.photoBytes,
          photoUrl: guard.photoUrl,
          bucketName: 'avatars',
          size: 60,
          viewerTitle: guard.fullName,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                headline,
                style: TextStyle(
                  fontFamily: AppTypography.displayFont,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: AppColors.dangerText,
                ),
              ),
              const SizedBox(height: 2),
              // The hours stay whole when the line is too narrow for both.
              Wrap(
                spacing: 6,
                children: <Widget>[
                  Text(
                    context.l10n.gdExpected(guard.fullName),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(shift.timeRangeLabel, style: _quietStyle),
                ],
              ),
              if (onCall != null)
                // Named: beside the guard's face a bare phone icon would seem
                // to call the guard. Its touch area is taller than it looks.
                OutlinedButton.icon(
                  key: const ValueKey<String>('guard_call_btn'),
                  onPressed: onCall,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.dangerText,
                    side: BorderSide(
                      color: AppColors.dangerBorder.withAlpha(110),
                    ),
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.call_rounded, size: 16),
                  label: Text(context.l10n.gdCallCoordinator),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One quiet line: « the guard before, the guard after ».
class _BeforeAndAfter extends StatelessWidget {
  const _BeforeAndAfter(this.outlook);

  final GuardDutyOutlook outlook;

  @override
  Widget build(BuildContext context) {
    final previous = outlook.previous;
    final next = outlook.next;
    return Row(
      children: <Widget>[
        Expanded(
          child: previous == null
              ? const SizedBox.shrink()
              : _side(
                  key: const ValueKey<String>('guard_previous'),
                  label: context.l10n.gdPrevious,
                  guard: previous,
                  children: <Widget>[
                    _arrow(Icons.keyboard_double_arrow_left_rounded),
                    _name(previous, TextAlign.start),
                  ],
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: next == null
              ? const SizedBox.shrink()
              : _side(
                  key: const ValueKey<String>('guard_next'),
                  label: context.l10n.gdNext,
                  guard: next,
                  children: <Widget>[
                    _name(next, TextAlign.end),
                    _arrow(Icons.keyboard_double_arrow_right_rounded),
                  ],
                ),
        ),
      ],
    );
  }

  /// The arrows carry the meaning on screen; [label] says it to a reader.
  Widget _side({
    required Key key,
    required String label,
    required GuardProfile guard,
    required List<Widget> children,
  }) => Semantics(
    key: key,
    label: '$label: ${guard.fullName}',
    excludeSemantics: true,
    child: Row(spacing: 4, children: children),
  );

  Widget _arrow(IconData icon) =>
      Icon(icon, size: 20, color: AppColors.textSecondary);

  Widget _name(GuardProfile guard, TextAlign align) => Expanded(
    child: Text(
      guard.fullName,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    ),
  );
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
                child: Text.rich(
                  TextSpan(
                    text: 'Jadwal satpam',
                    children: <InlineSpan>[
                      TextSpan(text: '  ${WibDateTime.zone}', style: headStyle),
                    ],
                  ),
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
                          TextSpan(text: '  ${s.timeRange}'),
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
