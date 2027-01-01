import 'dart:math' as math;

import 'package:flutter/material.dart';

/// These anchors belong to one drawer, including when several shells exist
/// during route restoration. Only the two endpoints listen for hand-offs.
class DrawerPortraitAnchors {
  final home = GlobalKey();
  final drawer = GlobalKey();
  final page = GlobalKey();
  final stack = GlobalKey();

  Widget? get portrait => (home.currentWidget as Opacity?)?.child;
}

class DrawerPortraitScope extends InheritedWidget {
  const DrawerPortraitScope({
    super.key,
    required this.anchors,
    required this.hideHome,
    required this.hideDrawer,
    required super.child,
  });

  final DrawerPortraitAnchors anchors;
  final bool hideHome;
  final bool hideDrawer;

  @override
  bool updateShouldNotify(DrawerPortraitScope oldWidget) =>
      anchors != oldWidget.anchors ||
      hideHome != oldWidget.hideHome ||
      hideDrawer != oldWidget.hideDrawer;
}

/// Keep the original size and hit target as ownership passes to the overlay.
class DrawerPortrait extends StatelessWidget {
  const DrawerPortrait({
    super.key,
    required this.child,
    this.destination = false,
  });
  final Widget child;
  final bool destination;

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<DrawerPortraitScope>();
    if (scope == null) return child;
    return Opacity(
      key: destination ? scope.anchors.drawer : scope.anchors.home,
      opacity: (destination ? scope.hideDrawer : scope.hideHome) ? 0 : 1,
      child: child,
    );
  }
}

/// Read both endpoints after layout. Measure Home before the page transform,
/// and remove the drawer parallax to get its resting position. Reversing an
/// edge drag follows exactly the same path with no extra animation clock.
class DrawerPortraitPath extends FlowDelegate {
  DrawerPortraitPath(this.anchors, this.progress, this.parallax, this.full);
  final DrawerPortraitAnchors anchors;
  final double progress;
  final double parallax;
  final bool full;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    RenderBox? box(GlobalKey key) {
      final render = key.currentContext?.findRenderObject();
      return render is RenderBox && render.attached && render.hasSize
          ? render
          : null;
    }

    final home = box(anchors.home);
    final drawer = box(anchors.drawer);
    final page = box(anchors.page);
    final stack = box(anchors.stack);
    final child = context.getChildSize(0);
    if (home == null ||
        drawer == null ||
        page == null ||
        stack == null ||
        child == null ||
        child.width == 0) {
      return;
    }
    final from = home.localToGlobal(
      home.size.center(Offset.zero),
      ancestor: page,
    );
    final to =
        drawer.localToGlobal(drawer.size.center(Offset.zero), ancestor: stack) -
        Offset(parallax, 0);
    if (!from.isFinite || !to.isFinite) return;
    final t = progress.clamp(0.0, 1.0);
    final arc = full ? math.sin(math.pi * t) * 18 : 0.0;
    final center = Offset.lerp(from, to, t)! + Offset(0, arc);
    final width = home.size.width + (drawer.size.width - home.size.width) * t;
    final scale = width / child.width;
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-child.width / 2, -child.height / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(DrawerPortraitPath oldDelegate) => true;
}
