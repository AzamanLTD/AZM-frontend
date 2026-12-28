import 'dart:math' as math;
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/cart_provider.dart';

/// Observe the basket before the floating rail appears. An older line can
/// gain quantity without moving to the end of the basket.
final latestDishProvider = Provider.autoDispose<_DishArrival>((ref) {
  final latest = _DishArrival();
  ref.listen(cartProvider, (previous, current) {
    if (current.isEmpty) {
      latest.key = null;
      return;
    }
    if (previous == null || current.itemCount <= previous.itemCount) return;
    final old = {
      for (final line in previous.items) line.lineKey: line.quantity,
    };
    latest.key = current.items
        .where((line) => line.quantity > (old[line.lineKey] ?? 0))
        .firstOrNull
        ?.lineKey;
    latest.pending = true;
  });
  return latest;
});

class _DishArrival {
  String? key;
  bool pending = false;
  CartItem line(CartState cart) =>
      cart.items.where((line) => line.lineKey == key).firstOrNull ??
      cart.items.last;
}

/// A paper takeaway bag. The dish sits behind the folded lip as it lands.
class EatOrderBag extends StatefulWidget {
  const EatOrderBag({
    super.key,
    required this.count,
    required this.tier,
    required this.accent,
    required this.dish,
    this.retail = false,
    this.externalFlight = false,
    this.animateOnMount = false,
  });
  final int count;
  final AzTier tier;
  final Color accent;
  final Widget dish;
  final bool retail;
  final bool externalFlight, animateOnMount;
  @override
  State<EatOrderBag> createState() => _EatOrderBagState();
}

class _EatOrderBagState extends State<EatOrderBag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    value: 1,
  );
  @override
  void initState() {
    super.initState();
    if (widget.animateOnMount && widget.tier != AzTier.still) {
      _arrival.duration = Duration(
        milliseconds: widget.tier == AzTier.full ? 500 : 220,
      );
      _arrival.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _arrival.value = 1;
  }

  @override
  void didUpdateWidget(EatOrderBag old) {
    super.didUpdateWidget(old);
    if (widget.count < old.count ||
        widget.tier == AzTier.still ||
        MediaQuery.disableAnimationsOf(context)) {
      _arrival.value = 1;
    } else if (widget.count > old.count) {
      _arrival.duration = Duration(
        milliseconds: widget.tier == AzTier.lite
            ? 220
            : widget.externalFlight
            ? 700
            : 500,
      );
      _arrival.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 44,
      height: 38,
      child: AnimatedBuilder(
        animation: _arrival,
        child: widget.dish,
        builder: (context, dish) {
          final full = widget.tier == AzTier.full;
          final t = _arrival.value;
          final land = full && widget.externalFlight ? .74 : .62;
          final impact = math.sin(
            math.pi * ((t - land) / (1 - land)).clamp(0, 1),
          );
          final flight = Curves.easeIn.transform((t / land).clamp(0, 1));
          if (widget.retail) {
            // Part the folds ahead of the item, then close them as it lands.
            final open = Curves.easeOut.transform(
              (t / (land * .7)).clamp(0, 1),
            );
            final close = Curves.easeInOut.transform(
              ((t - land) / (1 - land)).clamp(0, 1),
            );
            final mouth = open * (1 - close) * (full ? 1 : .45);
            final drop = 1 - flight;
            final external = full && widget.externalFlight;
            return Transform.scale(
              alignment: Alignment.bottomCenter,
              scaleX: 1 + (full ? impact * .055 : 0),
              scaleY: 1 - (full ? impact * .09 : 0),
              child: CustomPaint(
                painter: _RetailBagPaint(widget.accent, mouth, false),
                foregroundPainter: _RetailBagPaint(widget.accent, mouth, true),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (widget.count > 0)
                      Positioned(
                        left: 9,
                        top: 5,
                        child: Transform.translate(
                          offset: Offset(
                            full && !external ? drop * 8 : 0,
                            external ? 0 : -drop * (full ? 24 : 6),
                          ),
                          child: Transform.rotate(
                            angle: full && !external ? drop * .24 : 0,
                            child: Opacity(
                              opacity: external && t < .64 ? 0 : 1,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: SizedBox.square(
                                  dimension: 24,
                                  child: dish,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }
          final lift = full ? (widget.externalFlight ? 0.0 : 24.0) : 7.0;
          // The paper fold parts just ahead of the dish and settles after it.
          final opening =
              Curves.easeOut.transform((t / land).clamp(0, 1)) *
              (1 -
                  Curves.easeInOut.transform(
                    ((t - land) / (1 - land)).clamp(0, 1),
                  )) *
              (full ? 1 : .35);
          return Transform.scale(
            alignment: Alignment.bottomCenter,
            scaleX: 1 + impact * .08,
            scaleY: 1 - impact * .13,
            child: CustomPaint(
              painter: _BagPaint(opening, false),
              foregroundPainter: _BagPaint(opening, true),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (widget.count > 0)
                    Positioned(
                      left: 10,
                      top: 1,
                      child: Transform.translate(
                        offset: Offset(
                          full && !widget.externalFlight
                              ? (1 - flight) * 13
                              : 0,
                          -(1 - flight) * lift,
                        ),
                        child: Opacity(
                          opacity: widget.externalFlight && full && t < .64
                              ? 0
                              : 1,
                          child: ClipOval(
                            child: SizedBox.square(dimension: 24, child: dish),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _BagPaint extends CustomPainter {
  const _BagPaint(this.opening, this.front);
  final double opening;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    const paper = Color(0xffffbe69);
    const toast = Color(0xffc76928);
    const cream = Color(0xfffff2d6);
    const ink = Color(0xff872a1d);
    final paint = Paint()..strokeCap = StrokeCap.round;
    final lip = 11 + opening * 4;
    final back = 8 - opening * 5;
    final left = 6 - opening * 2;
    final right = 38 + opening * 2;
    if (!front) {
      canvas.drawPath(
        Path()
          ..moveTo(left, lip)
          ..lineTo(9, back)
          ..lineTo(35, back)
          ..lineTo(right, lip)
          ..lineTo(36, 32)
          ..lineTo(8, 32)
          ..close(),
        paint..color = ink,
      );
      return;
    }
    // Kraft paper, a gusset on either side, and a folded base.
    canvas.drawPath(
      Path()
        ..moveTo(left, lip)
        ..lineTo(right, lip)
        ..lineTo(40, 34)
        ..lineTo(36, 37)
        ..lineTo(8, 37)
        ..lineTo(4, 34)
        ..close(),
      paint..color = toast,
    );
    canvas.drawPath(
      Path()
        ..moveTo(left, lip)
        ..lineTo(right - 4, lip)
        ..lineTo(35, 34)
        ..lineTo(5, 34)
        ..close(),
      paint..color = paper,
    );
    canvas.drawPath(
      Path()
        ..moveTo(right, lip)
        ..lineTo(37, 31)
        ..lineTo(40, 34)
        ..close(),
      paint..color = const Color(0xffec913f),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left - 1, lip - 1, right + 1, lip + 3),
        const Radius.circular(1.4),
      ),
      paint..color = cream,
    );
    for (int i = 0; i < 8; i++) {
      final x = left + 1 + (right - left - 2) * i / 7;
      canvas.drawLine(
        Offset(x - 1, lip + 2),
        Offset(x + 1, lip),
        paint
          ..color = const Color(0xffdb4d2e)
          ..strokeWidth = 1.7,
      );
    }
    // Chef's seal. Keep the rim clear of the crimp as it opens.
    canvas.drawCircle(const Offset(20, 25.5), 7.8, paint..color = cream);
    canvas.drawCircle(const Offset(20, 25.5), 6.9, paint..color = ink);
    canvas.drawPath(
      Path()
        ..moveTo(15.6, 27)
        ..cubicTo(15.6, 21.3, 24.4, 21.3, 24.4, 27)
        ..close()
        ..moveTo(15, 29)
        ..lineTo(25, 29)
        ..moveTo(20, 21.6)
        ..lineTo(20, 22.6),
      paint
        ..color = cream
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15,
    );
  }

  @override
  bool shouldRepaint(_BagPaint old) =>
      opening != old.opening || front != old.front;
}

/// The two paper panels share a fold line. The product is between them so
/// the front lip and cord progressively cover it as it drops into the bag.
class _RetailBagPaint extends CustomPainter {
  const _RetailBagPaint(this.accent, this.opening, this.front);

  final Color accent;
  final double opening;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    final ink = Color.lerp(accent, const Color(0xff17132f), .68)!;
    final paper = Color.lerp(accent, const Color(0xff5353ff), .2)!;
    final back = 10 - opening * 1.8;
    final lip = 13 + opening * 3.5;
    final left = 3 - opening;
    final right = 35 + opening;
    const cream = Color(0xfffff4d6);
    const gold = Color(0xffffb941);

    void fill(Path path, Color color) => canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.fill
        ..color = color,
    );
    void cord(Path path, double width, Color color) => canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color,
    );

    if (!front) {
      // The rear handle stays upright while the front one hangs loose.
      cord(
        Path()
          ..moveTo(15, back + 1)
          ..cubicTo(15, -2, 31, -2, 31, back + 1),
        2.1,
        ink,
      );
      fill(
        Path()
          ..moveTo(left, lip)
          ..lineTo(10, back)
          ..quadraticBezierTo(24, back - 1, 41, back)
          ..lineTo(right, lip)
          ..lineTo(33, 30)
          ..lineTo(6, 30)
          ..close(),
        ink,
      );
      cord(
        Path()
          ..moveTo(10, back)
          ..quadraticBezierTo(24, back - 1, 41, back),
        1.1,
        Color.lerp(paper, Colors.white, .52)!,
      );
      return;
    }

    // A warm accordion gusset with a darker inward fold.
    fill(
      Path()
        ..moveTo(right, lip)
        ..lineTo(41, back)
        ..lineTo(42, 32)
        ..lineTo(36, 37)
        ..lineTo(30, 31)
        ..close(),
      gold,
    );
    fill(
      Path()
        ..moveTo(right, lip)
        ..lineTo(38, back + 2)
        ..lineTo(37.5, 31)
        ..lineTo(36, 37)
        ..close(),
      const Color(0xffe26547),
    );
    fill(
      Path()
        ..moveTo(37.5, 31)
        ..lineTo(42, 32)
        ..lineTo(36, 37)
        ..close(),
      const Color(0xffff904c),
    );

    final sag = 2 + opening * 2;
    fill(
      Path()
        ..moveTo(left, lip)
        ..quadraticBezierTo(19, lip + sag, right, lip)
        ..lineTo(36, 37)
        ..lineTo(3, 37)
        ..quadraticBezierTo(1.5, 37, 1.5, 35)
        ..close(),
      paper,
    );
    fill(
      Path()
        ..moveTo(left, lip)
        ..quadraticBezierTo(19, lip + sag, right, lip)
        ..lineTo(right, lip + 2.5)
        ..quadraticBezierTo(19, lip + sag + 2.5, left, lip + 2.5)
        ..close(),
      Color.lerp(paper, Colors.white, .35)!,
    );

    final y = lip + 5;
    paint
      ..style = PaintingStyle.fill
      ..color = ink;
    for (final x in [10.5, 27.5]) {
      canvas.drawCircle(Offset(x, y), 1.75, paint);
    }
    final handle = Path()
      ..moveTo(10.5, y)
      ..cubicTo(10.5, 34 + opening, 27.5, 34 + opening, 27.5, y);
    cord(handle.shift(const Offset(0, .85)), 2.5, ink);
    cord(handle, 1.9, cream);

    // A small folded paper tag hangs from the right eyelet.
    fill(
      Path()
        ..moveTo(28, y)
        ..lineTo(32, y + 2.5)
        ..lineTo(34, y + 8)
        ..lineTo(29, y + 10)
        ..lineTo(27, y + 4)
        ..close(),
      gold,
    );
    canvas.drawCircle(Offset(29, y + 3), .85, paint..color = ink);
  }

  @override
  bool shouldRepaint(_RetailBagPaint old) =>
      accent != old.accent || opening != old.opening || front != old.front;
}
