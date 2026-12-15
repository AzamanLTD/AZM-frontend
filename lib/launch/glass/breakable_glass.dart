// =============================================================================
// AZAMAN — THE BREAKABLE GLASS
//
// A locked feature sits behind frosted glass, tinted to its own colour, over a
// real (but non-functional) preview of the screen. Three taps:
//
//   1. a hairline crack spreads from the exact touch point, light haptic;
//   2. the crack branches and a glint runs along it, medium haptic;
//   3. the glass breaks into shards that fall away from the touch point with
//      depth and a little spin, strong haptic. Then [onBroken] fires.
//
// How it is built (the hybrid): Flutter owns the frost, the cracks and the
// shard physics. At rest there is exactly ONE live blur. On the first tap the
// frosted screen is captured once as a single image; at the break each shard is
// that one image clipped by a triangle and drawn by ONE painter, so there is
// never a blur per shard. The shatter lasts at most 1.5 s, then the shards,
// the image and the controllers are released.
//
// Tiers (plan U.4), reduced motion always resolves to Still before it gets here:
//   Full  — live blur, crack draws on, branches plus glint, spinning shards.
//   Lite  — flat tint (no live blur), cracks fade in, fewer larger shards, no
//           spin, 0.7 s.
//   Still — flat tint, no crack, no shards: one tap goes straight on, with a
//           short crossfade.
//
// Screen readers and keyboards get a single button: activating it skips the
// game and goes straight to [onBroken].
// =============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/glass/glass_geometry.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/glass/az_glass.dart';

/// The mark's aspect (575.2 x 556.2 of `assets/brand/azaman_mark.svg`).
const double _kMarkAspect = 575.2 / 556.2;

class BreakableGlass extends StatefulWidget {
  const BreakableGlass({
    super.key,
    required this.child,
    required this.tint,
    required this.tier,
    required this.dark,
    required this.semanticLabel,
    required this.chipLabel,
    required this.onBroken,
    this.seed = 7,
  });

  /// The locked screen's preview, shown under the glass. It is decorative:
  /// hidden from screen readers and from touch until the glass is gone.
  final Widget child;

  /// The feature's own colour.
  final Color tint;

  /// The effective tier (reduced motion already applied).
  final AzTier tier;

  /// Dark mode: the glass is smoked instead of milky.
  final bool dark;

  /// What a screen reader says about the glass.
  final String semanticLabel;

  /// The line on the lock chip.
  final String chipLabel;

  /// Called once the glass is gone (after the shatter, or at once in Still).
  final VoidCallback onBroken;

  /// Seeds the cracks and shards so a given glass breaks the same way.
  final int seed;

  @override
  State<BreakableGlass> createState() => BreakableGlassState();
}

class BreakableGlassState extends State<BreakableGlass>
    with TickerProviderStateMixin {
  final GlobalKey _snapKey = GlobalKey(debugLabel: 'breakable-glass-snapshot');

  late final AnimationController _c1 = AnimationController(vsync: this);
  late final AnimationController _c2 = AnimationController(vsync: this);
  late final AnimationController _glint = AnimationController(vsync: this);
  late final AnimationController _fall = AnimationController(vsync: this);

  /// 0 = whole, 1 = hairline, 2 = branched, 3 = breaking.
  int _stage = 0;
  bool _shattering = false;
  bool _broken = false;
  bool _frostOn = true;
  bool _fadingOut = false;

  Offset _origin = Offset.zero;
  Size _size = Size.zero;
  List<GlassCrack> _cracks = const [];
  List<GlassShard> _shards = const [];
  ui.Image? _snapshot;

  /// How far the glass has got: 0 whole .. 3 breaking. For tests.
  int get stage => _stage;
  bool get isBroken => _broken;

  AzTier get _tier => widget.tier;

  @override
  void dispose() {
    _c1.dispose();
    _c2.dispose();
    _glint.dispose();
    _fall.dispose();
    _snapshot?.dispose();
    _snapshot = null;
    super.dispose();
  }

  // ── Taps ──────────────────────────────────────────────────────────────────

  void _onTapDown(TapDownDetails d) => _origin = d.localPosition;

  void _onTap() {
    if (_shattering || _broken) return;
    if (_tier == AzTier.still) {
      _skipToEnd();
      return;
    }
    final full = _tier == AzTier.full;
    switch (_stage) {
      case 0:
        if (_origin == Offset.zero) _origin = _size.center(Offset.zero);
        _stage = 1;
        _cracks = buildCracks(origin: _origin, stage: 1, seed: widget.seed);
        _c1.duration = Duration(milliseconds: full ? 380 : 160);
        _c1.forward(from: 0);
        unawaited(AzHaptics.play(AzMaterial.glass, AzTouch.tap));
        unawaited(_capture());
      case 1:
        _stage = 2;
        _cracks = buildCracks(origin: _origin, stage: 2, seed: widget.seed);
        _c2.duration = Duration(milliseconds: full ? 420 : 160);
        _c2.forward(from: 0);
        if (full) {
          _glint.duration = const Duration(milliseconds: 900);
          _glint.forward(from: 0);
        }
        unawaited(AzHaptics.play(AzMaterial.wood, AzTouch.tap));
      default:
        _shatter();
    }
    setState(() {});
  }

  /// A screen reader, a keyboard, or Still: no game, straight on.
  void _skipToEnd() {
    if (_broken || _shattering) return;
    setState(() {
      _stage = 3;
      _broken = true;
      _fadingOut = true;
    });
    widget.onBroken();
  }

  /// One capture of the frosted screen, taken while the member is still
  /// tapping, so the break itself never waits on it.
  Future<void> _capture() async {
    try {
      final box = _snapKey.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary) return;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final img = await box.toImage(pixelRatio: math.min(dpr, 2.0));
      if (!mounted || _broken) {
        img.dispose();
        return;
      }
      _snapshot?.dispose();
      _snapshot = img;
    } catch (_) {
      // No snapshot: the shards fall as flat tinted glass instead.
    }
  }

  void _shatter() {
    final full = _tier == AzTier.full;
    _stage = 3;
    _shattering = true;
    _frostOn = false;
    _shards = buildShards(
      size: _size,
      origin: _origin,
      columns: full ? 6 : 4,
      spin: full,
      seed: widget.seed + 4,
    );
    _fall.duration = Duration(milliseconds: full ? 1500 : 700);
    unawaited(AzHaptics.play(AzMaterial.metal, AzTouch.tap));
    _fall.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _shattering = false;
        _broken = true;
        _shards = const [];
        _cracks = const [];
        _snapshot?.dispose();
        _snapshot = null;
      });
      widget.onBroken();
    });
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final still = _tier == AzTier.still;
    final blur = _tier == AzTier.full;

    return LayoutBuilder(
      builder: (context, c) {
        _size = c.biggest;
        final glass = Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              key: _snapKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AbsorbPointer(
                    absorbing: !_broken,
                    child: ExcludeSemantics(child: widget.child),
                  ),
                  if (_frostOn)
                    Positioned.fill(
                      child: AnimatedOpacity(
                        opacity: _fadingOut ? 0 : 1,
                        // A short crossfade for Still and for screen readers;
                        // the shatter removes the frost at once.
                        duration: Duration(milliseconds: _fadingOut ? 160 : 0),
                        onEnd: () {
                          if (_fadingOut && mounted) {
                            setState(() => _frostOn = false);
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Frost(
                              tint: widget.tint,
                              dark: widget.dark,
                              blur: blur,
                            ),
                            _GlassFace(
                              chipLabel: widget.chipLabel,
                              hint: still
                                  ? 'Tap to see early access'
                                  : 'Tap the glass',
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_cracks.isNotEmpty && !_shattering && !_broken)
              IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('glass-cracks'),
                  painter: _CracksPainter(
                    cracks: _cracks,
                    p1: _c1,
                    p2: _c2,
                    glint: _glint,
                    drawOn: _tier == AzTier.full,
                  ),
                ),
              ),
            if (_shattering)
              IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('glass-shards'),
                  painter: _ShardsPainter(
                    shards: _shards,
                    t: _fall,
                    image: _snapshot,
                    tint: widget.tint,
                    dark: widget.dark,
                  ),
                ),
              ),
          ],
        );

        if (_broken) return glass;

        return Semantics(
          container: true,
          button: true,
          label: widget.semanticLabel,
          onTap: _skipToEnd,
          child: FocusableActionDetector(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  _skipToEnd();
                  return null;
                },
              ),
            },
            child: GestureDetector(
              key: const ValueKey('breakable-glass'),
              behavior: HitTestBehavior.opaque,
              onTapDown: _onTapDown,
              onTap: _onTap,
              child: glass,
            ),
          ),
        );
      },
    );
  }
}

// ── Frost ───────────────────────────────────────────────────────────────────

class _Frost extends StatelessWidget {
  const _Frost({required this.tint, required this.dark, required this.blur});

  final Color tint;
  final bool dark;
  final bool blur;

  /// The tinted pane. [lift] is the extra opacity that has to do the hiding
  /// when there is no live blur behind it.
  Widget _pane(double lift) {
    final top = dark
        ? Color.alphaBlend(
            tint.withValues(alpha: 0.30),
            Colors.black.withValues(alpha: 0.66 + lift * 0.4),
          )
        : Color.alphaBlend(
            tint.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.62 + lift),
          );
    final bottom = dark
        ? Color.alphaBlend(
            tint.withValues(alpha: 0.18),
            Colors.black.withValues(alpha: 0.70 + lift * 0.4),
          )
        : Color.alphaBlend(
            tint.withValues(alpha: 0.24),
            Colors.white.withValues(alpha: 0.44 + lift),
          );
    return DecoratedBox(
      key: const ValueKey('glass-pane'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (blur)
            // The one live blur, from the shared glass layer, so Reduce
            // effects and high contrast switch it off like every other glass.
            AzGlassBackdrop.builder(
              sigma: AzGlass.fullBlur,
              builder: (context, tier) =>
                  _pane(tier == AzGlassTier.solid ? 0.22 : 0),
            )
          else
            _pane(0.22),
          const IgnorePointer(
            child: CustomPaint(painter: _GrainPainter(), size: Size.infinite),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0x55FFFFFF), width: 1.5),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [Color(0x26FFFFFF), Color(0x00FFFFFF)],
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fine static grain so the glass reads as material, not a flat veil.
class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(3);
    final n = ((size.width * size.height) / 520).clamp(200, 1600).toInt();
    final light = <Offset>[];
    final shade = <Offset>[];
    for (var i = 0; i < n; i++) {
      final o = Offset(
        rnd.nextDouble() * size.width,
        rnd.nextDouble() * size.height,
      );
      (i.isEven ? light : shade).add(o);
    }
    final p = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    p.color = const Color(0x1AFFFFFF);
    canvas.drawPoints(ui.PointMode.points, light, p);
    p.color = const Color(0x0F000000);
    canvas.drawPoints(ui.PointMode.points, shade, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The arch mark, the lock chip and the hint, centred on the glass.
class _GlassFace extends StatelessWidget {
  const _GlassFace({required this.chipLabel, required this.hint});

  final String chipLabel;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Align(
              alignment: const Alignment(0, -0.38),
              child: SizedBox(
                key: const ValueKey('glass-mark'),
                width: 76,
                height: 76 / _kMarkAspect,
                child: SvgPicture.asset(
                  'assets/brand/azaman_mark.svg',
                  fit: BoxFit.contain,
                  colorFilter: const ColorFilter.mode(
                    Color(0xE6FFFFFF),
                    BlendMode.srcIn,
                  ),
                  excludeFromSemantics: true,
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 64 + bottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    key: const ValueKey('glass-chip'),
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: ShapeDecoration(
                      color: const Color(0x4D000000),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(48),
                      ),
                      shadows: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          HugeIconsStroke.lockKey,
                          size: 20,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            chipLabel,
                            textAlign: TextAlign.center,
                            style: AzText.button.copyWith(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hint,
                    key: const ValueKey('glass-hint'),
                    style: AzText.caption.copyWith(
                      color: const Color(0xD9FFFFFF),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Cracks ──────────────────────────────────────────────────────────────────

class _CracksPainter extends CustomPainter {
  _CracksPainter({
    required this.cracks,
    required this.p1,
    required this.p2,
    required this.glint,
    required this.drawOn,
  }) : _paths = [for (final c in cracks) c.toPath()],
       super(repaint: Listenable.merge([p1, p2, glint]));

  final List<GlassCrack> cracks;
  final Animation<double> p1;
  final Animation<double> p2;
  final Animation<double> glint;

  /// Full: the crack draws on along its length. Lite: it fades in whole.
  final bool drawOn;

  final List<Path> _paths;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final light = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final stage2 = Path();
    for (var i = 0; i < cracks.length; i++) {
      final c = cracks[i];
      final raw = c.stage == 1 ? p1.value : p2.value;
      final local = ((raw - c.delay) / (1 - c.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final path = _paths[i];
      Path shown = path;
      double alpha = 1;
      if (drawOn) {
        shown = Path();
        for (final m in path.computeMetrics()) {
          shown.addPath(m.extractPath(0, m.length * local), Offset.zero);
        }
      } else {
        alpha = local;
      }
      dark
        ..strokeWidth = c.width + 1.4
        ..color = Color.fromRGBO(0, 0, 0, 0.32 * alpha);
      canvas.drawPath(shown.shift(const Offset(0.8, 1)), dark);
      light
        ..strokeWidth = c.width
        ..color = Color.fromRGBO(255, 255, 255, 0.92 * alpha);
      canvas.drawPath(shown, light);
      if (c.stage == 2) stage2.addPath(path, Offset.zero);
    }

    // One glint: a single bright band sweeping across every crack at once.
    final g = glint.value;
    if (g > 0 && g < 1 && p2.value > 0.3) {
      final x = size.width * (-0.3 + 1.6 * g);
      final band = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4
        ..shader = ui.Gradient.linear(
          Offset(x - 70, 0),
          Offset(x + 70, size.height * 0.5),
          const [Color(0x00FFFFFF), Color(0xF2FFFFFF), Color(0x00FFFFFF)],
          const [0, 0.5, 1],
        );
      canvas.drawPath(stage2, band);
    }
  }

  @override
  bool shouldRepaint(covariant _CracksPainter old) =>
      old.cracks != cracks || old.drawOn != drawOn;
}

// ── Shards ──────────────────────────────────────────────────────────────────

/// All the falling pieces in ONE painter: the single snapshot, clipped per
/// triangle. No blur here.
class _ShardsPainter extends CustomPainter {
  _ShardsPainter({
    required this.shards,
    required this.t,
    required this.image,
    required this.tint,
    required this.dark,
  }) : super(repaint: t);

  final List<GlassShard> shards;
  final Animation<double> t;
  final ui.Image? image;
  final Color tint;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final flat = dark
        ? Color.alphaBlend(
            tint.withValues(alpha: 0.24),
            const Color(0xCC000000),
          )
        : Color.alphaBlend(
            tint.withValues(alpha: 0.30),
            const Color(0xCCFFFFFF),
          );
    final img = image;
    final src = img == null
        ? null
        : Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final dst = Offset.zero & size;
    final paint = Paint()..isAntiAlias = true;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..isAntiAlias = true;

    for (final s in shards) {
      final u = ((t.value - s.delay) / 0.55).clamp(0.0, 1.0);
      final e = u * u; // gravity
      final opacity = 1 - ((u - 0.6) / 0.4).clamp(0.0, 1.0);
      if (opacity <= 0) continue;
      final c = s.centroid;
      canvas.save();
      canvas.translate(s.drift * e, s.fall * e);
      canvas.translate(c.dx, c.dy);
      canvas.rotate(s.spin * e);
      final k = 1 - 0.12 * e;
      canvas.scale(k, k);
      canvas.translate(-c.dx, -c.dy);
      final path = s.toPath();
      canvas.save();
      canvas.clipPath(path, doAntiAlias: true);
      if (img != null) {
        paint.color = Color.fromRGBO(255, 255, 255, opacity);
        canvas.drawImageRect(img, src!, dst, paint);
      } else {
        paint.color = flat.withValues(alpha: flat.a * opacity);
        canvas.drawPath(path, paint);
      }
      canvas.restore();
      edge.color = Color.fromRGBO(255, 255, 255, 0.4 * opacity);
      canvas.drawPath(path, edge);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ShardsPainter old) =>
      old.shards != shards || old.image != image;
}
