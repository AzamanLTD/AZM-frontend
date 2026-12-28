// =============================================================================
// THE VERTICAL ENTRANCE HERO  (plan E.3, U.3; porthole mock 15 Dec 2026)
//
// The band that sits in the upper tone when a porthole has been dived into.
// It continues the dive: the same glass disc and scene the user just tapped,
// larger, beside the vertical's name, with a backdrop that belongs to that
// vertical alone and is tinted in its colour:
//
//   Eat   steam rising over a table line (an empty dining room)
//   Shop  a scalloped striped awning over a shelf line
//   Stay  a dusk sky, a moon and a skyline of warm windows
//   Ride  a road with moving dashes and a headlight beam
//   Fuel  a lit canopy with a falling drop
//
// Tiers (plan U.4): Full steps the backdrop at 30 frames a second, Lite at 6,
// Still paints one static frame. Reduced motion always gives Still. The clock
// stops with the route (TickerMode), so a covered entrance costs nothing.
//
// No glow: only flat tints and the disc's contact shadow. Unknown values show
// a dash, never 0.
// =============================================================================

import 'category_art.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_tier.dart';

/// Height of the hero band (the disc is [kEntranceDiscSize] inside it).
const double kEntranceHeroHeight = 124;
const double kEntranceDiscSize = 92;

/// The one line under each vertical's name. Values the server has not given
/// yet are a dash.
String entranceTagline(PortholeVertical v) => switch (v) {
  PortholeVertical.eat => 'Restaurants and dishes near you',
  PortholeVertical.shop => 'Stores and their shelves',
  PortholeVertical.stay => 'Hotels, rooms and events',
  PortholeVertical.ride => 'Operators and trips',
  PortholeVertical.fuel => 'Fuel stations',
};

// Keep the full Stay action readable in the half-width hero. Wrap the
// words before scaling down and reserve the original 48 dp tap area.
class _StayExploreLabel extends StatelessWidget {
  const _StayExploreLabel();

  @override
  Widget build(BuildContext context) {
    final font = MediaQuery.textScalerOf(context).scale(14);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 48),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: font * 8),
          child: const Text(
            'Browse rooms and events',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }
}

class VerticalEntranceHero extends StatefulWidget {
  const VerticalEntranceHero({
    super.key,
    required this.vertical,
    required this.isDark,
    required this.tier,
    required this.ink,
    required this.mutedInk,
    this.onExplore,
    this.categoryHome = false,
    this.height = kEntranceHeroHeight,
  });

  final PortholeVertical vertical;
  final bool isDark;
  final AzTier tier;
  final Color ink;
  final Color mutedInk;
  final VoidCallback? onExplore;
  final bool categoryHome;

  /// Of the category's own page. The rest are always [kEntranceHeroHeight].
  final double height;

  @override
  State<VerticalEntranceHero> createState() => _VerticalEntranceHeroState();
}

class _VerticalEntranceHeroState extends State<VerticalEntranceHero>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _sync();
  }

  @override
  void didUpdateWidget(VerticalEntranceHero old) {
    super.didUpdateWidget(old);
    if (old.tier != widget.tier || old.vertical != widget.vertical) _sync();
  }

  void _sync() {
    if (widget.categoryHome || widget.tier == AzTier.still) {
      _ticker.stop();
      _clock.value = 0;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  bool get _travel =>
      widget.vertical == PortholeVertical.ride ||
      widget.vertical == PortholeVertical.stay;

  void _onTick(Duration elapsed) {
    if (_travel && elapsed.inMilliseconds >= 900) {
      _clock.value = 1;
      _ticker.stop();
      return;
    }
    final fps = widget.tier == AzTier.lite ? portholeLiteFps : portholeFullFps;
    final secs = elapsed.inMilliseconds / 1000.0;
    _clock.value = (secs * fps).floorToDouble() / fps;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.vertical;
    if (widget.categoryHome) {
      return SizedBox(
        key: ValueKey('entrance-hero-${v.name}'),
        height: widget.height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Semantics(
                          header: true,
                          label: '${v.label}. ${entranceTagline(v)}',
                          excludeSemantics: true,
                          child: Text(
                            v.label,
                            style: TextStyle(
                              color: widget.ink,
                              fontSize: 50,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.onExplore != null)
                      TextButton(
                        onPressed: widget.onExplore,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: EdgeInsets.zero,
                          foregroundColor: widget.ink,
                        ),
                        child: v == PortholeVertical.stay
                            ? const _StayExploreLabel()
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  v == PortholeVertical.shop
                                      ? 'My sizes'
                                      : 'Find trips',
                                  maxLines: 1,
                                ),
                              ),
                      ),
                  ],
                ),
              ),
              Expanded(child: CategoryArt(vertical: v)),
            ],
          ),
        ),
      );
    }
    final animated = widget.tier != AzTier.still;
    if (_travel) {
      final ride = v == PortholeVertical.ride;
      return SizedBox(
        key: ValueKey('entrance-hero-${v.name}'),
        height: kEntranceHeroHeight,
        width: double.infinity,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: ride ? const Color(0xff092d20) : const Color(0xff361f12),
                child: CustomPaint(
                  key: ValueKey('entrance-backdrop-${v.name}'),
                  painter: VerticalBackdropPainter(
                    vertical: v,
                    isDark: widget.isDark,
                    clock: animated ? _clock : null,
                  ),
                ),
              ),
              ValueListenableBuilder<double>(
                valueListenable: _clock,
                child: Image.asset(
                  ride
                      ? 'assets/visual/vehicles/ride_entrance.webp'
                      : 'assets/render/stay/stay_entrance.webp',
                  fit: BoxFit.cover,
                  alignment: const Alignment(.45, 0),
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
                builder: (_, elapsed, child) {
                  final t = animated
                      ? Curves.easeOutCubic.transform(
                          (elapsed / .9).clamp(0.0, 1.0),
                        )
                      : 1.0;
                  return Transform.scale(
                    scale: widget.tier == AzTier.full ? 1 + .045 * (1 - t) : 1,
                    child: Opacity(opacity: .75 + .25 * t, child: child),
                  );
                },
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0x66000000), Color(0x00000000)],
                    stops: [.08, .62],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: .52,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 18),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          label: '${v.label}. ${entranceTagline(v)}',
                          excludeSemantics: true,
                          child: SizedBox(
                            height: 50,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                v.label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 39,
                                  letterSpacing: -1.4,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.onExplore != null)
                          TextButton(
                            onPressed: widget.onExplore,
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: ride
                                  ? const Color(0xff103927)
                                  : const Color(0xff472916),
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              visualDensity: VisualDensity.standard,
                            ),
                            child: !ride
                                ? const _StayExploreLabel()
                                : const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Find trips',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      header: true,
      label: '${v.label}. ${entranceTagline(v)}',
      explicitChildNodes:
          v == PortholeVertical.shop && widget.onExplore != null,
      child: ExcludeSemantics(
        excluding: v != PortholeVertical.shop || widget.onExplore == null,
        child: SizedBox(
          key: ValueKey('entrance-hero-${v.name}'),
          height: kEntranceHeroHeight,
          width: double.infinity,
          child: Stack(
            children: [
              // The tint wash: the vertical's colour fading into the upper
              // tone, so there is no hard edge and no blank gap.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        v.color.withValues(alpha: widget.isDark ? .22 : .16),
                        v.color.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: ValueKey('entrance-backdrop-${v.name}'),
                    painter: VerticalBackdropPainter(
                      vertical: v,
                      isDark: widget.isDark,
                      clock: animated ? _clock : null,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: [
                    PortholeDisc(
                      vertical: v,
                      isDark: widget.isDark,
                      size: kEntranceDiscSize,
                      clock: animated ? _clock : null,
                      animated: animated,
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            v.label,
                            textScaler: MediaQuery.textScalerOf(
                              context,
                            ).clamp(maxScaleFactor: 1.2),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.ink,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                          if (v == PortholeVertical.shop &&
                              widget.onExplore != null)
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                foregroundColor: widget.ink,
                                backgroundColor: v.color.withValues(alpha: .15),
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: widget.onExplore,
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('My sizes'),
                              ),
                            )
                          else ...[
                            const SizedBox(height: 4),
                            Text(
                              entranceTagline(v),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.mutedInk,
                                fontSize: 14,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The vertical's own backdrop, drawn in its colour on the upper tone. [clock]
/// is scene seconds; null paints the still frame.
class VerticalBackdropPainter extends CustomPainter {
  VerticalBackdropPainter({
    required this.vertical,
    required this.isDark,
    this.clock,
  }) : super(repaint: clock);

  final PortholeVertical vertical;
  final bool isDark;
  final ValueListenable<double>? clock;

  double get _t => clock?.value ?? 0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    switch (vertical) {
      case PortholeVertical.eat:
        _eat(canvas, size);
      case PortholeVertical.shop:
        _shop(canvas, size);
      case PortholeVertical.stay:
        _stay(canvas, size);
      case PortholeVertical.ride:
        _ride(canvas, size);
      case PortholeVertical.fuel:
        _fuel(canvas, size);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(VerticalBackdropPainter old) =>
      old.vertical != vertical || old.isDark != isDark || old.clock != clock;

  Paint _fill(double a) => Paint()
    ..color = vertical.color.withValues(alpha: a)
    ..style = PaintingStyle.fill;

  Paint _line(double a, double w) => Paint()
    ..color = vertical.color.withValues(alpha: a)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  // Eat: three wisps of steam over a table line.
  void _eat(Canvas c, Size s) {
    final t = _t;
    final base = s.height - 14;
    c.drawRRect(
      RRect.fromLTRBR(
        s.width * .42,
        base,
        s.width - 20,
        base + 4,
        const Radius.circular(2),
      ),
      _fill(.28),
    );
    for (var i = 0; i < 3; i++) {
      final x = s.width * (.58 + i * .12);
      final phase = (t * .35 + i * .31) % 1.0;
      final rise = phase * 54;
      final fade = math.sin(phase * math.pi);
      final p = Path()..moveTo(x, base - 6 - rise);
      for (var k = 1; k <= 4; k++) {
        final dx = math.sin(t * 1.6 + i + k * 1.4) * 5;
        p.lineTo(x + dx, base - 6 - rise - k * 9);
      }
      c.drawPath(p, _line(.34 * fade, 2.4));
    }
  }

  // Shop: a scalloped striped awning across the top, a shelf line below.
  void _shop(Canvas c, Size s) {
    const scallops = 12;
    final w = s.width / scallops;
    for (var i = 0; i < scallops; i++) {
      final rect = Rect.fromLTWH(i * w, 0, w, 14);
      c.drawRect(rect, _fill(i.isEven ? .34 : .16));
      c.drawArc(
        Rect.fromLTWH(i * w, 4, w, 20),
        0,
        math.pi,
        true,
        _fill(i.isEven ? .34 : .16),
      );
    }
    final glint = (_t * .4) % 1.0;
    c.drawRRect(
      RRect.fromLTRBR(
        s.width * .42,
        s.height - 16,
        s.width - 20,
        s.height - 12,
        const Radius.circular(2),
      ),
      _fill(.28),
    );
    c.drawCircle(
      Offset(s.width * (.46 + .46 * glint), s.height - 14),
      2.2,
      Paint()
        ..color = Colors.white.withValues(
          alpha: .7 * math.sin(glint * math.pi),
        ),
    );
  }

  // Stay: a moon, stars that twinkle and a skyline of warm windows.
  void _stay(Canvas c, Size s) {
    final t = _t;
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(
        Rect.fromCircle(center: Offset(s.width - 44, 30), radius: 11),
      ),
      Path()..addOval(
        Rect.fromCircle(center: Offset(s.width - 40, 27), radius: 9.5),
      ),
    );
    c.drawPath(moon, _fill(.34));
    const stars = [
      Offset(.50, .16),
      Offset(.64, .30),
      Offset(.78, .12),
      Offset(.56, .44),
      Offset(.88, .40),
    ];
    for (var i = 0; i < stars.length; i++) {
      final a = .22 + .22 * (.5 + .5 * math.sin(t * 1.4 + i * 1.7));
      c.drawCircle(
        Offset(s.width * stars[i].dx, s.height * stars[i].dy),
        1.5,
        _fill(a),
      );
    }
    final base = s.height - 6;
    const heights = [26.0, 38.0, 22.0, 32.0, 24.0];
    var x = s.width * .46;
    for (var i = 0; i < heights.length; i++) {
      c.drawRRect(
        RRect.fromLTRBR(
          x,
          base - heights[i],
          x + 28,
          base,
          const Radius.circular(3),
        ),
        _fill(.22),
      );
      c.drawRect(
        Rect.fromLTWH(x + 9, base - heights[i] + 8, 6, 7),
        Paint()..color = const Color(0xFFFFD27A).withValues(alpha: .75),
      );
      x += 31;
      if (x > s.width) break;
    }
  }

  // Ride: a road, moving dashes and a headlight beam.
  void _ride(Canvas c, Size s) {
    final t = _t;
    final y = s.height - 16;
    c.drawRRect(
      RRect.fromLTRBR(
        s.width * .36,
        y,
        s.width,
        y + 8,
        const Radius.circular(2),
      ),
      _fill(.26),
    );
    final off = (t * 26) % 26;
    for (var x = s.width * .36 - off; x < s.width; x += 26) {
      final x0 = math.max(x, s.width * .36);
      final x1 = x + 12;
      if (x1 <= x0) continue;
      c.drawLine(Offset(x0, y + 4), Offset(x1, y + 4), _line(.55, 1.6));
    }
    final beam = Path()
      ..moveTo(s.width * .40, y - 22)
      ..lineTo(s.width - 12, y - 40)
      ..lineTo(s.width - 12, y - 4)
      ..close();
    c.drawPath(beam, _fill(.10 + .05 * math.sin(t * 2)));
  }

  // Fuel: a lit canopy and a falling drop. No price: none is known yet.
  void _fuel(Canvas c, Size s) {
    final t = _t;
    c.drawRRect(
      RRect.fromLTRBR(
        s.width * .40,
        8,
        s.width - 16,
        20,
        const Radius.circular(4),
      ),
      _fill(.34),
    );
    for (var i = 0; i < 5; i++) {
      c.drawCircle(
        Offset(s.width * .46 + i * ((s.width * .46 - 16) / 4), 14),
        1.8,
        Paint()..color = Colors.white.withValues(alpha: .8),
      );
    }
    final phase = (t * .6) % 1.0;
    c.drawOval(
      Rect.fromCenter(
        center: Offset(s.width * .70, 36 + phase * 48),
        width: 5,
        height: 7,
      ),
      _fill(.5 * (1 - phase)),
    );
    c.drawRRect(
      RRect.fromLTRBR(
        s.width * .42,
        s.height - 14,
        s.width - 20,
        s.height - 10,
        const Radius.circular(2),
      ),
      _fill(.28),
    );
  }
}
