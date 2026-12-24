/// The one place a story row opens into (Chat inbox and Marketplace).
///
/// The collapsed stories sit in the title's place. When they expand, the
/// row opens into the row directly beneath them and pushes everything under
/// it down, 1:1 with the host's progress; it never travels past the search
/// field or any other control. While it is between closed and open the real
/// row hides and [StoryMorphOverlay] flies the same avatars between the
/// stack and this slot. At rest the real row is shown and interactive.
///
/// Hosts differ only in where the progress comes from (chat: the inbox
/// scroll position; marketplace: the page scroll plus the explicit
/// expansion), the row's extent and the row itself, so they share this slot,
/// [StoryMorphOverlay] and [StoryMorphLayout] instead of each carrying its
/// own expand mechanism.
///
/// Full, Lite and Still: Full and Lite fly the avatars (Lite without the
/// left-to-right unfurl); Still, which is also what reduced motion resolves
/// to, flies nothing and simply shows the real row at the height the
/// progress gives it, with no flight to follow.
library;

import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/stories/story_morph_overlay.dart';

class StoryRailSlot extends ConsumerWidget {
  const StoryRailSlot({
    super.key,
    required this.progress,
    required this.extent,
    required this.child,
    this.listenable,
    this.dragScroll,
    this.heightKey,
  });

  /// 0 closed .. 1 open, read on every build of the slot.
  final double Function() progress;

  /// Rebuilds the slot whenever [progress] may have changed. Null when the
  /// host rebuilds the slot itself.
  final Listenable? listenable;

  /// The open row's height.
  final double extent;

  /// The real row. Always laid out at [extent]; the slot clips it.
  final Widget child;

  /// When set, a vertical drag on the row drives this controller (the chat
  /// list's scroll), so pulling the row up closes it just as dragging the
  /// list does, snap and all.
  final ScrollController? dragScroll;

  /// Keys the box whose height is the row's current extent (tests read it).
  final Key? heightKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flies = azTierOf(context, ref) != AzTier.still;
    final slot = AnimatedBuilder(
      animation: listenable ?? const AlwaysStoppedAnimation<double>(0),
      builder: (context, _) {
        final p = progress().clamp(0.0, 1.0);
        final flying = flies && StoryMorphOverlay.inFlight(p);
        final shown = p > 0.001;
        return SizedBox(
          key: heightKey,
          height: extent * p,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: extent,
              maxHeight: extent,
              child: ExcludeSemantics(
                excluding: !shown,
                child: IgnorePointer(
                  ignoring: flying || !shown,
                  // The real row shows only at rest (or in Still); between
                  // the detents the overlay flies the same avatars, so
                  // nothing is ever drawn twice.
                  child: Opacity(
                    opacity: flying ? 0 : 1,
                    child: RepaintBoundary(child: child),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    final drive = dragScroll;
    return drive == null ? slot : _RailDragProxy(scroll: drive, child: slot);
  }
}

/// Hands vertical drags on the slot to a scroll position, so the row moves
/// the list with the same physics as dragging the list itself.
class _RailDragProxy extends StatefulWidget {
  const _RailDragProxy({required this.scroll, required this.child});

  final ScrollController scroll;
  final Widget child;

  @override
  State<_RailDragProxy> createState() => _RailDragProxyState();
}

class _RailDragProxyState extends State<_RailDragProxy> {
  Drag? _drag;

  @override
  void dispose() {
    _drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (d) {
        if (!widget.scroll.hasClients) return;
        _drag = widget.scroll.position.drag(d, () => _drag = null);
      },
      onVerticalDragUpdate: (d) => _drag?.update(d),
      onVerticalDragEnd: (d) {
        _drag?.end(d);
        _drag = null;
      },
      onVerticalDragCancel: () {
        _drag?.cancel();
        _drag = null;
      },
      child: widget.child,
    );
  }
}
