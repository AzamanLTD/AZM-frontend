import 'package:flutter/material.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/motion_tokens.dart';

/// Home and Work share resting dimensions even when their destinations differ.
abstract final class NavBandMetrics {
  static const double itemHeight = 48;
  static const double barExtra = 4;
  static const double sideButton = 50;
  static const double maxBarWidth = 214;

  static double bottomInset(double safeArea) =>
      safeArea > 0 ? safeArea + AzSpace.sm : AzSpace.lg;
}

/// The badge, if any, scales with the icon but stays outside its crossfade.
class NavTabGlyph extends StatelessWidget {
  const NavTabGlyph({
    super.key,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.colors,
    this.decorate,
  });

  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final AzamanColors colors;
  final Widget Function(Widget glyph)? decorate;

  @override
  Widget build(BuildContext context) {
    final time = AzMotion.of(context).travel
        ? MotionTokens.fast
        : Duration.zero;
    final glyph = AnimatedSwitcher(
      duration: time,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.8, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: Icon(
        selected ? activeIcon : icon,
        key: ValueKey(selected),
        color: selected ? colors.accent : colors.textTertiary,
        size: 26,
      ),
    );
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1.0, end: selected ? 1.0 : 0.92),
        duration: time,
        curve: MotionTokens.spring,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: decorate?.call(glyph) ?? glyph,
      ),
    );
  }
}
