import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';

/// Catatan di atas tombol selfie: wajah tidak terbaca, dan jam HP yang salah.
class SelfieCheckNotes extends StatelessWidget {
  const SelfieCheckNotes({
    super.key,
    required this.noFace,
    required this.canUseAnyway,
    required this.flagged,
    required this.serverClock,
    required this.onUseAnyway,
  });

  final bool noFace;

  /// Sudah beberapa kali gagal; satpam boleh memakai fotonya.
  final bool canUseAnyway;

  /// Foto tanpa wajah yang tetap dipakai.
  final bool flagged;

  /// Jam server (WIB), hanya diisi bila jam HP berbeda.
  final DateTime? serverClock;
  final VoidCallback? onUseAnyway;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget note(String key, String text, Color color) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        key: ValueKey<String>(key),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: color,
          height: 1.4,
        ),
      ),
    );
    final clock = serverClock;
    return Column(
      children: <Widget>[
        if (clock != null)
          note(
            'clock_wrong_note',
            l10n.clockWrongNote(WibDateTime.formatClockZone(clock)),
            AppColors.warningText,
          ),
        if (noFace) ...<Widget>[
          note('selfie_no_face', l10n.selfieNoFace, AppColors.dangerText),
          if (canUseAnyway) ...<Widget>[
            TextButton(
              key: const ValueKey<String>('selfie_use_anyway'),
              onPressed: onUseAnyway,
              child: Text(l10n.selfieUseAnyway),
            ),
            note(
              'selfie_use_anyway_hint',
              l10n.selfieUseAnywayHint,
              AppColors.textSecondary,
            ),
          ],
        ],
        if (flagged)
          note('selfie_flagged', l10n.selfieFlaggedNote, AppColors.warningText),
      ],
    );
  }
}
