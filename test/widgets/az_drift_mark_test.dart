// =============================================================================
// AZAMAN — THE DRIFTING MARK
//
// The loader's tiers float past one another on one wave, a third of a turn
// apart. Full loops, Lite loops smaller, Still (reduced motion) rests.
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_drift_mark.dart';

Widget _mark(AzTier tier) => MaterialApp(
  home: Center(
    child: AzDriftMark(size: 80, color: Colors.black, tier: tier),
  ),
);

void main() {
  test('the tiers are a third of a turn apart, so the gaps open and close', () {
    const a = 1.0;
    final o0 = DriftMarkPainter.offsetOf(0, 0.1, a);
    final o1 = DriftMarkPainter.offsetOf(1, 0.1, a);
    final o2 = DriftMarkPainter.offsetOf(2, 0.1, a);
    expect(o0, isNot(closeTo(o1, 0.001)));
    expect(o1, isNot(closeTo(o2, 0.001)));
    // The loop closes: the end looks like the start.
    for (var i = 0; i < 3; i++) {
      expect(
        DriftMarkPainter.offsetOf(i, 0, a),
        closeTo(DriftMarkPainter.offsetOf(i, 1, a), 1e-9),
      );
    }
  });

  test('no amplitude holds every tier in place', () {
    for (var i = 0; i < 3; i++) {
      expect(DriftMarkPainter.offsetOf(i, 0.37, 0), 0);
    }
  });

  testWidgets('Full and Lite keep looping', (tester) async {
    await tester.pumpWidget(_mark(AzTier.full));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_mark(AzTier.lite));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Still rests with nothing ticking', (tester) async {
    await tester.pumpWidget(_mark(AzTier.still));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('switching to Still stops the loop', (tester) async {
    await tester.pumpWidget(_mark(AzTier.full));
    await tester.pumpWidget(_mark(AzTier.still));
    expect(tester.hasRunningAnimations, isFalse);
  });
}
