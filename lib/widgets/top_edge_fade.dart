import 'package:flutter/material.dart';

/// Dissolves the top [extent] dp of [child] into whatever is behind it, so
/// scrolling content never meets a hard straight edge under a pinned header.
///
/// A plain alpha ramp (a [ShaderMask] with a linear gradient), not a blur or
/// frosted glass: it is the same in Full, Lite and Still, has no motion, and
/// works over any background in light and dark. The ramp is smooth (smoothstep
/// stops) so no band is visible. Taps pass straight through; only the paint is
/// masked.
///
/// Where the page behind is one flat colour, give it as [ground]. The fade is
/// then a short strip of that colour drawn over the edge: the same picture,
/// pixel for pixel, without the phone drawing the whole list aside and masking
/// it on every frame that anything in it moves. Leave [ground] out over a
/// picture, a gradient or doodles.
class TopEdgeFade extends StatelessWidget {
  const TopEdgeFade({
    super.key,
    required this.child,
    this.extent = 20,
    this.ground,
  }) : _fromBottom = false;

  /// The same fade on the bottom edge: content dissolves as it scrolls under
  /// a composer or a bottom bar.
  const TopEdgeFade.bottom({
    super.key,
    required this.child,
    this.extent = 20,
    this.ground,
  }) : _fromBottom = true;

  final bool _fromBottom;

  final Widget child;

  /// How tall the fade is, in dp.
  final double extent;

  /// The one flat, opaque colour behind [child], when there is one.
  final Color? ground;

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
        final ground = this.ground;
        if (ground != null) {
          return Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              Positioned(
                left: 0,
                right: 0,
                top: _fromBottom ? null : 0,
                bottom: _fromBottom ? 0 : null,
                height: extent,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: _fromBottom
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        end: _fromBottom
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        colors: [
                          for (var i = 0; i <= steps; i++)
                            ground.withValues(alpha: 1 - alphaAt(i / steps)),
                        ],
                        stops: [for (var i = 0; i <= steps; i++) i / steps],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        final frac = extent / h;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: _fromBottom ? Alignment.bottomCenter : Alignment.topCenter,
            end: _fromBottom ? Alignment.topCenter : Alignment.bottomCenter,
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
