import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Shared opt-in card that requests OS/browser notification permission on user
/// tap and registers the device's FCM token in Supabase `push_tokens`.
///
/// Used across Warga (`W06`), Satpam / HP Pos (`S01`), and Pengurus settings
/// so every role—including paired guard post phones—can receive emergency and
/// operational push alerts.
class PushActivationCard extends StatefulWidget {
  const PushActivationCard({
    super.key,
    required this.session,
    this.description =
        'Aktifkan notifikasi supaya alarm darurat, status verifikasi iuran, dan jadwal patroli masuk langsung ke HP Anda.',
    this.successMessage =
        'Notifikasi perangkat aktif! Info darurat & iuran akan langsung masuk.',
  });

  final AppSession session;
  final String description;
  final String successMessage;

  @override
  State<PushActivationCard> createState() => _PushActivationCardState();
}

class _PushActivationCardState extends State<PushActivationCard> {
  bool _busy = false;

  Future<void> _activate() async {
    if (_busy) return;
    final cloudAuth = widget.session.cloudAuth;
    if (cloudAuth == null) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _busy = true);
    try {
      final res = await cloudAuth.pushService.requestPermissionAndRegister();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.isSuccess ? widget.successMessage : res.errorOrNull!.message,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _buildCard({required bool active}) {
    return AppSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StatusPill(
            label: active ? 'Notifikasi perangkat aktif' : 'Belum diaktifkan',
            tone: active ? SemanticTone.success : SemanticTone.warning,
            icon: active
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
          ),
          const SizedBox(height: 8),
          Text(
            widget.description,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          AppPrimaryButton(
            key: const ValueKey<String>('activate_push_btn'),
            label: _busy
                ? 'Mengaktifkan notifikasi...'
                : active
                ? 'Perbarui token notifikasi'
                : 'Aktifkan notifikasi di perangkat ini',
            icon: Icons.notifications_active_rounded,
            onPressed: _busy ? null : _activate,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pushService = widget.session.cloudAuth?.pushService;
    if (pushService == null) {
      return _buildCard(active: false);
    }
    return ValueListenableBuilder<String?>(
      valueListenable: pushService.tokenListenable,
      builder: (context, token, _) {
        final active = token != null && token.isNotEmpty;
        return _buildCard(active: active);
      },
    );
  }
}
