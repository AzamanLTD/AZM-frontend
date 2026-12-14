// lib/widgets/shared_bill/kitchen_state_pill.dart
// =============================================================================
// Where each dish on a table bill is in the kitchen.
//
// The server gives every tab line its own `kitchenState` (the least-progressed
// of that line's live tickets). It sends no time for it, so nothing here
// states a time. A line the server sent no state for reads "—", never a
// guessed stage. Static: nothing here animates, so Full, Lite and Still look
// the same and reduced motion has nothing to switch off.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/providers/theme_provider.dart';

/// Where a dish is in the kitchen, as a small tinted pill on its bill line.
/// A null [state] (the server did not say) reads "—".
class KitchenStatePill extends StatelessWidget {
  final KitchenState? state;
  final AzamanColors colors;

  const KitchenStatePill({
    super.key,
    required this.state,
    required this.colors,
  });

  Color _tone() => switch (state?.tone) {
    null => colors.textTertiary,
    KitchenTone.quiet => colors.textTertiary,
    KitchenTone.waiting => colors.warning,
    KitchenTone.active => colors.accent,
    KitchenTone.ready => colors.success,
    KitchenTone.done => colors.textSecondary,
    KitchenTone.problem => colors.danger,
  };

  @override
  Widget build(BuildContext context) {
    final tone = _tone();
    final label = state?.customerLabel ?? '—';
    return Semantics(
      label: state == null ? 'Kitchen status unknown' : 'Kitchen: $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: tone,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// The stages a guest cares about, in the order food moves through them.
enum KitchenStage { waiting, cooking, ready, served, unavailable, unknown }

KitchenStage kitchenStageOf(KitchenState? state) => switch (state) {
  null => KitchenStage.unknown,
  KitchenState.notSent ||
  KitchenState.awaitingConfirmation ||
  KitchenState.held => KitchenStage.waiting,
  KitchenState.sent || KitchenState.preparing => KitchenStage.cooking,
  KitchenState.ready => KitchenStage.ready,
  KitchenState.served => KitchenStage.served,
  KitchenState.unavailable => KitchenStage.unavailable,
};

String kitchenStageLabel(KitchenStage stage) => switch (stage) {
  KitchenStage.waiting => 'Waiting',
  KitchenStage.cooking => 'Cooking',
  KitchenStage.ready => 'Ready',
  KitchenStage.served => 'Served',
  KitchenStage.unavailable => 'Not available',
  KitchenStage.unknown => '—',
};

/// How many dish lines sit at each stage. Quantity is not counted: a line of
/// three is one line moving through the kitchen together.
Map<KitchenStage, int> kitchenStageCounts(Iterable<KitchenState?> states) {
  final counts = <KitchenStage, int>{};
  for (final state in states) {
    final stage = kitchenStageOf(state);
    counts[stage] = (counts[stage] ?? 0) + 1;
  }
  return counts;
}

/// "Your order": one card above the lines saying how many dishes are waiting,
/// cooking, ready and served. Counts only what the server sent per line.
class KitchenProgressCard extends StatelessWidget {
  const KitchenProgressCard({
    super.key,
    required this.states,
    required this.colors,
  });

  final List<KitchenState?> states;
  final AzamanColors colors;

  Color _ink(KitchenStage s) => switch (s) {
    KitchenStage.waiting => colors.warning,
    KitchenStage.cooking => colors.accent,
    KitchenStage.ready => colors.success,
    KitchenStage.served => colors.textSecondary,
    KitchenStage.unavailable => colors.danger,
    KitchenStage.unknown => colors.textTertiary,
  };

  @override
  Widget build(BuildContext context) {
    final counts = kitchenStageCounts(states);
    final shown = [
      for (final s in KitchenStage.values)
        if ((counts[s] ?? 0) > 0) s,
    ];
    final total = states.length;
    final spoken = [
      for (final s in shown) '${counts[s]} ${kitchenStageLabel(s)}',
    ].join(', ');
    return Semantics(
      container: true,
      label: 'Kitchen: $spoken',
      excludeSemantics: true,
      child: Container(
        key: const Key('kitchen-progress-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  HugeIconsStroke.restaurant01,
                  size: 16,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'At the kitchen',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    for (final s in shown)
                      Expanded(
                        flex: counts[s]!,
                        child: ColoredBox(
                          color: _ink(s).withValues(alpha: 0.85),
                        ),
                      ),
                    if (total == 0)
                      Expanded(child: ColoredBox(color: colors.softSurface)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final s in shown)
                  Row(
                    key: Key('kitchen-count-${s.name}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _ink(s),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${counts[s]} ${kitchenStageLabel(s)}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
