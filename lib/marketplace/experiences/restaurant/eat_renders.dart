// =============================================================================
// EAT RENDERS (milestone M3b)
//
// Blender-rendered Eat pictures (AZM-assets, blender/m3b):
//
//   EatDiningRoom   an isometric cut-away dining room with the four kinds of
//                   table (two-seat, four-seat, round, booth). The table kinds
//                   that fit the party are ringed, with a soft pulse on Full.
//                   The layout is the same for every restaurant: it shows how
//                   a table of that size looks, never where a real table is.
//   EatDishHero     a stylised dish for a menu section's header (rice, grill,
//                   soup, burger, pizza, drink, dessert, breakfast, bowl),
//                   with steam on hot dishes (Full). It is an illustration of
//                   a KIND of food. It never stands in for a dish photo.
//
// A render that cannot load falls back to a painted scene (the table layout
// as plain shapes; a tinted tile). Tiers: Full pulses and steams, Lite and
// Still are static (Still also has no pulse; reduced motion gives Still).
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_render_kit.dart';
import 'package:azaman/visual/az_tier.dart';

/// Eat orange (the vertical's colour).
const Color kEatOrange = Color(0xFFE4572E);

// ── Dishes ──────────────────────────────────────────────────────────────────

enum EatDishKind {
  rice,
  grill,
  soup,
  burger,
  pizza,
  drink,
  dessert,
  breakfast,
  bowl,
}

const List<(List<String>, EatDishKind)> _dishRules = [
  (
    ['breakfast', 'morning', 'brunch', 'egg', 'omelette'],
    EatDishKind.breakfast,
  ),
  (['rice', 'jollof', 'waakye', 'fried rice'], EatDishKind.rice),
  (['bofrot', 'puff puff', 'doughnut', 'donut'], EatDishKind.dessert),
  (
    [
      'grill',
      'bbq',
      'barbecue',
      'suya',
      'kebab',
      'chicken',
      'wings',
      'chichinga',
    ],
    EatDishKind.grill,
  ),
  (
    ['soup', 'stew', 'fufu', 'banku', 'kenkey', 'omo tuo', 'swallow'],
    EatDishKind.soup,
  ),
  (['burger'], EatDishKind.burger),
  (['pizza'], EatDishKind.pizza),
  (
    [
      'drink',
      'juice',
      'beverage',
      'sobolo',
      'water',
      'soda',
      'smoothie',
      'cocktail',
      'coffee',
      'tea',
      'wine',
      'asana',
      'beer',
    ],
    EatDishKind.drink,
  ),
  (
    ['dessert', 'sweet', 'cake', 'ice cream', 'bakery', 'pastry', 'sundae'],
    EatDishKind.dessert,
  ),
  (
    [
      'salad',
      'vegetarian',
      'vegan',
      'noodle',
      'pasta',
      'spaghetti',
      'indomie',
      'fish',
      'seafood',
      'kelewele',
      'plantain',
      'beans',
      'red red',
      'tilapia',
    ],
    EatDishKind.bowl,
  ),
];

/// The illustration for a menu section called [title], or null when its words
/// name no kind of food (the page then shows no illustration).
EatDishKind? eatDishKindFor(String title) {
  final name = title.toLowerCase();
  for (final (words, kind) in _dishRules) {
    for (final word in words) {
      if (RegExp(r'\b' + RegExp.escape(word) + r's?\b').hasMatch(name)) {
        return kind;
      }
    }
  }
  return null;
}

String eatDishAsset(EatDishKind kind) =>
    'assets/render/eat/dish_${kind.name}.webp';

bool _hot(EatDishKind k) => const {
  EatDishKind.rice,
  EatDishKind.grill,
  EatDishKind.soup,
  EatDishKind.breakfast,
  EatDishKind.burger,
}.contains(k);

String _kindWords(EatDishKind k) => switch (k) {
  EatDishKind.rice => 'a rice dish',
  EatDishKind.grill => 'grilled chicken',
  EatDishKind.soup => 'a soup with a swallow',
  EatDishKind.burger => 'a burger',
  EatDishKind.pizza => 'a pizza',
  EatDishKind.drink => 'a drink',
  EatDishKind.dessert => 'a dessert',
  EatDishKind.breakfast => 'a breakfast plate',
  EatDishKind.bowl => 'a bowl',
};

/// A dish illustration for a section header, with steam on hot kinds.
class EatDishHero extends StatefulWidget {
  const EatDishHero({
    super.key,
    required this.kind,
    this.height = 120,
    this.accent = kEatOrange,
  });

  final EatDishKind kind;
  final double height;
  final Color accent;

  @override
  State<EatDishHero> createState() => _EatDishHeroState();
}

class _EatDishHeroState extends State<EatDishHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _steam = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  bool _steamPlayed = false;

  @override
  void dispose() {
    _steam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AzRenderTierBuilder(
      builder: (context, tier) {
        final steams =
            tier == AzTier.full &&
            _hot(widget.kind) &&
            (!_steamPlayed || _steam.isAnimating);
        if (steams && !_steamPlayed) {
          _steamPlayed = true;
          _steam.repeat(count: 3);
        } else if (!steams && _steam.isAnimating) {
          _steam.stop();
        }
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: ColoredBox(
            color: widget.accent.withValues(alpha: 0.10),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: AzRenderImage(
                    key: ValueKey('eat-dish-${widget.kind.name}'),
                    image: AssetImage(eatDishAsset(widget.kind)),
                    semanticLabel: 'Illustration of ${_kindWords(widget.kind)}',
                    fallback: const SizedBox.shrink(),
                  ),
                ),
                if (steams)
                  IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _steam,
                      builder: (_, __) => CustomPaint(
                        size: Size.infinite,
                        painter: _SteamPainter(_steam.value),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SteamPainter extends CustomPainter {
  _SteamPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final ph = (t + i / 3) % 1.0;
      final x = size.width / 2 + (i - 1) * 16 + math.sin(ph * 6.28 + i) * 5;
      final y = size.height * 0.42 - ph * size.height * 0.3;
      final p = Paint()
        ..color = Colors.white.withValues(alpha: 0.7 * (1 - ph))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(x + 6, y - 7, x, y - 14)
        ..quadraticBezierTo(x - 6, y - 21, x, y - 28);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_SteamPainter old) => old.t != t;
}

// ── The dining room ─────────────────────────────────────────────────────────

/// Image positions (0..1, origin top-left) of each table kind in the render
/// (printed by blender/m3b/eat_dining_room.py).
const Map<String, Offset> kEatTableSlots = {
  't8': Offset(0.8304, 0.5257),
  't4a': Offset(0.2957, 0.4092),
  't4b': Offset(0.6311, 0.6627),
  't6': Offset(0.5348, 0.4572),
  't2a': Offset(0.2844, 0.5686),
  't2b': Offset(0.4434, 0.6613),
};

const String kEatDiningAsset = 'assets/render/eat/dining_room.webp';

/// The slots that seat a party of [party]; empty for an unknown size.
List<String> eatSlotsForParty(int? party) {
  if (party == null || party < 1) return const [];
  if (party <= 2) return const ['t2a', 't2b'];
  if (party <= 4) return const ['t4a', 't4b'];
  if (party <= 6) return const ['t6'];
  return const ['t8'];
}

String eatTableKindWords(int? party) {
  if (party == null || party < 1) return '—';
  if (party <= 2) return 'two-seat table';
  if (party <= 4) return 'four-seat table';
  if (party <= 6) return 'round table';
  return 'booth';
}

class EatDiningRoom extends StatefulWidget {
  const EatDiningRoom({
    super.key,
    required this.partySize,
    this.accent = kEatOrange,
    this.mutedColor,
    this.textColor,
  });

  /// The party the guest is booking for, or null when unknown.
  final int? partySize;
  final Color accent;
  final Color? mutedColor;
  final Color? textColor;

  @override
  State<EatDiningRoom> createState() => _EatDiningRoomState();
}

class _EatDiningRoomState extends State<EatDiningRoom>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  // The ring pulses a few times each time the party changes, then rests.
  int? _pulsedFor;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slots = eatSlotsForParty(widget.partySize);
    final party0 = widget.partySize;
    return AzRenderTierBuilder(
      builder: (context, tier) {
        if (tier == AzTier.full && slots.isNotEmpty && _pulsedFor != party0) {
          _pulsedFor = party0;
          _pulse.repeat(reverse: true, count: 4);
        } else if ((tier != AzTier.full || slots.isEmpty) &&
            _pulse.isAnimating) {
          _pulse.stop();
        }
        final party = widget.partySize;
        final line = party == null || party < 1
            ? 'Tables: —'
            : 'A ${eatTableKindWords(party)} seats $party';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AzRadius.xxl),
              child: ColoredBox(
                color: widget.accent.withValues(alpha: 0.08),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Semantics(
                    container: true,
                    label:
                        'Illustration of a dining room with two-seat, '
                        'four-seat, round and booth tables. $line.',
                    child: ExcludeSemantics(
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          fit: StackFit.expand,
                          children: [
                            AzRenderImage(
                              key: const ValueKey('eat-dining-room'),
                              image: const AssetImage(kEatDiningAsset),
                              fit: BoxFit.contain,
                              fallback: CustomPaint(
                                painter: _PaintedRoomPainter(widget.accent),
                              ),
                            ),
                            AnimatedBuilder(
                              animation: _pulse,
                              builder: (_, __) => CustomPaint(
                                painter: _RingPainter(
                                  slots,
                                  widget.accent,
                                  tier == AzTier.full ? _pulse.value : 0,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              line,
              key: const ValueKey('eat-dining-line'),
              style: AzText.caption.copyWith(
                color: widget.textColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'An illustration of a dining room. The restaurant seats you.',
              style: AzText.caption.copyWith(color: widget.mutedColor),
            ),
          ],
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.slots, this.accent, this.t);
  final List<String> slots;
  final Color accent;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // The image is contained in a 4:3 box; it is 4:3 itself, so it fills it.
    for (final k in slots) {
      final o = kEatTableSlots[k];
      if (o == null) continue;
      final c = Offset(o.dx * size.width, o.dy * size.height);
      final r = size.width * (0.075 + 0.012 * t);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r * 2.4, height: r * 1.3),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.t != t || old.slots != slots || old.accent != accent;
}

class _PaintedRoomPainter extends CustomPainter {
  _PaintedRoomPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = accent.withValues(alpha: 0.35);
    for (final o in kEatTableSlots.values) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(o.dx * size.width, o.dy * size.height),
          width: size.width * 0.1,
          height: size.width * 0.06,
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_PaintedRoomPainter old) => old.accent != accent;
}
