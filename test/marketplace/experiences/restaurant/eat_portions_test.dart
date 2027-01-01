import 'package:azaman/marketplace/experiences/restaurant/eat_portions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<List<int>> changes;
  setUp(() => changes = []);

  Future<void> show(WidgetTester t, int guests, int quantity) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 268,
            child: EatPortions(
              guests: guests,
              quantity: quantity,
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('single portions can belong to a guest but cannot be split', (
    t,
  ) async {
    await show(t, 2, 1);
    expect(changes, isEmpty);
    expect(find.text('Share'), findsNothing);
    await t.tap(find.text('Guest 2'));
    await t.pump();
    expect(changes.single, [0, 1]);
    await show(t, 2, 2);
    expect(changes.last, [0, 2]);
    await t.tap(find.text('You'));
    await t.pump();
    expect(changes.last, [2, 0]);
  });

  testWidgets('each transfer preserves the quantity and nonnegative counts', (
    t,
  ) async {
    await show(t, 2, 3);
    await t.tap(find.text('Share'));
    await t.pump();
    expect(changes.single, [2, 1]);
    final more = find.byTooltip('Give one to Guest 2');
    final less = find.byTooltip('Take one back from Guest 2');
    for (final control in [more, more, more, less, less, less, less]) {
      await t.tap(control);
      await t.pump();
      expect(changes.last.reduce((a, b) => a + b), 3);
      expect(changes.last.every((n) => n >= 0), isTrue);
    }
    expect(changes, [
      [2, 1],
      [1, 2],
      [0, 3],
      [1, 2],
      [2, 1],
      [3, 0],
    ]);
  });

  testWidgets('changing the party and dish count retains only valid shares', (
    t,
  ) async {
    await show(t, 3, 5);
    await t.tap(find.text('Share'));
    await t.pump();
    expect(changes.single, [2, 2, 1]);
    await show(t, 2, 5);
    expect(changes.last, [3, 2]);
    await show(t, 2, 1);
    expect(changes.last, [0, 1]);
    expect(find.text('Share'), findsNothing);
    await show(t, 1, 1);
    expect(changes.last, [1]);
    expect(find.text('Who is this for?'), findsNothing);
  });

  testWidgets('at most eight people are offered, even with excess seats', (
    t,
  ) async {
    await show(t, 15, 2);
    expect(find.text('Guest 9'), findsNothing);
    await t.tap(find.text('Share'));
    await t.pump();
    expect(changes.single, [1, 1, 0, 0, 0, 0, 0, 0]);
    expect(t.takeException(), isNull);
  });
}
