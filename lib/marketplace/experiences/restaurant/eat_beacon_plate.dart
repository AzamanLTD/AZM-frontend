import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';

/// The three arches are the radio signal. Only a scan in progress pulses.
class EatBeaconPlate extends StatefulWidget {
  const EatBeaconPlate({
    super.key,
    required this.ink,
    required this.tier,
    required this.running,
    required this.label,
    required this.scan,
  });
  final Color ink;
  final AzTier tier;
  final bool running;
  final String label;
  final VoidCallback? scan;
  @override
  State<EatBeaconPlate> createState() => _PlateState();
}

class _PlateState extends State<EatBeaconPlate>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1320),
  );
  void sync() {
    pulse.loopInMotion(
      context,
      when: widget.running && widget.tier != AzTier.still,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(EatBeaconPlate old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.scan != null || widget.running;
    final ink = enabled ? widget.ink : const Color(0xff797572);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 366),
        child: AspectRatio(
          aspectRatio: 350 / 250,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _PlaceSetting(widget.ink)),
                ),
              ),
              FractionallySizedBox(
                widthFactor: .65,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Semantics(
                    button: true,
                    enabled: widget.scan != null,
                    child: GestureDetector(
                      key: const ValueKey('eat_presence_scan'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.scan,
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: .63,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              RepaintBoundary(
                                child: AnimatedBuilder(
                                  animation: pulse,
                                  builder: (_, _) {
                                    final lite = widget.tier != AzTier.full;
                                    double arch(int i) {
                                      if (!pulse.isAnimating) return 1;
                                      final t = ((pulse.value - i * .135) / .50)
                                          .clamp(0.0, 1.0);
                                      return (lite ? 0.6 : .21) +
                                          (lite ? 0.4 : .79) *
                                              math.pow(
                                                math.sin(t * math.pi),
                                                2,
                                              );
                                    }

                                    return AzLogoMark(
                                      size: Size.square(
                                        (MediaQuery.sizeOf(context).width * .16)
                                            .clamp(40, 64),
                                      ),
                                      outlineColor: ink.withValues(alpha: .16),
                                      fillColor: ink,
                                      fill1: arch(0),
                                      fill2: arch(1),
                                      fill3: arch(2),
                                    );
                                  },
                                ),
                              ),
                              Align(
                                alignment: const Alignment(0, .56),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    widget.label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.1,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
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
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceSetting extends CustomPainter {
  const _PlaceSetting(this.ink);
  final Color ink;
  @override
  bool shouldRepaint(_PlaceSetting old) => old.ink != ink;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 350);
    const brass = Color(0xffc09a52), center = Offset(175, 125);
    final p = Paint()..isAntiAlias = true;
    void shadow(Path path, double height) =>
        canvas.drawShadow(path, const Color(0x650e0700), height, true);
    canvas.save();
    // Balance the napkin and knife around the same axis as the scan target.
    canvas.translate(33, 125);
    canvas.rotate(-.04);
    final cloth = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-21, -98, 42, 196),
          const Radius.circular(2),
        ),
      );
    shadow(cloth, 3);
    canvas.drawPath(cloth, p..color = ink);
    canvas.clipPath(cloth);
    for (double i = -135; i < 125; i += 9) {
      canvas.drawLine(
        Offset(-30, i),
        Offset(30, i + 42),
        p..color = Colors.white.withValues(alpha: .075),
      );
    }
    for (final y in [-94.0, -90.0, 90.0, 94.0]) {
      canvas.drawLine(Offset(-21, y), Offset(21, y), p..color = brass);
    }
    canvas.restore();
    void silver(Path path) {
      shadow(path, 2);
      canvas.drawPath(
        path,
        p
          ..shader = const LinearGradient(
            colors: [
              Color(0xff877f71),
              Color(0xfffffdf3),
              Color(0xffbfb8ab),
              Color(0xffffffff),
              Color(0xff9d9484),
            ],
          ).createShader(path.getBounds()),
      );
      p.shader = null;
    }

    final fork = Path()..moveTo(21, 68);
    for (double x = 21; x < 45; x += 6) {
      fork
        ..lineTo(x + 1, 29)
        ..quadraticBezierTo(x + 2, 26, x + 3, 29)
        ..lineTo(x + 4, 68);
    }
    fork
      ..quadraticBezierTo(45, 80, 37, 85)
      ..lineTo(40, 213)
      ..quadraticBezierTo(33, 224, 26, 213)
      ..lineTo(29, 85)
      ..quadraticBezierTo(21, 80, 21, 68);
    silver(fork);
    silver(
      Path()
        ..moveTo(321, 27)
        ..quadraticBezierTo(306, 40, 306, 111)
        ..lineTo(317, 115)
        ..lineTo(314, 214)
        ..quadraticBezierTo(321, 224, 328, 214)
        ..lineTo(325, 31)
        ..quadraticBezierTo(325, 25, 321, 27),
    );
    final plate = Rect.fromCircle(center: center, radius: 112);
    shadow(Path()..addOval(plate), 8);
    canvas.drawOval(
      plate,
      p
        ..shader = const RadialGradient(
          center: Alignment(-.04, -.045),
          radius: .54,
          colors: [
            Color(0xfffffef9),
            Color(0xfff9f6eb),
            Color(0xffe0d9ca),
            Colors.white,
            Color(0xfffaf7ed),
            Color(0xffd5cbbb),
          ],
          stops: [0, .595, .63, .68, .88, 1],
        ).createShader(plate),
    );
    p.shader = null;
    p.style = PaintingStyle.stroke;
    canvas.drawCircle(
      center,
      104,
      p
        ..color = brass
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      center,
      99,
      p
        ..color = ink
        ..strokeWidth = 1.7,
    );
    p.style = PaintingStyle.fill;
  }
}
