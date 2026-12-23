import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/billing_models.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Opens the transfer proof of [payment] in the photo viewer.
///
/// The photo bytes only exist on the phone that sent the proof. On every other
/// phone (the bendahara verifying it) the proof is downloaded from the private
/// `payment-proofs` bucket first; Storage RLS decides who may see it.
Future<void> showPaymentProof(
  BuildContext context,
  PaymentSubmission payment,
  List<PhotoGalleryItem> Function(Uint8List? proofBytes) buildItems,
) async {
  var bytes = payment.proofImageBytes;
  final path = payment.proofStoragePath;
  if (bytes == null && path != null) {
    final storage = AppSessionScope.maybeOf(context)?.cloudAuth?.storageService;
    if (storage != null) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final res = await _withLoading(
        context,
        storage.downloadBytes(bucket: StorageBuckets.paymentProofs, path: path),
      );
      if (!context.mounted) return;
      if (res == null || res.isFailure) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              'Foto bukti belum bisa dimuat'
              '${res?.errorOrNull == null ? '' : ': ${res!.errorOrNull!.message}'}. '
              'Cek sinyal lalu coba lagi.',
            ),
          ),
        );
      } else {
        bytes = res.valueOrNull;
      }
    }
  }
  if (!context.mounted) return;
  final extras = payment.receiptItems.isEmpty
      ? payment.extraProofStoragePaths
      : const <String>[];
  await AppPhotoViewerDialog.show(
    context,
    items: <PhotoGalleryItem>[
      ...buildItems(bytes),
      for (var i = 0; i < extras.length; i++)
        PhotoGalleryItem(
          title: 'Struk #${i + 2} dari ${extras.length + 1}',
          subtitle: 'Rumah ${payment.houseLabel}',
          storageBucket: StorageBuckets.paymentProofs,
          storagePath: extras[i],
          accentIcon: Icons.receipt_long_rounded,
        ),
    ],
  );
}

Future<T?> _withLoading<T>(BuildContext context, Future<T> work) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  // Loading overlay; closed below once [work] finishes.
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    ).whenComplete(() => open = false),
  );
  try {
    return await work.timeout(const Duration(seconds: 20));
  } catch (_) {
    return null;
  } finally {
    if (open && navigator.mounted) navigator.pop();
  }
}
