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
// frames or rebuilds), very low ink (about 7%), drawn once and shown as a
// picture until its size or theme changes ([AzStill]). Off when the
// member turns ambient effects off, or the platform asks for high contrast.
// It never takes pointer input.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_still.dart';
import 'package:azaman/widgets/az_logo_mark.dart';

/// Which page's pack to draw.
///
/// Append only: a page's place in this list seeds its scatter.
enum DoodlePage { home, chat, marketplace, save, susu, bills, stay, settings }

/// Today, for the season. A golden pins it so the picture does not change
/// with the calendar.
@visibleForTesting
DateTime Function() doodleNow = DateTime.now;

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
///
/// [cediOnly] is the launch edition, where cedi is the only currency.
List<DoodleGlyph> doodlePack(DoodlePage page, {bool cediOnly = false}) => [
  for (final glyph in _doodlePack(page))
    if (cediOnly && glyph is DoodleWord && glyph.word == 'USDC')
      const DoodleWord('Cedi')
    else
      glyph,
];

List<DoodleGlyph> _doodlePack(DoodlePage page) => switch (page) {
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
  // Save and Vaults: putting money aside and watching it grow.
  DoodlePage.save => const [
    DoodleMark(),
    DoodleWord('Save'),
    DoodleWord('Goal'),
    DoodleWord('₵'),
    DoodleIcon(HugeIconsStroke.piggyBank),
    DoodleIcon(HugeIconsStroke.moneySavingJar),
    DoodleIcon(HugeIconsStroke.target01),
    DoodleIcon(HugeIconsStroke.safe),
    DoodleIcon(HugeIconsStroke.plant01),
    DoodleIcon(HugeIconsStroke.chartIncrease),
    DoodleIcon(HugeIconsStroke.coins01),
  ],
  // Susu: a circle of people taking turns.
  DoodlePage.susu => const [
    DoodleMark(),
    DoodleWord('Susu'),
    DoodleWord('My turn'),
    DoodleWord('₵'),
    DoodleIcon(HugeIconsStroke.userGroup),
    DoodleIcon(HugeIconsStroke.moneyBag01),
    DoodleIcon(HugeIconsStroke.calendar03),
    DoodleIcon(HugeIconsStroke.calendarCheckIn01),
    DoodleIcon(HugeIconsStroke.coins01),
    DoodleIcon(HugeIconsStroke.money03),
  ],
  // Bills: the things a household pays for.
  DoodlePage.bills => const [
    DoodleMark(),
    DoodleWord('Paid'),
    DoodleWord('₵'),
    DoodleIcon(HugeIconsStroke.flash),
    DoodleIcon(HugeIconsStroke.bulb),
    DoodleIcon(HugeIconsStroke.droplet),
    DoodleIcon(HugeIconsStroke.tv01),
    DoodleIcon(HugeIconsStroke.wifi01),
    DoodleIcon(HugeIconsStroke.smartPhone01),
    DoodleIcon(HugeIconsStroke.invoice01),
    DoodleIcon(HugeIconsStroke.receiptDollar),
  ],
  // Stay: a hotel stay, from the room key to the beach.
  DoodlePage.stay => const [
    DoodleMark(),
    DoodleWord('Stay'),
    DoodleWord('Akwaaba'),
    DoodleWord('₵'),
    DoodleIcon(HugeIconsStroke.bed),
    DoodleIcon(HugeIconsStroke.key01),
    DoodleIcon(HugeIconsStroke.hotel01),
    DoodleIcon(HugeIconsStroke.luggage01),
    DoodleIcon(HugeIconsStroke.beach),
    DoodleIcon(HugeIconsStroke.sun01),
    DoodleIcon(HugeIconsStroke.swimming),
  ],
  // Settings: the person, their keys, their phone and some quiet.
  DoodlePage.settings => const [
    DoodleMark(),
    DoodleWord('Azaman'),
    DoodleWord('Quiet'),
    DoodleIcon(HugeIconsStroke.userGroup),
    DoodleIcon(HugeIconsStroke.image01),
    DoodleIcon(HugeIconsStroke.lockKey),
    DoodleIcon(HugeIconsStroke.bubbleChat),
    DoodleIcon(HugeIconsStroke.settings02),
    DoodleIcon(HugeIconsStroke.key01),
    DoodleIcon(HugeIconsStroke.shield01),
    DoodleIcon(HugeIconsStroke.notification01),
    DoodleIcon(HugeIconsStroke.smartPhone01),
    DoodleIcon(HugeIconsStroke.paintBrush01),
    DoodleIcon(HugeIconsStroke.moon02),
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

/// The wallpaper. Owner (8 Dec 2026): it goes on the UPPER tone (white in
/// light mode, black in dark mode), right above that tone's fill and below
/// its content. The lower, coloured tone carries most of the information,
/// so it stays clean.
class AzDoodleWallpaper extends StatelessWidget {
  const AzDoodleWallpaper({
    super.key,
    required this.page,
    required this.ink,
    this.season,
    this.opacity = 0.07,
    this.fadeBottom = 0,
    this.originY = 0,
  });

  final DoodlePage page;

  /// The tone's ink (its text colour); drawn at [opacity].
  final Color ink;

  /// Defaults to the season for today.
  final DoodleSeason? season;
  final double opacity;

  /// Over this many logical pixels at the bottom the doodles thin out
  /// (fewer, smaller) and fade, so none are left where the upper tone gives
  /// way to the lower one.
  final double fadeBottom;

  /// Where this piece starts within the page's pattern. Two pieces of one
  /// tone (a fixed header and the scrolling part under it) draw one
  /// continuous pattern when the lower piece passes the upper one's height.
  final double originY;

  @override
  Widget build(BuildContext context) {
    if (!AzSensory.ambientEnabled || MediaQuery.highContrastOf(context)) {
      return const SizedBox.shrink();
    }
    final paint = CustomPaint(
      key: ValueKey('doodles-${page.name}'),
      isComplex: true,
      painter: DoodlePainter(
        page: page,
        season: season ?? doodleSeasonFor(doodleNow()),
        color: ink.withValues(alpha: opacity),
        textDirection: Directionality.of(context),
        thinBottom: fadeBottom,
        originY: originY,
        cediOnly: launchEditionOn(context),
      ),
      child: const SizedBox.expand(),
    );
    return IgnorePointer(
      child: ExcludeSemantics(child: AzStill(child: paint)),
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
    this.thinBottom = 0,
    this.originY = 0,
    this.cediOnly = false,
  });

  final bool cediOnly;

  final DoodlePage page;
  final DoodleSeason season;
  final Color color;
  final TextDirection textDirection;

  /// Over this many logical pixels at the bottom, the scatter thins out:
  /// fewer glyphs and smaller ones the lower they sit, until none are left
  /// at the very bottom. Owner (8 Dec 2026): the doodles disappear with the
  /// fade, deliberately, instead of being cut by it.
  final double thinBottom;

  /// The pattern row this canvas's top edge sits at (see
  /// [AzDoodleWallpaper.originY]).
  final double originY;

  static const double cell = 76;

  @override
  void paint(Canvas canvas, Size size) {
    // Glyphs near an edge are turned and nudged; never let them draw over
    // whatever sits above or beside the wallpaper.
    canvas.clipRect(Offset.zero & size);
    if (thinBottom <= 0) {
      _scatter(canvas, size);
      return;
    }
    // The last [thinBottom] pixels also fade out.
    final rect = Offset.zero & size;
    final start = size.height <= thinBottom
        ? 0.0
        : (size.height - thinBottom) / size.height;
    canvas.saveLayer(rect, Paint());
    _scatter(canvas, size);
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, start, 1],
        ).createShader(rect),
    );
    canvas.restore();
  }

  void _scatter(Canvas canvas, Size size) {
    final pack = doodlePack(page, cediOnly: cediOnly);
    final extra = doodleSeasonPack(season);
    final cols = (size.width / cell).ceil() + 1;
    final firstRow = math.max(0, (originY / cell).floor() - 1);
    final lastRow = ((originY + size.height) / cell).ceil() + 1;
    for (var r = firstRow; r < lastRow; r++) {
      for (var c = 0; c < cols; c++) {
        final rng = math.Random(page.index * 1000003 + r * 7919 + c * 104729);
        if (rng.nextDouble() < 0.18) continue;
        final glyph = extra.isNotEmpty && rng.nextDouble() < 0.3
            ? extra[rng.nextInt(extra.length)]
            : pack[rng.nextInt(pack.length)];
        final stagger = r.isOdd ? cell / 2 : 0.0;
        final x = c * cell + stagger + (rng.nextDouble() - 0.5) * cell * 0.4;
        final y = r * cell + (rng.nextDouble() - 0.5) * cell * 0.4 - originY;
        final turn = (rng.nextDouble() - 0.5) * 0.6;
        // Drawn after the placement draws, so the pattern above the fade
        // is identical with or without thinning.
        final keep = rng.nextDouble();
        var shrink = 1.0;
        if (thinBottom > 0) {
          final depth = ((y - (size.height - thinBottom)) / thinBottom).clamp(
            0.0,
            1.0,
          );
          // Eased so the thinning starts gently and is total at the end.
          final gone = depth * depth * (3 - 2 * depth);
          if (keep < gone) continue;
          shrink = 1 - 0.4 * gone;
        }

        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(turn);
        if (shrink != 1.0) canvas.scale(shrink);
        paintDoodleGlyph(
          canvas,
          glyph,
          color,
          textDirection,
          laidOut: _laidOut,
        );
        canvas.restore();
      }
    }
  }

  /// The few glyphs of the pack, laid out once. The wallpaper draws again on
  /// every step of a fold (its panel changes height), and laying out forty
  /// pieces of text each time was most of the cost.
  final Map<String, TextPainter> _laidOut = {};

  @override
  bool shouldRepaint(DoodlePainter old) =>
      old.page != page ||
      old.season != season ||
      old.color != color ||
      old.thinBottom != thinBottom ||
      old.originY != originY ||
      old.cediOnly != cediOnly;
}

final Path _doodleMark = azLogoPath();

/// Draws one glyph centred on the canvas's origin. A painter that draws the
/// same few glyphs many times keeps them in [laidOut].
void paintDoodleGlyph(
  Canvas canvas,
  DoodleGlyph glyph,
  Color color,
  TextDirection textDirection, {
  Map<String, TextPainter>? laidOut,
}) {
  final kept = laidOut ?? <String, TextPainter>{};
  void text(String text, TextStyle style) {
    final tp = kept['${style.fontFamily}/$text'] ??= TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  }

  switch (glyph) {
    case DoodleIcon(:final icon):
      text(
        String.fromCharCode(icon.codePoint),
        TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 20,
          color: color,
        ),
      );
    case DoodleWord(:final word):
      text(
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
      canvas.drawPath(
        _doodleMark,
        Paint()
          ..color = color
          ..isAntiAlias = true,
      );
  }
}
