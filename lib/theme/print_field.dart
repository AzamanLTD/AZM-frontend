import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'balance_card_brand.dart';

/// Let the background show through the gaps between ink marks.
class PrintField extends StatelessWidget {
  const PrintField({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final print = theme.extension<PrintTheme>();
    if (print?.palette == null || MediaQuery.highContrastOf(context)) {
      return child;
    }
    return CustomPaint(
      painter: _Field(print!.variant!, theme.brightness),
      child: child,
    );
  }
}

class _Field extends CustomPainter {
  const _Field(this.variant, this.brightness);
  final BalanceCardVariant variant;
  final Brightness brightness;
  @override
  void paint(Canvas canvas, Size size) {
    final p = kCardPalettes[variant]!;
    final dark = brightness == Brightness.dark;
    final inks = [
      Paint()
        ..color = (dark ? p.bright : p.mid).withValues(
          alpha: dark ? .115 : .10,
        ),
      Paint()..color = p.inkAccent.withValues(alpha: .09),
    ];
    final compass = variant == BalanceCardVariant.compass;
    final pitch = compass ? 14.0 : 6.0;
    final h = math.min(size.height, 220.0);
    final w = math.max(1.0, size.width);
    final phase = variant.index * .68;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (int band = 0; band < 2; band++) {
      for (double x = pitch / 2; x < w; x += pitch) {
        final center =
            h * (.48 + .24 * math.sin(x / w * 4 + phase + band * 2.1));
        for (int j = -5; j <= 5; j++) {
          final y = center + j * pitch;
          if (y < 0 || y > h) continue;
          final r = (1 - j.abs() / 6) * math.sin(math.pi * y / h);
          final c = Offset(x + (j.isOdd ? 1 : 0) * pitch * .5, y);
          if (compass) {
            canvas.drawOval(
              Rect.fromCenter(center: c, width: 4 * r, height: 12 * r),
              inks[band],
            );
          } else {
            canvas.drawCircle(c, 1.85 * r, inks[band]);
          }
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Field oldDelegate) =>
      variant != oldDelegate.variant || brightness != oldDelegate.brightness;
}
