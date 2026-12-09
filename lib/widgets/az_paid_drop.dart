import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'package:azaman/theme/az_motion.dart';

/// The "paid" moment: [child] drops into place from just above and settles
/// on the motion tokens' spring, a small physical landing.
///
/// Build it only once the server has confirmed the payment; with
/// [play] false (a booking still pending, an order saved but not paid) the
/// child is shown still. Under reduced motion it is always still.
class AzPaidDrop extends StatefulWidget {
  const AzPaidDrop({
    super.key,
    required this.child,
    this.play = true,
    this.height = 36,
  });

  final Widget child;
  final bool play;

  /// How far above its place the child starts, in logical pixels.
  final double height;

  @override
  State<AzPaidDrop> createState() => _AzPaidDropState();
}

class _AzPaidDropState extends State<AzPaidDrop>
    with SingleTickerProviderStateMixin {
  // -1 is "up above", 0 is landed; the spring may pass slightly beyond 0.
  late final AnimationController _drop = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.play || !AzMotion.of(context).travel) return;
    _drop.value = -1;
    _drop
        .animateWith(
          SpringSimulation(AzMotion.tokens(context).spring, -1, 0, 0),
        )
        // The spring stops within its tolerance; land exactly.
        .whenCompleteOrCancel(() {
          if (mounted) _drop.value = 0;
        });
  }

  @override
  void dispose() {
    _drop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _drop,
      child: widget.child,
      builder: (context, child) {
        final v = _drop.value;
        if (v == 0) return child!;
        // A touch of squash as it lands below its place, none in the air.
        final squash = v > 0 ? 1 - (v * 0.6).clamp(0.0, 0.08) : 1.0;
        return Opacity(
          opacity: (1 + v).clamp(0.0, 1.0),
          child: Transform(
            key: const ValueKey('az-paid-drop-moving'),
            alignment: Alignment.bottomCenter,
            transform: Matrix4.translationValues(0, v * widget.height, 0)
              ..scaleByDouble(1 / squash, squash, 1, 1),
            child: child,
          ),
        );
      },
    );
  }
}
