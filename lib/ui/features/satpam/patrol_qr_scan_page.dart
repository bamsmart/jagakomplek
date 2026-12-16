import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Full-screen QR scanner for a patrol post. Pops with the scanned text, or
/// the typed backup code, or null when the guard goes back.
class PatrolQrScanPage extends StatefulWidget {
  const PatrolQrScanPage({super.key});

  /// Tests replace the live camera with their own widget.
  @visibleForTesting
  static Widget Function(ValueChanged<String> onCode)? debugCameraOverride;

  static Future<String?> open(BuildContext context) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const PatrolQrScanPage()),
    );
  }

  @override
  State<PatrolQrScanPage> createState() => _PatrolQrScanPageState();
}

class _PatrolQrScanPageState extends State<PatrolQrScanPage> {
  MobileScannerController? _controller;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (PatrolQrScanPage.debugCameraOverride == null) {
      _controller = MobileScannerController(
        formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
        detectionSpeed: DetectionSpeed.noDuplicates,
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _finish(String value) {
    if (_done || !mounted) return;
    _done = true;
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop(value);
  }

  void _onDetect(BarcodeCapture capture) {
    for (final code in capture.barcodes) {
      final raw = code.rawValue;
      if (raw != null && raw.trim().isNotEmpty) {
        _finish(raw);
        return;
      }
    }
  }

  Future<void> _typeCode() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _ManualCodeDialog(),
    );
    if (code != null) _finish(code);
  }

  Widget _camera(BuildContext context) {
    final override = PatrolQrScanPage.debugCameraOverride;
    if (override != null) return override(_finish);
    return MobileScanner(
      controller: _controller,
      onDetect: _onDetect,
      errorBuilder: (context, _) => _CameraProblem(onTypeCode: _typeCode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: AppColors.darkInk,
      appBar: AppBar(
        backgroundColor: AppColors.darkInk,
        foregroundColor: Colors.white,
        title: AppBarTitle(
          l10n.qrScanTitle,
          style: const TextStyle(color: Colors.white),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.qrScanHint,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.r(20)),
                  child: ColoredBox(
                    color: Colors.black,
                    child: _camera(context),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AppSecondaryButton(
                key: const ValueKey<String>('qr_scan_type_code_btn'),
                label: l10n.qrScanTypeCode,
                icon: Icons.keyboard_alt_outlined,
                onPressed: _typeCode,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraProblem extends StatelessWidget {
  const _CameraProblem({required this.onTypeCode});

  final VoidCallback onTypeCode;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.no_photography_outlined,
              size: 44,
              color: AppColors.textOnDarkMuted,
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.qrScanCameraError,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManualCodeDialog extends StatefulWidget {
  const _ManualCodeDialog();

  @override
  State<_ManualCodeDialog> createState() => _ManualCodeDialogState();
}

class _ManualCodeDialogState extends State<_ManualCodeDialog> {
  final TextEditingController _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = PatrolQrCode.parse(_text.text);
    if (parsed == null || !parsed.isManualCode) {
      setState(() => _error = context.l10n.qrManualInvalid);
      return;
    }
    Navigator.of(context).pop(parsed.value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: AppDialogTitle(title: l10n.qrManualTitle),
      content: TextField(
        key: const ValueKey<String>('qr_manual_code_field'),
        controller: _text,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        maxLength: 9,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F\- ]')),
        ],
        decoration: InputDecoration(
          hintText: l10n.qrManualHint,
          errorText: _error,
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('qr_manual_code_submit'),
          onPressed: _submit,
          child: Text(l10n.qrManualUse),
        ),
      ],
    );
  }
}
