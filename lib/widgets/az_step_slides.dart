// =============================================================================
// ONE PAGE, SEVERAL STEPS
//
// A short task asks one thing at a time without opening a new page each time:
// the next step slides in from the right, and a step back slides the other
// way. What was entered belongs to the page, so going back never loses it.
//
//   Full   slides
//   Lite   cross-fades
//   Still  changes at once
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_tier.dart';

class AzStepSlides extends ConsumerStatefulWidget {
  const AzStepSlides({super.key, required this.step, required this.child});

  /// Which step [child] is. A higher number slides in as a step on.
  final int step;
  final Widget child;

  @override
  ConsumerState<AzStepSlides> createState() => _AzStepSlidesState();
}

class _AzStepSlidesState extends ConsumerState<AzStepSlides> {
  bool _on = true;

  @override
  void didUpdateWidget(AzStepSlides old) {
    super.didUpdateWidget(old);
    if (old.step != widget.step) _on = widget.step > old.step;
  }

  @override
  Widget build(BuildContext context) {
    final tier = azTierOf(context, ref);
    final step = KeyedSubtree(key: ValueKey(widget.step), child: widget.child);
    if (tier == AzTier.still) return step;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, leaving) => Stack(
        alignment: Alignment.topCenter,
        children: [
          // A step on its way out can no longer be pressed or read out.
          for (final child in leaving)
            ExcludeSemantics(child: IgnorePointer(child: child)),
          ?current,
        ],
      ),
      transitionBuilder: (child, move) {
        if (tier != AzTier.full) {
          return FadeTransition(opacity: move, child: child);
        }
        final arrives = child.key == ValueKey(widget.step);
        // A little further than its own width, so that it clears the page's
        // side padding too.
        final from = (arrives ? 1.12 : -1.12) * (_on ? 1 : -1);
        return SlideTransition(
          position: Tween(
            begin: Offset(from, 0),
            end: Offset.zero,
          ).animate(move),
          child: child,
        );
      },
      child: step,
    );
  }
}

/// How far along: one bar for each step, filled up to the present one.
class AzStepBars extends StatelessWidget {
  const AzStepBars({
    super.key,
    required this.step,
    required this.steps,
    required this.ink,
  });

  /// Counted from 0.
  final int step;
  final int steps;
  final Color ink;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step ${step + 1} of $steps',
    child: Row(
      children: [
        for (var i = 0; i < steps; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              height: 5,
              decoration: ShapeDecoration(
                color: ink.withValues(alpha: i <= step ? 1 : 0.16),
                shape: const StadiumBorder(),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
