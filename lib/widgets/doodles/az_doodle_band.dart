// =============================================================================
// DOODLE BAND — the page's doodles in the title band only.
//
// Settings keeps its doodles where there is nothing to read: beside the title
// and between the clock and the signal marks. They are drawn closer together
// and darker than the wallpaper, and a glyph that would touch the title, the
// back button or the status bar's corners is left out.
//
// Still by nature: nothing here moves, so Full, Lite and Still look the same.
// It goes away with the doodles switch and in high contrast, like the
// wallpaper.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class AzDoodleBand extends StatelessWidget {
  const AzDoodleBand({
    super.key,
    required this.page,
    required this.ink,
    required this.titleWidth,
    this.opacity = 0.24,
    this.season,
  });

  final DoodlePage page;
  final Color ink;

  /// From the left edge to the end of the title: kept clear.
  final double titleWidth;
  final double opacity;
  final DoodleSeason? season;

  @override
  Widget build(BuildContext context) {
    if (!AzSensory.ambientEnabled || MediaQuery.highContrastOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            key: ValueKey('doodle-band-${page.name}'),
            isComplex: true,
            painter: DoodleBandPainter(
              page: page,
              season: season ?? doodleSeasonFor(doodleNow()),
              color: ink.withValues(alpha: opacity),
              textDirection: Directionality.of(context),
              top: MediaQuery.paddingOf(context).top,
              titleWidth: titleWidth,
              cediOnly: launchEditionOn(context),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class DoodleBandPainter extends CustomPainter {
  DoodleBandPainter({
    required this.page,
    required this.season,
    required this.color,
    required this.textDirection,
    required this.top,
    required this.titleWidth,
    required this.cediOnly,
  });

  final DoodlePage page;
  final DoodleSeason season;
  final Color color;
  final TextDirection textDirection;

  /// The status bar's height.
  final double top;
  final double titleWidth;
  final bool cediOnly;

  static const Size cell = Size(52, 36);

  /// Room kept for the clock and for the signal and battery marks.
  static const double corner = 92;

  /// How far a glyph reaches from its centre: a word is wider than an icon.
  static double _reach(DoodleGlyph glyph) =>
      glyph is DoodleWord ? 6 + glyph.word.length * 4.2 : 13;

  /// Whether a glyph centred at [at] would touch something to read.
  @visibleForTesting
  bool covered(Offset at, double reach, double width) {
    if (at.dy < top + 8) {
      return at.dx - reach < corner || at.dx + reach > width - corner;
    }
    return at.dx - reach < titleWidth + 6;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final pack = doodlePack(page, cediOnly: cediOnly);
    final extra = doodleSeasonPack(season);
    final rows = (size.height / cell.height).ceil();
    final cols = (size.width / cell.width).ceil() + 1;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final rng = math.Random(page.index * 1000003 + r * 7919 + c * 104729);
        if (rng.nextDouble() < 0.12) continue;
        final glyph = extra.isNotEmpty && rng.nextDouble() < 0.25
            ? extra[rng.nextInt(extra.length)]
            : pack[rng.nextInt(pack.length)];
        final at = Offset(
          c * cell.width +
              (r.isOdd ? cell.width / 2 : 0) +
              (rng.nextDouble() - 0.5) * 12,
          (r + 0.5) * cell.height + (rng.nextDouble() - 0.5) * 10,
        );
        final turn = (rng.nextDouble() - 0.5) * 0.6;
        if (covered(at, _reach(glyph), size.width)) continue;
        canvas.save();
        canvas.translate(at.dx, at.dy);
        canvas.rotate(turn);
        canvas.scale(0.9);
        paintDoodleGlyph(canvas, glyph, color, textDirection);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(DoodleBandPainter old) =>
      old.page != page ||
      old.season != season ||
      old.color != color ||
      old.top != top ||
      old.titleWidth != titleWidth ||
      old.cediOnly != cediOnly;
}
