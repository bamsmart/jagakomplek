import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';

/// Selfie absen terbaru untuk diperiksa pengurus, terletak di atas daftar
/// satpam supaya mudah dibandingkan dengan foto profilnya.
class RecentCheckInSelfies extends StatelessWidget {
  const RecentCheckInSelfies({super.key, required this.repository});

  final KomplekRepository repository;

  static const int _maxItems = 10;

  @override
  Widget build(BuildContext context) {
    final guards = <String, GuardProfile>{
      for (final g in repository.guards) g.id: g,
    };
    final items =
        repository.attendances
            .where(
              (a) =>
                  guards.containsKey(a.guardId) &&
                  ((a.selfieUrl?.trim().isNotEmpty ?? false) ||
                      a.selfieBytes != null),
            )
            .toList()
          ..sort((a, b) => b.loginAtWib.compareTo(a.loginAtWib));
    if (items.isEmpty) return const SizedBox.shrink();
    final hint = TextStyle(
      fontSize: 14,
      color: AppColors.textSecondary,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppSurfaceCard(
        key: const ValueKey<String>('recent_check_in_selfies'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.l10n.selfieRecentTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(context.l10n.selfieRecentHint, style: hint),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final a in items.take(_maxItems))
                    _SelfieItem(attendance: a, guard: guards[a.guardId]!),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelfieItem extends StatelessWidget {
  const _SelfieItem({required this.attendance, required this.guard});

  final ShiftAttendance attendance;
  final GuardProfile guard;

  @override
  Widget build(BuildContext context) {
    final time = attendance.loginAtWib;
    final shown = WibDateTime.toDisplay(time);
    final when =
        '${shown.day}/${shown.month} ${WibDateTime.formatClockZone(time)}';
    return SizedBox(
      width: 104,
      child: Column(
        children: <Widget>[
          GuardPortrait(
            initials: guard.initials,
            photoBytes: attendance.selfieBytes,
            photoUrl: attendance.selfieUrl,
            bucketName: 'selfies',
            viewerTitle: guard.fullName,
            viewerSubtitle: when,
          ),
          const SizedBox(height: 6),
          Text(
            guard.fullName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          Text(
            when,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
