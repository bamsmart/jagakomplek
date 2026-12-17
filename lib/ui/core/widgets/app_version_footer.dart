import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/app_version.dart';

/// Subtle app version footer shown at the bottom of onboarding and entry screens.
class AppVersionFooter extends StatefulWidget {
  const AppVersionFooter({
    super.key,
    this.padding = const EdgeInsets.only(top: 16, bottom: 4),
  });

  final EdgeInsetsGeometry padding;

  @override
  State<AppVersionFooter> createState() => _AppVersionFooterState();
}

class _AppVersionFooterState extends State<AppVersionFooter> {
  late final Future<String> _versionFuture = AppVersionInfo.resolve();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _versionFuture,
      initialData: AppVersionInfo.current,
      builder: (context, snapshot) {
        final version = snapshot.data ?? AppVersionInfo.current;
        final l10n =
            Localizations.of<AppLocalizations>(context, AppLocalizations) ??
            AppStrings.current.l10n;
        final label = l10n.appVersionLabel(version);
        return Padding(
          padding: widget.padding,
          child: Center(
            child: Text(
              label,
              key: const ValueKey<String>('app_version_footer'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textMuted,
              ),
            ),
          ),
        );
      },
    );
  }
}
