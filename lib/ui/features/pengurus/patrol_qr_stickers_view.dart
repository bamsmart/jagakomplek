import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/image_hasher.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_bar_title.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Committee page that shows each patrol post's QR sticker and backup code,
/// to print or screenshot and put up at the post.
class PatrolQrStickersView extends StatefulWidget {
  const PatrolQrStickersView({
    super.key,
    required this.repository,
    this.rpcGateway,
  });

  final KomplekRepository repository;

  /// Tests pass a gateway; the app uses the signed-in session's gateway.
  final SupabaseRpcGateway? rpcGateway;

  static Future<void> open(BuildContext context, KomplekRepository repo) {
    final rpc = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PatrolQrStickersView(repository: repo, rpcGateway: rpc),
      ),
    );
  }

  /// Sample stickers for the demo complex, which has no server.
  @visibleForTesting
  static List<CheckpointQrSticker> demoStickers(List<Checkpoint> checkpoints) {
    return <CheckpointQrSticker>[
      for (final cp in checkpoints)
        if (!Checkpoint.isWholeComplexId(cp.id))
          () {
            final token = ImageHasher.sha256Hex(
              Uint8List.fromList(utf8.encode('demo-qr:${cp.id}')),
            );
            return CheckpointQrSticker(
              checkpointId: cp.id,
              name: cp.name,
              qrPayload: 'jagakomplek:cp:${cp.id}:$token',
              manualCode: token.substring(0, 8).toUpperCase(),
            );
          }(),
    ];
  }

  @override
  State<PatrolQrStickersView> createState() => _PatrolQrStickersViewState();
}

class _PatrolQrStickersViewState extends State<PatrolQrStickersView> {
  List<CheckpointQrSticker>? _stickers;
  bool _loading = true;
  bool _failed = false;

  bool get _isDemo => widget.repository.isDemoMode || widget.rpcGateway == null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    if (_isDemo) {
      setState(() {
        _stickers = PatrolQrStickersView.demoStickers(
          widget.repository.checkpoints,
        );
        _loading = false;
      });
      return;
    }
    final res = await widget.rpcGateway!.listCheckpointQrCodes();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = res.isFailure;
      _stickers = res.valueOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stickers = _stickers ?? const <CheckpointQrSticker>[];
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(l10n.qrStickersTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Text(l10n.qrStickersIntro, style: const TextStyle(fontSize: 15)),
            if (_isDemo) ...<Widget>[
              const SizedBox(height: 10),
              StatusPill(
                label: l10n.qrStickersDemo,
                tone: SemanticTone.neutral,
              ),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_failed) ...<Widget>[
              StatusPill(
                label: l10n.qrStickersLoadError,
                tone: SemanticTone.danger,
              ),
              const SizedBox(height: 10),
              AppSecondaryButton(
                label: l10n.retry,
                icon: Icons.refresh_rounded,
                onPressed: () => unawaited(_load()),
              ),
            ] else if (stickers.isEmpty)
              Text(l10n.qrStickersEmpty, style: const TextStyle(fontSize: 15))
            else
              for (final s in stickers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _StickerCard(sticker: s),
                ),
          ],
        ),
      ),
    );
  }
}

class _StickerCard extends StatelessWidget {
  const _StickerCard({required this.sticker});

  final CheckpointQrSticker sticker;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('qr_sticker_${sticker.checkpointId}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSpacing.r(16)),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Column(
        children: <Widget>[
          Text(
            sticker.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          QrImageView(
            data: sticker.qrPayload,
            size: 200,
            backgroundColor: Colors.white,
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.qrStickersBackupCode(
              PatrolQrCode.formatManualCode(sticker.manualCode),
            ),
            style: const TextStyle(
              color: Colors.black,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
