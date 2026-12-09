import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';

/// Shared Bamako Podcast design-system building blocks for all Studio screens.
/// Follows dark/gold (#0B0B0B / #FFBF00) & light luxury tokens with zero shadow,
/// Iconsax icons only, and WCAG AA contrast across light, dark and AMOLED themes.
class StudioSectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const StudioSectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final textSec = BkoTheme.getTextSecondary(context);
    final label = Text(
      text.toUpperCase(),
      style: BkoTheme.fontPoppins(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: textSec,
      ),
    );
    if (trailing == null) return label;
    return Row(
      children: [
        Expanded(child: label),
        const SizedBox(width: 8),
        trailing!,
      ],
    );
  }
}

class StudioCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;
  final Color? backgroundColor;

  const StudioCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.borderColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? BkoTheme.getBgSurface(context),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? BkoTheme.getBorderSubtle(context),
        ),
      ),
      child: child,
    );
  }
}

class StudioPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool loading;
  final bool fullWidth;

  const StudioPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.loading = false,
    this.fullWidth = true,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = loading || onTap == null;
    return BkoBounceable(
      onTap: disabled
          ? null
          : () {
              BkoHaptics.light();
              onTap?.call();
            },
      child: Opacity(
        opacity: disabled ? 0.55 : 1.0,
        child: Container(
          width: fullWidth ? double.infinity : null,
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: BkoTheme.goldAccent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: BkoTheme.onBrand,
                  ),
                )
              : Row(
                  mainAxisSize:
                      fullWidth ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: BkoTheme.onBrand),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: BkoTheme.onBrand,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class StudioSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final Color? labelColor;
  final VoidCallback? onTap;
  final bool loading;
  final bool fullWidth;

  const StudioSecondaryButton({
    super.key,
    required this.label,
    this.icon,
    this.iconColor,
    this.labelColor,
    this.onTap,
    this.loading = false,
    this.fullWidth = true,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = loading || onTap == null;
    final textPri = labelColor ?? BkoTheme.getTextPrimary(context);
    final accent = iconColor ?? BkoTheme.getAccent(context);

    return BkoBounceable(
      onTap: disabled
          ? null
          : () {
              BkoHaptics.light();
              onTap?.call();
            },
      child: Opacity(
        opacity: disabled ? 0.55 : 1.0,
        child: Container(
          width: fullWidth ? double.infinity : null,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: BkoTheme.getBgSurfaceElevated(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: BkoTheme.getBorderSubtle(context)),
          ),
          child: loading
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                )
              : Row(
                  mainAxisSize:
                      fullWidth ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 17, color: accent),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textPri,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

enum StudioBadgeTone { accent, success, error, neutral }

class StudioStatusBadge extends StatelessWidget {
  final String label;
  final StudioBadgeTone tone;
  final IconData? icon;

  const StudioStatusBadge({
    super.key,
    required this.label,
    this.tone = StudioBadgeTone.accent,
    this.icon,
  });

  static StudioBadgeTone toneForStatus(dynamic raw) {
    final status = '$raw'.toUpperCase();
    switch (status) {
      case 'PUBLISHED':
      case 'APPROVED':
      case 'CONFIRMED':
      case 'ACTIVE':
      case 'COMPLETED':
      case 'SUCCESS':
        return StudioBadgeTone.success;
      case 'REJECTED':
      case 'CANCELLED':
      case 'FAILED':
      case 'ERROR':
        return StudioBadgeTone.error;
      case 'ARCHIVED':
      case 'PAUSED':
        return StudioBadgeTone.neutral;
      default:
        return StudioBadgeTone.accent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (tone == StudioBadgeTone.accent && !isDark) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: BkoTheme.goldAccent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: BkoTheme.onBrand),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: BkoTheme.fontPoppins(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: BkoTheme.onBrand,
              ),
            ),
          ],
        ),
      );
    }

    final color = switch (tone) {
      StudioBadgeTone.accent => BkoTheme.getAccent(context),
      StudioBadgeTone.success => BkoTheme.getSuccess(context),
      StudioBadgeTone.error => BkoTheme.getError(context),
      StudioBadgeTone.neutral => BkoTheme.getTextSecondary(context),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: BkoTheme.fontPoppins(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class StudioAlertBanner extends StatelessWidget {
  final String message;
  final StudioBadgeTone tone;
  final VoidCallback? onDismiss;

  const StudioAlertBanner({
    super.key,
    required this.message,
    this.tone = StudioBadgeTone.error,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      StudioBadgeTone.accent => BkoTheme.getAccent(context),
      StudioBadgeTone.success => BkoTheme.getSuccess(context),
      StudioBadgeTone.error => BkoTheme.getError(context),
      StudioBadgeTone.neutral => BkoTheme.getTextSecondary(context),
    };
    final icon = switch (tone) {
      StudioBadgeTone.success => IconsaxPlusLinear.tick_circle,
      StudioBadgeTone.error => IconsaxPlusLinear.warning_2,
      StudioBadgeTone.accent => IconsaxPlusLinear.info_circle,
      StudioBadgeTone.neutral => IconsaxPlusLinear.info_circle,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: BkoTheme.fontPoppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: BkoTheme.getTextPrimary(context),
                height: 1.4,
              ),
            ),
          ),
          if (onDismiss != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onDismiss,
              child: Icon(IconsaxPlusLinear.close_circle, color: color, size: 18),
            ),
          ],
        ],
      ),
    );
  }
}

class StudioInputDecoration {
  static InputDecoration build(
    BuildContext context, {
    String? hintText,
    String? labelText,
    String? errorText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    bool hideCounter = false,
  }) {
    final border = BkoTheme.getBorderSubtle(context);
    final accent = BkoTheme.getAccent(context);
    final errorColor = BkoTheme.getError(context);
    final fill = BkoTheme.getBgSurfaceElevated(context);
    final muted = BkoTheme.getTextMuted(context);
    final secondary = BkoTheme.getTextSecondary(context);

    return InputDecoration(
      hintText: hintText,
      labelText: labelText,
      errorText: errorText,
      errorMaxLines: 3,
      counterText: hideCounter ? '' : null,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      hintStyle: BkoTheme.fontPoppins(fontSize: 13, color: muted),
      labelStyle: BkoTheme.fontPoppins(fontSize: 13, color: secondary),
      errorStyle: BkoTheme.fontPoppins(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: errorColor,
      ),
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: errorColor),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: errorColor, width: 1.5),
      ),
    );
  }
}

class StudioSheetHandle extends StatelessWidget {
  const StudioSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: BkoTheme.getBorderStrong(context),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}
