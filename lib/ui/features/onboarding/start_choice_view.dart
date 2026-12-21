import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_version_footer.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// "Baru pertama kali?": shown once a Google account is signed in but has no
/// complex yet. The person either makes a new complex (and becomes Ketua) or
/// opens the invite link they got from a pengurus.
class StartChoiceView extends StatelessWidget {
  const StartChoiceView({super.key, required this.nav});

  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.current;
    final session = AppSessionScope.maybeOf(context);
    final user = session?.cloudAuth?.currentFirebaseUser;
    final account = user?.email ?? user?.displayName;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: MobileResponsiveFrame(
          maxWidth: AppSpacing.formMaxWidth,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppSurfaceCard(
                    key: const ValueKey<String>('start_choice_card'),
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.iconPlate,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.apartment_rounded,
                              color: AppColors.iconPlateInk,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          s.firstTimeTitle,
                          style: TextStyle(
                            fontFamily: AppTypography.displayFont,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.firstTimeSubtitle,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 20),
                        AppPrimaryButton(
                          key: const ValueKey<String>('start_create_btn'),
                          label: s.createComplex,
                          icon: Icons.add_home_work_outlined,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            nav.push(AppRoute.createComplex);
                          },
                        ),
                        const SizedBox(height: 10),
                        AppSecondaryButton(
                          key: const ValueKey<String>('start_join_btn'),
                          label: s.joinComplex,
                          icon: Icons.link_rounded,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            nav.push(AppRoute.joinInvite);
                          },
                        ),
                        if (account != null) ...<Widget>[
                          const SizedBox(height: 16),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  'Masuk sebagai $account',
                                  key: const ValueKey<String>(
                                    'start_account_text',
                                  ),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const ValueKey<String>(
                                  'start_sign_out_btn',
                                ),
                                onPressed: () =>
                                    unawaited(session?.signOutCloud()),
                                child: const Text('Ganti akun'),
                              ),
                            ],
                          ),
                        ] else if (session == null ||
                            session.cloudAuth == null) ...<Widget>[
                          const SizedBox(height: 8),
                          TextButton(
                            key: const ValueKey<String>('start_back_btn'),
                            onPressed: () {
                              if (!nav.pop()) nav.go(AppRoute.login);
                            },
                            child: const Text('Kembali ke layar masuk'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const AppVersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
