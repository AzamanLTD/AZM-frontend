import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

const eatGold = Color(0xffffcf70);
const eatIvory = Color(0xfffffbf2);
const eatNavy = Color(0xff222959);
Color eatInk(BusinessProfile business) {
  final brand = business.storefrontNeutral ?? business.storefrontAccent;
  if (brand == null) return eatNavy;
  if (brand.computeLuminance() < .14) return brand;
  return Color.alphaBlend(const Color(0xb31a1936), brand);
}

class EatVisitFrame extends StatelessWidget {
  const EatVisitFrame({
    super.key,
    required this.business,
    required this.subtitle,
    required this.onBack,
    required this.menu,
    required this.toggle,
    required this.progress,
    required this.body,
    required this.duration,
    required this.step,
  });
  final BusinessProfile business;
  final String subtitle;
  final VoidCallback onBack;
  final VoidCallback? toggle;
  final bool menu;
  final Widget progress, body;
  final Duration duration;
  final int step;
  @override
  Widget build(BuildContext context) {
    final ink = eatInk(business);
    final logo = business.logoUrl?.trim() ?? '';
    const fallback = Icon(
      HugeIconsStroke.servingFood,
      size: 32,
      color: eatGold,
    );
    final light = ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      colorScheme: ColorScheme.fromSeed(
        seedColor: ink,
        primary: ink,
        surface: eatIvory,
        onSurface: ink,
      ),
    );
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        500;
    return Theme(
      data: light,
      child: Scaffold(
        backgroundColor: eatIvory,
        body: Column(
          children: [
            ColoredBox(
              color: ink,
              child: CustomPaint(
                painter: const _Linen(),
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: onBack,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white12,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(HugeIconsStroke.arrowLeft01),
                            ),
                            const SizedBox(width: 7),
                            if (logo.isEmpty)
                              fallback
                            else
                              AzamanNetworkImage(
                                imageUrl: logo,
                                width: 38,
                                height: 38,
                                borderRadius: BorderRadius.circular(13),
                                errorWidget: (_, _, _) => fallback,
                                placeholder: (_, _) => fallback,
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    business.businessName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'DMSerifDisplay',
                                      fontSize: 20,
                                      height: 1.15,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (toggle != null)
                              TextButton(
                                onPressed: toggle,
                                style: TextButton.styleFrom(
                                  backgroundColor: Colors.white12,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(48, 40),
                                  textStyle: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                                child: Text(menu ? 'Return' : 'Full menu'),
                              ),
                          ],
                        ),
                      ),
                      if (!menu && !compact) progress,
                      TweenAnimationBuilder<double>(
                        key: ValueKey((menu, step)),
                        duration: duration,
                        tween: Tween(
                          begin: duration == Duration.zero ? 1 : 0,
                          end: 1,
                        ),
                        builder: (_, t, _) => CustomPaint(
                          size: const Size(double.infinity, 23),
                          painter: _Tide(t),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: SafeArea(top: false, bottom: false, child: body)),
          ],
        ),
      ),
    );
  }
}

class _Linen extends CustomPainter {
  const _Linen();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = Colors.white.withValues(alpha: .09)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (double x = 0; x < size.width + 80; x += 80) {
      for (double y = 0; y < size.height + 80; y += 80) {
        canvas.drawPath(
          Path()
            ..moveTo(x - 38, y)
            ..lineTo(x, y - 38)
            ..lineTo(x + 38, y)
            ..lineTo(x, y + 38)
            ..close()
            ..moveTo(x - 18, y)
            ..lineTo(x, y - 18)
            ..lineTo(x + 18, y)
            ..lineTo(x, y + 18)
            ..close(),
          p,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Linen old) => false;
}

class _Tide extends CustomPainter {
  const _Tide(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final tide = TideFrame.flat(0).towards(0, progress, 1);
    void layer(Color color, List<double> heights, double sign) {
      final path = Path()..moveTo(0, size.height);
      for (int i = 0; i < heights.length; i++) {
        final x = i / (heights.length - 1);
        path.lineTo(
          size.width * x,
          12 +
              sign * 5 * math.cos(x * math.pi * 1.25) +
              heights[i].clamp(-6.0, 6.0),
        );
      }
      canvas.drawPath(
        path
          ..lineTo(size.width, size.height)
          ..close(),
        Paint()..color = color,
      );
    }

    layer(eatGold, tide.back, -1);
    layer(eatIvory, tide.front, 1);
  }

  @override
  bool shouldRepaint(_Tide old) => old.progress != progress;
}
