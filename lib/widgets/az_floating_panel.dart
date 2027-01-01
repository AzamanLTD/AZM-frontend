import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keep all four corners and the same safe bottom gap as content grows.
/// The parent owns the height, including any keyboard or device insets.
class AzFloatingPanel extends StatelessWidget {
  const AzFloatingPanel({
    super.key,
    required this.color,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Color color;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final bottom = math.max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewInsetsOf(context).bottom,
    );
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(64),
    );
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
      decoration: ShapeDecoration(
        color: color,
        shape: shape,
        shadows: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
