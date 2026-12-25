import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

/// Edge-to-edge system bars for every Android version.
///
/// * Android 15+ (API 35+, enforced because we target API 36) and Android
///   10–14 (API 29–34): the app draws behind transparent status and
///   navigation bars, and every screen pads itself with `SafeArea` /
///   Scaffold insets. The button color follows whatever sits under the
///   navigation bar (see [overlayStyle]).
/// * Android 8–9 (API 26–28): edge-to-edge mode is not available, so the
///   navigation bar keeps a solid color that matches the bottom bar.
/// * Android 7 (API 24–25) cannot draw dark navigation buttons, so the bar is
///   painted with the theme's dark ink and light buttons.
abstract final class AppSystemBars {
  static const MethodChannel _channel = MethodChannel(
    'com.yubana.jagakomplek/media_ocr',
  );

  /// Android API level, or null on web/iOS/tests.
  static int? androidSdkInt;

  /// Reads the API level once at startup and turns on edge-to-edge.
  static Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      androidSdkInt = await _channel.invokeMethod<int>('sdkInt');
    } on Object {
      androidSdkInt = null;
    }
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(overlayStyle());
  }

  /// Overlay style for a screen whose top edge is the light app background
  /// and whose bottom edge is [bottom] (the color under the navigation bar).
  /// Wrap a bottom bar in an [AnnotatedRegion] with its own color so the
  /// navigation buttons always contrast with what is behind them.
  static SystemUiOverlayStyle overlayStyle({Color? bottom, int? sdkInt}) {
    final sdk = sdkInt ?? androidSdkInt;
    final navBg = bottom ?? AppColors.background;
    final navIsDark = navBg.computeLuminance() < 0.4;

    final Color navColor;
    final Brightness navIcons;
    if (sdk != null && sdk < 26) {
      // Android 7 cannot draw dark navigation buttons.
      navColor = AppColors.darkInk;
      navIcons = Brightness.light;
    } else if (sdk != null && sdk < 29) {
      // Android 8–9: no edge-to-edge, a solid bar in the bottom color.
      navColor = navBg;
      navIcons = navIsDark ? Brightness.light : Brightness.dark;
    } else {
      navColor = Colors.transparent;
      navIcons = navIsDark ? Brightness.light : Brightness.dark;
    }

    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: navColor,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: navIcons,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    );
  }

  /// For pages whose top edge is a dark header band: light status bar icons.
  static SystemUiOverlayStyle onBand({Color? bottom}) =>
      overlayStyle(bottom: bottom).copyWith(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      );

  /// For full-screen dark layers such as the photo viewer.
  static SystemUiOverlayStyle get onDark =>
      overlayStyle(bottom: Colors.black).copyWith(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      );
}
