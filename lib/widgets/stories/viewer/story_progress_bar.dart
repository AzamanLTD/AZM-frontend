// =============================================================================
// AZAMAN — STORY VIEWER: PROGRESS BAR
//
// One segment per story in the active creator's group. Reads the playback
// controller's AnimationController via AnimatedBuilder so the segments tick
// without rebuilding the page (Overhaul 05 §4.1). The segment of a story that
// sells several things is cut into one piece for each.
// =============================================================================

import 'package:flutter/material.dart';

class StoryProgressBar extends StatelessWidget {
  const StoryProgressBar({
    super.key,
    required this.count,
    required this.index,
    required this.progress,
    required this.boosted,
    this.parts = _one,
    this.part = 0,
  });

  static int _one(int index) => 1;

  final int count;
  final int index;
  final Animation<double> progress;
  final bool boosted;

  /// How many pieces the story at an index has.
  final int Function(int index) parts;

  /// The piece of the current story that is running.
  final int part;

  double _filled(int i, int p) {
    if (i != index) return i < index ? 1 : 0;
    return p == part ? progress.value : (p < part ? 1 : 0);
  }

  Widget _piece(int i, int p) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: LinearProgressIndicator(
      minHeight: 3,
      value: _filled(i, p),
      backgroundColor: Colors.white.withValues(alpha: 0.2),
      valueColor: AlwaysStoppedAnimation(
        boosted ? Colors.amberAccent : Colors.white,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: progress,
        builder: (_, __) => Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              Expanded(
                child: Row(
                  children: [
                    for (var p = 0; p < parts(i); p++) ...[
                      if (p > 0) const SizedBox(width: 1.5),
                      Expanded(child: _piece(i, p)),
                    ],
                  ],
                ),
              ),
              if (i < count - 1) const SizedBox(width: 3),
            ],
          ],
        ),
      ),
    ),
  );
}
