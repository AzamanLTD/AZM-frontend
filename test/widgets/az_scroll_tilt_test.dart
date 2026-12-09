import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/az_scroll_tilt.dart';

void main() {
  Widget host({bool reduced = false}) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: MaterialApp(
      home: AzScrollTilt(
        child: ListView.builder(
          key: const Key('list'),
          itemCount: 60,
          itemBuilder: (context, i) => AzScrollTiltItem(
            child: SizedBox(height: 80, child: Text('item $i')),
          ),
        ),
      ),
    ),
  );

  final lean = find.byKey(const ValueKey('az-scroll-tilt-lean'));

  testWidgets('items lean while scrolling fast and settle when it stops', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    expect(lean, findsNothing, reason: 'at rest the shelf is flat');

    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(lean, findsWidgets);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(lean, findsNothing, reason: 'settled flat again');
  });

  testWidgets('reduced motion: nothing leans', (tester) async {
    await tester.pumpWidget(host(reduced: true));
    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
      expect(lean, findsNothing);
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(lean, findsNothing);
  });

  testWidgets('outside a tilt scope an item is drawn untouched', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AzScrollTiltItem(child: Text('alone')),
      ),
    );
    expect(find.text('alone'), findsOneWidget);
    expect(lean, findsNothing);
  });
}
