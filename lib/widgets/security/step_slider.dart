// One page, several steps. A later step comes in from the right and an earlier
// one from the left, so the person stays in the same place and can see which
// way they went.
//
//   Full   slides
//   Lite   fades, and faster
//   Still  swaps in place (also for anyone who asked for less motion)

import 'package:flutter/material.dart';

import 'package:azaman/visual/az_tier.dart';

class StepSlider extends StatefulWidget {
  const StepSlider({super.key, required this.step, required this.child});

  /// Where this step comes in the order. Higher is later.
  final int step;
  final Widget child;

  @override
  State<StepSlider> createState() => _StepSliderState();
}

class _StepSliderState extends State<StepSlider> {
  bool _onward = true;

  @override
  void didUpdateWidget(StepSlider old) {
    super.didUpdateWidget(old);
    if (old.step != widget.step) _onward = widget.step > old.step;
  }

  @override
  Widget build(BuildContext context) => AzTierBuilder(
    builder: (context, tier) {
      final current = KeyedSubtree(
        key: ValueKey(widget.step),
        child: widget.child,
      );
      if (tier == AzTier.still) return current;
      final slides = tier == AzTier.full;
      final time = Duration(milliseconds: slides ? 280 : 150);
      return AnimatedSize(
        duration: time,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: time,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (now, before) => Stack(
            alignment: Alignment.topCenter,
            children: [
              // The step that is leaving does not hold the height, and cannot
              // be touched or read out.
              for (final leaving in before)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ExcludeSemantics(child: IgnorePointer(child: leaving)),
                ),
              ?now,
            ],
          ),
          transitionBuilder: (child, animation) {
            final fade = FadeTransition(opacity: animation, child: child);
            if (!slides) return fade;
            final entering = child.key == ValueKey(widget.step);
            final from = entering == _onward ? 0.35 : -0.35;
            return SlideTransition(
              position: Tween(
                begin: Offset(from, 0),
                end: Offset.zero,
              ).animate(animation),
              child: fade,
            );
          },
          child: current,
        ),
      );
    },
  );
}
