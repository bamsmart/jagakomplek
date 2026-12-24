import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';

class AppSurfaceCard extends StatelessWidget {
  const AppSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.borderWidth,
    this.backgroundColor,
    this.borderRadius,
    this.shadows,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final double? borderWidth;
  final Color? backgroundColor;
  final double? borderRadius;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final borderColor =
        this.borderColor == null || this.borderColor == AppColors.border
        ? AppColors.cardBorder
        : this.borderColor!;
    final borderWidth = this.borderWidth ?? AppSpacing.cardBorderWidth;
    final backgroundColor = this.backgroundColor ?? AppColors.surface;
    final borderRadius = this.borderRadius ?? AppSpacing.cardRadius;
    final shadows = this.shadows ?? AppShadows.card;
    final radius = BorderRadius.circular(borderRadius);
    // A real Material surface (not a painted box) so ripples from ListTile,
    // InkWell and buttons inside the card stay visible instead of being
    // hidden underneath the card background. Uses DecoratedBox instead of
    // AnimatedContainer to avoid per-card AnimationController overhead on
    // low-RAM devices.
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: Material(
        color: backgroundColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: borderWidth),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class AppTintedIcon extends StatelessWidget {
  const AppTintedIcon({
    super.key,
    required this.icon,
    this.backgroundColor,
    this.iconColor,
    this.size = 38,
    this.iconSize = 20,
    this.borderRadius,
  });

  final IconData icon;
  final Color? backgroundColor;
  final Color? iconColor;
  final double size;
  final double iconSize;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final borderRadius = this.borderRadius ?? AppSpacing.r(11);
    final backgroundColor = this.backgroundColor ?? AppColors.iconPlate;
    final iconColor = this.iconColor ?? AppColors.iconPlateInk;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(icon, color: iconColor, size: iconSize),
    );
  }
}

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.2,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class AppPrimaryButton extends StatelessWidget {
  const AppPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.backgroundColor,
    this.foregroundColor,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// A custom mark shown before the label (e.g. a sign-in provider badge).
  final Widget? leading;
  final IconData? trailingIcon;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final backgroundColor = this.backgroundColor ?? AppColors.primary;
    final foregroundColor = this.foregroundColor ?? AppColors.onPrimary;
    return SizedBox(
      width: double.infinity,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: FilledButton(
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onPressed!();
                },
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            backgroundColor: backgroundColor,
            foregroundColor: foregroundColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            ),
            textStyle: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontFamilyFallback: AppTheme.fontFamilyFallback,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (leading != null) ...<Widget>[
                leading!,
                const SizedBox(width: 10),
              ] else if (icon != null) ...<Widget>[
                Icon(icon, size: 19),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
              if (trailingIcon != null) ...<Widget>[
                const SizedBox(width: 8),
                Icon(trailingIcon, size: 19),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AppSecondaryButton extends StatelessWidget {
  const AppSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: OutlinedButton(
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onPressed!();
                },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            backgroundColor: AppColors.tonal,
            foregroundColor: AppColors.iconPlateInk,
            side: AppSpacing.soft
                ? BorderSide.none
                : BorderSide(color: AppColors.inputBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            ),
            textStyle: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontFamilyFallback: AppTheme.fontFamilyFallback,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 19),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width soft pink-red button with red text & icon for logout, cancel,
/// delete, and other negative/destructive actions.
class AppDangerButton extends StatelessWidget {
  const AppDangerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: OutlinedButton(
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onPressed!();
                },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            backgroundColor: AppColors.dangerSurface,
            foregroundColor: AppColors.dangerText,
            overlayColor: AppColors.dangerBg,
            side: AppSpacing.soft
                ? BorderSide.none
                : BorderSide(color: AppColors.dangerBorderSoft, width: 1.3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            ),
            textStyle: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontFamilyFallback: AppTheme.fontFamilyFallback,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 19, color: AppColors.dangerText),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Centers screens in a column whose width follows the device: 480 on phones,
/// wider on tablets and desktop browsers ([AppSpacing.contentMaxWidthFor]).
/// Pass [maxWidth] to pin a fixed width (forms that should stay narrow).
/// Also honors Android 15–17 edge-to-edge bottom/horizontal system bars.
class MobileResponsiveFrame extends StatelessWidget {
  const MobileResponsiveFrame({
    super.key,
    required this.child,
    this.maxWidth,
    this.safeAreaTop = false,
    this.safeAreaBottom = true,
  });

  final Widget child;
  final double? maxWidth;
  final bool safeAreaTop;
  final bool safeAreaBottom;

  @override
  Widget build(BuildContext context) {
    final width =
        maxWidth ??
        AppSpacing.contentMaxWidthFor(MediaQuery.sizeOf(context).width);
    return SafeArea(
      top: safeAreaTop,
      bottom: safeAreaBottom,
      // Top-aligned (not Center): short pages used to float in the middle of
      // the screen, leaving an odd empty band under the app bar.
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: child,
        ),
      ),
    );
  }
}

/// Edge-to-edge safe modal bottom sheet wrapper:
/// - Respects status bar (`useSafeArea: true`) and system navigation bar (`SafeArea(top: false)`)
/// - Shifts above IME keyboard (`viewInsetsOf`)
/// - Scrolls safely on compact viewports without clipping or overflowing
/// - Constrains width on tablets/desktops
Future<T?> showAppModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = AppSpacing.mobileMaxContentWidth,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    constraints: BoxConstraints(maxWidth: maxWidth),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.r(24)),
      ),
    ),
    builder: (sheetContext) {
      final viewInsetsBottom = MediaQuery.viewInsetsOf(sheetContext).bottom;
      final viewportHeight = MediaQuery.sizeOf(sheetContext).height;
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: viewInsetsBottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: viewportHeight * 0.86),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: builder(sheetContext),
            ),
          ),
        ),
      );
    },
  );
}

/// Back button used in every page header.
class AppRoundBackButton extends StatelessWidget {
  const AppRoundBackButton({
    super.key,
    required this.onPressed,
    this.onDark = false,
  });

  final VoidCallback onPressed;

  /// For pages with a dark app bar (patrol camera, emergency).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Kembali',
      onPressed: () {
        HapticFeedback.selectionClick();
        onPressed();
      },
      icon: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: onDark ? Colors.white.withAlpha(36) : AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
          border: onDark ? null : Border.all(color: AppColors.cardBorder),
        ),
        child: Icon(
          Icons.arrow_back_rounded,
          size: 20,
          color: onDark ? Colors.white : AppColors.textPrimary,
        ),
      ),
    );
  }
}

/// Standard dialog header with a crisp `(X)` close icon button on the top-right.
class AppDialogTitle extends StatelessWidget {
  const AppDialogTitle({
    super.key,
    required this.title,
    this.style,
    this.onClose,
    this.closeResult,
  });

  final String title;
  final TextStyle? style;
  final VoidCallback? onClose;
  final Object? closeResult;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(title, style: style),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          key: const ValueKey<String>('dialog_close_btn'),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: onClose ?? () => Navigator.of(context).pop(closeResult),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}
