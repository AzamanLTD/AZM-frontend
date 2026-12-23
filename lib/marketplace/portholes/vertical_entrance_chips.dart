// =============================================================================
// THE VERTICAL ENTRANCE CHIPS
//
// The ordering filters under the search field on an entrance. Each chip is a
// real ordering the marketplace list already supports (newest, top rated, most
// completed orders); only the wording belongs to the vertical. Each chip is a
// 48 dp target, announces its selected state, and fills in the vertical's
// colour when chosen.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/theme/az_motion.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';

/// The labels for the three real orderings, in the order newest, top rated,
/// most completed.
List<String> entranceChipLabels(PortholeVertical v) => switch (v) {
  PortholeVertical.eat => const ['Newest', 'Top rated', 'Most ordered'],
  PortholeVertical.shop => const ['New stores', 'Top rated', 'Most sold'],
  PortholeVertical.stay => const ['New hotels', 'Top rated', 'Most booked'],
  PortholeVertical.ride => const ['New operators', 'Top rated', 'Most trips'],
  PortholeVertical.fuel => const [],
};

class VerticalEntranceChips extends StatelessWidget {
  const VerticalEntranceChips({
    super.key,
    required this.vertical,
    required this.selected,
    required this.onSelected,
    required this.ink,
    required this.isDark,
  });

  final PortholeVertical vertical;
  final int selected;
  final ValueChanged<int> onSelected;
  final Color ink;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final labels = entranceChipLabels(vertical);
    if (labels.isEmpty) return const SizedBox.shrink();
    final fillOn = vertical.color;
    final inkOn = fillOn.computeLuminance() > .4
        ? const Color(0xFF14171F)
        : Colors.white;
    return SizedBox(
      key: ValueKey('entrance-chips-${vertical.name}'),
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final on = i == selected;
          return Semantics(
            button: true,
            selected: on,
            label: labels[i],
            excludeSemantics: true,
            onTap: () => onSelected(i),
            child: GestureDetector(
              key: ValueKey('entrance-chip-${vertical.name}-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(i),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Center(
                  child: AnimatedContainer(
                    duration: AzMotion.duration(
                      context,
                      const Duration(milliseconds: 160),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: on
                          ? fillOn
                          : fillOn.withValues(alpha: isDark ? .20 : .12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      labels[i],
                      style: TextStyle(
                        color: on ? inkOn : ink,
                        fontSize: 14,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
