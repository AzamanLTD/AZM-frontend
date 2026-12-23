// =============================================================================
// FUEL: the forecourt from above, to tap a pump on.
//
// Asphalt, the canopy's edge, a kerbed island per row and a pump on it with a
// car lane in front. A free pump has a green lit ring; a pump in use has an
// amber ring and a car pulled up to it and cannot be chosen; the pump you pick
// turns the station's colour and lifts. Every pump is a 48dp-plus target with a
// spoken label ("Pump 3, free"). State comes from the server, never guessed.
//
// Motion (Full and Lite): free rings breathe, headlights of a car at a busy
// pump pulse. Still shows the same frame without moving.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/theme/az_motion.dart';

const Color kFuelFree = Color(0xFF4ADE80);
const Color kFuelBusy = Color(0xFFFFB020);

const double _rowHeight = 124;
const int _maxPerRow = 4;

class FuelForecourt extends StatelessWidget {
  const FuelForecourt({
    super.key,
    required this.station,
    required this.selected,
    required this.onPick,
    required this.clock,
    this.onBusyTap,
  });

  final FuelStation station;
  final int? selected;
  final ValueChanged<int> onPick;
  final VoidCallback? onBusyTap;
  final ValueListenable<double>? clock;

  @override
  Widget build(BuildContext context) {
    final n = station.pumpCount;
    final perRow = math.min(n, _maxPerRow);
    final rows = perRow == 0 ? 0 : (n / perRow).ceil();
    final height = math.max(rows, 1) * _rowHeight + 28;
    return Semantics(
      container: true,
      label: '${station.name} forecourt, ${station.pumpsText}',
      child: SizedBox(
        key: const ValueKey('fuel-forecourt'),
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _AsphaltPainter(
                      rows: rows,
                      perRow: perRow,
                      accent: station.accent,
                    ),
                  ),
                ),
              ),
              if (n == 0)
                const Center(
                  child: Text(
                    'Pumps: —',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                )
              else
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final cellW = box.maxWidth / perRow;
                      return Stack(
                        children: [
                          for (var i = 0; i < n; i++)
                            Positioned(
                              left: (i % perRow) * cellW,
                              top: 14.0 + (i ~/ perRow) * _rowHeight,
                              width: cellW,
                              height: _rowHeight,
                              child: _PumpCell(
                                number: i + 1,
                                state: station.pumpState(i + 1),
                                selected: selected == i + 1,
                                accent: station.accent,
                                clock: clock,
                                onTap:
                                    station.pumpState(i + 1) ==
                                        FuelPumpState.free
                                    ? () => onPick(i + 1)
                                    : onBusyTap,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AsphaltPainter extends CustomPainter {
  const _AsphaltPainter({
    required this.rows,
    required this.perRow,
    required this.accent,
  });
  final int rows;
  final int perRow;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E1D2E), Color(0xFF14131F)],
        ).createShader(r),
    );
    // The canopy edge: a thin accent line along the top, with the lit soffit
    // seen from above as a row of soft dots.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 3),
      Paint()..color = accent.withValues(alpha: .9),
    );
    final cellW = size.width / math.max(perRow, 1);
    for (var row = 0; row < rows; row++) {
      final top = 14.0 + row * _rowHeight;
      // The island, a long kerbed capsule the pumps stand on.
      final island = RRect.fromLTRBR(
        14,
        top + 22,
        size.width - 14,
        top + 66,
        const Radius.circular(22),
      );
      canvas.drawRRect(island, Paint()..color = const Color(0xFF2E2D44));
      canvas.drawRRect(
        island.deflate(3),
        Paint()..color = const Color(0xFF383752),
      );
      // Overhead lights above each pump.
      for (var i = 0; i < perRow; i++) {
        canvas.drawCircle(
          Offset(cellW * i + cellW / 2, top + 8),
          2.2,
          Paint()..color = const Color(0xFFFFE9B0).withValues(alpha: .7),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_AsphaltPainter old) =>
      old.rows != rows || old.perRow != perRow || old.accent != accent;
}

class _PumpCell extends StatelessWidget {
  const _PumpCell({
    required this.number,
    required this.state,
    required this.selected,
    required this.accent,
    required this.clock,
    required this.onTap,
  });

  final int number;
  final FuelPumpState state;
  final bool selected;
  final Color accent;
  final ValueListenable<double>? clock;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final busy = state == FuelPumpState.busy;
    final label = busy
        ? 'Pump $number, in use'
        : selected
        ? 'Pump $number, free, selected'
        : 'Pump $number, free';
    final lift = AzMotion.duration(context, const Duration(milliseconds: 220));
    return Semantics(
      button: !busy,
      enabled: !busy,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            // The car at a pump in use sits in the lane in front of it.
            Positioned(
              top: 74,
              child: busy
                  ? RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(60, 30),
                        painter: _CarPainter(
                          color: Color.lerp(
                            accent,
                            const Color(0xFF8A8CA8),
                            .55,
                          )!,
                          clock: clock,
                          seed: number,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Positioned(
              top: 12,
              child: AnimatedScale(
                scale: selected ? 1.12 : 1,
                duration: lift,
                curve: Curves.easeOutBack,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: const Size(54, 64),
                    painter: _PumpPainter(
                      state: state,
                      selected: selected,
                      accent: accent,
                      clock: clock,
                      seed: number,
                    ),
                    child: SizedBox(
                      width: 54,
                      height: 64,
                      child: Align(
                        alignment: const Alignment(0, .52),
                        child: Text(
                          '$number',
                          style: TextStyle(
                            color: selected
                                ? const Color(0xFF14131F)
                                : Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                            height: 1,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 4,
              child: Text(
                busy
                    ? 'IN USE'
                    : selected
                    ? 'PICKED'
                    : 'FREE',
                style: TextStyle(
                  color: busy
                      ? kFuelBusy
                      : selected
                      ? Colors.white
                      : kFuelFree,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .8,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PumpPainter extends CustomPainter {
  _PumpPainter({
    required this.state,
    required this.selected,
    required this.accent,
    required this.clock,
    required this.seed,
  }) : super(repaint: clock);

  final FuelPumpState state;
  final bool selected;
  final Color accent;
  final ValueListenable<double>? clock;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final busy = state == FuelPumpState.busy;
    final ring = busy ? kFuelBusy : kFuelFree;
    final t = clock?.value;
    final breathe = t == null || busy
        ? .5
        : .5 + .5 * math.sin(t * 2.2 + seed * .9);
    final body = RRect.fromLTRBR(
      4,
      0,
      size.width - 4,
      size.height,
      const Radius.circular(14),
    );
    if (!busy || selected) {
      // The lit ring: a flat translucent halo, then a crisp ring.
      canvas.drawRRect(
        body.inflate(3 + 2 * breathe),
        Paint()..color = (selected ? accent : ring).withValues(alpha: .20),
      );
    }
    canvas.drawRRect(
      body,
      Paint()
        ..color = selected
            ? accent
            : busy
            ? const Color(0xFF2A2940)
            : const Color(0xFF34334C),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2.5 : 2
        ..color = selected
            ? Colors.white
            : ring.withValues(alpha: busy ? .55 : .95),
    );
    // The pump's little screen at the head.
    final screen = RRect.fromLTRBR(
      14,
      8,
      size.width - 14,
      20,
      const Radius.circular(4),
    );
    canvas.drawRRect(
      screen,
      Paint()
        ..color = busy
            ? const Color(0xFF5A4A1A)
            : selected
            ? const Color(0xFF14131F)
            : const Color(0xFF9EF3C0),
    );
    // The nozzle holster on the side.
    canvas.drawRRect(
      RRect.fromLTRBR(
        size.width - 8,
        24,
        size.width - 3,
        44,
        const Radius.circular(2.5),
      ),
      Paint()..color = Colors.white.withValues(alpha: .35),
    );
  }

  @override
  bool shouldRepaint(_PumpPainter old) =>
      old.state != state ||
      old.selected != selected ||
      old.accent != accent ||
      old.clock != clock;
}

class _CarPainter extends CustomPainter {
  _CarPainter({required this.color, required this.clock, required this.seed})
    : super(repaint: clock);

  final Color color;
  final ValueListenable<double>? clock;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    // A car seen from above, nose toward the pump.
    final w = size.width;
    final h = size.height;
    final body = RRect.fromLTRBR(
      w * .18,
      0,
      w * .82,
      h,
      const Radius.circular(12),
    );
    canvas.drawRRect(body, Paint()..color = color);
    // Windscreen and rear glass.
    canvas.drawRRect(
      RRect.fromLTRBR(w * .26, 4, w * .74, 11, const Radius.circular(3)),
      Paint()..color = const Color(0xFF1B1A2B),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(w * .28, h - 9, w * .72, h - 4, const Radius.circular(3)),
      Paint()..color = const Color(0xFF1B1A2B),
    );
    // Roof.
    canvas.drawRRect(
      RRect.fromLTRBR(w * .26, 12, w * .74, h - 11, const Radius.circular(6)),
      Paint()..color = Colors.white.withValues(alpha: .16),
    );
    // Headlights pulse softly while the car is there.
    final t = clock?.value;
    final a = t == null ? .9 : .65 + .3 * math.sin(t * 2.4 + seed);
    final lamp = Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: a);
    canvas.drawCircle(Offset(w * .28, 2.5), 2.4, lamp);
    canvas.drawCircle(Offset(w * .72, 2.5), 2.4, lamp);
    final tail = Paint()..color = const Color(0xFFFF5A5A);
    canvas.drawCircle(Offset(w * .3, h - 1.5), 1.8, tail);
    canvas.drawCircle(Offset(w * .7, h - 1.5), 1.8, tail);
  }

  @override
  bool shouldRepaint(_CarPainter old) =>
      old.color != color || old.clock != clock;
}
