import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Face of a guard, framed in the language of the active theme:
/// a round portrait (Kawung), a pasfoto with paper margin (Buku Kas) or a
/// hard-edged ID plate (Papan Pos). Falls back to initials when there is no
/// decodable photo. Tapping a real photo opens it full screen.
class GuardPortrait extends StatefulWidget {
  const GuardPortrait({
    super.key,
    required this.initials,
    this.photoBytes,
    this.photoUrl,
    this.bucketName,
    this.size = 64,
    this.viewerTitle,
    this.viewerSubtitle,
  });

  final String initials;
  final Uint8List? photoBytes;
  final String? photoUrl;
  final String? bucketName;

  /// Width of the frame. Buku Kas uses a 3:4 pasfoto, so it is taller.
  final double size;
  final String? viewerTitle;
  final String? viewerSubtitle;

  bool get hasPhoto => isDecodableImageBytes(photoBytes);

  @override
  State<GuardPortrait> createState() => _GuardPortraitState();
}

class _GuardPortraitState extends State<GuardPortrait> {
  static final Map<String, Uint8List> _urlCache = <String, Uint8List>{};
  Uint8List? _downloadedBytes;
  String? _lastFetchedUrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveUrl();
  }

  @override
  void didUpdateWidget(GuardPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl != widget.photoUrl ||
        oldWidget.photoBytes != widget.photoBytes) {
      _resolveUrl();
    }
  }

  void _resolveUrl() {
    final directBytes = widget.photoBytes;
    if (isDecodableImageBytes(directBytes)) return;

    final url = widget.photoUrl?.trim();
    if (url == null || url.isEmpty || url == _lastFetchedUrl) return;

    _lastFetchedUrl = url;
    if (_urlCache.containsKey(url)) {
      setState(() {
        _downloadedBytes = _urlCache[url];
      });
      return;
    }

    final session = AppSessionScope.maybeOf(context);
    final storage = session?.cloudAuth?.storageService;
    if (storage == null) return;

    final bucket = widget.bucketName ??
        (url.contains('selfie') || url.contains('/selfies/')
            ? StorageBuckets.selfies
            : StorageBuckets.avatars);

    unawaited(() async {
      final res = await storage.downloadBytes(bucket: bucket, path: url);
      if (!mounted) return;
      if (res.isSuccess) {
        final bytes = res.valueOrNull!;
        _urlCache[url] = bytes;
        setState(() {
          _downloadedBytes = bytes;
        });
      }
    }());
  }

  Uint8List? get _effectiveBytes =>
      isDecodableImageBytes(widget.photoBytes)
          ? widget.photoBytes
          : _downloadedBytes;

  bool get hasPhoto => isDecodableImageBytes(_effectiveBytes);

  @override
  Widget build(BuildContext context) {
    final photoBytes = _effectiveBytes;
    final variant = AppThemeController.instance.variant;
    final height =
        variant == AppThemeVariant.bukuKas ? widget.size * 4 / 3 : widget.size;
    final face = hasPhoto
        ? Image.memory(
            photoBytes!,
            fit: BoxFit.cover,
            cacheWidth: (2 * height * MediaQuery.devicePixelRatioOf(context))
                .ceil(),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _initials(),
          )
        : _initials();

    final Widget framed = switch (variant) {
      AppThemeVariant.kawung => ClipOval(
        child: SizedBox(width: widget.size, height: height, child: face),
      ),
      AppThemeVariant.bukuKas => Container(
        width: widget.size,
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.darkInk),
        ),
        child: face,
      ),
      AppThemeVariant.papanPos => Container(
        width: widget.size,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.darkInk,
          border: Border.all(color: AppColors.darkInk, width: 2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(2), child: face),
      ),
    };

    if (!hasPhoto) return framed;
    return Semantics(
      button: true,
      label: 'Lihat foto ${widget.viewerTitle ?? 'satpam'}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => unawaited(
            AppPhotoViewerDialog.show(
              context,
              items: <PhotoGalleryItem>[
                PhotoGalleryItem(
                  title: widget.viewerTitle ?? 'Satpam',
                  subtitle: widget.viewerSubtitle,
                  imageBytes: photoBytes,
                  accentIcon: Icons.badge_outlined,
                ),
              ],
            ),
          ),
          child: framed,
        ),
      ),
    );
  }

  Widget _initials() {
    final variant = AppThemeController.instance.variant;
    final (bg, fg) = switch (variant) {
      AppThemeVariant.papanPos => (AppColors.darkInk, AppColors.accent),
      AppThemeVariant.kawung => (AppColors.iconPlate, AppColors.iconPlateInk),
      AppThemeVariant.bukuKas => (AppColors.primarySoft, AppColors.primary),
    };
    return ColoredBox(
      color: bg,
      child: Center(
        child: Text(
          widget.initials,
          style: TextStyle(
            fontFamily: AppTypography.labelFont,
            fontWeight: FontWeight.w800,
            fontSize: widget.size * 0.3,
            color: fg,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Asks for a new guard face photo (front camera or gallery) and returns the
/// bytes, or `null` when cancelled. Returns an empty list when the user chose
/// to remove the photo.
Future<Uint8List?> pickGuardFacePhoto(
  BuildContext context, {
  required DeviceMediaOcrService mediaOcrService,
  required bool hasPhoto,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            key: const Key('guard_photo_camera'),
            leading: const Icon(Icons.photo_camera_front_outlined),
            title: Text(ctx.l10n.takeFacePhotoTitle),
            subtitle: Text(ctx.l10n.takeFacePhotoSubtitle),
            onTap: () => Navigator.of(ctx).pop('camera'),
          ),
          ListTile(
            key: const Key('guard_photo_gallery'),
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(ctx.l10n.pickFromGalleryTitle),
            onTap: () => Navigator.of(ctx).pop('gallery'),
          ),
          if (hasPhoto)
            ListTile(
              key: const Key('guard_photo_remove'),
              leading: Icon(Icons.delete_outline, color: AppColors.dangerText),
              title: Text(
                'Hapus foto',
                style: TextStyle(color: AppColors.dangerText),
              ),
              onTap: () => Navigator.of(ctx).pop('remove'),
            ),
        ],
      ),
    ),
  );
  if (choice == null) return null;
  if (choice == 'remove') return Uint8List(0);
  final result = choice == 'camera'
      ? await mediaOcrService.capturePhoto(
          preferFrontCamera: true,
          maxDimension: DeviceMediaOcrService.patrolMaxDimension,
          jpegQuality: DeviceMediaOcrService.patrolJpegQuality,
        )
      : await mediaOcrService.pickImageFromGallery();
  return result?.bytes;
}
