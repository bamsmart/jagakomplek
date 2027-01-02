import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/app_version.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';

/// Decides whether this Android install is too old to keep using.
///
/// Fails open: without internet, or when the server cannot answer, the app
/// stays usable, so a guard on an offline round is never locked out.
class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    required this.fetchMinBuild,
    Future<String> Function()? resolveVersion,
    DateTime Function()? clock,
  }) : _resolveVersion = resolveVersion ?? AppVersionInfo.resolve,
       _clock = clock ?? DateTime.now;

  static const Duration checkInterval = Duration(hours: 1);

  /// How long "Darurat" keeps the app open, so SOS is never out of reach.
  static const Duration emergencyPass = Duration(minutes: 15);

  /// Lowest allowed build, or null when it could not be read.
  final Future<int?> Function() fetchMinBuild;
  final Future<String> Function() _resolveVersion;
  final DateTime Function() _clock;

  bool _outdated = false;
  bool _checking = false;
  bool _disposed = false;
  DateTime? _lastAnswerAt;
  DateTime? _passUntil;
  Timer? _passTimer;

  bool get updateRequired {
    final pass = _passUntil;
    return _outdated && (pass == null || !_clock().isBefore(pass));
  }

  /// Asks the server at most once per [checkInterval]; while an update is
  /// required it asks every time, so lowering the limit frees the phone.
  Future<void> check() async {
    if (_checking || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final last = _lastAnswerAt;
    if (!_outdated &&
        last != null &&
        _clock().difference(last) < checkInterval) {
      return;
    }
    _checking = true;
    try {
      final minBuild = await fetchMinBuild();
      if (minBuild == null) return;
      final build = AppVersionInfo.buildNumberOf(await _resolveVersion());
      if (_disposed) return;
      _lastAnswerAt = _clock();
      _outdated = build != null && build < minBuild;
      notifyListeners();
    } on Object catch (err) {
      debugPrint('Cek versi minimal dilewati: ${err.runtimeType}');
    } finally {
      _checking = false;
    }
  }

  void openForEmergency() {
    _passUntil = _clock().add(emergencyPass);
    _passTimer?.cancel();
    _passTimer = Timer(emergencyPass, notifyListeners);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _passTimer?.cancel();
    super.dispose();
  }
}

/// Covers [child] with the update screen while an update is required. The
/// child stays alive underneath, so queued offline photos keep uploading and
/// nothing being typed is lost.
class AppUpdateGate extends StatelessWidget {
  const AppUpdateGate({
    super.key,
    required this.controller,
    required this.child,
  });

  final AppUpdateController? controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    if (controller == null) return child;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final blocked = controller.updateRequired;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ExcludeFocus(
              excluding: blocked,
              child: Offstage(offstage: blocked, child: child),
            ),
            if (blocked)
              UpdateRequiredView(onEmergency: controller.openForEmergency),
          ],
        );
      },
    );
  }
}

class UpdateRequiredView extends StatefulWidget {
  const UpdateRequiredView({super.key, required this.onEmergency});

  static const String storeUrl =
      'https://play.google.com/store/apps/details?id=com.yubana.jagakomplek';

  final VoidCallback onEmergency;

  @override
  State<UpdateRequiredView> createState() => _UpdateRequiredViewState();
}

class _UpdateRequiredViewState extends State<UpdateRequiredView> {
  bool _storeFailed = false;

  Future<void> _openStore() async {
    final opened = await ShareService.openUrl(UpdateRequiredView.storeUrl);
    if (mounted) setState(() => _storeFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      key: const ValueKey<String>('update_required_view'),
      color: AppColors.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(
                    Icons.system_update_rounded,
                    size: 64,
                    color: AppColors.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.updateRequiredTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.updateRequiredMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 28),
                  AppPrimaryButton(
                    key: const ValueKey<String>('update_required_store_btn'),
                    label: l10n.updateRequiredAction,
                    onPressed: () => unawaited(_openStore()),
                  ),
                  if (_storeFailed) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      l10n.updateRequiredStoreFailed,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.dangerText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextButton(
                    key: const ValueKey<String>('update_required_sos_btn'),
                    onPressed: widget.onEmergency,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.dangerText,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(
                      l10n.updateRequiredEmergency,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
