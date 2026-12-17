import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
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

/// Compact dismissible prompt shown on Home / Action Center screens when a
/// signed-in production user has not yet registered a push token on this device.
class PushOptInBanner extends StatefulWidget {
  const PushOptInBanner({
    super.key,
    this.title = 'Notifikasi belum aktif di perangkat ini',
    this.description =
        'Aktifkan agar alarm darurat, status iuran, dan persetujuan masuk langsung ke HP Anda.',
    this.successMessage =
        'Notifikasi perangkat aktif! Info penting akan langsung masuk.',
    this.margin = EdgeInsets.zero,
  });

  final String title;
  final String description;
  final String successMessage;
  final EdgeInsetsGeometry margin;

  @visibleForTesting
  static void resetDismissedForTest() {
    _PushOptInBannerState._cachedDismissed = null;
  }

  @override
  State<PushOptInBanner> createState() => _PushOptInBannerState();
}

class _PushOptInBannerState extends State<PushOptInBanner> {
  static const String _dismissedPrefKey = 'jk_push_banner_dismissed_v1';
  static bool? _cachedDismissed;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_cachedDismissed == null) {
      unawaited(_loadDismissed());
    }
  }

  Future<void> _loadDismissed() async {
    var dismissed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      dismissed = prefs.getBool(_dismissedPrefKey) ?? false;
    } catch (_) {
      dismissed = false;
    }
    _cachedDismissed = dismissed;
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _dismiss() async {
    unawaited(HapticFeedback.selectionClick());
    _cachedDismissed = true;
    if (mounted) {
      setState(() {});
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dismissedPrefKey, true);
    } catch (_) {
      // Safe when SharedPreferences is unavailable.
    }
  }

  Future<void> _activate(AppSession session) async {
    if (_busy) return;
    final cloudAuth = session.cloudAuth;
    if (cloudAuth == null) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _busy = true);
    try {
      final res = await cloudAuth.pushService.requestPermissionAndRegister();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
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

  @override
  Widget build(BuildContext context) {
    final session = AppSessionScope.maybeOf(context);
    final pushService = session?.cloudAuth?.pushService;
    if (session == null ||
        pushService == null ||
        session.repository.isDemoMode ||
        _cachedDismissed != false) {
      return const SizedBox.shrink();
    }

    return ValueListenableBuilder<String?>(
      valueListenable: pushService.tokenListenable,
      builder: (context, token, _) {
        if (token != null && token.isNotEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: AppSurfaceCard(
            key: const ValueKey<String>('push_opt_in_banner'),
            borderColor: AppColors.primary.withAlpha(65),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const AppTintedIcon(
                      icon: Icons.notifications_active_outlined,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.description,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    TextButton(
                      key: const ValueKey<String>('push_banner_dismiss_btn'),
                      onPressed: _busy ? null : () => unawaited(_dismiss()),
                      child: const Text('Nanti'),
                    ),
                    FilledButton(
                      key: const ValueKey<String>('push_banner_activate_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      onPressed: _busy
                          ? null
                          : () => unawaited(_activate(session)),
                      child: Text(_busy ? 'Mengaktifkan...' : 'Aktifkan'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
