// =============================================================================
// PORTHOLE GLASS  (plan U.3, Y; approved mock 15 Dec 2026)
//
// The glass over each porthole scene and the lens used when diving in.
//
//   Full  - `shaders/porthole.frag` draws the lens, the rim glint and a trace of
//           frost. The glint follows the One Sun light plus device tilt. With no
//           sensor it simply stays where the time of day puts it.
//   Lite  - a static gradient highlight (no shader, no sensor).
//   Still - no extra glass layer at all. Reduced motion always gives Still.
//
// If a shader fails to load, or the engine cannot use shaders as image filters,
// Full quietly falls back to the Lite glass and the 3 percent scale lens hint.
// Nothing on screen depends on a shader being available.
//
// Cost: one cheap fragment pass per porthole that only repaints when the glint
// moves, the sensor is only listened to while the row is on screen and its
// ticker is enabled, and the dive filter exists only while the dive runs.
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_tier.dart';

// ── Shaders ─────────────────────────────────────────────────────────────────

const String portholeGlassAsset = 'shaders/porthole.frag';
const String portholeLensAsset = 'shaders/porthole_lens.frag';

/// Loads and caches the two compiled programs. A failed load is remembered as
/// null so the fallbacks are used without retrying every frame.
class PortholeShaders {
  PortholeShaders._();

  static Future<ui.FragmentProgram?>? _glass;
  static Future<ui.FragmentProgram?>? _lens;
  static ui.FragmentProgram? _glassReady;
  static ui.FragmentProgram? _lensReady;

  /// Tests replace this to simulate a missing or broken shader.
  @visibleForTesting
  static Future<ui.FragmentProgram> Function(String asset) loader =
      ui.FragmentProgram.fromAsset;

  static Future<ui.FragmentProgram?> glass() =>
      _glass ??= _load(portholeGlassAsset, (p) => _glassReady = p);

  static Future<ui.FragmentProgram?> lens() =>
      _lens ??= _load(portholeLensAsset, (p) => _lensReady = p);

  /// The glass program if it has finished loading, else null. Never waits.
  static ui.FragmentProgram? get glassIfReady => _glassReady;

  /// The lens program if it has finished loading, else null. Never waits.
  static ui.FragmentProgram? get lensIfReady => _lensReady;

  /// Starts loading both, so the first dive never waits on a shader.
  static void warmUp() {
    glass();
    lens();
  }

  static Future<ui.FragmentProgram?> _load(
    String asset,
    void Function(ui.FragmentProgram) ready,
  ) async {
    try {
      final p = await loader(asset);
      ready(p);
      return p;
    } catch (e) {
      debugPrint('Porthole: $asset unavailable, using the Lite glass ($e)');
      return null;
    }
  }

  @visibleForTesting
  static void reset() {
    _glass = null;
    _lens = null;
    _glassReady = null;
    _lensReady = null;
    loader = ui.FragmentProgram.fromAsset;
  }
}

// ── The glint (pure) ────────────────────────────────────────────────────────

/// Where the One Sun light lands on the glass, in disc units (-1..1, y down).
@immutable
class PortholeGlint {
  const PortholeGlint({
    required this.x,
    required this.y,
    required this.color,
    required this.intensity,
  });

  final double x;
  final double y;
  final Color color;
  final double intensity;

  /// A calm upper-left light: the fallback with no sun, no sensor.
  static const PortholeGlint fixed = PortholeGlint(
    x: -.34,
    y: -.42,
    color: Color(0xFFFFFFFF),
    intensity: .8,
  );

  @override
  bool operator ==(Object other) =>
      other is PortholeGlint &&
      other.x == x &&
      other.y == y &&
      other.color == color &&
      other.intensity == intensity;

  @override
  int get hashCode => Object.hash(x, y, color, intensity);
}

/// The glint for [tier]. Pure.
///
/// The time-of-day light leans the glint left or right as the sun crosses the
/// sky; tilt then moves it further, but only in Full (see [azTiltAllowed]).
/// Every other tier, and Full with no sensor, gets a fixed, steady glint.
PortholeGlint portholeGlintFor({
  required AzLight base,
  required AzTilt tilt,
  required AzTier tier,
}) {
  final t = azTiltAllowed(tier) ? tilt : AzTilt.zero;
  final x = (-.30 + .42 * base.direction.x + t.xDeg / azMaxTiltDeg * .36).clamp(
    -.8,
    .8,
  );
  final y = (-.40 - .30 * base.direction.y + t.yDeg / azMaxTiltDeg * .26).clamp(
    -.8,
    -.05,
  );
  return PortholeGlint(
    x: x.toDouble(),
    y: y.toDouble(),
    color: base.color,
    intensity: base.intensity.clamp(0.0, 1.0),
  );
}

// ── Scope: shares the program and the glint with every disc in a row ────────

/// What a disc needs to draw its glass. Null outside a [PortholeGlassScope].
@immutable
class PortholeGlassData {
  const PortholeGlassData({
    required this.tier,
    required this.program,
    required this.glint,
  });

  final AzTier tier;

  /// Null until the shader has loaded, or for good if it failed.
  final ui.FragmentProgram? program;
  final ValueListenable<PortholeGlint> glint;

  /// Which glass this scope gives a disc.
  PortholeGlassKind get kind {
    if (tier == AzTier.still) return PortholeGlassKind.none;
    if (tier == AzTier.full && program != null) return PortholeGlassKind.shader;
    return PortholeGlassKind.gradient;
  }
}

enum PortholeGlassKind { none, gradient, shader }

class _GlassInherited extends InheritedWidget {
  const _GlassInherited({required this.data, required super.child});
  final PortholeGlassData data;

  @override
  bool updateShouldNotify(_GlassInherited old) =>
      old.data.tier != data.tier ||
      old.data.program != data.program ||
      old.data.glint != data.glint;
}

/// Owns the glint and the shader for the discs below it.
class PortholeGlassScope extends ConsumerStatefulWidget {
  const PortholeGlassScope({
    super.key,
    required this.tier,
    required this.child,
  });

  final AzTier tier;
  final Widget child;

  static PortholeGlassData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassInherited>()?.data;

  @override
  ConsumerState<PortholeGlassScope> createState() => _PortholeGlassScopeState();
}

class _PortholeGlassScopeState extends ConsumerState<PortholeGlassScope> {
  final ValueNotifier<PortholeGlint> _glint = ValueNotifier(
    PortholeGlint.fixed,
  );
  ui.FragmentProgram? _program;

  @override
  void initState() {
    super.initState();
    _maybeLoad();
  }

  @override
  void didUpdateWidget(PortholeGlassScope old) {
    super.didUpdateWidget(old);
    _maybeLoad();
  }

  void _maybeLoad() {
    if (widget.tier != AzTier.full || _program != null) return;
    PortholeShaders.warmUp();
    PortholeShaders.glass().then((p) {
      if (mounted && p != null && p != _program) setState(() => _program = p);
    });
  }

  @override
  void dispose() {
    _glint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tier = widget.tier;
    if (tier == AzTier.full && TickerMode.valuesOf(context).enabled) {
      // Listening here (and only here) means the sensor is released the moment
      // the row leaves the screen or the tier drops.
      // The time-of-day light is read afresh on every build rather than from
      // the minute-ticking provider: the glint moves with tilt many times a
      // minute anyway, and this keeps a periodic timer out of the row.
      final base = lightForTime(
        ref.read(azClockProvider)(),
        harmattan: ref.watch(azHarmattanProvider),
      );
      final tilt = ref.watch(azTiltProvider).valueOrNull ?? AzTilt.zero;
      _glint.value = portholeGlintFor(base: base, tilt: tilt, tier: tier);
    } else if (tier != AzTier.full) {
      _glint.value = PortholeGlint.fixed;
    }
    return _GlassInherited(
      data: PortholeGlassData(
        tier: tier,
        program: tier == AzTier.full ? _program : null,
        glint: _glint,
      ),
      child: widget.child,
    );
  }
}

// ── Layers ──────────────────────────────────────────────────────────────────

/// The glass layer for a disc, or nothing for Still. Sits above the scene.
class PortholeGlassLayer extends StatelessWidget {
  const PortholeGlassLayer({super.key, required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final data = PortholeGlassScope.maybeOf(context);
    if (data == null) return const SizedBox.shrink();
    switch (data.kind) {
      case PortholeGlassKind.none:
        return const SizedBox.shrink();
      case PortholeGlassKind.gradient:
        return const IgnorePointer(
          key: ValueKey('porthole-glass-gradient'),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: Alignment(-.42, -.5),
                radius: .8,
                colors: [Color(0x38FFFFFF), Color(0x00FFFFFF)],
                stops: [0, 1],
              ),
            ),
            child: SizedBox.expand(),
          ),
        );
      case PortholeGlassKind.shader:
        return IgnorePointer(
          child: _ShaderGlass(
            key: const ValueKey('porthole-glass-shader'),
            program: data.program!,
            glint: data.glint,
            isDark: isDark,
          ),
        );
    }
  }
}

class _ShaderGlass extends StatefulWidget {
  const _ShaderGlass({
    super.key,
    required this.program,
    required this.glint,
    required this.isDark,
  });

  final ui.FragmentProgram program;
  final ValueListenable<PortholeGlint> glint;
  final bool isDark;

  @override
  State<_ShaderGlass> createState() => _ShaderGlassState();
}

class _ShaderGlassState extends State<_ShaderGlass> {
  late ui.FragmentShader _shader = widget.program.fragmentShader();

  @override
  void didUpdateWidget(_ShaderGlass old) {
    super.didUpdateWidget(old);
    if (old.program != widget.program) {
      _shader.dispose();
      _shader = widget.program.fragmentShader();
    }
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: PortholeGlassPainter(
        shader: _shader,
        glint: widget.glint,
        isDark: widget.isDark,
      ),
    ),
  );
}

/// Paints the glass shader. Repaints only when the glint moves.
class PortholeGlassPainter extends CustomPainter {
  PortholeGlassPainter({
    required this.shader,
    required this.glint,
    required this.isDark,
  }) : super(repaint: glint);

  final ui.FragmentShader shader;
  final ValueListenable<PortholeGlint> glint;
  final bool isDark;

  static const double frost = .5;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final g = glint.value;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, g.x)
      ..setFloat(3, g.y)
      ..setFloat(4, g.color.r)
      ..setFloat(5, g.color.g)
      ..setFloat(6, g.color.b)
      ..setFloat(7, g.intensity)
      ..setFloat(8, frost)
      ..setFloat(9, isDark ? 1 : 0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(PortholeGlassPainter old) =>
      old.shader != shader || old.isDark != isDark || old.glint != glint;
}

// ── The dive lens ───────────────────────────────────────────────────────────

/// How the dive bends the page at its mid-point.
enum PortholeLensMode {
  /// The refraction shader as an image filter (Full, Impeller, shader loaded).
  shader,

  /// The 3 percent scale hint (Full, no usable shader).
  scale,

  /// No lens (Lite and Still).
  none,
}

/// Which lens to use. Pure.
PortholeLensMode portholeLensMode({
  required AzTier tier,
  required bool programReady,
  required bool filterSupported,
}) {
  if (tier != AzTier.full) return PortholeLensMode.none;
  return programReady && filterSupported
      ? PortholeLensMode.shader
      : PortholeLensMode.scale;
}

/// Whether the engine can run a fragment shader as an image filter. False on
/// anything that throws, so the caller falls back.
bool portholeFilterSupported() {
  try {
    return ui.ImageFilter.isShaderFilterSupported;
  } catch (_) {
    return false;
  }
}

/// The refraction strength for dive progress [p] (0..1): a bell that is zero
/// at both ends and one half-way.
double portholeLensStrength(double p) {
  final x = p.clamp(0.0, 1.0);
  final s = 1 - (2 * x - 1).abs();
  return s * s * (3 - 2 * s); // smoothstep of a triangle: soft in and out
}

/// Wraps [child] in the refraction filter. Below a tiny strength the child is
/// returned untouched, so the start and end of the dive pay nothing.
class PortholeLens extends StatelessWidget {
  const PortholeLens({
    super.key,
    required this.program,
    required this.centre,
    required this.radius,
    required this.strength,
    required this.size,
    required this.child,
  });

  final ui.FragmentProgram program;
  final Offset centre;
  final double radius;
  final double strength;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (strength < .004) return child;
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, centre.dx)
      ..setFloat(3, centre.dy)
      ..setFloat(4, radius)
      ..setFloat(5, strength);
    return ImageFiltered(
      imageFilter: ui.ImageFilter.shader(shader),
      child: child,
    );
  }
}
