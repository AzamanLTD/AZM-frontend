// The shared swipe row: buttons come from the caller, the long swipe runs the
// last button on the left and the start button on the right, a row without a
// start action has no right swipe, and every button is a semantics action.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/swipe/az_swipe_row.dart';

Future<List<String>> _pump(
  WidgetTester tester, {
  bool withStart = true,
  int ends = 2,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final log = <String>[];
  AzSwipeAction a(String name, Color c) => AzSwipeAction(
    key: ValueKey('act-$name'),
    label: name,
    icon: Icons.circle,
    color: c,
    onTap: () => log.add(name),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AzSwipeRow(
          key: const ValueKey('row'),
          rowId: 'r',
          start: withStart ? a('Go', AzSwipeColors.go) : null,
          end: [
            if (ends > 1) a('Quiet', AzSwipeColors.quiet),
            if (ends > 0) a('Remove', AzSwipeColors.danger),
          ],
          child: const SizedBox(height: 76, child: Center(child: Text('row'))),
        ),
      ),
    ),
  );
  return log;
}

void main() {
  final row = find.byKey(const ValueKey('row'));

  testWidgets('a short swipe left shows both buttons; tapping one runs it', (
    tester,
  ) async {
    final log = await _pump(tester);
    await tester.drag(row, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('act-Quiet')), findsOneWidget);
    expect(find.byKey(const ValueKey('act-Remove')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('act-Quiet')));
    await tester.pumpAndSettle();
    expect(log, ['Quiet']);
  });

  testWidgets('a flick back shuts an open row, however far it still is', (
    tester,
  ) async {
    final log = await _pump(tester);
    await tester.drag(row, const Offset(-120, 0));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(row));
    for (var ms = 8; ms <= 40; ms += 8) {
      await finger.moveBy(
        const Offset(6, 0),
        timeStamp: Duration(milliseconds: ms),
      );
    }
    await finger.up(timeStamp: const Duration(milliseconds: 42));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('act-Quiet')), findsNothing);
    expect(log, isEmpty);
  });

  testWidgets('a long swipe left runs the last button only', (tester) async {
    final log = await _pump(tester);
    await tester.drag(row, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(log, ['Remove']);
  });

  testWidgets('a long swipe right runs the start action', (tester) async {
    final log = await _pump(tester);
    await tester.drag(row, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(log, ['Go']);
  });

  testWidgets('without a start action there is no right swipe', (tester) async {
    final log = await _pump(tester, withStart: false);
    await tester.drag(row, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(find.byKey(const ValueKey('act-Go')), findsNothing);
  });

  testWidgets('without end actions there is no left swipe', (tester) async {
    final log = await _pump(tester, ends: 0);
    await tester.drag(row, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
  });

  testWidgets('every button is also a semantics action', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final node = tester.getSemantics(find.text('row'));
    final labels = <String>[
      for (final id in node.getSemanticsData().customSemanticsActionIds ?? [])
        CustomSemanticsAction.getAction(id)!.label!,
    ];
    expect(labels, containsAll(['Go', 'Quiet', 'Remove']));
    handle.dispose();
  });

  test('white text reads on every shared strip colour', () {
    for (final c in [
      AzSwipeColors.go,
      AzSwipeColors.info,
      AzSwipeColors.quiet,
      AzSwipeColors.warn,
      AzSwipeColors.danger,
    ]) {
      final contrast = 1.05 / (c.computeLuminance() + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: '$c');
    }
  });
}
