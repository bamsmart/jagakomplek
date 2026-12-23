import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';

/// Opens the public privacy policy page in the browser.
Future<void> openPrivacyPolicy(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.privacyPolicyCopied;
  final opened = await ShareService.openUrl(OnboardingLinks.privacyPolicy);
  if (!opened) {
    messenger.showSnackBar(SnackBar(content: Text(copied)));
  }
}

/// Google Play meminta link kebijakan privasi juga ada di dalam aplikasi.
class PrivacyPolicyLink extends StatelessWidget {
  const PrivacyPolicyLink({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        key: const ValueKey<String>('privacy_policy_link'),
        style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
        onPressed: () => openPrivacyPolicy(context),
        child: Text(context.l10n.menuPrivacyPolicy),
      ),
    );
  }
}
