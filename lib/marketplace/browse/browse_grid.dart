// Two columns of pictures, each as tall as its picture. The next tile goes
// under the shorter column, so the server's order reads from the top down.
//
// Every height is known before anything is drawn, so only the tiles on the
// screen are built and nothing moves when a picture arrives.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';

class BrowseGridDelegate extends SliverGridDelegate {
  const BrowseGridDelegate({
    required this.ratios,
    required this.captionHeight,
    this.gap = 10,
    this.columnWidth = 230,
  });

  /// Width over height of every picture, in order.
  final List<double> ratios;
  final double captionHeight;
  final double gap;

  /// Wider screens get another column once each would be wider than this.
  final double columnWidth;

  /// A very tall or very wide picture is cut to a shape that sits well beside
  /// the others.
  static double shown(double ratio) => ratio.clamp(.62, 1.35);

  @override
  BrowseGridLayout getLayout(SliverConstraints constraints) {
    final across = constraints.crossAxisExtent;
    final columns = math.max(2, (across / columnWidth).floor());
    final width = (across - gap * (columns - 1)) / columns;
    final bottoms = List<double>.filled(columns, 0);
    final tiles = <SliverGridGeometry>[];
    for (final ratio in ratios) {
      var column = 0;
      for (var c = 1; c < columns; c++) {
        if (bottoms[c] < bottoms[column] - .5) column = c;
      }
      final height = width / shown(ratio) + captionHeight;
      tiles.add(
        SliverGridGeometry(
          scrollOffset: bottoms[column],
          crossAxisOffset: column * (width + gap),
          mainAxisExtent: height,
          crossAxisExtent: width,
        ),
      );
      bottoms[column] += height;
    }
    return BrowseGridLayout(tiles);
  }

  @override
  bool shouldRelayout(BrowseGridDelegate old) =>
      !identical(old.ratios, ratios) ||
      old.captionHeight != captionHeight ||
      old.gap != gap ||
      old.columnWidth != columnWidth;
}

class BrowseGridLayout extends SliverGridLayout {
  BrowseGridLayout(this.tiles) {
    var end = 0.0;
    for (final t in tiles) {
      end = math.max(end, t.trailingScrollOffset);
      _ends.add(end);
    }
  }

  final List<SliverGridGeometry> tiles;

  /// The furthest bottom of this tile and all before it: it never goes back
  /// up, so it can be searched.
  final List<double> _ends = [];

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      _first((i) => _ends[i] > scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      math.max(0, _first((i) => tiles[i].scrollOffset >= scrollOffset) - 1);

  int _first(bool Function(int) test) {
    var low = 0;
    var high = tiles.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      test(mid) ? high = mid : low = mid + 1;
    }
    return low;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => index < tiles.length
      ? tiles[index]
      : SliverGridGeometry(
          scrollOffset: _ends.isEmpty ? 0 : _ends.last,
          crossAxisOffset: 0,
          mainAxisExtent: 0,
          crossAxisExtent: 0,
        );

  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 || _ends.isEmpty
      ? 0
      : _ends[math.min(childCount, _ends.length) - 1];
}
