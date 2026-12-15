/// The scroll range of the inbox's story rail (Overhaul 04 §3.4, UX pass C:
/// the hub rests at the OPEN detent, so the rail is fully revealed on entry;
/// scrolling into the list collapses it).
///
/// The rail's row itself no longer lives in the scroll view: it opens into
/// the row directly under the collapsed stories in the header
/// ([StoryRailSlot]), so it pushes the search field and the rest of the
/// header down instead of appearing below them. This sliver only keeps the
/// rail's extent in the scroll range (the negative offsets before the
/// `center`), which is what the snap physics and the progress are measured
/// against; the screen shifts the viewport up by the revealed extent so the
/// rows sit directly under the header at every position.
library;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/stories/story_rail_strip.dart';

class InboxStoryRailSliver extends StatelessWidget {
  const InboxStoryRailSliver({super.key});

  /// 0 = hidden, 1 = fully open. Pure; exposed for tests.
  static double revealExtent({
    required double minScrollExtent,
    required double pixels,
  }) {
    if (minScrollExtent >= 0) return 1;
    return (pixels / minScrollExtent).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(
      key: ValueKey('inbox_story_rail'),
      child: SizedBox(height: StoryRailMetrics.height),
    );
  }
}

/// Seats the inbox's scroll view under a header that grows with the rail.
///
/// The header's story slot already makes room for the revealed rail, so the
/// scroll view must not make room for it a second time: this lifts the
/// viewport by the revealed extent (and lengthens it by the same amount, so
/// its size never changes while it scrolls). The rows therefore sit directly
/// under the header at every position of the rail, exactly where the rail
/// pushed them before it moved up into the header.
class InboxRailViewport extends StatelessWidget {
  const InboxRailViewport({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  /// The rail's revealed height at the controller's position.
  static double revealedExtent(ScrollController c) {
    if (!c.hasClients) return StoryRailMetrics.height;
    final pos = c.position;
    if (!pos.hasContentDimensions || !pos.hasPixels) {
      return StoryRailMetrics.height;
    }
    return StoryRailMetrics.height *
        InboxStoryRailSliver.revealExtent(
          minScrollExtent: pos.minScrollExtent,
          pixels: pos.pixels,
        );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final lift = revealedExtent(controller);
        return LayoutBuilder(
          builder: (context, box) {
            final length = box.maxHeight + lift;
            return ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: length,
                maxHeight: length,
                child: Transform.translate(
                  offset: Offset(0, -lift),
                  child: child,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
