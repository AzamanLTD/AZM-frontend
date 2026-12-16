import 'package:flutter/material.dart';

/// Dissolves the top [extent] dp of [child] into whatever is behind it, so
/// scrolling content never meets a hard straight edge under a pinned header.
///
/// A plain alpha ramp (a [ShaderMask] with a linear gradient), not a blur or
/// frosted glass: it is the same in Full, Lite and Still, has no motion, and
/// works over any background in light and dark. The ramp is smooth (smoothstep
/// stops) so no band is visible. Taps pass straight through; only the paint is
/// masked.
class TopEdgeFade extends StatelessWidget {
  const TopEdgeFade({super.key, required this.child, this.extent = 20});

  final Widget child;

  /// How tall the fade is, in dp.
  final double extent;

  /// The alpha at fraction [t] (0 at the very top edge, 1 once past the fade).
  static double alphaAt(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        if (!h.isFinite || h <= extent) return child;
        const steps = 8;
        final frac = extent / h;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              for (var i = 0; i <= steps; i++)
                Color.fromRGBO(0, 0, 0, alphaAt(i / steps)),
              const Color(0xFF000000),
            ],
            stops: [for (var i = 0; i <= steps; i++) frac * i / steps, 1.0],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}
