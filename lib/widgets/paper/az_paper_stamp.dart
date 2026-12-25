// =============================================================================
// AZ PAPER STAMP
//
// A rubber stamp on an [AzPaper] sheet: PAID, VOID. It states something the
// server has confirmed, so whoever draws it must have read that status from
// the server; it is never shown for something that is only being tried.
//
// It comes down once, when it first appears. With motion turned off it is
// simply there.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_motion.dart';

class AzPaperStamp extends StatefulWidget {
  const AzPaperStamp({
    super.key,
    required this.word,
    required this.ink,
    this.note,
    this.worn = true,
    this.delay = Duration.zero,
    this.onLanded,
  });

  /// In capitals, as a stamp has it.
  final String word;

  /// A second, smaller line: the date.
  final String? note;
  final Color ink;

  /// Gaps where the ink did not take.
  final bool worn;
  final Duration delay;

  /// When the stamp touches the paper. Not called with motion turned off.
  final VoidCallback? onLanded;

  @override
  State<AzPaperStamp> createState() => _AzPaperStampState();
}

class _AzPaperStampState extends State<AzPaperStamp>
    with SingleTickerProviderStateMixin {
  static const _drop = Duration(milliseconds: 420);
  static const double _rest = -0.19;

  late final AnimationController _fall = AnimationController(
    vsync: this,
    duration: _drop,
  );
  Timer? _wait;
  bool _begun = false;
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _fall.addListener(() {
      if (_landed || _fall.value < 0.7) return;
      _landed = true;
      widget.onLanded?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    if (!AzMotion.of(context).travel) {
      _landed = true;
      _fall.value = 1;
    } else if (widget.delay == Duration.zero) {
      _fall.forward();
    } else {
      _wait = Timer(widget.delay, _fall.forward);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: widget.worn ? const _Wear() : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: widget.ink),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: widget.ink, width: 3),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.word,
                      style: TextStyle(
                        color: widget.ink,
                        fontSize: 25,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    if (widget.note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          widget.note!,
                          style: TextStyle(
                            color: widget.ink,
                            fontSize: 11,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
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
    );
    // The word and date are part of the sheet's own reading order.
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _fall,
        builder: (context, child) {
          final t = _fall.value;
          final down = Curves.easeInCubic.transform((t / 0.7).clamp(0, 1));
          final settle = ((t - 0.7) / 0.3).clamp(0.0, 1.0);
          final size = t < 0.7
              ? 2.3 - 1.35 * down
              : 0.95 + 0.05 * Curves.easeOut.transform(settle);
          return Opacity(
            opacity: 0.9 * down,
            child: Transform.rotate(
              angle: _rest - 0.14 * (1 - down),
              child: Transform.scale(scale: size, child: child),
            ),
          );
        },
        child: mark,
      ),
    );
  }
}

/// Takes specks of ink out of what was drawn under it.
class _Wear extends CustomPainter {
  const _Wear();

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(4);
    final gap = Paint()..blendMode = BlendMode.dstOut;
    final count = (size.width * size.height / 26).round();
    for (var i = 0; i < count; i++) {
      gap.color = Color.fromRGBO(0, 0, 0, 0.35 + rng.nextDouble() * 0.6);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
        0.3 + rng.nextDouble() * 0.8,
        gap,
      );
    }
  }

  @override
  bool shouldRepaint(_Wear old) => false;
}
