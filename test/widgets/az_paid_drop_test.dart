import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/az_paid_drop.dart';

void main() {
  final moving = find.byKey(const ValueKey('az-paid-drop-moving'));

  Widget host({bool play = true, bool reduced = false}) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: AzPaidDrop(
          play: play,
          child: const SizedBox(key: Key('mark'), width: 40, height: 40),
        ),
      ),
    ),
  );

  testWidgets('drops in from above and settles in its place', (tester) async {
    await tester.pumpWidget(host());
    expect(moving, findsOneWidget);
    final start = tester.getTopLeft(find.byKey(const Key('mark'))).dy;

    await tester.pumpAndSettle();
    expect(moving, findsNothing);
    final rest = tester.getTopLeft(find.byKey(const Key('mark'))).dy;
    expect(start, lessThan(rest), reason: 'it starts above its place');
    expect(rest, 280, reason: 'and lands exactly where it belongs');
  });

  testWidgets('not played: shown still', (tester) async {
    await tester.pumpWidget(host(play: false));
    expect(moving, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion: shown still', (tester) async {
    await tester.pumpWidget(host(reduced: true));
    expect(moving, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
