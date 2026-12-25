import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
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
    required this.onCallTap,
  });

  final GuardCurrentDisplayState state;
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
        ],
      ),
    );
  }
}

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
