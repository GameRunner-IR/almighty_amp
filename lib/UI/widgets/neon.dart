import 'package:flutter/material.dart';

import '../theme.dart';

/// Presentation-only helpers for the "powered-on hardware" look.
///
/// Everything here is static: small, bounded box shadows and gradients only.
/// No animations, blurs, shaders or custom painters are used, so the cost of
/// an illuminated control is the same as any other decorated box.
class Neon {
  const Neon._();

  /// A restrained outer glow. Keep [blur] small; large blurs are expensive.
  static List<BoxShadow> glow(
    Color color, {
    double alpha = 0.30,
    double blur = 10,
    double spread = 0,
    Offset offset = Offset.zero,
  }) {
    return [
      BoxShadow(
        color: color.withValues(alpha: alpha),
        blurRadius: blur,
        spreadRadius: spread,
        offset: offset,
      ),
    ];
  }

  /// A dormant surface: clearly present, but not powered on.
  static BoxDecoration dormantBox({required double radius}) {
    return BoxDecoration(
      color: AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.outlineVariant),
    );
  }

  static BoxDecoration sliderTrack({required bool enabled}) {
    return BoxDecoration(
      color: enabled ? AppColors.surfaceContainerHighest : AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(
        color: enabled ? AppColors.outlineVariant : AppColors.outline,
      ),
    );
  }

  static BoxDecoration sliderFill({required Color color, required bool enabled}) {
    if (!enabled) {
      return BoxDecoration(
        color: AppColors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(4),
      );
    }
    return BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      gradient: LinearGradient(
        colors: [
          color.withValues(alpha: 0.88),
          color,
        ],
      ),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: 0.58),
          blurRadius: 10,
          spreadRadius: 1,
        ),
      ],
    );
  }

  static BoxDecoration sliderThumb({
    required Color color,
    required bool enabled,
    required BorderRadius radius,
  }) {
    if (!enabled) {
      return BoxDecoration(
        color: AppColors.textDisabled,
        borderRadius: radius,
        border: Border.all(color: AppColors.outline),
      );
    }
    return BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.42),
          color,
          color.withValues(alpha: 0.90),
        ],
      ),
      border: Border.all(color: Colors.white.withValues(alpha: 0.52)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: color.withValues(alpha: 0.80),
          blurRadius: 11,
          spreadRadius: 1,
        ),
      ],
    );
  }

  /// Text/icon level emission for small LEDs (preset icons, transport icons).
  static List<Shadow> iconShadows(
    Color color, {
    double alpha = 0.72,
    double blur = 10,
  }) {
    return [
      Shadow(
        color: color.withValues(alpha: alpha),
        blurRadius: blur,
      ),
    ];
  }

  /// Stronger two-layer halo for circular LEDs, so the icon itself reads as a
  /// lit element rather than relying on a surrounding box.
  static List<Shadow> iconGlow(
    Color color, {
    double alpha = 0.90,
    double blur = 15,
  }) {
    return [
      Shadow(
        color: color.withValues(alpha: alpha),
        blurRadius: blur,
      ),
      Shadow(
        color: color.withValues(alpha: alpha * 0.55),
        blurRadius: blur * 0.45,
      ),
    ];
  }
}

/// Wraps a control in a static outer glow when [active] is true.
///
/// The child keeps its normal size and hit area; only painting changes.
class NeonGlow extends StatelessWidget {
  final bool active;
  final Color color;
  final double alpha;
  final double blur;
  final double spread;
  final BorderRadius borderRadius;
  final Widget child;

  const NeonGlow({
    super.key,
    required this.child,
    this.active = true,
    this.color = AppColors.accent,
    this.alpha = 0.30,
    this.blur = 10,
    this.spread = 0,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
  });

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: Neon.glow(
          color,
          alpha: alpha,
          blur: blur,
          spread: spread,
        ),
      ),
      child: child,
    );
  }
}
