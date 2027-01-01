import 'package:flutter/material.dart';

import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/shared_bill/dine_in_kitchen_art.dart';
import 'package:azaman/widgets/shared_bill/kitchen_state_pill.dart';

/// The solo tab only has the time a line was added. That can precede a
/// waiter accepting it, so it must never be presented as a cooking time.
String? addedAgeLabel(DineInTabItem item, DateTime now) {
  final stage = kitchenStageOf(item.kitchenState);
  if (stage != KitchenStage.waiting && stage != KitchenStage.cooking) {
    return null;
  }
  final age = now.difference(item.addedAt);
  if (age.isNegative) return null;
  if (age.inMinutes < 1) return 'Added just now';
  if (age.inHours < 1) return 'Added ${age.inMinutes} min ago';
  return 'Added ${age.inHours} h ago';
}

/// Dishes on the same table can be at different stages. Filled dots mean
/// there are lines at that step now. Empty dots make no completion claim.
class DineInKitchenTimeline extends StatelessWidget {
  const DineInKitchenTimeline({
    super.key,
    required this.states,
    required this.colors,
  });

  final List<KitchenState?> states;
  final AzamanColors colors;

  static const _steps = [
    KitchenStage.waiting,
    KitchenStage.cooking,
    KitchenStage.ready,
    KitchenStage.served,
  ];

  @override
  Widget build(BuildContext context) {
    if (!states.any((state) => state != null)) return const SizedBox.shrink();
    final counts = kitchenStageCounts(states);
    final scene = kitchenSceneFor(states);
    // SENT also belongs to this stage. It does not confirm preparation.
    String label(KitchenStage step) =>
        step == KitchenStage.cooking ? 'In kitchen' : kitchenStageLabel(step);
    final spoken = [
      for (final step in KitchenStage.values)
        if (counts.containsKey(step))
          '${counts[step]} ${step == KitchenStage.unknown ? "status unknown" : label(step)}',
    ].join(', ');
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Kitchen: $spoken',
      child: Container(
        key: const Key('kitchen-progress-card'),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            if (scene != null) KitchenArt(scene: scene),
            if (_steps.any(counts.containsKey)) ...[
              Row(
                children: [
                  for (final step in _steps)
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: step == _steps.first
                                ? const SizedBox()
                                : _dots(),
                          ),
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: counts.containsKey(step)
                                  ? colors.accent
                                  : null,
                              border: Border.all(
                                width: 2,
                                color: counts.containsKey(step)
                                    ? colors.accent
                                    : colors.textTertiary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: step == _steps.last
                                ? const SizedBox()
                                : _dots(),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final step in _steps)
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Text(
                            counts.containsKey(step)
                                ? '${counts[step]} ${label(step)}'
                                : label(step),
                            key: counts.containsKey(step)
                                ? Key('kitchen-count-${step.name}')
                                : null,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: counts.containsKey(step)
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: counts.containsKey(step)
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            for (final step in [KitchenStage.unavailable, KitchenStage.unknown])
              if (counts.containsKey(step))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${counts[step]} ${label(step)}',
                    key: Key('kitchen-count-${step.name}'),
                    style: TextStyle(
                      fontSize: 12,
                      color: step == KitchenStage.unavailable
                          ? colors.danger
                          : colors.textSecondary,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _dots() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceAround,
    children: [
      for (var i = 0; i < 4; i++)
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.textTertiary,
            shape: BoxShape.circle,
          ),
          child: const SizedBox.square(dimension: 2),
        ),
    ],
  );
}
