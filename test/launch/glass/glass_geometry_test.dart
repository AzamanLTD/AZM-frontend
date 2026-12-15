// The cracks and shards are seeded data: the same seed breaks the same way,
// stage 2 keeps stage 1, and the shards tile the screen.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/glass/glass_geometry.dart';

void main() {
  const origin = Offset(120, 300);

  test('cracks radiate from the touch point', () {
    final cracks = buildCracks(origin: origin, stage: 1);
    expect(cracks, hasLength(5));
    for (final c in cracks) {
      expect(c.points.first, origin);
      expect(c.stage, 1);
    }
  });

  test('stage 2 keeps the stage 1 cracks and adds longer branching ones', () {
    final one = buildCracks(origin: origin, stage: 1);
    final two = buildCracks(origin: origin, stage: 2);
    final keptStage1 = two.where((c) => c.stage == 1).toList();
    expect(keptStage1, hasLength(one.length));
    for (var i = 0; i < one.length; i++) {
      expect(keptStage1[i].points, one[i].points);
    }
    final added = two.where((c) => c.stage == 2).toList();
    expect(added.length, greaterThanOrEqualTo(4));
  });

  test('the same seed gives the same glass, another seed another glass', () {
    final a = buildCracks(origin: origin, stage: 2, seed: 3);
    final b = buildCracks(origin: origin, stage: 2, seed: 3);
    final c = buildCracks(origin: origin, stage: 2, seed: 4);
    expect(a.map((e) => e.points).toList(), b.map((e) => e.points).toList());
    expect(a.first.points, isNot(c.first.points));
  });

  test('shards tile the whole screen and stay within the Full budget', () {
    const size = Size(390, 780);
    final full = buildShards(size: size, origin: origin, columns: 6);
    final lite = buildShards(
      size: size,
      origin: origin,
      columns: 4,
      spin: false,
    );
    expect(full.length, lessThanOrEqualTo(150));
    expect(lite.length, lessThanOrEqualTo(70));
    expect(lite.length, lessThan(full.length));

    double area(GlassShard s) =>
        ((s.b.dx - s.a.dx) * (s.c.dy - s.a.dy) -
                (s.c.dx - s.a.dx) * (s.b.dy - s.a.dy))
            .abs() /
        2;
    final total = full.fold<double>(0, (sum, s) => sum + area(s));
    expect(total, closeTo(size.width * size.height, 1));
    expect(lite.every((s) => s.spin == 0), isTrue);
    expect(full.any((s) => s.spin != 0), isTrue);
  });

  test('pieces nearest the touch point fall first', () {
    const size = Size(390, 780);
    final shards = buildShards(size: size, origin: origin, columns: 6);
    shards.sort(
      (a, b) => (a.centroid - origin).distance.compareTo(
        (b.centroid - origin).distance,
      ),
    );
    expect(shards.first.delay, lessThan(shards.last.delay));
    expect(shards.every((s) => s.delay >= 0 && s.delay <= 0.45), isTrue);
  });
}
