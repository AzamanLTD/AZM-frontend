import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'eat_visit_art.dart';

/// The diner can revisit a course without losing progress or unlocking
/// the next course. The parent owns validation and the furthest open step.
class EatVisitProgress extends ConsumerWidget {
  const EatVisitProgress({
    super.key,
    required this.labels,
    required this.current,
    required this.furthest,
    required this.onStep,
    this.gold = const Color(0xffffcf70),
  });

  final List<String> labels;
  final int current;
  final int furthest;
  final ValueChanged<int> onStep;

  final Color gold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (labels.isEmpty) return const SizedBox.shrink();
    assert(current >= 0 && current <= furthest && furthest < labels.length);
    const ink = Colors.white;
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
        icon: prior
            ? TweenAnimationBuilder<double>(
                tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
                duration: duration,
                curve: motion.full ? motion.tokens.overshoot : motion.curve,
                builder: (_, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: Icon(HugeIconsStroke.tick02, size: 29, color: gold),
              )
            : Opacity(
                opacity: unlocked ? 1 : .68,
                child: EatVisitArt(
                  label: labels[index],
                  active: false,
                  gold: gold,
                ),
              ),
      );
    }

    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 234),
        child: Column(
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
                              scale: Tween<double>(
                                begin: .85,
                                end: 1,
                              ).animate(a),
                              child: FadeTransition(opacity: a, child: child),
                            ),
                            child: EatVisitArt(
                              key: ValueKey((title, current)),
                              label: title,
                              active: true,
                              gold: gold,
                            ),
                          ),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.title.copyWith(
                              color: ink,
                              fontSize: 13,
                            ),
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
                builder: (_, fraction, _) => SizedBox(
                  width: labels.length * 12.0,
                  child: ClipPath(
                    clipper: _CourseDots(labels.length),
                    child: LinearProgressIndicator(
                      value: fraction,
                      color: gold,
                      backgroundColor: ink.withValues(alpha: .32),
                      minHeight: 5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The underlying progress value still covers the full range from zero to one.
/// Each course contributes one evenly spaced cutout to the progress track.
class _CourseDots extends CustomClipper<Path> {
  const _CourseDots(this.count);

  final int count;

  @override
  Path getClip(Size size) {
    final path = Path();
    final pitch = size.width / count;
    final radius = (pitch * .36).clamp(0.0, size.height / 2).toDouble();
    for (var i = 0; i < count; i++) {
      path.addOval(
        Rect.fromCircle(
          center: Offset((i + .5) * pitch, size.height / 2),
          radius: radius,
        ),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_CourseDots oldClipper) => oldClipper.count != count;
}
