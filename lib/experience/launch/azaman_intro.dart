// =============================================================================
// AZAMAN — LAUNCH
//
// The splash, drawn in code from the master mark (azaman_mark.dart):
//
//   0.00s  The mark alone, centred, in the theme's metal: silver on black,
//          gunmetal on light. This frame is also the native launch screen,
//          so the hand-off from the operating system is invisible.
//   0.14s  It turns to liquid: ripples refract it, with red and cyan
//          fringes (the earlier launch's refraction), and a wave spreading
//          from its centre carries Ghana's colours through it. Red crown,
//          gold middle, green foundation; the water settles.
//   0.90s  One heartbeat: the mark pulses and breathes out a glow of the
//          three colours.
//   1.30s  The mark becomes the A of Azaman. It moves left and settles to
//          cap height while "zaman" glides in beside it.
//   1.96s  A light passes across the lockup.
//   2.44s  Held until the app is ready, then it blurs away.
//
// Start-up work runs behind it; the splash leaves when both are done. It
// plays once per app process.
// =============================================================================

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'azaman_mark.dart';

export 'azaman_mark.dart';

/// One timing contract for the splash, its callers and the tests.
abstract final class AzamanIntro {
  // Milliseconds from the first frame.

  /// The refraction: it builds, holds while the colour passes, and settles.
  static const int refractStart = 140;
  static const int refractFull = 480;
  static const int refractSettle = 620;
  static const int refractEnd = 1100;

  /// The wave that carries Ghana's colours out from the mark's centre.
  static const int waveStart = 260;
  static const int waveEnd = 880;

  static const int pulseStart = 900;
  static const int pulseEnd = 1500;
  static const int lockupStart = 1180;
  static const int lockupEnd = 1760;

  /// The word slides out from behind the mark while the mark is still
  /// settling, faded in from the mark's edge so the two never cross.
  static const int wordStart = 1440;
  static const int wordEnd = 1980;
  static const int glintStart = 1980;
  static const int glintEnd = 2440;

  /// The whole entrance, including the glint. The splash never leaves before
  /// this has played.
  static const Duration total = Duration(milliseconds: 2440);

  /// The blur-out, played once the app is ready to show its first screen.
  static const Duration exit = Duration(milliseconds: 420);

  /// With reduced motion there is no travel: the mark cross-fades to the
  /// finished lockup, and fades away the same way.
  static const Duration reducedFade = Duration(milliseconds: 240);

  /// The mark's width at frame 0, in logical pixels. The native launch
  /// screens draw it at exactly this size, centred.
  static const double markWidth = 96;
}

/// The splash's look in each brightness. Artwork, not theme tokens.
@immutable
class LaunchChrome {
  const LaunchChrome({
    required this.background,
    required this.metal,
    required this.word,
    required this.glowOpacity,
    required this.glint,
  });

  final Color background;

  /// The mark before Ghana's colours rise through it.
  final MarkMaterial metal;

  /// "zaman": top to bottom across the x-height.
  final List<Color> word;
  final double glowOpacity;
  final Color glint;

  static const LaunchChrome dark = LaunchChrome(
    background: Color(0xFF000000),
    metal: MarkMaterial.silver,
    word: <Color>[Color(0xFFFFFFFF), Color(0xFFEDEFF1), Color(0xFFC2C6CA)],
    glowOpacity: 0.42,
    glint: Color(0x8CFFFFFF),
  );

  /// On paper the light that crosses the lockup is steel, not white: white
  /// over near-black letters reads as a hole, steel reads as a sheen.
  static const LaunchChrome light = LaunchChrome(
    background: Color(0xFFF4F4F7),
    metal: MarkMaterial.graphite,
    word: <Color>[Color(0xFF4F585F), Color(0xFF2A3035), Color(0xFF111417)],
    glowOpacity: 0.18,
    glint: Color(0x669FAAB2),
  );

  /// Follows the DEVICE's light or dark setting, not the app's: the native
  /// launch screen in front of it can only follow the device, and the two
  /// must match.
  static LaunchChrome of(BuildContext context) =>
      MediaQuery.platformBrightnessOf(context) == Brightness.dark
      ? dark
      : light;
}

/// Where everything sits on a screen of a given size.
@immutable
class LaunchLayout {
  const LaunchLayout._({
    required this.heroInk,
    required this.lockInk,
    required this.fontSize,
    required this.wordLeft,
    required this.baseline,
    required this.lockupBounds,
  });

  // Inter's proportions, in em.
  static const double _capHeight = 0.727;
  static const double xHeight = 0.546;

  /// The mark stands above cap height and a hair below the baseline. Its
  /// crown and feet are round, and it is three open bands rather than a solid
  /// letter, so at cap height exactly it looks smaller than the letters
  /// beside it.
  static const double _markHeight = _capHeight * 1.12;
  static const double _markDrop = 0.008;
  static const double _gap = 0.012;

  /// The lockup's width as a share of the screen, within limits.
  static const double _share = 0.56;
  static const double _minWidth = 180;
  static const double _maxWidth = 300;

  /// [wordEm] is the width of "zaman" for a 1px font size.
  factory LaunchLayout.of(Size size, double wordEm) {
    final center = size.center(Offset.zero);
    final heroInk = AzamanMarkGeometry.inkRect(center, AzamanIntro.markWidth);
    final markEm = _markHeight / AzamanMarkGeometry.aspect;
    final lockWidth = (size.width * _share).clamp(_minWidth, _maxWidth);
    final f = lockWidth / (markEm + _gap + wordEm);
    final baseline = center.dy + _capHeight * f / 2;
    final markH = _markHeight * f;
    final lockInk = Rect.fromLTWH(
      center.dx - lockWidth / 2,
      baseline + _markDrop * f - markH,
      markH / AzamanMarkGeometry.aspect,
      markH,
    );
    return LaunchLayout._(
      heroInk: heroInk,
      lockInk: lockInk,
      fontSize: f,
      wordLeft: lockInk.right + _gap * f,
      baseline: baseline,
      lockupBounds: Rect.fromLTRB(
        lockInk.left,
        lockInk.top,
        center.dx + lockWidth / 2,
        lockInk.bottom,
      ),
    );
  }

  /// The mark at frame 0 (and on the native launch screen).
  final Rect heroInk;

  /// The mark as the A of the lockup.
  final Rect lockInk;
  final double fontSize;
  final double wordLeft;
  final double baseline;
  final Rect lockupBounds;
}

/// Test hook: the entrance plays once per process, and tests need to clear
/// that between cases.
@visibleForTesting
void resetLaunchPlayGuard() => AzamanLaunchState._playedInProcess = false;

/// The launch splash.
///
/// [onSettled] fires once the entrance has fully played (straight away when
/// it already played in this process). The caller then awaits
/// [AzamanLaunchState.exit] before it navigates, so the app's first screen
/// arrives after the blur-out, never in the middle of it.
class AzamanLaunch extends StatefulWidget {
  const AzamanLaunch({
    super.key,
    this.onSettled,
    this.reduceMotion = false,
    this.chrome,
  });

  final VoidCallback? onSettled;

  /// The device asked for less motion: no travel, only cross-fades.
  final bool reduceMotion;

  /// Defaults to [LaunchChrome.of].
  final LaunchChrome? chrome;

  @override
  State<AzamanLaunch> createState() => AzamanLaunchState();
}

class AzamanLaunchState extends State<AzamanLaunch>
    with TickerProviderStateMixin {
  /// One entrance per app process. A rebuild, a theme change or the splash
  /// route being built again shows the finished lockup instead.
  static bool _playedInProcess = false;

  late final AnimationController _entrance;
  late final AnimationController _exit;
  late final bool _reduced = widget.reduceMotion;
  bool _settledReported = false;

  MarkRaster? _metal;
  MarkRaster? _ghana;
  MarkRaster? _silhouette;
  MarkMaterial? _rasterMetal;
  double? _rasterRatio;
  final _WordArt _word = _WordArt();
  final _Refraction _refraction = _Refraction();

  @override
  void initState() {
    super.initState();
    final replay = _playedInProcess;
    _playedInProcess = true;
    _entrance = AnimationController(
      vsync: this,
      duration: _reduced ? AzamanIntro.reducedFade : AzamanIntro.total,
    );
    _exit = AnimationController(
      vsync: this,
      duration: _reduced ? AzamanIntro.reducedFade : AzamanIntro.exit,
    );
    if (replay) {
      // Jump to the end BEFORE listening, and report after the first frame:
      // reporting from inside initState would let a caller's setState run
      // during build.
      _entrance.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportSettled());
    } else {
      _entrance
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _reportSettled();
        })
        ..forward();
    }
  }

  void _reportSettled() {
    if (_settledReported || !mounted) return;
    _settledReported = true;
    widget.onSettled?.call();
  }

  Future<void>? _exiting;

  /// Plays the blur-out and completes when it has finished. Every call while
  /// it plays gets the same future, so a second caller cannot cut the first
  /// one short. Also safe before the entrance has finished and after
  /// unmount.
  Future<void> exit() {
    if (!mounted) return Future<void>.value();
    return _exiting ??= () async {
      try {
        await _exit.forward().orCancel;
      } on TickerCanceled {
        // Unmounted mid-exit: nothing left to wait for.
      }
    }();
  }

  LaunchChrome get _chrome => widget.chrome ?? LaunchChrome.of(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepareRasters();
  }

  @override
  void didUpdateWidget(AzamanLaunch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chrome != widget.chrome) _prepareRasters();
  }

  /// Renders both metals once, at this screen's density, so each frame only
  /// moves and clips two images instead of re-running every blur.
  void _prepareRasters() {
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final metal = _chrome.metal;
    if (_metal != null && _rasterMetal == metal && _rasterRatio == ratio) {
      return;
    }
    // At the mark's own size, so the hero frames draw it 1:1. The pulse's
    // 6% swell is brief and in motion; the lockup only ever scales it down.
    // The clear margin lets the refraction push pixels outward without
    // running off the edge of the image.
    const width = AzamanIntro.markWidth;
    const padding = _Refraction.padding;
    _metal?.dispose();
    _metal = MarkRaster.render(
      metal,
      maxInkWidth: width,
      pixelRatio: ratio,
      padding: padding,
    );
    if (_ghana == null || _rasterRatio != ratio) {
      _ghana?.dispose();
      _ghana = MarkRaster.render(
        MarkMaterial.ghana,
        maxInkWidth: width,
        pixelRatio: ratio,
        padding: padding,
      );
      _silhouette?.dispose();
      _silhouette = MarkRaster.silhouette(
        maxInkWidth: width,
        pixelRatio: ratio,
        padding: padding,
      );
    }
    _rasterMetal = metal;
    _rasterRatio = ratio;
  }

  @override
  void dispose() {
    _entrance.dispose();
    _exit.dispose();
    _metal?.dispose();
    _ghana?.dispose();
    _silhouette?.dispose();
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = _chrome;
    return Semantics(
      label: 'Azaman',
      image: true,
      child: ColoredBox(
        color: chrome.background,
        child: SizedBox.expand(
          child: CustomPaint(
            painter: _LaunchPainter(
              entrance: _entrance,
              exit: _exit,
              reduced: _reduced,
              chrome: chrome,
              metal: _metal!,
              ghana: _ghana!,
              silhouette: _silhouette!,
              refraction: _refraction,
              word: _word,
            ),
          ),
        ),
      ),
    );
  }
}

/// "zaman", laid out once per size and look.
class _WordArt {
  TextPainter? _painter;
  double? _fontSize;
  LaunchChrome? _chrome;
  double? _em;

  static TextStyle _style(double fontSize) => TextStyle(
    fontFamily: 'Inter',
    fontSize: fontSize,
    height: 1,
    letterSpacing: -0.02 * fontSize,
    fontVariations: const <FontVariation>[FontVariation('wght', 590)],
  );

  /// Width of "zaman" for a 1px font size.
  double get em {
    if (_em != null) return _em!;
    final probe = TextPainter(
      text: TextSpan(text: 'zaman', style: _style(100)),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    _em = probe.width / 100;
    probe.dispose();
    return _em!;
  }

  TextPainter painter(double fontSize, LaunchChrome chrome) {
    if (_painter != null && _fontSize == fontSize && _chrome == chrome) {
      return _painter!;
    }
    _painter?.dispose();
    final probe = TextPainter(
      text: TextSpan(text: 'zaman', style: _style(fontSize)),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    final baseline = probe.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    probe.dispose();
    // The metal runs across the x-height, as it does down the mark.
    final shader = ui.Gradient.linear(
      Offset(0, baseline - LaunchLayout.xHeight * fontSize),
      Offset(0, baseline),
      chrome.word,
      const <double>[0, 0.5, 1],
    );
    _painter = TextPainter(
      text: TextSpan(
        text: 'zaman',
        style: _style(fontSize).copyWith(foreground: Paint()..shader = shader),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    _fontSize = fontSize;
    _chrome = chrome;
    return _painter!;
  }

  void dispose() => _painter?.dispose();
}

class _LaunchPainter extends CustomPainter {
  _LaunchPainter({
    required this.entrance,
    required this.exit,
    required this.reduced,
    required this.chrome,
    required this.metal,
    required this.ghana,
    required this.silhouette,
    required this.refraction,
    required this.word,
  }) : super(repaint: Listenable.merge(<Listenable>[entrance, exit]));

  final Animation<double> entrance;
  final Animation<double> exit;
  final bool reduced;
  final LaunchChrome chrome;
  final MarkRaster metal;
  final MarkRaster ghana;
  final MarkRaster silhouette;
  final _Refraction refraction;
  final _WordArt word;

  static double _seg(double t, int from, int to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final layout = LaunchLayout.of(size, word.em);
    final e = exit.value;

    if (e > 0) {
      // The exit: the whole lockup softens, swells slightly and fades.
      final blur = 20 * Curves.easeOutSine.transform(e);
      final opacity = 1 - Curves.easeInCubic.transform(e);
      if (opacity <= 0) return;
      // The mark and the lockup are both centred on the screen, so the exit
      // grows from the same point whenever it starts.
      final focus = size.center(Offset.zero);
      canvas.saveLayer(
        // Only the artwork and the reach of the blur, not the whole screen.
        layout.heroInk.expandToInclude(layout.lockupBounds).inflate(90),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, opacity)
          ..imageFilter = blur > 0.05 && !reduced
              ? ui.ImageFilter.blur(
                  sigmaX: blur,
                  sigmaY: blur,
                  tileMode: TileMode.decal,
                )
              : null,
      );
      if (!reduced) {
        final grow = 1 + 0.04 * Curves.easeOutCubic.transform(e);
        canvas.translate(focus.dx, focus.dy);
        canvas.scale(grow);
        canvas.translate(-focus.dx, -focus.dy);
      }
    }

    if (reduced) {
      _paintReduced(canvas, layout, Curves.easeInOut.transform(entrance.value));
    } else {
      _paintEntrance(
        canvas,
        layout,
        entrance.value * AzamanIntro.total.inMilliseconds,
      );
    }

    if (e > 0) canvas.restore();
  }

  void _paintReduced(Canvas canvas, LaunchLayout layout, double f) {
    if (f < 1) metal.draw(canvas, layout.heroInk, opacity: 1 - f);
    if (f > 0) {
      ghana.draw(canvas, layout.lockInk, opacity: f);
      _paintWord(canvas, layout, opacity: f, shift: 0, blur: 0);
    }
  }

  void _paintEntrance(Canvas canvas, LaunchLayout layout, double t) {
    // Travel into the lockup.
    final travel = Curves.easeInOutCubic.transform(
      _seg(t, AzamanIntro.lockupStart, AzamanIntro.lockupEnd),
    );
    var ink = Rect.lerp(layout.heroInk, layout.lockInk, travel)!;

    // The heartbeat: a quick swell and a slower settle.
    final beat = _seg(t, AzamanIntro.pulseStart, AzamanIntro.pulseEnd);
    final swell = beat <= 0 || beat >= 1
        ? 0.0
        : beat < 0.26
        ? Curves.easeOutCubic.transform(beat / 0.26)
        : 1 - Curves.easeInOutCubic.transform((beat - 0.26) / 0.74);
    if (swell > 0) {
      final k = 1 + 0.06 * swell;
      ink = Rect.fromCenter(
        center: ink.center,
        width: ink.width * k,
        height: ink.height * k,
      );
    }
    if (beat > 0 && beat < 1) _paintGlow(canvas, ink, beat);

    final glint = _seg(t, AzamanIntro.glintStart, AzamanIntro.glintEnd);
    final glinting = glint > 0 && glint < 1;
    if (glinting) {
      canvas.saveLayer(layout.lockupBounds.inflate(24), Paint());
    }

    // The mark turns to liquid and Ghana's colours pass through it.
    if (t <= AzamanIntro.refractStart) {
      // Still the native launch frame: drawn as the vector, exactly as the
      // native images were rendered.
      paintAzamanMark(canvas, ink, chrome.metal);
    } else if (t >= AzamanIntro.refractEnd) {
      ghana.draw(canvas, ink);
    } else {
      _paintRefraction(canvas, ink, t);
    }

    // "zaman" glides in from the right as the mark settles into the A.
    final w = Curves.easeOutCubic.transform(
      _seg(t, AzamanIntro.wordStart, AzamanIntro.wordEnd),
    );
    if (w > 0) {
      _paintWord(
        canvas,
        layout,
        opacity: w,
        shift: (1 - w) * 0.5 * layout.fontSize,
        blur: (1 - w) * 7,
        // Invisible at the mark's moving edge, so a letter never lies over
        // the mark; the word seems to come out from behind it. The fade
        // withdraws behind the mark as the word arrives, so the finished
        // lockup is fully solid.
        emergeFrom: ink.right - 0.3 * layout.fontSize * w,
      );
    }

    if (glinting) {
      _paintGlint(canvas, layout.lockupBounds, glint);
      canvas.restore();
    }
  }

  /// How strongly the mark is refracted: builds, holds while the colour
  /// passes, settles to nothing.
  static double _refractAmount(double t) {
    double smooth(double a, double b) {
      final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
      return x * x * (3 - 2 * x);
    }

    return smooth(
          AzamanIntro.refractStart.toDouble(),
          AzamanIntro.refractFull.toDouble(),
        ) *
        (1 -
            smooth(
              AzamanIntro.refractSettle.toDouble(),
              AzamanIntro.refractEnd.toDouble(),
            ));
  }

  /// The mark seen through moving water: refracted, with red and cyan
  /// fringes, while a wave from its centre turns the metal to Ghana's colours
  /// behind it.
  void _paintRefraction(Canvas canvas, Rect ink, double t) {
    final amount = _refractAmount(t);
    final wave = Curves.easeInOutCubic.transform(
      _seg(t, AzamanIntro.waveStart, AzamanIntro.waveEnd),
    );
    final out = metal.placement(ink);
    final front = _Refraction.frontRadius(wave);
    refraction.update(
      out: out,
      image: metal.image,
      inkWidthInImage: metal.inkInImage.width * metal.pixelRatio,
      seconds: t / 1000,
      strength: amount * 0.065,
      front: front,
      // The wave front itself is a lens, strongest mid-way.
      frontStrength: 0.03 * math.sin(math.pi * wave),
      fringe: 0.006 + amount * 0.026,
    );

    // The colour fringes sit behind the mark and show where it has moved.
    final fringe = amount * 0.7;
    if (fringe > 0.01) {
      refraction.draw(
        canvas,
        silhouette.image,
        refraction.uvRed,
        opacity: fringe,
        tint: const Color(0xFFFF2E63),
      );
      refraction.draw(
        canvas,
        silhouette.image,
        refraction.uvCyan,
        opacity: fringe,
        tint: const Color(0xFF22E4FF),
      );
    }

    if (wave <= 0) {
      refraction.draw(canvas, metal.image, refraction.uv);
      return;
    }
    if (wave >= 1) {
      refraction.draw(canvas, ghana.image, refraction.uv);
      return;
    }

    // Metal outside the wave front, Ghana inside it. The two are added in
    // their own layer with complementary masks, so where they meet the
    // result is an exact blend: no doubled shadow, no seam.
    final centre = ink.center;
    final reach = front * ink.width;
    final feather = _Refraction.feather * ink.width;
    final inner = math.max(reach - feather / 2, 0.0);
    final outer = math.max(reach + feather / 2, 0.01);
    final stops = <double>[0, inner / outer, 1];
    Shader mask(bool inside) => ui.Gradient.radial(
      centre,
      outer,
      inside
          ? const <Color>[
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ]
          : const <Color>[
              Color(0x00000000),
              Color(0x00000000),
              Color(0xFF000000),
            ],
      stops,
    );

    canvas.saveLayer(out, Paint());
    canvas.saveLayer(out, Paint());
    refraction.draw(canvas, metal.image, refraction.uv);
    canvas.drawRect(
      out,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = mask(false),
    );
    canvas.restore();
    canvas.saveLayer(out, Paint()..blendMode = BlendMode.plus);
    refraction.draw(canvas, ghana.image, refraction.uv);
    canvas.drawRect(
      out,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = mask(true),
    );
    canvas.restore();
    canvas.restore();
  }

  /// The pulse's glow: each tier breathes out its own colour.
  void _paintGlow(Canvas canvas, Rect ink, double beat) {
    final strength =
        math.pow(math.sin(math.pi * beat), 1.3) * chrome.glowOpacity;
    if (strength <= 0.002) return;
    final s = ink.width / AzamanMarkGeometry.ink.width;
    final radius =
        ink.width * (0.42 + 0.38 * Curves.easeOutCubic.transform(beat));
    for (var i = 0; i < 3; i++) {
      final (top, bottom) = AzamanMarkGeometry.tierSpans[i];
      final center = Offset(
        ink.center.dx,
        ink.top + ((top + bottom) / 2 - AzamanMarkGeometry.ink.top) * s,
      );
      final tint = AzamanMarkGeometry.ghanaTints[i];
      final r = radius * (i == 2 ? 1.15 : 0.85);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            r,
            <Color>[
              tint.withValues(alpha: strength),
              tint.withValues(alpha: strength * 0.35),
              tint.withValues(alpha: 0),
            ],
            const <double>[0, 0.45, 1],
          ),
      );
    }
  }

  void _paintWord(
    Canvas canvas,
    LaunchLayout layout, {
    required double opacity,
    required double shift,
    required double blur,
    double? emergeFrom,
  }) {
    final painter = word.painter(layout.fontSize, chrome);
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    final origin = Offset(layout.wordLeft + shift, layout.baseline - baseline);
    final area = (origin & painter.size).inflate(blur * 3 + 4);
    // The fade from the mark's edge only matters while the word could still
    // reach it.
    final ramp = 0.3 * layout.fontSize;
    final masked = emergeFrom != null && emergeFrom + ramp > origin.dx;
    final layered = opacity < 1 || blur > 0.05 || masked;
    if (layered) {
      canvas.saveLayer(
        area,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, opacity)
          ..imageFilter = blur > 0.05
              ? ui.ImageFilter.blur(
                  sigmaX: blur,
                  sigmaY: blur,
                  tileMode: TileMode.decal,
                )
              : null,
      );
    }
    if (masked) canvas.saveLayer(area, Paint());
    painter.paint(canvas, origin);
    if (masked) {
      canvas.drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(emergeFrom, 0),
            Offset(emergeFrom + ramp, 0),
            const <Color>[Color(0x00000000), Color(0xFF000000)],
          ),
      );
      canvas.restore();
    }
    if (layered) canvas.restore();
  }

  /// A band of light crossing the lockup, drawn only on what is already
  /// there (the caller holds the lockup in a layer).
  void _paintGlint(Canvas canvas, Rect bounds, double g) {
    final p = Curves.easeInOutSine.transform(g);
    final band = bounds.height * 1.1;
    const tilt = 0.36; // ~20 degrees
    final x = bounds.left - band + p * (bounds.width + band * 2);
    final from = Offset(x - band / 2, bounds.center.dy - band / 2 * tilt);
    final to = Offset(x + band / 2, bounds.center.dy + band / 2 * tilt);
    final peak = chrome.glint;
    final strength = math.sin(math.pi * g);
    canvas.drawRect(
      bounds.inflate(24),
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = ui.Gradient.linear(
          from,
          to,
          <Color>[
            peak.withValues(alpha: 0),
            peak.withValues(alpha: peak.a * strength),
            peak.withValues(alpha: 0),
          ],
          const <double>[0.2, 0.5, 0.8],
        ),
    );
  }

  @override
  bool shouldRepaint(_LaunchPainter old) =>
      old.chrome != chrome ||
      old.metal != metal ||
      old.ghana != ghana ||
      old.silhouette != silhouette ||
      old.reduced != reduced ||
      old.entrance != entrance ||
      old.exit != exit;
}

/// The earlier launch's liquid refraction (rive/azaman-liquid/liquid.luau),
/// ported: a grid over the mark image whose texture lookups are pushed
/// around by radial ripples, a swirl and a cross-current, with red and cyan
/// copies offset sideways for the colour fringes.
///
/// The constants are the original's, measured in mark widths (its mesh was
/// the mark's own image), so the ripples keep their size relative to the
/// mark. The mark images carry a clear margin ([padding]) so refracted
/// pixels have room to move instead of being cut at the image's edge.
class _Refraction {
  static const int _n = 36;
  static const int _row = _n + 1;

  /// Clear space around the mark in its images, per side, as a share of the
  /// mark's width.
  static const double padding = 0.24;

  /// Softness of the colour front, in mark widths.
  static const double feather = 0.14;

  /// The colour front's radius from the mark's centre, in mark widths, for
  /// wave progress [p]: from just inside the centre to past the corners.
  static double frontRadius(double p) => -feather + p * (0.72 + 2 * feather);

  final Float32List _positions = Float32List(_row * _row * 2);
  final Float32List uv = Float32List(_row * _row * 2);
  final Float32List uvRed = Float32List(_row * _row * 2);
  final Float32List uvCyan = Float32List(_row * _row * 2);
  final Uint16List _indices = () {
    final out = Uint16List(_n * _n * 6);
    var k = 0;
    for (var y = 0; y < _n; y++) {
      for (var x = 0; x < _n; x++) {
        final a = y * _row + x;
        final b = a + 1;
        final c = a + _row;
        final d = c + 1;
        out
          ..[k++] = a
          ..[k++] = c
          ..[k++] = b
          ..[k++] = b
          ..[k++] = c
          ..[k++] = d;
      }
    }
    return out;
  }();

  /// Lays the grid over [out] (where the image lands on screen) and works
  /// out every texture lookup for this moment.
  void update({
    required Rect out,
    required ui.Image image,
    required double inkWidthInImage,
    required double seconds,
    required double strength,
    required double front,
    required double frontStrength,
    required double fringe,
  }) {
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    final t = seconds;
    final offset = fringe * inkWidthInImage;
    var i = 0;
    for (var y = 0; y <= _n; y++) {
      for (var x = 0; x <= _n; x++) {
        final u = x / _n;
        final v = y / _n;
        // Position relative to the mark's centre, in mark widths.
        final qx = (u - 0.5) * w / inkWidthInImage;
        final qy = (v - 0.5) * h / inkWidthInImage;
        final r = math.sqrt(qx * qx + qy * qy);
        final nx = qx / math.max(r, 0.001);
        final ny = qy / math.max(r, 0.001);
        final ripple =
            math.sin(r * 31 - t * 7.4) * math.exp(-r * 2.2) +
            0.5 * math.sin(r * 58 - t * 9.2) * math.exp(-r * 3.8);
        final swirl = math.sin(r * 15 - t * 3.8 + qy * 7) * math.exp(-r * 2.6);
        final cross =
            math.sin((qx + 0.5) * 12 + (qy + 0.5) * 8 - t * 5.5) *
            math.exp(-r * 1.3);
        final d = (r - front) / 0.07;
        final lens = frontStrength * math.exp(-d * d);
        final sx =
            nx * ripple * strength -
            ny * swirl * strength * 0.58 +
            cross * strength * 0.2 +
            nx * lens;
        final sy =
            ny * ripple * strength +
            nx * swirl * strength * 0.58 +
            cross * strength * 0.13 +
            ny * lens;

        _positions[i] = out.left + u * out.width;
        _positions[i + 1] = out.top + v * out.height;
        final tx = u * w + sx * inkWidthInImage;
        final ty = v * h + sy * inkWidthInImage;
        uv[i] = tx;
        uv[i + 1] = ty;
        uvRed[i] = tx - offset;
        uvRed[i + 1] = ty;
        uvCyan[i] = tx + offset;
        uvCyan[i + 1] = ty;
        i += 2;
      }
    }
  }

  /// Draws [image] through the grid, sampling it at [lookups].
  void draw(
    Canvas canvas,
    ui.Image image,
    Float32List lookups, {
    double opacity = 1,
    Color? tint,
  }) {
    final paint = Paint()
      ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0))
      ..shader = ImageShader(
        image,
        TileMode.decal,
        TileMode.decal,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.medium,
      );
    if (tint != null) {
      paint.colorFilter = ColorFilter.mode(tint, BlendMode.srcIn);
    }
    canvas.drawVertices(
      ui.Vertices.raw(
        VertexMode.triangles,
        _positions,
        textureCoordinates: lookups,
        indices: _indices,
      ),
      BlendMode.srcOver,
      paint,
    );
  }
}
