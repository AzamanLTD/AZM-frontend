import 'package:flutter/material.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// One of a few answers on the lower tone. The chosen one is filled with the
/// page's strongest ink and carries a tick, so the choice never rests on a
/// tint alone.
class AzChoiceChip extends StatelessWidget {
  const AzChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.colors,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final fill = selected ? colors.textPrimary : colors.card;
    final ink = selected ? AzTwoTone.inkOn(fill) : colors.textPrimary;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
      selectedColor: fill,
      backgroundColor: fill,
      checkmarkColor: ink,
      side: BorderSide(color: selected ? fill : colors.divider),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: TextStyle(
        color: ink,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
