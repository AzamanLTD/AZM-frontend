// =============================================================================
// AZAMAN — THE SHARED LIQUID TURN
//
// The first-run flow turns every page the way the tour does. These tests pin
// the three tiers: Full paints the outgoing page being turned away with the
// band running ahead, Lite is a short plain fade, and Still (reduced motion)
// shows the new page at once with nothing painted over it. The turn must never
// catch touches or leave a picture behind.
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/liquid_turn/az_liquid_turn.dart';

Widget _host({
  required int step,
  required AzTier tier,
  bool forward = true,
  VoidCallback? onTap,
}) {
  return MaterialApp(
    home: Scaffold(
      body: AzLiquidTurnHost(
        turnKey: step,
        tier: tier,
        forward: forward,
        bandColor: Colors.blue,
        child: GestureDetector(
          onTap: onTap,
          child: ColoredBox(
            color: step.isEven ? Colors.white : Colors.black,
            child: Center(child: Text('page $step')),
          ),
        ),
      ),
    ),
  );
}

Finder get _snapshot => find.byType(RawImage);

void main() {
  testWidgets('Full: the old page turns away, then nothing is left', (
    tester,
  ) async {
    await tester.pumpWidget(_host(step: 0, tier: AzTier.full));
    expect(_snapshot, findsNothing);

    await tester.pumpWidget(_host(step: 1, tier: AzTier.full));
    await tester.pump(const Duration(milliseconds: 150));
    expect(_snapshot, findsOneWidget);
    expect(find.text('page 1'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 900));
    expect(_snapshot, findsNothing);
  });

  testWidgets('Lite: a short plain fade, no turn shape', (tester) async {
    await tester.pumpWidget(_host(step: 0, tier: AzTier.lite));
    await tester.pumpWidget(_host(step: 1, tier: AzTier.lite));
    await tester.pump(const Duration(milliseconds: 60));
    expect(_snapshot, findsOneWidget);
    expect(find.byType(ClipPath), findsNothing);

    await tester.pump(const Duration(milliseconds: 400));
    expect(_snapshot, findsNothing);
  });

  testWidgets('Still: the new page shows at once, nothing is painted over it', (
    tester,
  ) async {
    await tester.pumpWidget(_host(step: 0, tier: AzTier.still));
    await tester.pumpWidget(_host(step: 1, tier: AzTier.still));
    await tester.pump();
    expect(_snapshot, findsNothing);
    expect(find.text('page 1'), findsOneWidget);
  });

  testWidgets('the same key never turns', (tester) async {
    await tester.pumpWidget(_host(step: 3, tier: AzTier.full));
    await tester.pumpWidget(_host(step: 3, tier: AzTier.full));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_snapshot, findsNothing);
  });

  testWidgets('touches pass through the turn to the live page', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(step: 0, tier: AzTier.full));
    await tester.pumpWidget(
      _host(step: 1, tier: AzTier.full, onTap: () => taps++),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('page 1'), warnIfMissed: false);
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('going back turns from the other side', (tester) async {
    await tester.pumpWidget(_host(step: 1, tier: AzTier.full));
    await tester.pumpWidget(_host(step: 0, tier: AzTier.full, forward: false));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_snapshot, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(_snapshot, findsNothing);
  });
}
