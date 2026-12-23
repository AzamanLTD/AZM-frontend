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
    this.externalFlight = false,
    this.animateOnMount = false,
  });
  final int count;
  final AzTier tier;
  final Color accent;
  final Widget dish;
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
          final lift = full ? (widget.externalFlight ? 0.0 : 24.0) : 7.0;
          return Transform.scale(
            alignment: Alignment.bottomCenter,
            scaleX: 1 + impact * .08,
            scaleY: 1 - impact * .13,
            child: CustomPaint(
              painter: _BagPaint(widget.accent, false),
              foregroundPainter: _BagPaint(widget.accent, true),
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
  const _BagPaint(this.accent, this.front);
  final Color accent;
  final bool front;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final fold = Color.lerp(accent, Colors.black, .3)!;
    if (!front) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(4, 10, 40, 33),
          const Radius.circular(4),
        ),
        paint..color = fold,
      );
      canvas.drawPath(
        Path()
          ..moveTo(13, 12)
          ..cubicTo(13, -2, 31, -2, 31, 12),
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent,
      );
      return;
    }
    final face = Path()
      ..moveTo(4, 12)
      ..quadraticBezierTo(22, 17, 40, 12)
      ..lineTo(38, 33)
      ..quadraticBezierTo(38, 37, 34, 37)
      ..lineTo(10, 37)
      ..quadraticBezierTo(6, 37, 6, 33)
      ..close();
    canvas.drawPath(face, paint..color = accent);
    canvas.drawPath(
      Path()
        ..moveTo(4, 12)
        ..lineTo(10, 18)
        ..lineTo(10, 32)
        ..lineTo(7, 35)
        ..close(),
      paint..color = fold,
    );
    canvas.drawPath(
      Path()
        ..moveTo(5, 13)
        ..quadraticBezierTo(22, 18, 39, 13),
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = Color.lerp(accent, Colors.white, .35)!,
    );
    final ink = accent.computeLuminance() > .42 ? Colors.black : Colors.white;
    canvas.drawPath(
      Path()
        ..moveTo(16, 27)
        ..cubicTo(16, 19, 30, 19, 30, 27)
        ..close()
        ..moveTo(14, 30)
        ..lineTo(32, 30)
        ..moveTo(23, 20)
        ..lineTo(23, 21),
      paint
        ..strokeWidth = 1.65
        ..color = ink,
    );
  }

  @override
  bool shouldRepaint(_BagPaint old) =>
      accent != old.accent || front != old.front;
}
