import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/platform/system_bars.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Returns `true` when [bytes] starts with a standard decodable raster image
/// magic header (JPEG, PNG, GIF, or WebP).
///
/// Demo seed data and unit tests sometimes store synthetic placeholder bytes
/// (e.g. `utf8.encode('demo')`); checking the header avoids `ImageCodecException`
/// while still showing real camera/gallery photos crisply.
bool isDecodableImageBytes(Uint8List? bytes) {
  if (bytes == null || bytes.length < 12) return false;
  // JPEG: FF D8 FF
  if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return true;
  }
  // GIF: 47 49 46 38
  if (bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38) {
    return true;
  }
  // WebP: RIFF....WEBP
  if (bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return true;
  }
  return false;
}

/// View-model item for [AppPhotoViewerDialog] and gallery grids.
class PhotoGalleryItem {
  const PhotoGalleryItem({
    required this.title,
    this.imageBytes,
    this.storageBucket,
    this.storagePath,
    this.subtitle,
    this.metaLine,
    this.badgeLabel,
    this.badgeTone = SemanticTone.success,
    this.accentIcon = Icons.photo_camera_outlined,
  });

  final String title;
  final Uint8List? imageBytes;
  final String? storageBucket;
  final String? storagePath;
  final String? subtitle;
  final String? metaLine;
  final String? badgeLabel;
  final SemanticTone badgeTone;
  final IconData accentIcon;
}

/// Displays a real captured photo thumbnail when [imageBytes] is a decodable
/// image, or a crisp styled photo-proof preview card for seeded demo captures.
class AppPhotoThumbnail extends StatelessWidget {
  const AppPhotoThumbnail({
    super.key,
    required this.imageBytes,
    required this.label,
    this.storageBucket,
    this.storagePath,
    this.subtitle,
    this.width,
    this.height = 140,
    this.borderRadius = 14,
    this.onTap,
    this.badgeLabel,
    this.badgeTone = SemanticTone.success,
    this.showZoomHint = true,
  });

  final Uint8List? imageBytes;
  final String? storageBucket;
  final String? storagePath;
  final String label;
  final String? subtitle;
  final double? width;
  final double height;
  final double borderRadius;
  final VoidCallback? onTap;
  final String? badgeLabel;
  final SemanticTone badgeTone;
  final bool showZoomHint;

  @override
  Widget build(BuildContext context) {
    final decodable = isDecodableImageBytes(imageBytes);
    final hasPath = storagePath != null && storagePath!.trim().isNotEmpty;
    final radius = BorderRadius.circular(borderRadius);

    final content = ClipRRect(
      borderRadius: radius,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: radius,
          border: Border.all(color: AppColors.border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (decodable)
              Image.memory(
                imageBytes!,
                fit: BoxFit.cover,
                cacheWidth: 640,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _DemoPhotoPlaceholder(
                  label: label,
                  subtitle: subtitle,
                  compact: height < 100,
                ),
              )
            else if (hasPath)
              StorageImage(
                bucket: storageBucket ?? StorageBuckets.complaints,
                path: storagePath,
                width: width,
                height: height,
                errorWidget: _DemoPhotoPlaceholder(
                  label: label,
                  subtitle: subtitle,
                  compact: height < 100,
                ),
              )
            else
              _DemoPhotoPlaceholder(
                label: label,
                subtitle: subtitle,
                compact: height < 100,
              ),
            if (badgeLabel != null)
              Positioned(
                top: 8,
                left: 8,
                child: StatusPill(label: badgeLabel!, tone: badgeTone),
              ),
            if (onTap != null && showZoomHint)
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(AppSpacing.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.zoom_in_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        context.l10n.photoZoomViewLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        child: content,
      ),
    );
  }
}

class _DemoPhotoPlaceholder extends StatelessWidget {
  const _DemoPhotoPlaceholder({
    required this.label,
    this.subtitle,
    this.compact = false,
  });

  final String label;
  final String? subtitle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final iconBoxSize = compact ? 26.0 : 38.0;
    final iconSize = compact ? 15.0 : 20.0;
    return Container(
      padding: EdgeInsets.all(compact ? 6 : 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF173D2A), Color(0xFF0F281C)],
        ),
      ),
      // Ubin kecil (grid galeri) mengecilkan isi alih-alih overflow; ukuran
      // teks dasar tetap minimal 12/14 px (P2.3).
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: iconBoxSize,
              height: iconBoxSize,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.photo_camera_back_rounded,
                color: Colors.white,
                size: iconSize,
              ),
            ),
            SizedBox(height: compact ? 3 : 6),
            Text(
              label,
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 12 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!compact &&
                subtitle != null &&
                subtitle!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-screen dark photo gallery with pinch-to-zoom, swipe pagination, and
/// contextual metadata (gang, timestamp WIB, GPS/status badge).
class AppPhotoViewerDialog extends StatefulWidget {
  const AppPhotoViewerDialog({
    super.key,
    required this.items,
    this.initialIndex = 0,
  });

  final List<PhotoGalleryItem> items;
  final int initialIndex;

  static Future<void> show(
    BuildContext context, {
    required List<PhotoGalleryItem> items,
    int initialIndex = 0,
  }) async {
    if (items.isEmpty) return;
    final safeIndex = initialIndex.clamp(0, items.length - 1);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (_) =>
          AppPhotoViewerDialog(items: items, initialIndex: safeIndex),
    );
  }

  @override
  State<AppPhotoViewerDialog> createState() => _AppPhotoViewerDialogState();
}

class _AppPhotoViewerDialogState extends State<AppPhotoViewerDialog> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.items[_currentIndex];
    final hasMultiple = widget.items.length > 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status/navigation icons over the black viewer.
      value: AppSystemBars.onDark,
      child: Dialog.fullscreen(
        key: const ValueKey<String>('photo_viewer_dialog'),
        backgroundColor: const Color(0xFF0A0F0C),
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey<String>('photo_viewer_close_btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                      tooltip: 'Tutup',
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (hasMultiple)
                            Text(
                              'Foto ${_currentIndex + 1} dari ${widget.items.length}',
                              style: const TextStyle(
                                color: Color(0xB3FFFFFF),
                                fontSize: 14,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (current.badgeLabel != null)
                      StatusPill(
                        label: current.badgeLabel!,
                        tone: current.badgeTone,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    PageView.builder(
                      controller: _pageController,
                      itemCount: widget.items.length,
                      onPageChanged: (idx) =>
                          setState(() => _currentIndex = idx),
                      itemBuilder: (_, idx) {
                        final item = widget.items[idx];
                        final decodable = isDecodableImageBytes(
                          item.imageBytes,
                        );
                        final hasCloudPath =
                            item.storageBucket != null &&
                            item.storagePath != null &&
                            item.storagePath!.trim().isNotEmpty;
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: decodable
                                ? InteractiveViewer(
                                    minScale: 1,
                                    maxScale: 4,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        AppSpacing.r(14),
                                      ),
                                      child: Image.memory(
                                        item.imageBytes!,
                                        fit: BoxFit.contain,
                                        gaplessPlayback: true,
                                      ),
                                    ),
                                  )
                                : hasCloudPath
                                ? InteractiveViewer(
                                    minScale: 1,
                                    maxScale: 4,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        AppSpacing.r(14),
                                      ),
                                      child: StorageImage(
                                        bucket: item.storageBucket!,
                                        path: item.storagePath,
                                        fit: BoxFit.contain,
                                        errorWidget: _DemoFullPhotoCard(
                                          item: item,
                                          isCloudUnavailable: true,
                                        ),
                                      ),
                                    ),
                                  )
                                : _DemoFullPhotoCard(item: item),
                          ),
                        );
                      },
                    ),
                    if (hasMultiple && _currentIndex > 0)
                      Positioned(
                        left: 8,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: () {
                            _pageController.previousPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                            );
                          },
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    if (hasMultiple && _currentIndex < widget.items.length - 1)
                      Positioned(
                        right: 8,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: () {
                            _pageController.nextPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                            );
                          },
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (current.subtitle != null &&
                        current.subtitle!.isNotEmpty)
                      Text(
                        current.subtitle!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (current.metaLine != null &&
                        current.metaLine!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        current.metaLine!,
                        style: const TextStyle(
                          color: Color(0xB3FFFFFF),
                          fontSize: 14,
                          fontFeatures: <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                    if (hasMultiple) ...<Widget>[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List<Widget>.generate(widget.items.length, (
                          i,
                        ) {
                          final active = i == _currentIndex;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: active ? 20 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: active
                                  ? AppColors.primary
                                  : Colors.white.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pill,
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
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

class _DemoFullPhotoCard extends StatelessWidget {
  const _DemoFullPhotoCard({
    required this.item,
    this.isCloudUnavailable = false,
  });

  final PhotoGalleryItem item;
  final bool isCloudUnavailable;

  @override
  Widget build(BuildContext context) {
    final badgeText = isCloudUnavailable
        ? 'Foto belum termuat · Periksa koneksi internet untuk memuat foto ini'
        : 'Foto arsip demo · Ambil foto baru via kamera untuk pratinjau langsung';
    // Bisa digulir saat HP miring atau hurufnya besar.
    return SingleChildScrollView(
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 420, minHeight: 280),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppSpacing.r(20)),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFF1A4731), Color(0xFF0E2419)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(item.accentIcon, color: Colors.white, size: 36),
            ),
            const SizedBox(height: 16),
            Text(
              item.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (item.subtitle != null && item.subtitle!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                item.subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 14),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(AppSpacing.pill),
              ),
              child: Text(
                badgeText,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable photo-capture & gallery-picker card used across every screen that
/// requires or accepts photo proof (keluhan, nota pengeluaran, rekonsiliasi,
/// rumah titipan, aktivitas tambahan, dsb.).
class AppPhotoPickerCard extends StatefulWidget {
  const AppPhotoPickerCard({
    super.key,
    required this.title,
    required this.mediaOcrService,
    required this.isDemoMode,
    required this.photoBytes,
    required this.onPhotoChanged,
    this.subtitle,
    this.requiredPhoto = false,
    this.allowGallery = true,
    this.preferFrontCamera = false,
    this.cameraButtonKey,
    this.galleryButtonKey,
    this.demoSeedTag = 'photo',
  });

  final String title;
  final String? subtitle;
  final DeviceMediaOcrService mediaOcrService;
  final bool isDemoMode;
  final Uint8List? photoBytes;
  final ValueChanged<Uint8List?> onPhotoChanged;
  final bool requiredPhoto;
  final bool allowGallery;
  final bool preferFrontCamera;
  final Key? cameraButtonKey;
  final Key? galleryButtonKey;
  final String demoSeedTag;

  @override
  State<AppPhotoPickerCard> createState() => _AppPhotoPickerCardState();
}

class _AppPhotoPickerCardState extends State<AppPhotoPickerCard> {
  bool _capturing = false;
  String? _statusMessage;

  Future<void> _capture({required bool fromCamera}) async {
    if (_capturing) return;
    setState(() {
      _capturing = true;
      _statusMessage = null;
    });
    try {
      final image = fromCamera
          ? await widget.mediaOcrService.capturePhoto(
              preferFrontCamera: widget.preferFrontCamera,
            )
          : await widget.mediaOcrService.pickImageFromGallery();
      if (!mounted) return;
      if (image == null) {
        setState(() => _capturing = false);
        return;
      }
      unawaited(HapticFeedback.lightImpact());
      widget.onPhotoChanged(image.bytes);
      setState(() {
        _capturing = false;
        _statusMessage = fromCamera
            ? 'Foto berhasil diambil dari kamera.'
            : 'Foto berhasil dipilih dari galeri.';
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      if (e.isPluginUnavailable && widget.isDemoMode) {
        final demoBytes = Uint8List.fromList(
          utf8.encode(
            'demo_${widget.demoSeedTag}_${DateTime.now().millisecondsSinceEpoch}',
          ),
        );
        unawaited(HapticFeedback.lightImpact());
        widget.onPhotoChanged(demoBytes);
        setState(() {
          _capturing = false;
          _statusMessage = 'Foto contoh dilampirkan (mode demo).';
        });
        return;
      }
      setState(() {
        _capturing = false;
        _statusMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _capturing = false;
        _statusMessage = 'Gagal membuka media. Coba ulangi lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = widget.photoBytes != null && widget.photoBytes!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: hasPhoto ? AppColors.primarySoft : AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(
          color: hasPhoto ? AppColors.primary : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppSpacing.r(8)),
                ),
                child: Icon(
                  hasPhoto
                      ? Icons.check_circle_rounded
                      : Icons.photo_camera_outlined,
                  size: 18,
                  color: hasPhoto ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
                  style: AppTypography.title(15, weight: FontWeight.w700),
                ),
              ),
              StatusPill(
                label: hasPhoto
                    ? 'Terlampir'
                    : (widget.requiredPhoto ? 'Wajib' : 'Opsional'),
                tone: hasPhoto
                    ? SemanticTone.success
                    : (widget.requiredPhoto
                          ? SemanticTone.warning
                          : SemanticTone.neutral),
              ),
            ],
          ),
          if (widget.subtitle != null &&
              widget.subtitle!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              widget.subtitle!,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
          if (hasPhoto) ...<Widget>[
            const SizedBox(height: 10),
            AppPhotoThumbnail(
              imageBytes: widget.photoBytes,
              label: widget.title,
              subtitle: _statusMessage ?? 'Ketuk untuk perbesar foto',
              height: 132,
              onTap: () => AppPhotoViewerDialog.show(
                context,
                items: <PhotoGalleryItem>[
                  PhotoGalleryItem(
                    title: widget.title,
                    subtitle: widget.subtitle ?? 'Lampiran foto',
                    imageBytes: widget.photoBytes,
                    badgeLabel: 'Terlampir',
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  key: widget.cameraButtonKey,
                  onPressed: _capturing
                      ? null
                      : () => _capture(fromCamera: true),
                  icon: _capturing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(hasPhoto ? 'Foto ulang' : 'Kamera'),
                ),
              ),
              if (widget.allowGallery) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: widget.galleryButtonKey,
                    onPressed: _capturing
                        ? null
                        : () => _capture(fromCamera: false),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Galeri'),
                  ),
                ),
              ],
              if (hasPhoto) ...<Widget>[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Hapus foto',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.dangerSurface,
                    foregroundColor: AppColors.dangerText,
                    side: BorderSide(color: AppColors.dangerBorderSoft),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppSpacing.buttonRadius,
                      ),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    widget.onPhotoChanged(null);
                    setState(() => _statusMessage = null);
                  },
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.dangerText,
                  ),
                ),
              ],
            ],
          ),
          if (_statusMessage != null && !hasPhoto) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.dangerText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Converts [PatrolPhotoCapture] list into [PhotoGalleryItem]s with readable
/// gang name, WIB timestamp, GPS accuracy, and verification status badge.
List<PhotoGalleryItem> buildPatrolGalleryItems({
  required List<PatrolPhotoCapture> photos,
  required List<Checkpoint> checkpoints,
}) {
  final cpNames = <String, String>{
    for (final cp in checkpoints) cp.id: cp.name,
  };
  return <PhotoGalleryItem>[
    for (var i = 0; i < photos.length; i++)
      BuilderPhotoItem.fromPatrol(
        photo: photos[i],
        indexInList: i,
        checkpointName:
            cpNames[photos[i].checkpointId] ?? photos[i].checkpointId,
      ),
  ];
}

abstract final class BuilderPhotoItem {
  static PhotoGalleryItem fromPatrol({
    required PatrolPhotoCapture photo,
    required int indexInList,
    required String checkpointName,
  }) {
    final clock = WibDateTime.formatClock(photo.clientCapturedAtWib);
    final date = WibDateTime.formatDayMonthYear(photo.clientCapturedAtWib);
    final badge = photo.isFlagged
        ? 'Perlu cek'
        : (photo.isOfflineQueued ? 'Antre kirim' : 'Terverifikasi');
    final tone = photo.isFlagged
        ? SemanticTone.warning
        : (photo.isOfflineQueued ? SemanticTone.neutral : SemanticTone.success);
    final meta =
        'Foto #${indexInList + 1} · $date $clock WIB · GPS ±${photo.gpsAccuracyMeters.toStringAsFixed(0)} m'
        '${photo.flagReason != null ? ' · ${photo.flagReason}' : ''}';
    return PhotoGalleryItem(
      title: '$checkpointName · Foto #${indexInList + 1}',
      subtitle: 'Diambil pukul $clock WIB ($date)',
      metaLine: meta,
      imageBytes: photo.imageBytes,
      storageBucket: StorageBuckets.patrolPhotos,
      storagePath: photo.storagePath,
      badgeLabel: badge,
      badgeTone: tone,
      accentIcon: Icons.shield_outlined,
    );
  }
}

/// Displays an image either from direct [bytes] or by downloading from private
/// Supabase Storage using [bucket] and [path].
class StorageImage extends StatefulWidget {
  const StorageImage({
    super.key,
    required this.bucket,
    this.path,
    this.bytes,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorWidget,
  });

  final String bucket;
  final String? path;
  final Uint8List? bytes;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;
  final Widget? errorWidget;

  @override
  State<StorageImage> createState() => _StorageImageState();
}

class _StorageImageState extends State<StorageImage> {
  static const int _maxCacheEntries = 60;
  static final Map<String, Uint8List> _storageCache = <String, Uint8List>{};
  Uint8List? _fetchedBytes;
  bool _isLoading = false;
  String? _lastCacheKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadStorage(fromDependencies: true);
  }

  @override
  void didUpdateWidget(StorageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.bucket != widget.bucket ||
        oldWidget.bytes != widget.bytes) {
      _loadStorage(fromDependencies: false);
    }
  }

  void _putCache(String key, Uint8List bytes) {
    if (_storageCache.length >= _maxCacheEntries &&
        !_storageCache.containsKey(key)) {
      _storageCache.remove(_storageCache.keys.first);
    }
    _storageCache[key] = bytes;
  }

  void _loadStorage({required bool fromDependencies}) {
    if (isDecodableImageBytes(widget.bytes)) {
      _lastCacheKey = null;
      _fetchedBytes = null;
      _isLoading = false;
      return;
    }
    final path = widget.path?.trim();
    if (path == null || path.isEmpty) {
      _lastCacheKey = null;
      if (_fetchedBytes != null || _isLoading) {
        if (fromDependencies) {
          _fetchedBytes = null;
          _isLoading = false;
        } else {
          setState(() {
            _fetchedBytes = null;
            _isLoading = false;
          });
        }
      }
      return;
    }

    final cacheKey = '${widget.bucket}::$path';
    if (cacheKey == _lastCacheKey) return;

    _lastCacheKey = cacheKey;
    final cached = _storageCache[cacheKey];
    if (cached != null) {
      if (fromDependencies) {
        _fetchedBytes = cached;
        _isLoading = false;
      } else {
        setState(() {
          _fetchedBytes = cached;
          _isLoading = false;
        });
      }
      return;
    }

    final storage = AppSessionScope.maybeOf(context)?.cloudAuth?.storageService;
    if (storage == null) return;

    if (fromDependencies) {
      _fetchedBytes = null;
      _isLoading = true;
    } else {
      setState(() {
        _fetchedBytes = null;
        _isLoading = true;
      });
    }
    unawaited(() async {
      final res = await storage.downloadBytes(
        bucket: widget.bucket,
        path: path,
      );
      if (!mounted || _lastCacheKey != cacheKey) return;
      if (res.isSuccess) {
        final b = res.valueOrNull!;
        _putCache(cacheKey, b);
        setState(() {
          _fetchedBytes = b;
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final effective = isDecodableImageBytes(widget.bytes)
        ? widget.bytes
        : _fetchedBytes;

    if (isDecodableImageBytes(effective)) {
      return Image.memory(
        effective!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) => widget.errorWidget ?? _defaultError(),
      );
    }

    if (_isLoading) {
      return widget.placeholder ??
          SizedBox(
            width: widget.width,
            height: widget.height,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
    }

    return widget.errorWidget ?? _defaultError();
  }

  Widget _defaultError() {
    return Container(
      width: widget.width,
      height: widget.height,
      color: AppColors.surfaceSubtle,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
