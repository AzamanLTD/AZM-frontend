// =============================================================================
// AZAMAN — ONE CHOICE AMONG SEVERAL
//
// Tabs, pills and rows that show the picked one by colour alone tell a person
// who cannot see the colour nothing. Wrap the tappable in this and the phone
// says "Packing 3, selected, button".
// =============================================================================

import 'package:flutter/widgets.dart';

class AzChoice extends StatelessWidget {
  const AzChoice({
    super.key,
    required this.selected,
    required this.child,
    this.value,
  });

  final bool selected;

  /// Anything else the picture says by colour: "Held", "Taken".
  final String? value;

  /// The tappable itself. Its words and its tap are kept.
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    value: value,
    child: child,
  );
}
