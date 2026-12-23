import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/check_in_point_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';

/// Kartu "Titik absen" di layar Masuk shift: di mana harus absen, hasil cek
/// jarak, dan jalan keluar bila lokasi bermasalah. Hanya menampilkan
/// keputusan server.
class CheckInPointCard extends StatelessWidget {
  const CheckInPointCard({
    super.key,
    required this.status,
    required this.result,
    required this.isApproximate,
    required this.busy,
    required this.onCheck,
    required this.onRequestPermit,
    required this.onRefreshPermit,
    this.onOpenSettings,
  });

  final CheckInPointStatus? status;

  /// Hasil terakhir: dari "Cek jarak saya" atau dari Mulai shift yang ditolak.
  final CheckInLocationResult? result;

  /// Izin lokasi Android masih "Perkiraan".
  final bool isApproximate;
  final bool busy;
  final VoidCallback onCheck;
  final VoidCallback onRequestPermit;
  final VoidCallback onRefreshPermit;

  /// Diisi bila masalahnya ada di pengaturan HP (GPS mati, izin ditolak).
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = this.status;
    final result = this.result;
    final required = (status?.required ?? false) || (result?.required ?? false);
    final failed = result != null && !result.ok;
    if (!required && !failed) return const SizedBox.shrink();

    final permit = status?.permit;
    final approved = permit?.status == CheckInPermitStatus.approved;
    final pending = permit?.status == CheckInPermitStatus.pending;
    final hint = TextStyle(
      fontSize: 14,
      color: AppColors.textSecondary,
      height: 1.4,
    );
    return AppSurfaceCard(
      key: const ValueKey<String>('check_in_point_card'),
      borderColor: approved || (result?.ok ?? false)
          ? AppColors.successBorder
          : failed
          ? AppColors.dangerText
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.place_rounded, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.apGuardTitle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final p
              in status?.points ?? <({String name, int radiusMeters})>[])
            Text(l10n.apGuardPoint(p.name, p.radiusMeters), style: hint),
          if (result?.ok ?? false) ...<Widget>[
            const SizedBox(height: 8),
            StatusPill(
              key: const ValueKey<String>('check_in_point_ok'),
              label: l10n.apGuardInside(
                formatMeters(result!.distanceMeters ?? 0),
                result.pointName ?? '',
              ),
              tone: SemanticTone.success,
            ),
          ],
          if (failed && (!approved || result.isFakeGps)) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              result.message ?? '',
              key: const ValueKey<String>('check_in_point_problem'),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.dangerText,
              ),
            ),
            if (isApproximate && !result.isFakeGps) ...<Widget>[
              const SizedBox(height: 4),
              Text(l10n.apGuardApproximate, style: hint),
            ],
            if (!result.isFakeGps && result.checkId == null) ...<Widget>[
              const SizedBox(height: 4),
              Text(l10n.apGuardPermitAfterTry, style: hint),
            ],
          ],
          if (approved) ...<Widget>[
            const SizedBox(height: 8),
            StatusPill(
              key: const ValueKey<String>('check_in_permit_approved'),
              label: permit!.validUntilUtc == null
                  ? l10n.apGuardPermitOk
                  : l10n.apGuardPermitOkUntil(
                      WibDateTime.formatClock(
                        WibDateTime.toWib(permit.validUntilUtc!),
                      ),
                    ),
              tone: SemanticTone.success,
            ),
          ] else if (pending) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.apGuardPermitWaiting,
                    key: const ValueKey<String>('check_in_permit_waiting'),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: AppColors.warningText,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : onRefreshPermit,
                  child: Text(l10n.apGuardPermitRefresh),
                ),
              ],
            ),
          ] else if (permit != null && failed) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              permit.status == CheckInPermitStatus.rejected
                  ? l10n.apGuardPermitRejected
                  : l10n.apGuardPermitExpired,
              key: const ValueKey<String>('check_in_permit_closed'),
              style: hint,
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: <Widget>[
              TextButton.icon(
                key: const ValueKey<String>('check_in_point_check_btn'),
                onPressed: busy ? null : onCheck,
                icon: const Icon(Icons.my_location_rounded, size: 18),
                label: Text(
                  busy
                      ? l10n.apReadingLocation
                      : failed
                      ? l10n.apGuardCheckAgain
                      : l10n.apGuardCheck,
                ),
              ),
              if (onOpenSettings != null)
                TextButton.icon(
                  key: const ValueKey<String>('check_in_point_settings_btn'),
                  onPressed: busy ? null : onOpenSettings,
                  icon: const Icon(Icons.settings_rounded, size: 18),
                  label: Text(l10n.apGuardOpenSettings),
                ),
              if (failed && result.canRequestPermit && !approved && !pending)
                TextButton.icon(
                  key: const ValueKey<String>('check_in_permit_btn'),
                  onPressed: busy ? null : onRequestPermit,
                  icon: const Icon(Icons.support_agent_rounded, size: 18),
                  label: Text(l10n.apGuardAskPermit),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
