// Two columns of pictures, each as tall as its picture. The next tile goes
// under the shorter column, so the server's order reads from the top down.
//
// Now and then the columns nearly meet. There a banner fits right across: the
// place is picked where they are closest to level, the last picture of a
// shorter column grows by what is missing, and both end on one line.
//
// Every height is known before anything is drawn, so only the tiles on the
// screen are built and nothing moves when a picture arrives.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';

class BrowseGridDelegate extends SliverGridDelegate {
  BrowseGridDelegate({
    required this.ratios,
    required this.captionHeight,
    this.gap = 10,
    this.columnWidth = 230,
    this.banners = 0,
    this.bannerHeight = 0,
    this.ended = true,
  });

  /// Width over height of every picture, in order.
  final List<double> ratios;
  final double captionHeight;
  final double gap;

  /// Wider screens get another column once each would be wider than this.
  final double columnWidth;

  /// How many banners there are to place, and the room each one takes.
  final int banners;
  final double bannerHeight;

  /// No more things are coming. Until then a banner waits for all the things
  /// it could follow, so it never lands above something already seen.
  final bool ended;

  /// Things before the first banner, and between one banner and the next. The
  /// flattest place within [_choice] more is taken.
  static const _first = 6;
  static const _between = 10;
  static const _choice = 4;

  /// A very tall or very wide picture is cut to a shape that sits well beside
  /// the others.
  static double shown(double ratio) => ratio.clamp(.62, 1.35);

  BrowseGridLayout? _made;
  double? _madeFor;

  @override
  BrowseGridLayout getLayout(SliverConstraints constraints) =>
      layoutFor(constraints.crossAxisExtent);

  BrowseGridLayout layoutFor(double across) {
    if (_madeFor != across) {
      _madeFor = across;
      _made = _make(across);
    }
    return _made!;
  }

  BrowseGridLayout _make(double across) {
    final columns = math.max(2, (across / columnWidth).floor());
    final width = (across - gap * (columns - 1)) / columns;
    var bottoms = List<double>.filled(columns, 0);
    final tiles = <SliverGridGeometry>[];
    final slots = <int>[];

    /// Puts [i] under the shortest column.
    SliverGridGeometry under(List<double> bottoms, int i) {
      var column = 0;
      for (var c = 1; c < columns; c++) {
        if (bottoms[c] < bottoms[column] - .5) column = c;
      }
      final height = width / shown(ratios[i]) + captionHeight;
      final tile = SliverGridGeometry(
        scrollOffset: bottoms[column],
        crossAxisOffset: column * (width + gap),
        mainAxisExtent: height,
        crossAxisExtent: width,
      );
      bottoms[column] += height;
      return tile;
    }

    /// How many of the things from [start] on go before the next banner, or
    /// null when it cannot be said yet.
    int? before(int start, int least) {
      final left = ratios.length - start;
      if (left < least || (!ended && left < least + _choice)) return null;
      final trial = [...bottoms];
      var best = least;
      var flattest = double.infinity;
      for (var n = 1; n <= math.min(left, least + _choice); n++) {
        under(trial, start + n - 1);
        final uneven = trial.reduce(math.max) - trial.reduce(math.min);
        if (n >= least && uneven < flattest - .5) {
          best = n;
          flattest = uneven;
        }
      }
      return best;
    }

    var i = 0;
    for (var banner = 0; banner < banners; banner++) {
      final count = before(i, banner == 0 ? _first : _between);
      if (count == null) break;
      final from = tiles.length;
      for (var n = 0; n < count; n++, i++) {
        tiles.add(under(bottoms, i));
        slots.add(i);
      }
      final level = bottoms.reduce(math.max);
      for (var c = 0; c < columns; c++) {
        final last = tiles.lastIndexWhere(
          (t) => t.crossAxisOffset == c * (width + gap),
        );
        if (last < from) continue;
        final t = tiles[last];
        tiles[last] = SliverGridGeometry(
          scrollOffset: t.scrollOffset,
          crossAxisOffset: t.crossAxisOffset,
          mainAxisExtent: level - t.scrollOffset,
          crossAxisExtent: t.crossAxisExtent,
        );
      }
      tiles.add(
        SliverGridGeometry(
          scrollOffset: level,
          crossAxisOffset: 0,
          mainAxisExtent: bannerHeight,
          crossAxisExtent: across,
        ),
      );
      slots.add(-1 - banner);
      bottoms = List<double>.filled(columns, level + bannerHeight);
    }
    for (; i < ratios.length; i++) {
      tiles.add(under(bottoms, i));
      slots.add(i);
    }
    return BrowseGridLayout(tiles, slots);
  }

  @override
  bool shouldRelayout(BrowseGridDelegate old) =>
      !identical(old.ratios, ratios) ||
      old.captionHeight != captionHeight ||
      old.gap != gap ||
      old.columnWidth != columnWidth ||
      old.banners != banners ||
      old.bannerHeight != bannerHeight ||
      old.ended != ended;
}

class BrowseGridLayout extends SliverGridLayout {
  BrowseGridLayout(this.tiles, this.slots) {
    var end = 0.0;
    for (final t in tiles) {
      end = math.max(end, t.trailingScrollOffset);
      _ends.add(end);
    }
  }

  final List<SliverGridGeometry> tiles;

  /// What each place holds: the number of a thing, or -1 for the first
  /// banner, -2 for the second and so on.
  final List<int> slots;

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
