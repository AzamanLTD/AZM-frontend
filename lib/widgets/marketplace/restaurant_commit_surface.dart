import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/marketplace/experiences/marketplace_experience_blueprint.dart';
import 'package:azaman/marketplace/experiences/marketplace_tempo.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:hugeicons_pro/hugeicons.dart';

typedef RestaurantCommitAction = void Function();
typedef RestaurantCommitRunner =
    Future<void> Function(
      RestaurantCommitAction action, {
      String? label,
      String? subtitle,
    });

/// Owns the physical commit ritual for dining actions.
class RestaurantCommitSurface extends StatefulWidget {
  final Widget Function(RestaurantCommitRunner onCommit) childBuilder;
  final MarketplaceCommitStyle style;
  final MarketplaceMotionTempo motionTempo;

  const RestaurantCommitSurface({
    super.key,
    required this.childBuilder,
    required this.style,
    this.motionTempo = MarketplaceMotionTempo.balanced,
  });

  @override
  State<RestaurantCommitSurface> createState() =>
      _RestaurantCommitSurfaceState();
}

class _RestaurantCommitSurfaceState extends State<RestaurantCommitSurface>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _reducedMotionTimer;
  Timer? _commitTimer;
  bool _showReducedMotion = false;
  bool _showPaperRip = false;
  bool _commitInFlight = false;
  Offset? _lastPointerPosition;
  String? _commitLabel;
  String? _commitSubtitle;

  /// The commit-ritual ladder now lives in [MarketplaceTempo] (F-028). The
  /// three returned values are byte-identical to the literals this getter used
  /// to hold — this is de-duplication, not a retune.
  Duration get _commitDuration => MarketplaceTempo.commit(widget.motionTempo);

  Duration get _commitDelay {
    return Duration(
      microseconds: (_commitDuration.inMicroseconds * 0.39).round(),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _lastPointerPosition = event.localPosition;
  }

  Future<void> _commit(
    RestaurantCommitAction action, {
    String? label,
    String? subtitle,
  }) async {
    if (!mounted || _commitInFlight) return;
    _commitInFlight = true;
    _reducedMotionTimer?.cancel();
    _commitTimer?.cancel();
    _commitLabel = label;
    _commitSubtitle = subtitle;

    if (widget.style != MarketplaceCommitStyle.paperRip) {
      AzamanHaptics.addToCart();
      AzSound.tick();
      action();
      _commitInFlight = false;
      return;
    }

    if (MediaQuery.of(context).disableAnimations) {
      AzamanHaptics.addToCart();
      AzSound.rip();
      action();
      if (!mounted) return;
      setState(() => _showReducedMotion = true);
      _reducedMotionTimer = Timer(MotionTokens.celebration, () {
        if (!mounted) return;
        setState(() => _showReducedMotion = false);
        _commitInFlight = false;
      });
      return;
    }

    // A rip can only play from a fresh sheet: reset the controller so a
    // second commit animates the full arc. Without this, the controller sits
    // at 1 after the first rip, animateTo(1) completes instantly, and the
    // finally block cancels _commitTimer before the add ever runs.
    _controller.value = 0;
    setState(() {
      _showReducedMotion = false;
      _showPaperRip = true;
    });

    _commitTimer = Timer(_commitDelay, () {
      if (!mounted || !_commitInFlight) return;
      AzamanHaptics.addToCart();
      AzSound.rip();
      action();
    });

    try {
      await _controller.animateTo(
        1,
        duration: _commitDuration,
        curve: Curves.easeInOutCubic,
      );
    } finally {
      _commitTimer?.cancel();
      _commitTimer = null;
      if (mounted) {
        setState(() {
          _showPaperRip = false;
          _showReducedMotion = false;
        });
      }
      _commitInFlight = false;
      _commitLabel = null;
      _commitSubtitle = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _commitDuration);
  }

  @override
  void didUpdateWidget(covariant RestaurantCommitSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motionTempo != widget.motionTempo) {
      _controller.duration = _commitDuration;
    }
  }

  @override
  void dispose() {
    _reducedMotionTimer?.cancel();
    _commitTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = MotionTokens.accessibleDuration(
      context,
      MotionTokens.spatial,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          child: widget.childBuilder(_commit),
        ),
        if (widget.style == MarketplaceCommitStyle.paperRip)
          IgnorePointer(
            child: _showReducedMotion
                ? _reducedMotionConfirmation(duration)
                : !_showPaperRip
                ? const SizedBox.shrink()
                : Semantics(
                    key: const ValueKey('paper-rip-item-semantics'),
                    label: _commitLabel == null
                        ? 'Item added to tray'
                        : '${_commitLabel!}${_commitSubtitle == null ? '' : ', $_commitSubtitle'}',
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final progress = _controller.value;
                        return CustomPaint(
                          key: const ValueKey('paper-rip-animation'),
                          painter: _PaperRipPainter(
                            progress: Curves.easeInOutCubic.transform(progress),
                            textColor: const Color(0xFF2D2416),
                            origin: _lastPointerPosition,
                            label: _commitLabel,
                            subtitle: _commitSubtitle,
                          ),
                        );
                      },
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _reducedMotionConfirmation(Duration duration) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.96, end: 1),
        duration: duration,
        curve: MotionTokens.enter,
        builder: (_, value, child) =>
            Transform.scale(scale: value, child: child),
        child: Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                HugeIconsSolid.checkmarkCircle02,
                size: 18,
                color: Color(0xFF2D2416),
              ),
              const SizedBox(width: 8),
              Text(
                _commitLabel == null
                    ? 'Added to your order tray'
                    : '${_commitLabel} added to your tray',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF2D2416),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperRipPainter extends CustomPainter {
  final double progress;
  final Color textColor;
  final Offset? origin;
  final String? label;
  final String? subtitle;

  const _PaperRipPainter({
    required this.progress,
    required this.textColor,
    required this.origin,
    this.label,
    this.subtitle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final originPoint = origin ?? Offset(size.width / 2, size.height * 0.60);
    final targetY = size.height - 92;
    final target = Offset(
      originPoint.dx.clamp(24.0, size.width - 24.0).toDouble(),
      targetY,
    );
    final sheetWidth = math.min(250.0, size.width - 44).toDouble();
    const sheetHeight = 82.0;
    final reveal = Curves.easeOutCubic.transform(
      (progress / 0.42).clamp(0.0, 1.0).toDouble(),
    );
    final travel = Curves.easeInOutCubic.transform(
      ((progress - 0.34) / 0.66).clamp(0.0, 1.0).toDouble(),
    );
    final fade = (1 - (progress - 0.55) / 0.45).clamp(0.0, 1.0).toDouble();
    final startCenter = Offset(
      originPoint.dx
          .clamp(sheetWidth / 2 + 10, size.width - sheetWidth / 2 - 10)
          .toDouble(),
      originPoint.dy
          .clamp(sheetHeight / 2 + 10, size.height - sheetHeight / 2 - 30)
          .toDouble(),
    );
    final startRect = Rect.fromCenter(
      center: startCenter,
      width: sheetWidth * reveal,
      height: sheetHeight,
    );
    if (reveal > 0) _paintSheet(canvas, startRect, Colors.white, 1.0);
    if (travel <= 0) return;
    final from = Offset(startCenter.dx, startCenter.dy + sheetHeight / 2);
    final current = Offset.lerp(from, target, travel)!;
    final movingRect = Rect.fromCenter(
      center: current,
      width: sheetWidth * (1 - travel * 0.56),
      height: sheetHeight * (1 - travel * 0.38),
    );
    final top = _jaggedHalf(movingRect, upper: true);
    final bottom = _jaggedHalf(movingRect, upper: false);
    final paper = Paint()..color = Colors.white.withValues(alpha: fade);
    canvas.drawPath(top, paper);
    canvas.drawPath(bottom, paper);
    _paintItemText(canvas, movingRect, fade);
    final seam = Paint()
      ..color = const Color(0xFFD9C7A5).withValues(alpha: fade)
      ..strokeWidth = 1.2;
    for (var i = 0; i < 8; i++) {
      final x = movingRect.left + movingRect.width * (i + 0.5) / 8;
      final y = movingRect.center.dy + (i.isEven ? -3 : 3);
      canvas.drawCircle(Offset(x, y), 1.1, seam);
    }
    if (travel > 0.48) {
      final cartOpacity = ((travel - 0.48) / 0.52).clamp(0.0, 1.0).toDouble();
      final icon = HugeIconsStroke.shoppingBag01;
      final textPainter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontSize: 22,
            color: textColor.withValues(alpha: cartOpacity),
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(canvas, Offset(target.dx - 11, target.dy - 11));
    }
  }

  void _paintItemText(Canvas canvas, Rect rect, double opacity) {
    if (label == null || rect.width < 70) return;
    final maxWidth = math.max(40.0, rect.width - 26);
    final title = TextPainter(
      text: TextSpan(
        text: label!,
        style: TextStyle(
          color: const Color(0xFF2D2416).withValues(alpha: opacity),
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    title.paint(canvas, Offset(rect.left + 13, rect.top + 13));
    if (subtitle == null || rect.height < 42) return;
    final detail = TextPainter(
      text: TextSpan(
        text: subtitle!,
        style: TextStyle(
          color: const Color(0xFF8B7A5A).withValues(alpha: opacity),
          fontSize: 8.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    detail.paint(canvas, Offset(rect.left + 13, rect.top + 31));
  }

  Path _jaggedHalf(Rect rect, {required bool upper}) {
    final path = Path();
    final midY = rect.center.dy;
    path.moveTo(rect.left, upper ? rect.top : midY);
    path.lineTo(rect.right, upper ? rect.top : midY);
    const points = 10;
    for (var i = points; i >= 0; i--) {
      final x = rect.left + rect.width * i / points;
      final y = midY + math.sin(i * 2.4) * 2.4 * (upper ? -1 : 1);
      path.lineTo(x, y);
    }
    path.lineTo(rect.left, upper ? midY : rect.bottom);
    path.close();
    return path;
  }

  void _paintSheet(Canvas canvas, Rect rect, Color color, double opacity) {
    final shadow = Paint()
      ..color = const Color(0x30000000).withValues(alpha: opacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.shift(const Offset(0, 5)),
        const Radius.circular(12),
      ),
      shadow,
    );
    final paper = Paint()..color = color.withValues(alpha: opacity);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      paper,
    );
    final fold = Paint()
      ..color = const Color(0xFFE5D4B5).withValues(alpha: opacity);
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, 5, rect.height), fold);
    _paintItemText(canvas, rect, opacity);
  }

  @override
  bool shouldRepaint(covariant _PaperRipPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.textColor != textColor ||
      oldDelegate.origin != origin ||
      oldDelegate.label != label ||
      oldDelegate.subtitle != subtitle;
}
