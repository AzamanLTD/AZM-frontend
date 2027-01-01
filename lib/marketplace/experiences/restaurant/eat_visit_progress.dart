import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The diner can revisit a course without losing progress or unlocking
/// the next course. The parent owns validation and the furthest open step.
class EatVisitProgress extends ConsumerWidget {
  const EatVisitProgress({
    super.key,
    required this.labels,
    required this.current,
    required this.furthest,
    required this.onStep,
  });

  final List<String> labels;
  final int current;
  final int furthest;
  final ValueChanged<int> onStep;

  static IconData _icon(String label) => switch (label.trim().toLowerCase()) {
    'table' || 'your table' || 'seating' => HugeIconsStroke.restaurantTable,
    'guests' || 'party' || 'your party' => HugeIconsStroke.userGroup,
    'starters' || 'starter' => HugeIconsStroke.servingFood,
    'review' || 'your order' || 'order' => HugeIconsStroke.invoice01,
    'delivery' || 'address' => HugeIconsStroke.location01,
    _ => eatSectionIcon(label),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (labels.isEmpty) return const SizedBox.shrink();
    assert(current >= 0 && current <= furthest && furthest < labels.length);
    final theme = ref.watch(themeProvider);
    final ink = homeLowerColors(theme).textPrimary;
    final fill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final motion = AzControlMotion.of(context, ref);
    final duration = AzMotion.duration(context, motion.selection);
    final title = labels[current];

    Widget neighbour(int index) {
      if (index < 0 || index >= labels.length) {
        return const SizedBox.square(dimension: 48);
      }
      final prior = index < current;
      final unlocked = index <= furthest;
      return IconButton(
        key: ValueKey('eat-visit-step-$index'),
        tooltip: prior ? 'Back to ${labels[index]}' : 'Next: ${labels[index]}',
        onPressed: unlocked ? () => onStep(index) : null,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          foregroundColor: ink,
          disabledForegroundColor: ink.withValues(alpha: .48),
        ),
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(_icon(labels[index]), size: 22),
            if (prior)
              PositionedDirectional(
                top: -6,
                end: -8,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(
                    begin: duration == Duration.zero ? 1 : 0,
                    end: 1,
                  ),
                  duration: duration,
                  curve: motion.full ? motion.tokens.overshoot : motion.curve,
                  builder: (_, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ink,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        HugeIconsStroke.tick02,
                        size: 12,
                        color: fill,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            neighbour(current - 1),
            Expanded(
              child: Semantics(
                selected: true,
                liveRegion: true,
                excludeSemantics: true,
                label: '$title, step ${current + 1} of ${labels.length}',
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedSwitcher(
                        duration: duration,
                        transitionBuilder: (child, a) => ScaleTransition(
                          scale: Tween<double>(begin: .85, end: 1).animate(a),
                          child: FadeTransition(opacity: a, child: child),
                        ),
                        child: DecoratedBox(
                          key: ValueKey((title, current)),
                          decoration: BoxDecoration(
                            color: ink.withValues(alpha: .09),
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Icon(_icon(title), size: 32, color: ink),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.title.copyWith(color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            neighbour(current + 1),
          ],
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            duration: duration,
            curve: motion.curve,
            tween: Tween(end: (current + 1) / labels.length),
            builder: (_, fraction, _) => LinearProgressIndicator(
              value: fraction,
              color: ink,
              backgroundColor: ink.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(4),
              minHeight: 4,
            ),
          ),
        ),
      ],
    );
  }
}
