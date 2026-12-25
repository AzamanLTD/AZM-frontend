// =============================================================================
// AZAMAN RENDER KIT  (milestone M3b)
//
// Small building blocks for the Blender-rendered scenes of the verticals
// (Stay rooms and facade, Eat dining room and dishes, Shop storefront).
//
//   azRenderTier(...)   the visual tier for a widget that may sit above no
//                       ProviderScope (older tests): Lite when there is none.
//   AzRenderTurntable   swipe-to-rotate sprite turntable. Full: a gentle sway
//                       until the first touch. Lite: drag only. Still: two
//                       48dp step buttons and a crossfade, no drag, no motion.
//                       Every frame is a lazily loaded WebP asset. If the
//                       first frame cannot load, [fallback] is shown instead.
//   AzRenderImage       one rendered picture with the same fallback rule.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Resolves the tier for [context] without requiring a [ProviderScope].
AzTier azRenderTierNow(BuildContext context) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final s = container.read(azTierControllerProvider);
    return resolveAzTier(
      override: s.override,
      benchmark: s.benchmark,
      reducedMotion: azReducedMotion(context),
      lowPower: container.read(azLowPowerProvider),
    );
  } catch (_) {
    return azReducedMotion(context) ? AzTier.still : AzTier.lite;
  }
}

/// Rebuilds [builder] with the effective tier, and again when the user changes
/// the visual setting. Works with no [ProviderScope] (Lite).
class AzRenderTierBuilder extends StatefulWidget {
  const AzRenderTierBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, AzTier tier) builder;

  @override
  State<AzRenderTierBuilder> createState() => _AzRenderTierBuilderState();
}

class _AzRenderTierBuilderState extends State<AzRenderTierBuilder> {
  ProviderSubscription<AzTierState>? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub != null) return;
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      _sub = container.listen<AzTierState>(azTierControllerProvider, (_, __) {
        if (mounted) setState(() {});
      });
    } catch (_) {
      // No scope: stays Lite.
    }
  }

  @override
  void dispose() {
    _sub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, azRenderTierNow(context));
}

/// One rendered picture. A failed load shows [fallback] (the painted scene).
class AzRenderImage extends StatelessWidget {
  const AzRenderImage({
    super.key,
    required this.image,
    required this.fallback,
    this.semanticLabel,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  final ImageProvider image;
  final Widget fallback;
  final String? semanticLabel;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Image(
    image: image,
    fit: fit,
    alignment: alignment,
    gaplessPlayback: true,
    semanticLabel: semanticLabel,
    excludeFromSemantics: semanticLabel == null,
    errorBuilder: (_, __, ___) => fallback,
  );
}

/// A drag-to-rotate sprite turntable.
class AzRenderTurntable extends StatefulWidget {
  const AzRenderTurntable({
    super.key,
    required this.frames,
    required this.fallback,
    required this.semanticLabel,
    this.initialFrame,
    this.accent,
    this.overlay,
  });

  /// The frames, in order; the view sways between the first and the last.
  final List<ImageProvider> frames;

  /// Shown when the first frame cannot be loaded.
  final Widget fallback;

  /// What the picture shows, for screen readers.
  final String semanticLabel;

  /// Starts here (default: the middle frame).
  final int? initialFrame;

  /// Colour of the step buttons and the hint.
  final Color? accent;

  /// Drawn over the frames, clipped to the same box (Full: motion touches).
  final Widget? overlay;

  @override
  State<AzRenderTurntable> createState() => _AzRenderTurntableState();
}

class _AzRenderTurntableState extends State<AzRenderTurntable>
    with SingleTickerProviderStateMixin {
  late int _frame = (widget.initialFrame ?? (widget.frames.length ~/ 2)).clamp(
    0,
    widget.frames.isEmpty ? 0 : widget.frames.length - 1,
  );
  double _dragRemainder = 0;
  bool _touched = false;
  bool _precached = false;
  bool _swayPlayed = false;
  bool _broken = false;
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    // Lazy: the shown frame loads first, the rest after the first frame.
    scheduleMicrotask(() async {
      for (var i = 0; i < widget.frames.length; i++) {
        if (!mounted) return;
        var failed = false;
        try {
          await precacheImage(
            widget.frames[i],
            context,
            onError: (_, __) => failed = true,
          );
        } catch (_) {
          failed = true;
        }
        if (failed && i == _frame && mounted) setState(() => _broken = true);
      }
    });
  }

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  void _go(int to) {
    final n = widget.frames.length;
    if (n == 0) return;
    final next = to.clamp(0, n - 1);
    if (next != _frame) setState(() => _frame = next);
  }

  void _touch() {
    if (_touched) return;
    _touched = true;
    _sway.stop();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.frames.isEmpty || _broken) return widget.fallback;
    return AzRenderTierBuilder(
      builder: (context, tier) {
        final still = tier == AzTier.still;
        // One slow sweep there and back, then it rests: ambient motion
        // never runs for ever.
        if (tier == AzTier.full && !_touched && !_swayPlayed) {
          _swayPlayed = true;
          _sway.repeat(reverse: true, count: 2);
        } else if (tier != AzTier.full && _sway.isAnimating) {
          _sway.stop();
        }
        final n = widget.frames.length;
        return Semantics(
          container: true,
          label: widget.semanticLabel,
          value: 'View ${_frame + 1} of $n',
          increasedValue: 'View ${(_frame + 2).clamp(1, n)} of $n',
          decreasedValue: 'View ${_frame.clamp(1, n)} of $n',
          onIncrease: () => _go(_frame + 1),
          onDecrease: () => _go(_frame - 1),
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const ValueKey('az-turntable-drag'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: still ? null : (_) => _touch(),
                onHorizontalDragUpdate: still
                    ? null
                    : (d) {
                        _dragRemainder += d.delta.dx;
                        const step = 26.0;
                        while (_dragRemainder.abs() >= step) {
                          final dir = _dragRemainder > 0 ? 1 : -1;
                          _dragRemainder -= dir * step;
                          _go(_frame - dir);
                        }
                      },
                child: AnimatedBuilder(
                  animation: _sway,
                  builder: (context, _) {
                    final swaying =
                        tier == AzTier.full && !_touched && _sway.isAnimating;
                    final shown = swaying
                        ? (n * 0.25 + _sway.value * (n * 0.5)).floor().clamp(
                            0,
                            n - 1,
                          )
                        : _frame;
                    return AnimatedSwitcher(
                      duration: still
                          ? const Duration(milliseconds: 220)
                          : Duration.zero,
                      child: SizedBox.expand(
                        key: ValueKey(shown),
                        child: AzRenderImage(
                          image: widget.frames[shown],
                          fallback: shown == 0
                              ? widget.fallback
                              : const SizedBox.shrink(),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (widget.overlay != null && tier == AzTier.full)
                IgnorePointer(child: widget.overlay!),
              if (still) ...[
                Positioned(
                  left: 4,
                  bottom: 4,
                  child: _StepButton(
                    key: const ValueKey('az-turntable-prev'),
                    icon: HugeIconsStroke.arrowLeft01,
                    label: 'Turn left',
                    color: widget.accent,
                    onTap: _frame > 0 ? () => _go(_frame - 1) : null,
                  ),
                ),
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: _StepButton(
                    key: const ValueKey('az-turntable-next'),
                    icon: HugeIconsStroke.arrowRight01,
                    label: 'Turn right',
                    color: widget.accent,
                    onTap: _frame < n - 1 ? () => _go(_frame + 1) : null,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon, size: 28, color: onTap == null ? null : color),
    ),
  );
}
