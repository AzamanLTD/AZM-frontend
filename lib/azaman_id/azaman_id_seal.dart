// The Seal on the Azaman ID.
//
// Verified, under review and not valid use the app's Seal (waiting, confirmed,
// failed). "Not verified yet" is a dashed outline of the same mark, and "can't
// tell" is a dash in a soft disc, both drawn here. The Seal only ever shows
// what the server said: a missing answer is the dash, never a guess.
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

/// The words next to the Seal for each state.
class AzamanIdSealCopy {
  const AzamanIdSealCopy(this.heading, this.sentence, this.action);
  final String heading;
  final String sentence;

  /// The button label; null when there is nothing to do.
  final String? action;
}

/// [seal] null means the status could not be read.
AzamanIdSealCopy azamanIdSealCopy(AzamanIdSeal? seal) => switch (seal) {
  null => const AzamanIdSealCopy(
    "Can't check right now",
    'We can’t reach Azaman. Nothing here is guessed.',
    'Try again',
  ),
  AzamanIdSeal.unverified => const AzamanIdSealCopy(
    'Not verified yet',
    'Verify your identity to use everything Azaman offers.',
    'Verify',
  ),
  AzamanIdSeal.pending => const AzamanIdSealCopy(
    'Under review',
    'Your check is with our provider. Nothing changes until they answer.',
    'Check status',
  ),
  AzamanIdSeal.verified => const AzamanIdSealCopy(
    'Verified',
    'Azaman checked this identity.',
    null,
  ),
  AzamanIdSeal.rejected => const AzamanIdSealCopy(
    'Verification not valid',
    'Azaman could not confirm this identity. You can check again.',
    'Verify again',
  ),
};

class AzamanIdSealMark extends StatelessWidget {
  const AzamanIdSealMark({
    super.key,
    required this.seal,
    required this.accent,
    this.size = 56,
    this.animate = true,
  });

  final AzamanIdSeal? seal;
  final Color accent;
  final double size;

  /// False for the Lite and Still tiers (and reduced motion).
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final label = azamanIdSealCopy(seal).heading;
    final s = seal;
    final Widget body = switch (s) {
      AzamanIdSeal.verified => AzSeal(
        state: AzSealState.confirmed,
        accent: accent,
        size: size,
        animate: animate,
      ),
      AzamanIdSeal.pending => AzSeal(
        state: AzSealState.waiting,
        accent: accent,
        size: size,
        animate: animate,
      ),
      AzamanIdSeal.rejected => AzSeal(
        state: AzSealState.failed,
        accent: accent,
        size: size,
        animate: animate,
      ),
      _ => CustomPaint(
        key: ValueKey(s == null ? 'az-id-seal-unknown' : 'az-id-seal-outline'),
        size: Size.square(size),
        painter: _PosePainter(unknown: s == null, accent: accent),
      ),
    };
    return Semantics(
      label: 'Seal: $label',
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(width: size, height: size, child: body),
      ),
    );
  }
}

class _PosePainter extends CustomPainter {
  _PosePainter({required this.unknown, required this.accent});
  final bool unknown;
  final Color accent;

  static final Path _crown = azPathFromSvg(kAzMarkCrownPath);
  static final Path _middle = azPathFromSvg(kAzMarkMiddlePath);
  static final Path _foundation = azPathFromSvg(kAzMarkFoundationPath);

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final c = Offset(size.width / 2, size.height / 2);
    final r = side / 2;
    const grey = Color(0xFF8A8F98);

    if (unknown) {
      canvas.drawCircle(
        c,
        r * 0.94,
        Paint()..color = grey.withValues(alpha: 0.18),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: side * 0.32, height: side * 0.07),
          Radius.circular(side * 0.035),
        ),
        Paint()..color = grey,
      );
      return;
    }

    // Dashed outline of the disc.
    final ring = Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.9));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (side * 0.04).clamp(1.5, 4)
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: 0.7);
    final dash = side * 0.09;
    for (final PathMetric m in ring.computeMetrics()) {
      for (double d = 0; d < m.length; d += dash * 2) {
        canvas.drawPath(
          m.extractPath(d, (d + dash).clamp(0, m.length)),
          stroke,
        );
      }
    }

    // The mark, in grey.
    final scale = (side * 0.5) / kAzMarkBounds.width;
    canvas.save();
    canvas.translate(
      c.dx - kAzMarkBounds.width * scale / 2,
      c.dy - kAzMarkBounds.height * scale / 2,
    );
    canvas.scale(scale);
    canvas.translate(-kAzMarkBounds.left, -kAzMarkBounds.top);
    final fill = Paint()..color = grey.withValues(alpha: 0.75);
    for (final p in [_crown, _middle, _foundation]) {
      canvas.drawPath(p, fill);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PosePainter old) =>
      old.unknown != unknown || old.accent != accent;
}
