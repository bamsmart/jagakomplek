import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// `/memuat`: shown while a saved Google session is restored. The session
/// opens the right screen (komplek, persetujuan, undangan, or Masuk) once the
/// server profile is known, so no role home screen ever flashes first.
class SessionLoadingView extends StatefulWidget {
  const SessionLoadingView({super.key, required this.nav});

  final AppNavigationController nav;

  /// After this long without a result, the screen offers a retry.
  static const Duration slowAfter = Duration(seconds: 15);

  @override
  State<SessionLoadingView> createState() => _SessionLoadingViewState();
}

class _SessionLoadingViewState extends State<SessionLoadingView> {
  Timer? _slowTimer;
  bool _isSlow = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _armSlowTimer();
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    // Single-flight: joins a restore already started by app start-up or the
    // auth listener instead of running a second one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || session.isRestoringCloudSession) return;
      if (session.restoreError != null) return;
      unawaited(session.restoreCloudSession());
    });
  }

  void _armSlowTimer() {
    _slowTimer?.cancel();
    _isSlow = false;
    _slowTimer = Timer(SessionLoadingView.slowAfter, () {
      if (mounted) setState(() => _isSlow = true);
    });
  }

  void _retry(AppSession session) {
    setState(_armSlowTimer);
    unawaited(session.restoreCloudSession());
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSessionScope.maybeOf(context);
    return Scaffold(
      key: const ValueKey<String>('session_loading_view'),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: MobileResponsiveFrame(
          maxWidth: AppSpacing.formMaxWidth,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: session == null
                ? const Center(child: CircularProgressIndicator())
                : AnimatedBuilder(
                    animation: session,
                    builder: (context, _) => _body(session),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _body(AppSession session) {
    final error = session.isRestoringCloudSession ? null : session.restoreError;
    final showRetry = error != null || _isSlow;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (error == null)
          const Center(
            child: SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          )
        else
          Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: AppColors.dangerBorder,
          ),
        const SizedBox(height: 20),
        Text(
          error == null ? 'Menyiapkan data komplek…' : 'Data belum bisa dimuat',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          error?.message ??
              (_isSlow
                  ? 'Masih memuat. Periksa sinyal internet, lalu coba lagi.'
                  : 'Sebentar, sedang memeriksa akun dan komplek Anda.'),
          key: const ValueKey<String>('session_loading_message'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        if (showRetry) ...<Widget>[
          const SizedBox(height: 20),
          AppPrimaryButton(
            key: const ValueKey<String>('session_loading_retry_btn'),
            label: 'Coba lagi',
            icon: Icons.refresh_rounded,
            onPressed: () => _retry(session),
          ),
          const SizedBox(height: 10),
          AppSecondaryButton(
            key: const ValueKey<String>('session_loading_signout_btn'),
            label: 'Keluar dan masuk dengan akun lain',
            icon: Icons.logout_rounded,
            onPressed: () => unawaited(session.signOutCloud()),
          ),
        ],
      ],
    );
  }
}
