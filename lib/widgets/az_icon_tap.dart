// =============================================================================
// AZAMAN — A PICTURE SOMEBODY CAN TAP
//
// An icon without words needs three things that a bare GestureDetector does
// not give it: a name that is spoken aloud, its state (on, selected) and a
// target a thumb can hit. Use an [IconButton] with a tooltip where Material's
// own shape fits; use this where the picture draws its own shape.
// =============================================================================

import 'package:flutter/widgets.dart';

class AzIconTap extends StatelessWidget {
  const AzIconTap({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.selected,
    this.minSize = 44,
    this.alignment = Alignment.center,
  });

  /// What it does, in a few words: "Close", "Save Corner Kitchen".
  final String label;

  /// Null makes it a disabled button.
  final VoidCallback? onTap;

  /// Spoken as selected or not selected. Null when it has no such state.
  final bool? selected;

  /// The smallest side of the tap target. Apple asks for 44. Pass null only
  /// where the parent already gives the child that much room.
  final double? minSize;

  /// Where a small picture sits in its target, so an icon at the edge of a
  /// card stays on that edge.
  final AlignmentGeometry alignment;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final min = minSize;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: min == null
            ? child
            : ConstrainedBox(
                constraints: BoxConstraints(minWidth: min, minHeight: min),
                child: Align(
                  alignment: alignment,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: child,
                ),
              ),
      ),
    );
  }
}
