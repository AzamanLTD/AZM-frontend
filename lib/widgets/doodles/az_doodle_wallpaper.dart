// lib/widgets/doodles/az_doodle_wallpaper.dart
// =============================================================================
// AZAMAN — DOODLE WALLPAPER (owner direction, 8 Dec 2026)
//
// Small, faint line drawings scattered over the coloured (lower) tone, in the
// spirit of a chat wallpaper. Owner rules:
//   * Each page has its OWN pack, never one static set:
//       home        — the whole app: the Azaman mark, "Azaman", Save, Susu,
//                     USDC (letters only: Circle's logo has brand-use rules),
//                     the cedi sign, wallet, card, coins.
//       chat        — talking and sending money: bubbles, send, request,
//                     tickets, groups, hearts.
//       marketplace — the five verticals: Eat, Shop, Stay, Ride, Fuel.
//   * Seasons mix their own glyphs into every pack (Christmas, Independence
//     Day, Halloween), chosen by date.
//
// Drawing rules: one deterministic scatter per page (it never jumps between
// frames or rebuilds), very low ink (about 7%), painted once and cached by
// the raster cache (static painter inside a RepaintBoundary). Off when the
// member turns ambient effects off, or the platform asks for high contrast.
// It never takes pointer input.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_logo_mark.dart';

/// Which page's pack to draw.
enum DoodlePage { home, chat, marketplace }

/// A season that mixes its own glyphs into every pack.
enum DoodleSeason { none, christmas, independence, halloween }

/// The season for [date]: Christmas 1 Dec – 6 Jan, Ghana's Independence Day
/// week 1–7 Mar, Halloween 25–31 Oct.
DoodleSeason doodleSeasonFor(DateTime date) {
  final m = date.month;
  final d = date.day;
  if (m == 12 || (m == 1 && d <= 6)) return DoodleSeason.christmas;
  if (m == 3 && d <= 7) return DoodleSeason.independence;
  if (m == 10 && d >= 25) return DoodleSeason.halloween;
  return DoodleSeason.none;
}

/// One glyph in a pack: an icon, a short word, or the Azaman mark.
@immutable
sealed class DoodleGlyph {
  const DoodleGlyph();
}

final class DoodleIcon extends DoodleGlyph {
  final IconData icon;
  const DoodleIcon(this.icon);
}

final class DoodleWord extends DoodleGlyph {
  final String word;
  const DoodleWord(this.word);
}

final class DoodleMark extends DoodleGlyph {
  const DoodleMark();
}

/// The glyphs each page draws.
List<DoodleGlyph> doodlePack(DoodlePage page) => switch (page) {
  DoodlePage.home => const [
    DoodleMark(),
    DoodleWord('Azaman'),
    DoodleWord('Save'),
    DoodleWord('Susu'),
    DoodleWord('USDC'),
    DoodleWord('₵'),
    DoodleIcon(HugeIconsStroke.piggyBank),
    DoodleIcon(HugeIconsStroke.wallet01),
    DoodleIcon(HugeIconsStroke.creditCard),
    DoodleIcon(HugeIconsStroke.coins01),
    DoodleIcon(HugeIconsStroke.shield01),
    DoodleIcon(HugeIconsStroke.invoice01),
  ],
  DoodlePage.chat => const [
    DoodleMark(),
    DoodleWord('Hi'),
    DoodleWord('Sent'),
    DoodleWord('₵'),
    DoodleWord('Susu'),
    DoodleIcon(HugeIconsStroke.bubbleChat),
    DoodleIcon(HugeIconsStroke.message01),
    DoodleIcon(HugeIconsStroke.sent),
    DoodleIcon(HugeIconsStroke.moneySend01),
    DoodleIcon(HugeIconsStroke.moneyReceive01),
    DoodleIcon(HugeIconsStroke.ticket01),
    DoodleIcon(HugeIconsStroke.userGroup),
    DoodleIcon(HugeIconsStroke.favourite),
    DoodleIcon(HugeIconsStroke.smile),
  ],
  DoodlePage.marketplace => const [
    DoodleMark(),
    DoodleWord('Eat'),
    DoodleWord('Shop'),
    DoodleWord('Stay'),
    DoodleWord('Ride'),
    DoodleWord('Fuel'),
    DoodleIcon(HugeIconsStroke.restaurant01),
    DoodleIcon(HugeIconsStroke.dish01),
    DoodleIcon(HugeIconsStroke.coffee01),
    DoodleIcon(HugeIconsStroke.shoppingBag01),
    DoodleIcon(HugeIconsStroke.shoppingCart01),
    DoodleIcon(HugeIconsStroke.store01),
    DoodleIcon(HugeIconsStroke.hotel01),
    DoodleIcon(HugeIconsStroke.bed),
    DoodleIcon(HugeIconsStroke.bus01),
    DoodleIcon(HugeIconsStroke.taxi),
    DoodleIcon(HugeIconsStroke.motorbike01),
    DoodleIcon(HugeIconsStroke.fuelStation),
    DoodleIcon(HugeIconsStroke.deliveryBox01),
  ],
};

/// The glyphs a season mixes in.
List<DoodleGlyph> doodleSeasonPack(DoodleSeason season) => switch (season) {
  DoodleSeason.none => const [],
  DoodleSeason.christmas => const [
    DoodleIcon(HugeIconsStroke.gift),
    DoodleIcon(HugeIconsStroke.snow),
    DoodleIcon(HugeIconsStroke.star),
    DoodleIcon(HugeIconsStroke.sparkles),
    DoodleWord('Merry Xmas'),
  ],
  DoodleSeason.independence => const [
    DoodleIcon(HugeIconsStroke.star),
    DoodleIcon(HugeIconsStroke.flag01),
    DoodleWord('6 March'),
    DoodleWord('Ayekoo'),
  ],
  DoodleSeason.halloween => const [
    DoodleIcon(HugeIconsStroke.pumpkin),
    DoodleIcon(HugeIconsStroke.moon02),
    DoodleIcon(HugeIconsStroke.sparkles),
  ],
};

/// The wallpaper. Put it right above the lower tone's fill, below content.
class AzDoodleWallpaper extends StatelessWidget {
  const AzDoodleWallpaper({
    super.key,
    required this.page,
    required this.ink,
    this.season,
    this.opacity = 0.07,
  });

  final DoodlePage page;

  /// The tone's ink (its text colour); drawn at [opacity].
  final Color ink;

  /// Defaults to the season for today.
  final DoodleSeason? season;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    if (!AzSensory.ambientEnabled || MediaQuery.highContrastOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            key: ValueKey('doodles-${page.name}'),
            isComplex: true,
            painter: DoodlePainter(
              page: page,
              season: season ?? doodleSeasonFor(DateTime.now()),
              color: ink.withValues(alpha: opacity),
              textDirection: Directionality.of(context),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// Paints one deterministic scatter: a staggered grid of cells, each with a
/// glyph chosen, nudged and turned by a per-cell seed, some cells left empty
/// so the pattern breathes.
class DoodlePainter extends CustomPainter {
  DoodlePainter({
    required this.page,
    required this.season,
    required this.color,
    required this.textDirection,
  });

  final DoodlePage page;
  final DoodleSeason season;
  final Color color;
  final TextDirection textDirection;

  static const double cell = 76;
  static final Path _mark = azLogoPath();

  @override
  void paint(Canvas canvas, Size size) {
    // Glyphs near an edge are turned and nudged; never let them draw over
    // whatever sits above or beside the wallpaper.
    canvas.clipRect(Offset.zero & size);
    final pack = doodlePack(page);
    final extra = doodleSeasonPack(season);
    final cols = (size.width / cell).ceil() + 1;
    final rows = (size.height / cell).ceil() + 1;
    final fill = Paint()
      ..color = color
      ..isAntiAlias = true;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final rng = math.Random(page.index * 1000003 + r * 7919 + c * 104729);
        if (rng.nextDouble() < 0.18) continue;
        final glyph = extra.isNotEmpty && rng.nextDouble() < 0.3
            ? extra[rng.nextInt(extra.length)]
            : pack[rng.nextInt(pack.length)];
        final stagger = r.isOdd ? cell / 2 : 0.0;
        final x = c * cell + stagger + (rng.nextDouble() - 0.5) * cell * 0.4;
        final y = r * cell + (rng.nextDouble() - 0.5) * cell * 0.4;
        final turn = (rng.nextDouble() - 0.5) * 0.6;

        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(turn);
        switch (glyph) {
          case DoodleIcon(:final icon):
            _text(
              canvas,
              String.fromCharCode(icon.codePoint),
              TextStyle(
                fontFamily: icon.fontFamily,
                package: icon.fontPackage,
                fontSize: 20,
                color: color,
              ),
            );
          case DoodleWord(:final word):
            _text(
              canvas,
              word,
              TextStyle(
                fontFamily: AzText.uiFamily,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: color,
              ),
            );
          case DoodleMark():
            const s = 22.0;
            final k = s / azLogoViewBox.height;
            canvas.translate(
              -azLogoViewBox.width * k / 2 - azLogoViewBox.left * k,
              -s / 2 - azLogoViewBox.top * k,
            );
            canvas.scale(k);
            canvas.drawPath(_mark, fill);
        }
        canvas.restore();
      }
    }
  }

  void _text(Canvas canvas, String text, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  }

  @override
  bool shouldRepaint(DoodlePainter old) =>
      old.page != page || old.season != season || old.color != color;
}
