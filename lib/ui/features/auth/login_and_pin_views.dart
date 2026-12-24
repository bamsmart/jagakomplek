import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/clock_integrity.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/biometric_unlock_service.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/selfie_face_checker.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/check_in_point_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/firebase_options.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/app_version_footer.dart';
import 'package:jaga_komplek/ui/core/widgets/language_picker.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/privacy_policy_link.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/core/widgets/theme_signature.dart';
import 'package:jaga_komplek/ui/features/auth/check_in_point_card.dart';
import 'package:jaga_komplek/ui/features/auth/check_in_selfie_notes.dart';
import 'package:jaga_komplek/ui/features/auth/email_sign_in_dialog.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// W01-Masuk: Google login for residents/committee + Satpam PIN entry + quick demo switcher.
class LoginView extends StatefulWidget {
  const LoginView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  bool _signingIn = false;
  bool _emailSigningIn = false;
  String _lastEmail = '';

  KomplekRepository get repository => widget.repository;
  AppNavigationController get nav => widget.nav;

  Future<void> _handleGoogleSignIn() async {
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if ((!repository.isDemoMode || !BackendEnvironment.isDemoBuild) &&
        cloudAuth == null) {
      // Production build (DEMO_MODE=false) whose Firebase/Supabase bootstrap
      // was skipped: never pretend the Google sign-in worked.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(_cloudNotReadyMessage(session?.environment)),
        ),
      );
      return;
    }
    if (repository.isDemoMode || cloudAuth == null) {
      // Demo: act like a new Google account without a complex, so the whole
      // start flow (Buat komplek or Gabung) can be tried. The pilot roles
      // stay one tap away in the list below.
      nav.push(
        session?.pendingInviteCode != null
            ? AppRoute.joinInvite
            : AppRoute.startChoice,
      );
      return;
    }

    setState(() => _signingIn = true);
    try {
      final signInRes = await cloudAuth.signInWithGoogle();
      if (!mounted) return;
      if (signInRes.isFailure) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(signInRes.errorOrNull!.message)));
        return;
      }

      // The auth listener restores the session and opens the right screen
      // (komplek, undangan, persetujuan, or the start choice) exactly once.
      // Navigating here as well made Beranda flash before the real target.
      nav.go(AppRoute.loading);
      unawaited(session?.restoreCloudSession());
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  /// Email and password accounts are made by the app team in the Firebase
  /// console (Play Store reviewers), so this only signs in, never signs up.
  Future<void> _handleEmailSignIn() async {
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if (cloudAuth == null) return;
    final input = await showEmailSignInDialog(context, email: _lastEmail);
    if (input == null || !mounted) return;
    _lastEmail = input.email;
    setState(() => _emailSigningIn = true);
    try {
      final res = await cloudAuth.signInWithEmail(
        email: input.email,
        password: input.password,
      );
      if (!mounted) return;
      if (res.isFailure) {
        final err = res.errorOrNull!;
        final l10n = context.l10n;
        final message = switch (err.code) {
          FirebaseSupabaseSessionService.emailSignInWrongCode =>
            l10n.emailSignInWrong,
          FirebaseSupabaseSessionService.emailSignInTooManyCode =>
            l10n.emailSignInTooMany,
          FirebaseSupabaseSessionService.emailSignInDisabledCode =>
            l10n.emailSignInDisabled,
          _ => err.message,
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      nav.go(AppRoute.loading);
      unawaited(session?.restoreCloudSession());
    } finally {
      if (mounted) {
        setState(() => _emailSigningIn = false);
      }
    }
  }

  /// Email of the signed-in Google account when it has no complex yet (this
  /// screen then works as the start choice), else null.
  String? get _signedInEmail {
    final session = AppSessionScope.maybeOf(context);
    if (!_isCloudLogin || session == null || !session.isSignedIn) return null;
    final user = session.cloudAuth?.currentFirebaseUser;
    return user?.email ?? user?.displayName ?? 'akun Google';
  }

  bool get _isCloudLogin {
    final session = AppSessionScope.maybeOf(context);
    return !repository.isDemoMode && session?.cloudAuth != null;
  }

  /// A `/gabung/KODE` link opened before signing in: accept it here, then
  /// sign in with Google and continue to the invite.
  String? get _pendingInvite {
    final session = AppSessionScope.maybeOf(context);
    if (session == null || _signedInEmail != null) return null;
    return session.pendingInviteCode;
  }

  Future<void> _acceptPendingInvite() async {
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    session.inviteAcceptedBeforeSignIn = true;
    if (!_isCloudLogin || session.isSignedIn) {
      nav.push(AppRoute.joinInvite);
      return;
    }
    session.postLoginIntent = AppRoute.joinInvite;
    await _handleGoogleSignIn();
    if (!mounted) return;
    if (!session.isSignedIn) {
      session
        ..postLoginIntent = null
        ..inviteAcceptedBeforeSignIn = false;
    }
  }

  void _declinePendingInvite() {
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return;
    HapticFeedback.selectionClick();
    session
      ..pendingInviteCode = null
      ..inviteAcceptedBeforeSignIn = false;
    setState(() {});
  }

  /// Explains which build-time setting is missing so a test build on a
  /// physical phone points straight at the `.env` value to fix.
  static String _cloudNotReadyMessage(BackendEnvironment? env) {
    final missing = <String>[
      if (env == null || env.supabaseUrl.isEmpty) 'SUPABASE_URL',
      if (env == null || env.supabasePublishableKey.isEmpty)
        'SUPABASE_PUBLISHABLE_KEY',
      if (!DefaultFirebaseOptions.isCurrentPlatformConfigured)
        kIsWeb
            ? 'FIREBASE_PROJECT_ID / FIREBASE_MESSAGING_SENDER_ID / '
                  'FIREBASE_WEB_API_KEY / FIREBASE_WEB_APP_ID'
            : 'FIREBASE_PROJECT_ID / FIREBASE_MESSAGING_SENDER_ID / '
                  'FIREBASE_ANDROID_API_KEY / FIREBASE_ANDROID_APP_ID',
    ];
    if (missing.isEmpty) {
      return 'Server belum tersambung (Firebase/Supabase gagal dimulai). '
          'Cek koneksi internet lalu buka ulang aplikasi.';
    }
    // Nama pengaturan .env hanya berguna bagi pengembang; warga di versi
    // rilis cukup tahu langkah yang bisa mereka ambil.
    if (!kDebugMode) {
      return 'Aplikasi ini belum tersambung ke server. Perbarui aplikasi '
          'atau hubungi pengurus komplek.';
    }
    return 'Server belum tersambung. Isi di .env: ${missing.join(', ')}, '
        'lalu jalankan dengan --dart-define-from-file=.env.';
  }

  String _accountSubtitle(UserAccount account) {
    final house = account.houseIds.isEmpty
        ? ''
        : ' · Rumah ${account.houseIds.first.replaceAll('house_', '')}';
    if (account.hasCommitteeRole) {
      return 'Pengurus (${account.committeePositions.first.label})$house';
    }
    if (account.primaryRole == AppRole.satpam) {
      // The pilot demo seeds PIN 123456; new complexes get random PINs.
      return repository.joinCode == 'MELATI'
          ? 'Satpam · PIN demo 123456'
          : 'Satpam · PIN dari pengurus';
    }
    return 'Warga$house';
  }

  void _openAccount(UserAccount account) {
    if (account.primaryRole == AppRole.satpam) {
      repository.switchDemoAccount(account, mode: AppMode.warga);
      nav.push(AppRoute.satpamMasukShift);
    } else if (account.hasCommitteeRole) {
      repository.switchDemoAccount(account, mode: AppMode.pengurus);
      nav.go(AppRoute.pengurusDashboard);
    } else {
      repository.switchDemoAccount(account, mode: AppMode.warga);
      nav.go(AppRoute.wargaHome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = repository.demoAccounts;
    final s = AppStrings.current;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: MobileResponsiveFrame(
          maxWidth: AppSpacing.formMaxWidth,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _WelcomeHero(complexName: repository.config.complexName),
                const SizedBox(height: 16),
                if (!BackendEnvironment.isDemoBuild &&
                    AppSessionScope.maybeOf(context)?.cloudAuth ==
                        null) ...<Widget>[
                  AppSurfaceCard(
                    key: const ValueKey<String>('login_server_missing_card'),
                    borderColor: AppColors.dangerBorder,
                    child: Text(
                      _cloudNotReadyMessage(
                        AppSessionScope.maybeOf(context)?.environment,
                      ),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.dangerText,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_pendingInvite case final code?) ...<Widget>[
                  _PendingInviteCard(
                    code: code,
                    busy: _signingIn,
                    onAccept: () => unawaited(_acceptPendingInvite()),
                    onDecline: _declinePendingInvite,
                  ),
                  const SizedBox(height: 16),
                ],
                AppSurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        s.signInCardTitle,
                        style: TextStyle(
                          fontFamily: AppTypography.displayFont,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.signInCardSubtitle,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_signedInEmail case final email?) ...<Widget>[
                        _SignedInBanner(
                          email: email,
                          onSignOut: () => unawaited(
                            AppSessionScope.maybeOf(context)?.signOutCloud(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        AppPrimaryButton(
                          key: const ValueKey<String>('login_continue_btn'),
                          label: context.l10n.next,
                          icon: Icons.arrow_forward_rounded,
                          // The session decides: own complex, invite,
                          // waiting approval, or "Baru pertama kali?".
                          onPressed: () {
                            final session = AppSessionScope.maybeOf(context);
                            if (session == null) {
                              nav.go(AppRoute.startChoice);
                              return;
                            }
                            nav.go(AppRoute.loading);
                            unawaited(session.restoreCloudSession());
                          },
                        ),
                      ] else
                        AppPrimaryButton(
                          key: const ValueKey<String>('login_google_btn'),
                          label: _signingIn
                              ? s.signingInGoogle
                              : s.signInGoogle,
                          leading: const _GoogleMark(),
                          onPressed: _signingIn || _emailSigningIn
                              ? null
                              : _handleGoogleSignIn,
                        ),
                      if (_isCloudLogin && _signedInEmail == null) ...<Widget>[
                        const SizedBox(height: 4),
                        TextButton(
                          key: const ValueKey<String>('login_email_btn'),
                          onPressed: _signingIn || _emailSigningIn
                              ? null
                              : () => unawaited(_handleEmailSignIn()),
                          child: Text(
                            _emailSigningIn
                                ? context.l10n.emailSignInBusy
                                : context.l10n.emailSignInLink,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          const Expanded(child: Divider()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              s.orGuardDivider,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          const Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>('login_satpam_link'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            foregroundColor: AppColors.iconPlateInk,
                            side: AppSpacing.soft
                                ? BorderSide.none
                                : BorderSide(
                                    color: AppColors.border,
                                    width: 1.2,
                                  ),
                            textStyle: AppButtonStyles.buttonText(fontSize: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.buttonRadius,
                              ),
                            ),
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            final satpam = accounts.firstWhere(
                              (u) => u.primaryRole == AppRole.satpam,
                              orElse: () => accounts.last,
                            );
                            repository.switchDemoAccount(
                              satpam,
                              mode: AppMode.warga,
                            );
                            nav.push(AppRoute.satpamMasukShift);
                          },
                          icon: const Icon(Icons.badge_outlined, size: 18),
                          label: Text(s.guardShiftMode),
                        ),
                      ),
                    ],
                  ),
                ),
                // Trial roles exist only in demo builds, never in release.
                if (repository.isDemoMode &&
                    BackendEnvironment.isDemoBuild) ...<Widget>[
                  const SizedBox(height: 22),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Coba peran uji coba pilot',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const StatusPill(
                        label: 'Mode uji coba',
                        tone: SemanticTone.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final account in accounts) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppPressable(
                        key: ValueKey<String>('demo_account_${account.id}'),
                        borderRadius: BorderRadius.circular(
                          AppSpacing.cardRadius,
                        ),
                        onTap: () => _openAccount(account),
                        child: AppSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.iconPlate,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  account.fullName.characters
                                      .take(2)
                                      .toString()
                                      .toUpperCase(),
                                  style: TextStyle(
                                    fontFamily: AppTypography.labelFont,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppColors.iconPlateInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      account.fullName,
                                      style: TextStyle(
                                        fontFamily: AppTypography.displayFont,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _accountSubtitle(account),
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                const PrivacyPolicyLink(),
                const AppVersionFooter(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Signed in with Google but not yet in any complex: say who is signed in and
/// let them choose "Buat komplek" or "Gabung" below, or switch account.
class _SignedInBanner extends StatelessWidget {
  const _SignedInBanner({required this.email, required this.onSignOut});

  final String email;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('login_signed_in_banner'),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.verified_user_outlined, color: AppColors.successText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Masuk sebagai $email.',
              style: const TextStyle(fontSize: 14, height: 1.35),
            ),
          ),
          TextButton(onPressed: onSignOut, child: const Text('Ganti akun')),
        ],
      ),
    );
  }
}

/// An invite link was opened before signing in: accept (then Google sign-in
/// and the invite's own form) or decline it.
class _PendingInviteCard extends StatelessWidget {
  const _PendingInviteCard({
    required this.code,
    required this.busy,
    required this.onAccept,
    required this.onDecline,
  });

  final String code;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      key: const ValueKey<String>('login_invite_card'),
      padding: const EdgeInsets.all(18),
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.mail_outline_rounded, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Anda membuka link undangan',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Kode $code. Terima undangan ini untuk lanjut masuk dengan Google. '
            'Setelah masuk, nama komplek dan peran Anda tampil, lalu warga dan '
            'pengurus mendaftarkan data rumah, satpam membuat PIN.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          AppPrimaryButton(
            key: const ValueKey<String>('login_invite_accept_btn'),
            label: busy ? 'Membuka Google...' : 'Terima undangan',
            icon: Icons.check_rounded,
            onPressed: busy ? null : onAccept,
          ),
          const SizedBox(height: 8),
          AppSecondaryButton(
            key: const ValueKey<String>('login_invite_decline_btn'),
            label: 'Tolak',
            icon: Icons.close_rounded,
            onPressed: busy ? null : onDecline,
          ),
        ],
      ),
    );
  }
}

/// Dark brand card at the top of the sign-in screen.
class _WelcomeHero extends StatelessWidget {
  const _WelcomeHero({required this.complexName});

  final String complexName;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.current;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.darkInk,
        borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
        boxShadow: AppShadows.hero,
      ),
      child: Stack(
        children: <Widget>[
          const BrandRingsMotif(),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: AppColors.darkInkElevated,
                        borderRadius: BorderRadius.circular(AppSpacing.r(16)),
                        border: Border.all(color: AppColors.darkBorder),
                      ),
                      child: Icon(
                        Icons.shield_rounded,
                        color: AppColors.accent,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            complexName,
                            style: TextStyle(
                              color: AppColors.accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Jaga Komplek',
                            style: TextStyle(
                              fontFamily: AppTypography.displayFont,
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const CompactLanguageChipBar(onDarkBackground: true),
                const SizedBox(height: 14),
                Text(
                  s.loginTagline,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textOnDarkMuted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _HeroFeatureChip(
                      icon: Icons.verified_user_rounded,
                      label: 'Patroli live',
                    ),
                    _HeroFeatureChip(
                      icon: Icons.receipt_long_rounded,
                      label: 'Iuran transparan',
                    ),
                    _HeroFeatureChip(
                      icon: Icons.campaign_rounded,
                      label: 'Info warga',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroFeatureChip extends StatelessWidget {
  const _HeroFeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.darkInkElevated,
        borderRadius: BorderRadius.circular(AppSpacing.pill),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: AppColors.accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// White disc with a "G", in place of the Google logo artwork.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: const Text(
        'G',
        style: TextStyle(
          color: Color(0xFF1A56C4),
          fontSize: 15,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }
}

/// S01-Masuk-shift: Guard 6-digit PIN + mandatory selfie check-in.
class GuardShiftCheckInView extends StatefulWidget {
  const GuardShiftCheckInView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GuardShiftCheckInView> createState() => _GuardShiftCheckInViewState();
}

class _GuardShiftCheckInViewState extends State<GuardShiftCheckInView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _pairCodeController = TextEditingController();
  late String? _selectedGuardId =
      widget.repository.boundGuard?.id ?? widget.repository.currentGuard?.id;
  bool _selfieCaptured = false;
  bool _isCapturingSelfie = false;
  bool _isPairingPos = false;
  bool _waitingPosApproval = false;
  bool _isSubmitting = false;
  bool _cloudPosPaired = false;
  String? _pairedComplexName;
  Uint8List? _selfieBytes;
  CheckInSelfieTicket? _selfieTicket;

  /// Foto terakhir yang wajahnya tidak terbaca, belum dipakai.
  Uint8List? _noFacePhoto;
  int _noFaceTries = 0;
  bool _selfieFlagged = false;
  bool _pinVisible = false;
  String? _errorMessage;

  // Titik absen (0131). Server yang memutuskan; layar ini hanya menampilkan.
  CheckInPointStatus? _pointStatus;
  CheckInLocationResult? _locationResult;
  String? _locationErrorCode;
  bool _locationApproximate = false;
  bool _checkingLocation = false;
  Timer? _permitPoll;
  static const Duration _permitPollInterval = Duration(seconds: 10);

  /// Bila aturan titik absen tidak aktif, GPS yang lambat tidak boleh menahan
  /// satpam: cukup dicoba sebentar.
  static const Duration _optionalLocationTimeout = Duration(seconds: 6);

  // 1.9 / P3.2: sidik jari/wajah hanya di HP pribadi satpam (bukan HP pos).
  BiometricUnlockService get _biometric => BiometricUnlockService.instance;
  bool _biometricAvailable = false;
  bool _biometricPinSaved = false;
  bool _rememberWithBiometric = true;
  bool _usedBiometricPin = false;

  bool get _isPersonalPhone =>
      widget.repository.boundGuard != null &&
      !widget.repository.isGuardPostDevice;

  @override
  void initState() {
    super.initState();
    unawaited(_recoverLostSelfie());
    unawaited(_loadBiometricState());
    _checkAlreadyCheckedIn();
  }

  void _checkAlreadyCheckedIn() {
    final current = widget.repository.currentGuard;
    if (current != null &&
        widget.repository.activeAttendanceFor(current.id) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.nav.currentRoute == AppRoute.satpamMasukShift) {
          widget.nav.go(AppRoute.satpamHome);
        }
      });
    }
  }

  bool _prefilledPosCode = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefilledPosCode) return;
    _prefilledPosCode = true;
    unawaited(_loadPointStatus());
    // A `/pos/KODE` link opened from the committee phone's QR.
    final pending = AppSessionScope.maybeOf(context)?.pendingPosPairCode;
    if (pending != null && _pairCodeController.text.isEmpty) {
      _pairCodeController.text = pending;
    }
  }

  SupabaseRpcGateway? get _checkInGateway {
    if (widget.repository.isDemoMode) return null;
    // HP yang belum dipasangkan belum punya komplek, jadi belum ada aturan.
    if (widget.repository.boundGuard == null &&
        !widget.repository.isGuardPostDevice &&
        !_cloudPosPaired) {
      return null;
    }
    return AppSessionScope.maybeOf(context)?.cloudAuth?.rpcGateway;
  }

  /// Memuat aturan titik absen dan izin yang sedang berjalan. Gagal memuat
  /// tidak menghalangi apa pun: Mulai shift tetap diputuskan server.
  Future<void> _loadPointStatus({LocationFix? fix, String? error}) async {
    final rpc = _checkInGateway;
    if (rpc == null) return;
    final guardId = _selectedGuardId;
    final res = await rpc.checkInPointStatus(
      guardId: guardId,
      fix: fix,
      locationError: error,
    );
    if (!mounted || guardId != _selectedGuardId) return;
    final status = res.valueOrNull;
    if (status == null) {
      if (fix != null || error != null) {
        setState(() => _errorMessage = res.errorOrNull!.message);
      }
      return;
    }
    setState(() {
      _pointStatus = status;
      // Pengurus baru saja mematikan aturan: penolakan lama tidak berlaku.
      if (!status.required && !(_locationResult?.isFakeGps ?? false)) {
        _locationResult = null;
      }
      if (status.check case final check?) {
        // Nomor percobaan yang ditolak tetap disimpan supaya izin masih bisa
        // diminta setelah cek lokasi berikutnya juga gagal.
        final previousId = _locationResult?.checkId;
        _locationResult = check.ok || check.isFakeGps || previousId == null
            ? check
            : CheckInLocationResult(
                ok: false,
                required: check.required,
                code: check.code,
                message: check.message,
                checkId: previousId,
                pointName: check.pointName,
                distanceMeters: check.distanceMeters,
              );
      }
    });
    if (status.permit?.status == CheckInPermitStatus.pending) {
      _permitPoll ??= Timer.periodic(
        _permitPollInterval,
        (_) => unawaited(_loadPointStatus()),
      );
    } else {
      _permitPoll?.cancel();
      _permitPoll = null;
    }
  }

  /// Membaca GPS untuk absen. Kegagalan tidak dilempar: kodenya dikirim ke
  /// server, yang memutuskan apakah lokasi memang wajib.
  Future<LocationFix?> _readCheckInFix() async {
    LocationFix? fix;
    String? code;
    try {
      final reading = widget.repository.locationService.currentFix();
      fix = _pointStatus?.required == false
          ? await reading.timeout(_optionalLocationTimeout)
          : await reading;
    } on LocationException catch (e) {
      code = e.code;
    } on TimeoutException {
      code = 'GPS_ERROR';
    }
    if (mounted) {
      setState(() {
        _locationErrorCode = code;
        _locationApproximate = fix?.isApproximate ?? false;
      });
    }
    return fix;
  }

  Future<void> _checkMyLocation() async {
    if (_checkingLocation || _isSubmitting) return;
    setState(() {
      _checkingLocation = true;
      _errorMessage = null;
    });
    try {
      final fix = await _readCheckInFix();
      if (!mounted) return;
      await _loadPointStatus(fix: fix, error: _locationErrorCode);
    } finally {
      if (mounted) setState(() => _checkingLocation = false);
    }
  }

  Future<void> _openLocationSettings() async {
    await openLocationSettingsFor(
      _locationErrorCode == 'GPS_OFF' ? 'GPS_OFF' : 'GPS_DENIED',
    );
  }

  Future<void> _requestPermit() async {
    final checkId = _locationResult?.checkId;
    final rpc = _checkInGateway;
    if (checkId == null || rpc == null || _checkingLocation) return;
    final l10n = context.l10n;
    final reason = await askNote(
      context,
      title: l10n.apGuardAskTitle,
      message: l10n.apGuardAskBody,
      label: l10n.apGuardAskReason,
      confirmLabel: l10n.apGuardAskSend,
    );
    if (reason == null || !mounted) return;
    setState(() {
      _checkingLocation = true;
      _errorMessage = null;
    });
    try {
      final res = await rpc.requestCheckInPermit(
        checkId: checkId,
        reason: reason,
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _errorMessage = res.errorOrNull!.message);
      }
      await _loadPointStatus();
    } finally {
      if (mounted) setState(() => _checkingLocation = false);
    }
  }

  Future<void> _loadBiometricState() async {
    final guardId = widget.repository.boundGuard?.id;
    if (!_isPersonalPhone || guardId == null) return;
    final available = await _biometric.isAvailable();
    final saved = available && await _biometric.hasSavedPin(guardId);
    if (!mounted) return;
    setState(() {
      _biometricAvailable = available;
      _biometricPinSaved = saved;
    });
  }

  Future<void> _unlockWithBiometric() async {
    final guardId = _selectedGuardId;
    if (guardId == null || _isSubmitting) return;
    final pin = await _biometric.unlockPin(guardId);
    if (!mounted) return;
    if (pin == null) {
      setState(
        () => _errorMessage =
            'Sidik jari/wajah tidak dikenali. Coba lagi atau ketik PIN.',
      );
      return;
    }
    _pinController.text = pin;
    _usedBiometricPin = true;
    await _submit();
  }

  /// PIN tersimpan ternyata ditolak (diganti/direset koordinator): hapus
  /// supaya satpam mengetik PIN baru, lalu bisa menyimpannya lagi.
  Future<void> _forgetStalePin(String guardId) async {
    await _biometric.clear(guardId);
    if (!mounted) return;
    setState(() {
      _biometricPinSaved = false;
      _pinController.clear();
      _errorMessage =
          'PIN di sidik jari/wajah sudah tidak berlaku. Ketik PIN baru Anda.';
    });
  }

  static const Set<String> _pinErrorCodes = <String>{
    'WRONG_PIN',
    'INVALID_PIN',
    'INVALID_PIN_FORMAT',
    'PIN_LOCKED',
  };

  bool _isPinError(String? code) => _pinErrorCodes.contains(code);

  Future<void> _recoverLostSelfie() async {
    final prefs = await SharedPreferences.getInstance();
    final ticket = CheckInSelfieTicket.decode(
      prefs.getString(_selfieTicketPref),
    );
    final lost = await widget.repository.mediaOcrService.recoverLostPhoto();
    if (ticket != null) await _rememberTicket(null);
    if (!mounted || lost == null || lost.bytes.isEmpty) return;
    // Tanpa tiket, foto ini belum tentu selfie absen (bisa foto patroli).
    if (ticket == null && !widget.repository.isDemoMode) return;
    if (ticket != null) {
      setState(() => _selectedGuardId = ticket.guardId);
      unawaited(_loadPointStatus());
    }
    await _acceptSelfie(lost.bytes, ticket);
  }

  Future<void> _pairPosDevice() async {
    if (_isPairingPos) return;
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    if (session == null || cloudAuth == null) return;
    final code = OnboardingLinks.extractPosCode(_pairCodeController.text);
    if (code == null) {
      setState(
        () =>
            _errorMessage = 'Masukkan kode pemasangan HP pos dari HP pengurus.',
      );
      return;
    }

    setState(() {
      _isPairingPos = true;
      _errorMessage = null;
    });
    // Hold the session restore until the pairing is done (Tahap 3.1).
    session.beginPosPairing();
    var paired = false;
    try {
      final authRes = await cloudAuth.signInAsPosDevice();
      if (!mounted) return;
      if (authRes.isFailure) {
        setState(() => _errorMessage = authRes.errorOrNull!.message);
        return;
      }
      final anonUid = authRes.valueOrNull!.uid;
      final pairRes = await cloudAuth.rpcGateway.pairPosDevice(
        code: code,
        deviceFingerprint: anonUid,
      );
      if (!mounted) return;
      if (pairRes.isFailure) {
        setState(() => _errorMessage = pairRes.errorOrNull!.message);
        return;
      }
      // AB-11: HP baru aktif setelah pengurus menekan "Setujui HP ini".
      setState(() => _waitingPosApproval = true);
      final approvalError = await _waitForPosApproval(cloudAuth.rpcGateway);
      if (!mounted) return;
      setState(() => _waitingPosApproval = false);
      if (approvalError != null) {
        setState(() => _errorMessage = approvalError);
        return;
      }
      // Refresh Firebase custom claims so token gains `kind: "pos"` (F3.1).
      final claimRes = await cloudAuth.ensureSupabaseClaims(forceSync: true);
      if (!mounted) return;
      if (claimRes.isFailure) {
        setState(() => _errorMessage = claimRes.errorOrNull!.message);
        return;
      }
      paired = true;
      final pairedInfo = pairRes.valueOrNull!;
      setState(() {
        _cloudPosPaired = true;
        _pairedComplexName = pairedInfo.complexName;
        _pairCodeController.clear();
      });
      unawaited(_loadPointStatus());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'HP pos aktif untuk ${pairedInfo.complexName}. Memuat daftar satpam...',
          ),
        ),
      );
    } finally {
      // Loads the complex (guards, schedule) as the post phone; the screen is
      // rebuilt with the real guard list.
      await session.endPosPairing(paired: paired);
      if (mounted) {
        setState(() => _isPairingPos = false);
      }
    }
  }

  /// Menunggu pengurus menyetujui HP ini. Mengembalikan pesan bila gagal.
  Future<String?> _waitForPosApproval(SupabaseRpcGateway gateway) async {
    final l10n = context.l10n;
    final deadline = DateTime.now().add(PosApprovalWait.timeout);
    while (mounted && DateTime.now().isBefore(deadline)) {
      final res = await gateway.myPosPairingStatus();
      final status = res.valueOrNull;
      if (status == 'approved') return null;
      if (status == 'rejected') return l10n.posPairingRejected;
      if (status == 'expired' || status == 'none') {
        return l10n.posPairingTimedOut;
      }
      await Future<void>.delayed(PosApprovalWait.pollInterval);
    }
    return l10n.posPairingTimedOut;
  }

  static const String _selfieTicketPref = 'check_in_selfie_ticket_v1';

  /// Setelah gagal dua kali, satpam boleh memakai fotonya supaya tidak buntu
  /// (misalnya pos gelap); pengurus yang memeriksa.
  static const int _faceTriesBeforeOverride = 2;

  void _clearSelfie() {
    _selfieBytes = null;
    _selfieCaptured = false;
    _selfieTicket = null;
    _selfieFlagged = false;
    _noFacePhoto = null;
  }

  Future<void> _rememberTicket(CheckInSelfieTicket? ticket) async {
    final prefs = await SharedPreferences.getInstance();
    if (ticket == null) {
      await prefs.remove(_selfieTicketPref);
    } else {
      await prefs.setString(_selfieTicketPref, ticket.encode());
    }
  }

  Future<void> _captureSelfie() async {
    if (_isCapturingSelfie || _isSubmitting) return;
    final rpc = widget.repository.isDemoMode ? null : _checkInGateway;
    final guardId = _selectedGuardId;
    if (rpc != null && guardId == null) {
      setState(() => _errorMessage = context.l10n.selfiePickNameFirst);
      return;
    }
    setState(() {
      _isCapturingSelfie = true;
      _errorMessage = null;
    });
    try {
      CheckInSelfieTicket? ticket;
      if (rpc != null) {
        // Umur selfie dihitung server sejak sekarang, bukan dari jam HP.
        final res = await rpc.beginCheckInSelfie(guardId!);
        if (!mounted) return;
        // Pemeriksaan dimatikan pengurus: gagal mengambil tiket tidak
        // menghalangi selfie.
        if (res.isFailure && (_pointStatus?.selfieEnabled ?? true)) {
          setState(() => _errorMessage = res.errorOrNull!.message);
          return;
        }
        ticket = res.valueOrNull;
        if (ticket != null) {
          ServerClock.sync(ticket.issuedAtUtc);
        }
        await _rememberTicket(ticket);
      }
      final result = await widget.repository.mediaOcrService.capturePhoto(
        preferFrontCamera: true,
        maxDimension: DeviceMediaOcrService.patrolMaxDimension,
        jpegQuality: DeviceMediaOcrService.patrolJpegQuality,
      );
      if (rpc != null) await _rememberTicket(null);
      if (!mounted || result == null) return;
      await _acceptSelfie(result.bytes, ticket);
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.isPluginUnavailable && widget.repository.isDemoMode) {
          // Demo only (web/desktop without native camera).
          _selfieCaptured = true;
        } else {
          _errorMessage = e.message;
        }
      });
    } finally {
      if (mounted) setState(() => _isCapturingSelfie = false);
    }
  }

  Future<void> _acceptSelfie(
    Uint8List bytes,
    CheckInSelfieTicket? ticket,
  ) async {
    // Tanpa tiket berarti pemeriksaan selfie dimatikan atau belum ada.
    final hasFace = ticket == null
        ? null
        : await SelfieFaceChecker.instance.hasFace(bytes);
    if (!mounted) return;
    setState(() {
      _clearSelfie();
      _selfieTicket = ticket;
      if (hasFace == false) {
        _noFaceTries++;
        _noFacePhoto = bytes;
        return;
      }
      _noFaceTries = 0;
      _selfieBytes = bytes;
      _selfieCaptured = true;
    });
  }

  void _useSelfieWithoutFace() {
    setState(() {
      _selfieBytes = _noFacePhoto;
      _selfieCaptured = true;
      _selfieFlagged = true;
      _noFacePhoto = null;
    });
  }

  @override
  void dispose() {
    _permitPoll?.cancel();
    _pinController.dispose();
    _pairCodeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || _checkingLocation) return;
    if (!(_formKey.currentState?.validate() ?? true)) {
      return;
    }
    final guardId = _selectedGuardId;
    if (guardId == null) {
      setState(() => _errorMessage = 'Pilih nama Anda dulu.');
      return;
    }

    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;
    var cloudVerified = false;
    String? cloudAttendanceId;
    String? cloudAssignmentId;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      if (!_selfieCaptured || _selfieBytes == null) {
        setState(
          () => _errorMessage = 'Ambil foto selfie di pos terlebih dahulu.',
        );
        return;
      }
      setState(() {
        _isSubmitting = true;
        _errorMessage = null;
      });
      try {
        // Lokasi yang gagal atau palsu tetap dikirim: server menolaknya bila
        // perlu dan mencatat percobaannya untuk pengurus.
        final fix = await _readCheckInFix();
        if (!mounted) return;
        final clockSnap = ClockIntegrityMonitor.instance.capture();
        final ticket = _selfieTicket;
        // Tiket menjadi nama berkas dan nomor operasi: mencoba lagi setelah
        // sinyal putus tidak mengunggah atau mencatat dua kali.
        final opId =
            ticket?.id ??
            SupabaseDataGateway.normalizeOperationUuid(
              'checkin_${guardId}_${clockSnap.deviceWallTimeUtc.millisecondsSinceEpoch}',
            );
        if (ticket != null && _selfieFlagged) {
          final flagged = await cloudAuth.rpcGateway.flagCheckInSelfie(
            ticket.id,
          );
          if (!mounted) return;
          if (flagged.isFailure) {
            setState(() {
              if (flagged.errorOrNull!.code == 'SELFIE_REQUIRED') {
                _clearSelfie();
              }
              _errorMessage = flagged.errorOrNull!.message;
            });
            return;
          }
        }
        final uploadRes = await cloudAuth.storageService.uploadJpeg(
          bucket: StorageBuckets.selfies,
          complexId:
              session!.activeCloudComplexId ??
              widget.repository.config.complexId,
          objectName: '$opId.jpg',
          bytes: _selfieBytes!,
          timestampUtc: ticket?.issuedAtUtc ?? clockSnap.deviceWallTimeUtc,
        );
        if (!mounted) return;
        if (uploadRes.isFailure) {
          setState(() => _errorMessage = uploadRes.errorOrNull!.message);
          return;
        }

        final checkInRes = await cloudAuth.rpcGateway.guardCheckIn(
          guardId: guardId,
          pin: _pinController.text.trim(),
          selfieUrl: uploadRes.valueOrNull!,
          lat: fix?.latitude,
          lng: fix?.longitude,
          accuracyMeters: fix?.accuracyMeters,
          isMockLocation: fix?.isMocked,
          locationError: _locationErrorCode,
          clientOperationId: opId,
        );
        if (!mounted) return;
        if (checkInRes.isFailure) {
          final err = checkInRes.errorOrNull!;
          if (err.code == 'ALREADY_CHECKED_IN' ||
              err.message.contains('tercatat masuk')) {
            cloudVerified = true;
          } else {
            if (err.code == 'POS_REVOKED') {
              unawaited(session.handlePosDeviceRevoked(err.message));
            }
            if (_usedBiometricPin && _isPinError(err.code)) {
              _usedBiometricPin = false;
              await _forgetStalePin(guardId);
              return;
            }
            if (err is CheckInLocationException) {
              setState(() {
                _locationResult = err.result;
                _usedBiometricPin = false;
              });
              // Memuat nama titik dan izin yang mungkin sudah ada.
              await _loadPointStatus();
              return;
            }
            setState(() {
              // Selfie kedaluwarsa atau sudah dipakai: minta foto baru.
              if (err.code == 'SELFIE_REQUIRED') _clearSelfie();
              _errorMessage = err.message;
            });
            return;
          }
        } else {
          final outcome = checkInRes.valueOrNull!;
          cloudVerified = true;
          cloudAttendanceId = outcome.attendanceId;
          cloudAssignmentId = outcome.assignmentId;
          if (outcome.serverTime case final serverTime?) {
            ServerClock.sync(serverTime);
          }
        }
      } finally {
        if (mounted) {
          setState(() => _isSubmitting = false);
        }
      }
    }

    if (!cloudVerified && !widget.repository.isDemoMode) {
      // A real complex without a server connection: a shift started on this
      // phone only would not count for attendance or pay.
      setState(() => _errorMessage = BackendEnvironment.serverNotReadyMessage);
      return;
    }

    final result = widget.repository.startGuardShift(
      guardId: guardId,
      enteredPin: _pinController.text.trim(),
      selfieCaptured: _selfieCaptured,
      selfieBytes: _selfieBytes,
      skipLocalPinCheck: cloudVerified,
      serverAttendanceId: cloudAttendanceId,
      serverAssignmentId: cloudAssignmentId,
    );
    if (result.isFailure) {
      if (_usedBiometricPin && _isPinError(result.errorOrNull!.code)) {
        _usedBiometricPin = false;
        await _forgetStalePin(guardId);
        return;
      }
      setState(() => _errorMessage = result.errorOrNull!.message);
      return;
    }
    if (_isPersonalPhone &&
        _biometricAvailable &&
        _rememberWithBiometric &&
        !_usedBiometricPin) {
      // PIN baru saja terbukti benar; simpan untuk dibuka biometrik nanti.
      unawaited(
        _biometric.savePin(guardId: guardId, pin: _pinController.text.trim()),
      );
    }
    _usedBiometricPin = false;
    setState(() => _errorMessage = null);
    final isResume = cloudVerified && cloudAttendanceId == null;
    unawaited(
      Future<void>.microtask(() {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isResume
                  ? 'Anda sudah tercatat masuk pada shift ini. Selamat bertugas!'
                  : 'Shift dimulai. Selamat bertugas di pos!',
            ),
          ),
        );
      }),
    );
    widget.nav.go(AppRoute.satpamHome);
  }

  @override
  Widget build(BuildContext context) {
    final bound = widget.repository.boundGuard;
    // A personal phone only ever shows its owner; the post phone lists all.
    final guards = bound != null
        ? <GuardProfile>[bound]
        : widget.repository.guards.where((g) => g.isActive).toList();
    final selectedId = _selectedGuardId;
    final isPosReady = _cloudPosPaired || widget.repository.isGuardPostDevice;
    final deviceLabel = bound != null
        ? 'HP pribadi ${bound.fullName}'
        : isPosReady
        ? (_pairedComplexName != null
              ? 'HP Pos ${_pairedComplexName!}'
              : 'HP Pos Komplek Terdaftar')
        : 'HP ini belum dijadikan HP pos';
    final showCloudPosPairingCard =
        !widget.repository.isDemoMode &&
        AppSessionScope.maybeOf(context)?.cloudAuth != null &&
        bound == null &&
        !isPosReady;
    final pinRecord = selectedId == null
        ? null
        : widget.repository.pinAuthService.recordFor(selectedId);
    final assignment = selectedId == null
        ? null
        : widget.repository.checkInAssignmentFor(selectedId);
    final shiftTitle = selectedId == null
        ? 'Pilih nama Anda di bawah'
        : assignment == null
        ? 'Belum ada jadwal Anda saat ini'
        : '${assignment.shiftConfig.label} · ${WibDateTime.formatClock(assignment.startWib)}–${WibDateTime.formatClock(assignment.endWib)} WIB';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 4,
        title: AppBarTitle(context.l10n.guardCheckInTitle),
        leading: AppRoundBackButton(
          onPressed: () {
            if (!widget.nav.pop()) {
              widget.nav.go(AppRoute.login);
            }
          },
        ),
      ),
      body: MobileResponsiveFrame(
        maxWidth: AppSpacing.formMaxWidth,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.darkInk,
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                  boxShadow: AppShadows.hero,
                ),
                child: Stack(
                  children: <Widget>[
                    const BrandRingsMotif(),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          StatusPill(
                            label: deviceLabel,
                            tone:
                                bound != null ||
                                    widget.repository.isGuardPostDevice
                                ? SemanticTone.success
                                : SemanticTone.warning,
                            icon: Icons.verified_user_outlined,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            shiftTitle,
                            style: TextStyle(
                              fontFamily: AppTypography.displayFont,
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Minimal 3 ronde patroli (setiap 3 jam · toleransi 15 mnt)',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textOnDarkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (showCloudPosPairingCard) ...<Widget>[
                AppSurfaceCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const _FieldLabel('Pasangkan HP pos dengan kode QR'),
                      const SizedBox(height: 4),
                      Text(
                        'Minta pengurus membuka HP pos & satpam, lalu Buat kode QR HP pos. Pindai QR itu dengan kamera HP ini, atau ketik kodenya di sini.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey<String>('pos_pair_code_field'),
                        controller: _pairCodeController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: context.l10n.fieldPosQrCode,
                          hintMaxLines: 2,
                          hintText: context.l10n.hintInviteCode,
                          prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_waitingPosApproval) ...<Widget>[
                        _PosWaitingApprovalNote(
                          key: const ValueKey<String>('pos_waiting_approval'),
                          title: context.l10n.posWaitingApprovalTitle,
                          body: context.l10n.posWaitingApprovalBody,
                        ),
                        const SizedBox(height: 12),
                      ],
                      AppPrimaryButton(
                        key: const ValueKey<String>('pair_pos_submit_btn'),
                        label: _isPairingPos
                            ? 'Memasangkan HP pos...'
                            : 'Aktifkan HP pos',
                        icon: Icons.verified_user_outlined,
                        onPressed: _isPairingPos ? null : _pairPosDevice,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              AppSurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _FieldLabel(
                      bound != null ? 'Satpam di HP ini' : 'Pilih nama satpam',
                    ),
                    const SizedBox(height: 10),
                    if (guards.isEmpty)
                      Text(
                        showCloudPosPairingCard
                            ? 'Nama satpam muncul setelah HP ini dipasangkan sebagai HP pos dengan kode QR di atas.'
                            : 'Belum ada satpam terdaftar. Pengurus cukup menambah nama satpam di menu Satpam, lalu PIN dibuat otomatis.',
                        key: const ValueKey<String>('checkin_no_guards'),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const gap = 10.0;
                        final w = (constraints.maxWidth - gap) / 2;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: guards.map((g) {
                            return SizedBox(
                              width: w,
                              child: _GuardNameOption(
                                name: g.fullName,
                                selected: g.id == _selectedGuardId,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    // Selfie milik satpam yang dipilih tadi.
                                    if (g.id != _selectedGuardId) {
                                      _clearSelfie();
                                      _noFaceTries = 0;
                                    }
                                    _selectedGuardId = g.id;
                                    _errorMessage = null;
                                    // Hasil dan izin milik satpam sebelumnya.
                                    _locationResult = null;
                                    _pointStatus = null;
                                  });
                                  unawaited(_loadPointStatus());
                                },
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    if (selectedId != null &&
                        widget.repository.activeAttendanceFor(selectedId) !=
                            null) ...<Widget>[
                      AppSurfaceCard(
                        key: const ValueKey<String>(
                          'guard_already_checked_in_card',
                        ),
                        backgroundColor: AppColors.successBg,
                        borderColor: AppColors.successBorder,
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.check_circle_outline_rounded,
                              color: AppColors.successText,
                              size: 24,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    'Anda sudah tercatat masuk pada shift ini',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.successText,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Shift sedang aktif di pos. Masukkan PIN Anda untuk melanjutkan.',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (selectedId ==
                                widget.repository.currentGuard?.id) ...<Widget>[
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 120,
                                child: AppPrimaryButton(
                                  key: const ValueKey<String>(
                                    'go_to_satpam_home_btn',
                                  ),
                                  label: 'Ke beranda',
                                  height: 38,
                                  onPressed: () {
                                    widget.nav.go(AppRoute.satpamHome);
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_isPersonalPhone &&
                        _biometricAvailable &&
                        _biometricPinSaved) ...<Widget>[
                      OutlinedButton.icon(
                        key: const ValueKey<String>('biometric_unlock_btn'),
                        onPressed: _isSubmitting ? null : _unlockWithBiometric,
                        icon: const Icon(Icons.fingerprint_rounded, size: 26),
                        label: const Text('Masuk pakai sidik jari / wajah'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          textStyle: AppButtonStyles.buttonText(fontSize: 16),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Selfie & lokasi di pos tetap wajib. Atau ketik PIN:',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const _FieldLabel('PIN 6 digit'),
                    const SizedBox(height: 8),
                    Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: TextFormField(
                        key: const ValueKey<String>('guard_pin_field'),
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        validator: AppInputValidators.validatePin,
                        obscureText: !_pinVisible,
                        maxLength: 6,
                        style: AppTypography.mono(
                          fontSize: 16,
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintMaxLines: 2,
                          hintText: context.l10n.hintEnterSixDigitPin,
                          hintStyle: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            letterSpacing: 0,
                          ),
                          counterText: '',
                          filled: true,
                          fillColor: AppColors.surfaceSubtle,
                          prefixIcon: const Icon(Icons.lock_outline, size: 20),
                          suffixIcon: IconButton(
                            tooltip: _pinVisible
                                ? 'Sembunyikan PIN'
                                : 'Tampilkan PIN',
                            onPressed: () =>
                                setState(() => _pinVisible = !_pinVisible),
                            icon: Icon(
                              _pinVisible
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 20,
                            ),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.buttonRadius,
                            ),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.buttonRadius,
                            ),
                            borderSide: BorderSide(color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.buttonRadius,
                            ),
                            borderSide: BorderSide(
                              color: AppColors.primary,
                              width: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (pinRecord != null && pinRecord.isLocked) ...<Widget>[
                      const SizedBox(height: 8),
                      const StatusPill(
                        label: 'PIN terkunci (5x salah) — hubungi koordinator',
                        tone: SemanticTone.danger,
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: _FieldLabel('Verifikasi selfie di pos'),
                        ),
                        StatusPill(
                          key: const ValueKey<String>('selfie_status_pill'),
                          label: _selfieCaptured
                              ? 'Selfie tersimpan'
                              : 'Wajib di pos',
                          tone: _selfieCaptured
                              ? SemanticTone.success
                              : SemanticTone.warning,
                          icon: _selfieCaptured
                              ? Icons.check_circle_outline
                              : Icons.shield_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DashedOutlineBox(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                      child: Column(
                        children: <Widget>[
                          _SelfieDisc(
                            bytes: _selfieBytes,
                            captured: _selfieCaptured,
                            onTap: _selfieBytes == null
                                ? null
                                : () => AppPhotoViewerDialog.show(
                                    context,
                                    items: <PhotoGalleryItem>[
                                      PhotoGalleryItem(
                                        title: 'Selfie masuk shift',
                                        subtitle:
                                            'Bukti kehadiran satpam di pos komplek',
                                        imageBytes: _selfieBytes,
                                        badgeLabel: 'Terlampir',
                                        accentIcon: Icons.camera_front_rounded,
                                      ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _selfieCaptured
                                ? 'Selfie masuk shift tersimpan'
                                : 'Ambil foto selfie di pos',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTypography.displayFont,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _selfieCaptured
                                ? 'Foto ini tampil di beranda warga selama Anda bertugas, supaya warga kenal wajah satpamnya.'
                                : 'Selfie wajib diambil langsung di pos menggunakan kamera depan.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (!_selfieCaptured) ...<Widget>[
                            const AppSurfaceCard(
                              padding: EdgeInsets.all(12),
                              child: Column(
                                children: <Widget>[
                                  _SelfieTip(
                                    icon: Icons.camera_front_outlined,
                                    text:
                                        'Gunakan kamera depan (tanpa unggah galeri)',
                                  ),
                                  SizedBox(height: 8),
                                  _SelfieTip(
                                    icon: Icons.wb_sunny_outlined,
                                    text:
                                        'Pastikan wajah terlihat jelas & cukup cahaya',
                                  ),
                                  SizedBox(height: 8),
                                  _SelfieTip(
                                    icon: Icons.visibility_outlined,
                                    text:
                                        'Lepas masker atau penutup wajah saat foto',
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          SelfieCheckNotes(
                            noFace: _noFacePhoto != null,
                            canUseAnyway:
                                _noFaceTries >= _faceTriesBeforeOverride,
                            flagged: _selfieFlagged,
                            serverClock: ServerClock.isDeviceClockWrong
                                ? widget.repository.nowWib
                                : null,
                            onUseAnyway: _isSubmitting
                                ? null
                                : _useSelfieWithoutFace,
                          ),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>('capture_selfie_btn'),
                              onPressed: _isCapturingSelfie
                                  ? null
                                  : _captureSelfie,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: AppColors.surface,
                                foregroundColor: AppColors.textPrimary,
                                side: BorderSide(color: AppColors.primary),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.buttonRadius,
                                  ),
                                ),
                                textStyle: AppButtonStyles.buttonText(
                                  fontSize: 14,
                                ),
                              ),
                              icon: const Icon(
                                Icons.camera_front_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _isCapturingSelfie
                                    ? 'Membuka kamera depan...'
                                    : _selfieCaptured
                                    ? 'Ambil ulang selfie'
                                    : 'Buka kamera depan',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    CheckInPointCard(
                      status: _pointStatus,
                      result: _locationResult,
                      isApproximate: _locationApproximate,
                      busy: _checkingLocation || _isSubmitting,
                      onCheck: () => unawaited(_checkMyLocation()),
                      onRequestPermit: () => unawaited(_requestPermit()),
                      onRefreshPermit: () => unawaited(_loadPointStatus()),
                      onOpenSettings:
                          !kIsWeb &&
                              (_locationErrorCode == 'GPS_OFF' ||
                                  _locationErrorCode == 'GPS_DENIED' ||
                                  _locationApproximate)
                          ? () => unawaited(_openLocationSettings())
                          : null,
                    ),
                    if (_errorMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      StatusPill(
                        label: _errorMessage!,
                        tone: SemanticTone.danger,
                      ),
                    ],
                    if (_isPersonalPhone &&
                        _biometricAvailable &&
                        !_biometricPinSaved) ...<Widget>[
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        key: const ValueKey<String>('biometric_remember_tile'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _rememberWithBiometric,
                        onChanged: (v) =>
                            setState(() => _rememberWithBiometric = v ?? false),
                        title: const Text(
                          'Lain kali masuk pakai sidik jari / wajah',
                          style: TextStyle(fontSize: 14),
                        ),
                        subtitle: const Text(
                          'PIN disimpan aman di HP ini saja.',
                          style: TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    AppPrimaryButton(
                      key: const ValueKey<String>('start_shift_btn'),
                      label: _isSubmitting
                          ? context.l10n.apStartingShift
                          : context.l10n.apStartShift,
                      icon: Icons.play_arrow_rounded,
                      onPressed: _isSubmitting ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );
  }
}

/// One guard name in the 2-column picker: outlined pill, filled when picked.
class _GuardNameOption extends StatelessWidget {
  const _GuardNameOption({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onPrimary : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      child: AppPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 46,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? AppColors.onPrimary.withValues(alpha: 0.16)
                      : AppColors.surfaceSubtle,
                ),
                child: selected
                    ? Icon(Icons.check_rounded, size: 15, color: fg)
                    : Text(
                        _initials(name),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _initials(String name) {
  final parts = name
      .split(' ')
      .where((p) => p.isNotEmpty && p.toLowerCase() != 'pak')
      .toList();
  if (parts.isEmpty) return name.isEmpty ? '?' : name[0].toUpperCase();
  return parts.first
      .substring(0, parts.first.length >= 2 ? 2 : 1)
      .toUpperCase();
}

/// Round selfie preview: the captured face, or a face glyph waiting for it.
class _SelfieDisc extends StatelessWidget {
  const _SelfieDisc({required this.bytes, required this.captured, this.onTap});

  final Uint8List? bytes;
  final bool captured;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = isDecodableImageBytes(bytes);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 112,
        height: 112,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              width: 112,
              height: 112,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: captured ? AppColors.successBorder : AppColors.border,
                  width: captured ? 2 : 1,
                ),
                boxShadow: AppShadows.card,
              ),
              child: hasPhoto
                  ? Image.memory(
                      bytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      cacheWidth: (120 * MediaQuery.devicePixelRatioOf(context))
                          .ceil(),
                    )
                  : Icon(
                      captured
                          ? Icons.how_to_reg_rounded
                          : Icons.face_retouching_natural_outlined,
                      size: 40,
                      color: captured
                          ? AppColors.successText
                          : AppColors.iconPlateInk,
                    ),
            ),
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: captured ? AppColors.successBorder : AppColors.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.surface, width: 2),
                ),
                child: Icon(
                  captured ? Icons.check_rounded : Icons.photo_camera_rounded,
                  size: 16,
                  color: captured ? Colors.white : AppColors.accentInk,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelfieTip extends StatelessWidget {
  const _SelfieTip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppTintedIcon(icon: icon, size: 28, iconSize: 15),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              text,
              style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
            ),
          ),
        ),
      ],
    );
  }
}

/// AB-11: waktu tunggu persetujuan pengurus untuk HP Pos baru.
abstract final class PosApprovalWait {
  /// Jeda antar-cek (bisa dipercepat di tes).
  static Duration pollInterval = const Duration(seconds: 3);

  /// Batas menunggu sebelum HP diminta memindai QR baru.
  static Duration timeout = const Duration(minutes: 10);
}

/// AB-11: catatan "menunggu persetujuan pengurus" di layar pemasangan HP Pos.
class _PosWaitingApprovalNote extends StatelessWidget {
  const _PosWaitingApprovalNote({
    super.key,
    required this.title,
    required this.body,
  });

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
