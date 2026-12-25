import 'package:flutter/material.dart';

/// The house shape for a picture of somebody or something: a person, a shop, a
/// group, a way to pay. [side] is the length of one side; the curve grows with
/// it, so a small one and a large one look like the same shape.
///
/// Small round dots that say a state (online, unread) stay round.
ContinuousRectangleBorder azSquircle(
  double side, {
  BorderSide border = BorderSide.none,
}) => ContinuousRectangleBorder(
  borderRadius: BorderRadius.circular(side * 0.5),
  side: border,
);

/// A box in the house shape, with its child centred and cut to it. Use it
/// where a `CircleAvatar` would go.
class AzSquircle extends StatelessWidget {
  const AzSquircle({
    super.key,
    required this.side,
    this.color,
    this.gradient,
    this.border = BorderSide.none,
    this.shadows,
    this.child,
  });

  final double side;
  final Color? color;
  final Gradient? gradient;
  final BorderSide border;
  final List<BoxShadow>? shadows;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final shape = azSquircle(side, border: border);
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        shape: shape,
        color: gradient == null ? color : null,
        gradient: gradient,
        shadows: shadows,
      ),
      child: child,
    );
  }
}
