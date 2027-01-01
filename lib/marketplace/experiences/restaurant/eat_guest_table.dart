import 'dart:math' as math;

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// A place setting belongs to a seat in this visit, not an account. Only the
/// host has a known profile until another diner actually joins.
class EatGuestTable extends ConsumerWidget {
  const EatGuestTable({
    super.key,
    required this.guests,
    required this.onLess,
    required this.onMore,
    required this.ink,
    required this.gold,
  }) : assert(guests >= 1 && guests <= 8);

  final int guests;
  final VoidCallback? onLess;
  final VoidCallback? onMore;
  final Color ink;
  final Color gold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider.select((auth) => auth.user));
    final name = user?.profileName.trim() ?? '';
    final motion = AzControlMotion.of(context, ref);
    final label = guests == 1 ? 'guest' : 'guests';

    Widget control(bool more) => IconButton.filled(
      tooltip: more ? 'One more guest' : 'One fewer guest',
      onPressed: more
          ? (guests < 8 ? onMore : null)
          : (guests > 1 ? onLess : null),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        foregroundColor: ink,
        backgroundColor: ink.withValues(alpha: .08),
        disabledForegroundColor: ink.withValues(alpha: .32),
        disabledBackgroundColor: ink.withValues(alpha: .04),
      ),
      icon: Icon(more ? HugeIconsStroke.plusSign : HugeIconsStroke.minusSign),
    );

    Widget chair(int i) {
      final angle = 2 * math.pi * i / guests;
      return Transform.rotate(
        angle: angle,
        child: Transform.translate(
          offset: const Offset(0, 109),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: motion.moving ? .7 : 1, end: 1),
            duration: motion.selection,
            curve: motion.full ? motion.tokens.overshoot : motion.curve,
            builder: (_, value, child) =>
                Transform.scale(scale: value, child: child),
            child: Container(
              width: 54,
              height: 55,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xffdeac64),
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(19),
                  bottom: Radius.circular(25),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x30533621),
                    blurRadius: 7,
                    offset: Offset(0, 4),
                  ),
                  BoxShadow(color: Color(0xffa6612d), offset: Offset(0, 3)),
                ],
              ),
              child: Transform.rotate(
                angle: -angle,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Color(0xfffff9ec),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: ChatAvatar(
                      key: ValueKey('eat-guest-seat-$i'),
                      name: i == 0 && name.isNotEmpty ? name : '${i + 1}',
                      imageUrl: i == 0 ? user?.profilePictureUrl : null,
                      size: 42,
                      circular: true,
                      fallbackFill: const Color(0xfffcf0d5),
                      fallbackInk: _cloth,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final table = Semantics(
      label: '$guests $label including you',
      liveRegion: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox.square(
          dimension: 284,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _Setting(guests, gold)),
              ),
              SizedBox.square(
                dimension: 68,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$guests',
                        style: AzText.display.copyWith(color: gold),
                      ),
                      Text(
                        label,
                        style: AzText.body.copyWith(
                          color: const Color(0xfffffaf0),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (var i = 0; i < guests; i++) chair(i),
            ],
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (guests <= 2 && box.maxWidth >= 268) {
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: (box.maxWidth - 54).clamp(205.0, 284.0),
                child: table,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [control(false), control(true)],
              ),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: box.maxWidth < 312 ? 212 : 266,
              child: table,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                control(false),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    'Guests',
                    style: AzText.title.copyWith(color: ink),
                  ),
                ),
                const SizedBox(width: 16),
                control(true),
              ],
            ),
          ],
        );
      },
    );
  }
}

const _cloth = Color(0xff222959);

class _Setting extends CustomPainter {
  const _Setting(this.count, this.gold);
  final int count;
  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final center = size.center(Offset.zero);
    canvas.translate(center.dx, center.dy);
    void disk(double radius, Color color) =>
        canvas.drawCircle(Offset.zero, radius, paint..color = color);
    canvas.drawShadow(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 103)),
      const Color(0x60573521),
      7,
      true,
    );
    canvas.drawCircle(
      const Offset(0, 6),
      101,
      paint..color = const Color(0xff905127),
    );
    disk(103, const Color(0xffddb270));
    disk(101, const Color(0xffab6a32));
    disk(96, gold);
    disk(95, _cloth);
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 95)),
    );
    paint.color = const Color(0x09ffffff);
    for (var x = -288.0; x < 288; x += 6) {
      canvas.drawLine(Offset(x, -95), Offset(x + 190, 95), paint);
      canvas.drawLine(Offset(x, -95), Offset(x - 190, 95), paint);
    }
    canvas.restore();
    final ring = Rect.fromCircle(center: Offset.zero, radius: 42);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = gold.withValues(alpha: .55);
    for (var i = 0; i < 40; i++) {
      canvas.drawArc(ring, i * math.pi / 20, .085, false, paint);
    }
    paint.style = PaintingStyle.fill;
    for (var i = 0; i < count; i++) {
      canvas.save();
      canvas.rotate(2 * math.pi * i / count);
      canvas.translate(0, 64);
      if (count == 8) canvas.scale(.84);
      disk(15, gold);
      disk(14, const Color(0xfffff4df));
      disk(11, const Color(0xffd7c6a5));
      disk(10, const Color(0xfffffcef));
      paint
        ..color = gold
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final x in [-20.0, 20.0]) {
        canvas.drawLine(Offset(x, -12), Offset(x, 12), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Setting oldDelegate) =>
      count != oldDelegate.count || gold != oldDelegate.gold;
}
