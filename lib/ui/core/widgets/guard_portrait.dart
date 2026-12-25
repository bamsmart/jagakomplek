import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Face of a guard, framed in the language of the active theme:
/// a round portrait (Kawung), a pasfoto with paper margin (Buku Kas) or a
/// ID plate (Papan Pos). Falls back to initials when there is no
/// decodable photo. Tapping a real photo opens it full screen.
class GuardPortrait extends StatefulWidget {
  const GuardPortrait({
    super.key,
    required this.initials,
    this.photoBytes,
    this.photoUrl,
    this.bucketName,
    this.fallbackBytes,
    this.fallbackUrl,
    this.size = 64,
    this.viewerTitle,
    this.viewerSubtitle,
  });

  final String initials;
  final Uint8List? photoBytes;
  final String? photoUrl;
  final String? bucketName;

  /// Profile photo in the avatars bucket, shown while the main photo loads and
  /// when it cannot be read.
  final Uint8List? fallbackBytes;
  final String? fallbackUrl;

  /// Width of the frame. Buku Kas uses a 3:4 pasfoto, so it is taller.
  final double size;
  final String? viewerTitle;
  final String? viewerSubtitle;

  bool get hasPhoto =>
      isDecodableImageBytes(photoBytes) ||
      (photoUrl != null && photoUrl!.trim().isNotEmpty) ||
      isDecodableImageBytes(fallbackBytes) ||
      (fallbackUrl != null && fallbackUrl!.trim().isNotEmpty);

  @override
  State<GuardPortrait> createState() => _GuardPortraitState();
}

class _GuardPortraitState extends State<GuardPortrait> {
  static const int _maxCacheEntries = 50;
  static final Map<String, Uint8List> _urlCache = <String, Uint8List>{};
  Uint8List? _downloadedBytes;
  String? _lastCacheKey;
  bool _showsFallback = false;

  /// Set while no photo could be loaded; the next rebuild after this moment
  /// tries again, so a bad connection does not hide the face for good.
  DateTime? _retryAfter;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveUrl(fromDependencies: true);
  }

  @override
  void didUpdateWidget(GuardPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    final retryAfter = _retryAfter;
    final retry = retryAfter != null && DateTime.now().isAfter(retryAfter);
    if (retry) _lastCacheKey = null;
    if (retry ||
        oldWidget.photoUrl != widget.photoUrl ||
        oldWidget.bucketName != widget.bucketName ||
        oldWidget.fallbackUrl != widget.fallbackUrl ||
        oldWidget.photoBytes != widget.photoBytes) {
      _resolveUrl(fromDependencies: false);
    }
  }

  void _putCache(String key, Uint8List bytes) {
    if (_urlCache.length >= _maxCacheEntries && !_urlCache.containsKey(key)) {
      _urlCache.remove(_urlCache.keys.first);
    }
    _urlCache[key] = bytes;
  }

  void _resolveUrl({required bool fromDependencies}) {
    final directBytes = widget.photoBytes;
    if (isDecodableImageBytes(directBytes)) {
      _lastCacheKey = null;
      _downloadedBytes = null;
      return;
    }

    final url = widget.photoUrl?.trim();
    if (url == null || url.isEmpty) {
      _lastCacheKey = null;
      if (_downloadedBytes != null) {
        if (fromDependencies) {
          _downloadedBytes = null;
        } else {
          setState(() => _downloadedBytes = null);
        }
      }
      return;
    }

    final bucket =
        widget.bucketName ??
        (url.contains('selfie') || url.contains('/selfies/')
            ? StorageBuckets.selfies
            : StorageBuckets.avatars);
    final cacheKey = '$bucket::$url';
    if (cacheKey == _lastCacheKey) return;

    _lastCacheKey = cacheKey;
    _showsFallback = false;
    _retryAfter = null;
    final cached = _urlCache[cacheKey];
    if (cached != null) {
      if (fromDependencies) {
        _downloadedBytes = cached;
      } else {
        setState(() => _downloadedBytes = cached);
      }
      return;
    }

    if (_downloadedBytes != null) {
      if (fromDependencies) {
        _downloadedBytes = null;
      } else {
        setState(() => _downloadedBytes = null);
      }
    }

    final session = AppSessionScope.maybeOf(context);
    final storage = session?.cloudAuth?.storageService;
    if (storage == null) {
      final safePath = SensitiveRedactor.redact(
        '$bucket/$url',
        singleLine: true,
      );
      debugPrint('GuardPortrait: storageService unavailable for $safePath');
      return;
    }

    unawaited(() async {
      final res = await storage.downloadBytes(bucket: bucket, path: url);
      if (!mounted || _lastCacheKey != cacheKey) return;
      if (res.isSuccess) {
        final bytes = res.valueOrNull!;
        _putCache(cacheKey, bytes);
        setState(() {
          _downloadedBytes = bytes;
        });
        return;
      }
      final fallback = await _downloadFallback(storage, url);
      if (!mounted || _lastCacheKey != cacheKey) return;
      _retryAfter = DateTime.now().add(const Duration(seconds: 30));
      if (fallback == null) return;
      setState(() {
        _downloadedBytes = fallback;
        _showsFallback = true;
      });
    }());
  }

  Future<Uint8List?> _downloadFallback(
    SupabaseStorageService storage,
    String failedUrl,
  ) async {
    final path = widget.fallbackUrl?.trim();
    if (path == null || path.isEmpty || path == failedUrl) return null;
    const bucket = StorageBuckets.avatars;
    final key = '$bucket::$path';
    final cached = _urlCache[key];
    if (cached != null) return cached;
    final res = await storage.downloadBytes(bucket: bucket, path: path);
    final bytes = res.valueOrNull;
    if (bytes != null) _putCache(key, bytes);
    return bytes;
  }

  Uint8List? get _effectiveBytes {
    for (final bytes in <Uint8List?>[
      widget.photoBytes,
      _downloadedBytes,
      widget.fallbackBytes,
    ]) {
      if (isDecodableImageBytes(bytes)) return bytes;
    }
    return null;
  }

  bool get hasPhoto => isDecodableImageBytes(_effectiveBytes);

  @override
  Widget build(BuildContext context) {
    final photoBytes = _effectiveBytes;
    final variant = AppThemeController.instance.variant;
    final height = variant == AppThemeVariant.bukuKas
        ? widget.size * 4 / 3
        : widget.size;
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
      AppThemeVariant.kawung || AppThemeVariant.hijau => ClipOval(
        child: SizedBox(width: widget.size, height: height, child: face),
      ),
      AppThemeVariant.bukuKas => Container(
        width: widget.size,
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.inputBorder),
          borderRadius: BorderRadius.circular(6),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(3), child: face),
      ),
      AppThemeVariant.papanPos => Container(
        width: widget.size,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.darkInk,
          border: Border.all(color: AppColors.darkInk, width: 2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: face),
      ),
      AppThemeVariant.ceria => Container(
        width: widget.size,
        height: height,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: AppSpacing.inkOutline,
        ),
        child: ClipOval(child: face),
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
                  subtitle:
                      _showsFallback ||
                          identical(photoBytes, widget.fallbackBytes)
                      ? 'Foto profil'
                      : widget.viewerSubtitle,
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
      AppThemeVariant.kawung ||
      AppThemeVariant.hijau ||
      AppThemeVariant.ceria => (AppColors.iconPlate, AppColors.iconPlateInk),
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
