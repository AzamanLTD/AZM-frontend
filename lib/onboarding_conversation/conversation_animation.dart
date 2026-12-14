// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: ANIMATION SLOTS
//
// The conversation asks for four animated things (design note section 8):
//
//   greeter       the mark, listening while the person types
//   celebrate     the three tiers rise and the handle is stamped
//   thinking      the "server is confirming" loader
//   chapterWipe   the transition between chapters
//
// Each one is a SLOT: the screen calls [OnboardingAnimationSet.build] with a
// [SlotRequest] and draws whatever comes back. Today the set is
// [NativeOnboardingAnimations], a Flutter-only stand-in built from the real
// mark's three paths (never a substitute emblem). The Rive artboards are
// played by `RiveOnboardingAnimations` (conversation_rive.dart), which wraps
// this set and falls back to it whenever a file fails to load or bind.
//
// Every slot honours the tier: Full plays, Lite is shorter and simpler, Still
// shows the settled frame with no movement. Reduced motion arrives as Still
// (see `azTierOf`). Nothing here glows or casts a decorative shadow.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

enum OnboardingSlot { greeter, celebrate, thinking, chapterWipe }

/// What a slot needs to draw. Fields a slot does not use are ignored.
@immutable
class SlotRequest {
  const SlotRequest({
    required this.slot,
    required this.tier,
    required this.accent,
    required this.ink,
    this.size = 96,
    this.handle,
    this.busy = false,
    this.listening = false,
    this.mood = 0,
    this.chapter = 0,
    this.offline = false,
  });

  final OnboardingSlot slot;
  final AzTier tier;
  final Color accent;

  /// The neutral colour of the tiers (white or black on the upper tone).
  final Color ink;
  final double size;

  /// Celebrate: the handle to stamp. Null stamps "—".
  final String? handle;

  /// Thinking: true while a server call is in flight.
  final bool busy;

  /// Greeter: the field is focused.
  final bool listening;

  /// Greeter: 0 calm, 1 pleased, 2 puzzled.
  final int mood;

  /// Chapter wipe: the chapter just entered.
  final int chapter;

  /// Greeter: the phone has no connection.
  final bool offline;
}

abstract class OnboardingAnimationSet {
  const OnboardingAnimationSet();
  Widget build(BuildContext context, SlotRequest request);
}

// ── The static mark (the fallback of every slot) ────────────────────────────

/// The real logo, drawn as vectors from `assets/brand/azaman_mark.svg`.
class StaticAzamanMark extends StatelessWidget {
  const StaticAzamanMark({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  static const String asset = 'assets/brand/azaman_mark.svg';

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: SvgPicture.asset(
        asset,
        fit: BoxFit.contain,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      ),
    ),
  );
}

// ── The three tiers, drawn one at a time ────────────────────────────────────

/// Draws crown, middle and foundation with a progress each (0 hidden, 1
/// settled). A tier moves up from [lift] SVG units below and fades in.
class MarkTiersPainter extends CustomPainter {
  MarkTiersPainter({
    required this.color,
    required this.crown,
    required this.middle,
    required this.foundation,
    this.lift = 40,
  });

  final Color color;
  final double crown;
  final double middle;
  final double foundation;
  final double lift;

  static final Path _crown = azPathFromSvg(kAzMarkCrownPath);
  static final Path _middle = azPathFromSvg(kAzMarkMiddlePath);
  static final Path _foundation = azPathFromSvg(kAzMarkFoundationPath);

  @override
  void paint(Canvas canvas, Size size) {
    const b = kAzMarkBounds;
    final s = math.min(size.width / b.width, size.height / b.height);
    final dx = (size.width - b.width * s) / 2 - b.left * s;
    final dy = (size.height - b.height * s) / 2 - b.top * s;
    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(s);
    void tier(Path p, double v, double baseOpacity) {
      if (v <= 0) return;
      canvas.save();
      canvas.translate(0, (1 - v) * lift);
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: baseOpacity * v.clamp(0.0, 1.0)),
      );
      canvas.restore();
    }

    tier(_foundation, foundation, 0.90);
    tier(_middle, middle, 0.96);
    tier(_crown, crown, 1.0);
    canvas.restore();
  }

  @override
  bool shouldRepaint(MarkTiersPainter old) =>
      old.color != color ||
      old.crown != crown ||
      old.middle != middle ||
      old.foundation != foundation ||
      old.lift != lift;
}

// ── The stand-in set ────────────────────────────────────────────────────────

class NativeOnboardingAnimations extends OnboardingAnimationSet {
  const NativeOnboardingAnimations();

  @override
  Widget build(BuildContext context, SlotRequest r) => switch (r.slot) {
    OnboardingSlot.greeter => NativeGreeter(request: r),
    OnboardingSlot.celebrate => NativeCelebrate(request: r),
    OnboardingSlot.thinking => NativeThinking(request: r),
    OnboardingSlot.chapterWipe => NativeChapterWipe(
      key: ValueKey('wipe-${r.chapter}'),
      request: r,
    ),
  };
}

/// Greeter: Full breathes for a few seconds and then rests; Lite and Still
/// hold one calm pose, and the pose follows [SlotRequest.listening] and
/// [SlotRequest.mood].
class NativeGreeter extends StatefulWidget {
  const NativeGreeter({super.key, required this.request});
  final SlotRequest request;

  @override
  State<NativeGreeter> createState() => _NativeGreeterState();
}

class _NativeGreeterState extends State<NativeGreeter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    // Two breaths, then it rests: an idle loop that never stops would keep
    // the screen awake for nothing.
    if (widget.request.tier == AzTier.full) {
      _c.repeat(reverse: true, count: 4);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    if (r.tier == AzTier.still) {
      return StaticAzamanMark(size: r.size, color: r.ink);
    }
    final pose = r.mood == 1 ? 1.06 : (r.mood == 2 ? 0.96 : 1.0);
    final tilt = r.listening ? 0.04 : 0.0;
    final settle = r.tier == AzTier.full
        ? const Duration(milliseconds: 240)
        : const Duration(milliseconds: 120);
    return AnimatedRotation(
      turns: tilt / (2 * math.pi),
      duration: settle,
      child: AnimatedScale(
        scale: pose,
        duration: settle,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Transform.scale(
            scale: 1.0 + 0.03 * Curves.easeInOut.transform(_c.value),
            child: StaticAzamanMark(size: r.size, color: r.ink),
          ),
        ),
      ),
    );
  }
}

/// Celebrate: the tiers rise in turn (foundation, middle, crown), a squircle
/// pill stamps the handle, flat two-tone shapes drift out and stop. Full is
/// 1.6 s, Lite 0.9 s with no shapes, Still is the settled frame.
class NativeCelebrate extends StatefulWidget {
  const NativeCelebrate({super.key, required this.request});
  final SlotRequest request;

  @override
  State<NativeCelebrate> createState() => _NativeCelebrateState();
}

class _NativeCelebrateState extends State<NativeCelebrate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final tier = widget.request.tier;
    _c = AnimationController(
      vsync: this,
      duration: switch (tier) {
        AzTier.full => const Duration(milliseconds: 1600),
        AzTier.lite => const Duration(milliseconds: 900),
        AzTier.still => Duration.zero,
      },
    );
    if (tier == AzTier.still) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _span(double t, double a, double b) =>
      Curves.easeOutCubic.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final label = '@${r.handle ?? '—'}';
    return Semantics(
      label: "You're in, $label",
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final lite = r.tier == AzTier.lite;
          final pillIn = lite ? t : _span(t, 0.7, 1.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: r.size,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    if (r.tier == AzTier.full)
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _ConfettiPainter(
                            progress: t,
                            a: r.accent,
                            b: r.ink,
                          ),
                        ),
                      ),
                    CustomPaint(
                      size: Size.square(r.size),
                      painter: MarkTiersPainter(
                        color: r.ink,
                        foundation: lite ? t : _span(t, 0.0, 0.45),
                        middle: lite ? t : _span(t, 0.2, 0.65),
                        crown: lite ? t : _span(t, 0.4, 0.85),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Opacity(
                opacity: pillIn,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: ShapeDecoration(
                    color: r.accent,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Fourteen flat shapes that drift out from the middle and fade. Positions
/// are fixed (no randomness), so a frame is the same every run.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.progress, required this.a, required this.b});
  final double progress;
  final Color a;
  final Color b;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final out = Curves.easeOutCubic.transform(progress);
    final fade = (1 - ((progress - 0.55) / 0.45)).clamp(0.0, 1.0);
    if (fade <= 0) return;
    for (var i = 0; i < 14; i++) {
      final angle = i * (2 * math.pi / 14) + (i.isEven ? 0.12 : -0.12);
      final dist = size.shortestSide * (0.55 + (i % 3) * 0.16) * out;
      final p = c + Offset(math.cos(angle), math.sin(angle)) * dist;
      final paint = Paint()
        ..color = (i.isEven ? a : b).withValues(alpha: 0.9 * fade);
      final w = 5.0 + (i % 3) * 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: p, width: w, height: w),
          Radius.circular(w / 3),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.progress != progress;
}

/// Thinking: the tiers pulse in turn while a call is in flight. Lite pulses
/// the whole mark's opacity. Still is the static mark (the caption is the
/// caller's job, "Checking").
class NativeThinking extends StatefulWidget {
  const NativeThinking({super.key, required this.request});
  final SlotRequest request;

  @override
  State<NativeThinking> createState() => _NativeThinkingState();
}

class _NativeThinkingState extends State<NativeThinking>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  bool get _moves => widget.request.busy && widget.request.tier != AzTier.still;

  @override
  void initState() {
    super.initState();
    if (_moves) _c.repeat();
  }

  @override
  void didUpdateWidget(NativeThinking old) {
    super.didUpdateWidget(old);
    if (_moves && !_c.isAnimating) {
      _c.repeat();
    } else if (!_moves && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    if (r.tier == AzTier.still || !r.busy) {
      return StaticAzamanMark(size: r.size, color: r.ink);
    }
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          double pulse(double phase) {
            final x = (_c.value + phase) % 1.0;
            return 0.35 + 0.65 * (0.5 - 0.5 * math.cos(2 * math.pi * x));
          }

          if (r.tier == AzTier.lite) {
            return Opacity(
              opacity: pulse(0),
              child: StaticAzamanMark(size: r.size, color: r.ink),
            );
          }
          return CustomPaint(
            size: Size.square(r.size),
            painter: MarkTiersPainter(
              color: r.ink,
              lift: 0,
              foundation: pulse(0.0),
              middle: pulse(0.82),
              crown: pulse(0.66),
            ),
          );
        },
      ),
    );
  }
}

/// Chapter wipe: a band of the chapter's accent sweeps across (Full, 450 ms),
/// a short accent crossfade (Lite), nothing (Still). Ignores touches and is
/// hidden from screen readers.
class NativeChapterWipe extends StatefulWidget {
  const NativeChapterWipe({super.key, required this.request});
  final SlotRequest request;

  @override
  State<NativeChapterWipe> createState() => _NativeChapterWipeState();
}

class _NativeChapterWipeState extends State<NativeChapterWipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.request.tier == AzTier.full
        ? const Duration(milliseconds: 450)
        : const Duration(milliseconds: 200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.request.tier != AzTier.still && widget.request.chapter > 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    if (r.tier == AzTier.still || r.chapter == 0) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final t = _c.value;
            if (t >= 1) return const SizedBox.shrink();
            if (r.tier == AzTier.lite) {
              return ColoredBox(
                color: r.accent.withValues(alpha: 0.25 * (1 - t)),
                child: const SizedBox.expand(),
              );
            }
            return LayoutBuilder(
              builder: (_, box) {
                final w = box.maxWidth;
                final band = w * 0.35;
                final x = -band + (w + band) * Curves.easeInOut.transform(t);
                return Stack(
                  children: [
                    Positioned(
                      left: x,
                      top: 0,
                      bottom: 0,
                      width: band,
                      child: ColoredBox(
                        color: r.accent.withValues(alpha: 0.22),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
