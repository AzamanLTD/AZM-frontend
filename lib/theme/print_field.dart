import 'package:flutter/material.dart';
import 'package:azaman/visual/az_pictures.dart';
import 'balance_card_brand.dart';
import 'wallet_grain_tile.dart';
import 'wallet_material.dart';

/// The pouch changes the finish without changing text or action colours.
class PrintField extends StatelessWidget {
  const PrintField({super.key, required this.child, this.material});
  final Widget child;
  final WalletMaterial? material;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wallet = material ?? theme.extension<PrintTheme>()?.material;
    if (wallet == null || MediaQuery.highContrastOf(context)) return child;
    return CustomPaint(
      painter: _Finish(
        wallet,
        theme.brightness,
        MediaQuery.devicePixelRatioOf(context),
      ),
      child: child,
    );
  }
}

class _Finish extends CustomPainter {
  _Finish(this.wallet, this.brightness, this.pixelRatio)
    : super(repaint: AzPictures.instance);
  final WalletMaterial wallet;
  final Brightness brightness;
  final double pixelRatio;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final dark = brightness == Brightness.dark;
    final ink = dark ? Colors.white : Colors.black;
    final pen = Paint()..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(rect);
    switch (wallet) {
      case WalletMaterial.carbonLeather:
      case WalletMaterial.tanLeather:
        // One small tile repeated by the GPU. Drawn mark by mark, a page took
        // nine thousand draw calls on every frame, and a long one far more.
        final carbon = wallet == WalletMaterial.carbonLeather;
        canvas.drawRect(
          rect,
          Paint()
            ..shader = WalletGrainTile.shader(
              wallet,
              ink: ink,
              pixelRatio: pixelRatio,
            )
            ..color = Colors.black.withValues(alpha: carbon ? .045 : .023),
        );
      case WalletMaterial.canvas:
        pen
          ..color = ink.withValues(alpha: .38)
          ..strokeWidth = 1.4;
        for (double x = 16; x < size.width - 20; x += 10) {
          canvas.drawLine(Offset(x, 8), Offset(x + 5, 8), pen);
        }
      case WalletMaterial.denim:
      case WalletMaterial.wovenPrint:
        final satin = wallet == WalletMaterial.denim;
        pen.shader = LinearGradient(
          begin: satin ? Alignment.topCenter : Alignment.topLeft,
          end: satin ? Alignment.bottomCenter : Alignment.bottomRight,
          colors: satin
              ? const [Color(0x10ffffff), Colors.transparent, Color(0x08000000)]
              : const [Color(0x24ffffff), Color(0x04ffffff), Color(0x12ffffff)],
        ).createShader(rect);
        canvas.drawRect(rect, pen);
        if (!satin) {
          canvas.drawLine(
            Offset.zero,
            Offset(size.width, 0),
            Paint()
              ..color = Colors.white54
              ..strokeWidth = 2,
          );
        }
      case WalletMaterial.brushedMetal:
        canvas.drawLine(
          Offset.zero,
          Offset(size.width, 0),
          Paint()
            ..color = Colors.white70
            ..strokeWidth = 3,
        );
        canvas.drawLine(
          rect.bottomLeft,
          rect.bottomRight,
          Paint()
            ..color = Colors.black26
            ..strokeWidth = 3,
        );
        canvas.drawRect(
          Rect.fromLTWH(0, 1, size.width, 12),
          Paint()..color = Colors.white.withValues(alpha: .055),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Finish old) =>
      wallet != old.wallet ||
      brightness != old.brightness ||
      pixelRatio != old.pixelRatio;
}
