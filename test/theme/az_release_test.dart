import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/theme/az_release.dart';

void main() {
  /// Every frame of a release, 16 ms apart, until it rests.
  Future<List<double>> frames(
    WidgetTester tester,
    AnimationController at,
    void Function() go,
  ) async {
    final seen = <double>[at.value];
    go();
    await tester.pump();
    for (var i = 0; i < 200 && at.isAnimating; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(at.value);
    }
    expect(at.isAnimating, isFalse);
    return seen;
  }

  testWidgets('goes on at the speed of the finger, and ends exactly there', (
    tester,
  ) async {
    final at = AnimationController.unbounded(vsync: tester)..value = 40;
    addTearDown(at.dispose);
    final seen = await frames(tester, at, () => at.release(200, velocity: 900));
    // 900 points per second is about 14 points in a frame.
    expect(seen[1] - seen[0], inInclusiveRange(11, 20));
    expect(at.value, 200);
    expect(seen.reduce((a, b) => a > b ? a : b), lessThan(212));
  });

  testWidgets('a hard flick does not fly far past, nor the wrong way', (
    tester,
  ) async {
    final at = AnimationController.unbounded(vsync: tester)..value = 90;
    addTearDown(at.dispose);
    final on = await frames(tester, at, () => at.release(100, velocity: 9000));
    expect(on.reduce((a, b) => a > b ? a : b), lessThan(104));
    at.value = 90;
    final back = await frames(
      tester,
      at,
      () => at.release(100, velocity: -9000),
    );
    expect(back.reduce((a, b) => a < b ? a : b), greaterThan(50));
  });

  testWidgets('a finger can catch it on the way', (tester) async {
    final at = AnimationController.unbounded(vsync: tester);
    addTearDown(at.dispose);
    at.release(100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    at.stop();
    final caught = at.value;
    await tester.pump(const Duration(seconds: 1));
    expect(caught, inExclusiveRange(0, 100));
    expect(at.value, caught);
  });

  testWidgets('from 0 to 1 it says completed, back to 0 dismissed', (
    tester,
  ) async {
    final at = AnimationController(vsync: tester);
    addTearDown(at.dispose);
    await frames(tester, at, () => at.release(1, velocity: 3, point: 1 / 300));
    expect((at.value, at.status), (1, AnimationStatus.completed));
    await frames(tester, at, () => at.release(0, velocity: -3, point: 1 / 300));
    expect((at.value, at.status), (0, AnimationStatus.dismissed));
  });

  test('a short quick flick lands as far as a long slow pull', () {
    expect(azLanding(5, 400), greaterThan(34));
    expect(azLanding(35, 0), greaterThan(34));
    expect(azLanding(60, -700), lessThan(0));
  });
}
