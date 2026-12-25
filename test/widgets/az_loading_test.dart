// The two ways of saying "wait": they are read aloud once, they fit where a
// spinner stood, and they stand still when less motion is asked for.

import 'package:azaman/widgets/az_loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('the rows are read aloud once, by their own words', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const AzLoadingRows(label: 'Loading your orders')),
    );
    expect(find.bySemanticsLabel('Loading your orders'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the rows fit a short box and a scrolling page', (tester) async {
    await tester.pumpWidget(
      _app(const SizedBox(height: 60, child: AzLoadingRows())),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      _app(ListView(children: const [AzLoadingRows(), AzLoadingRows(rows: 1)])),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(_app(const Center(child: AzLoadingRows(rows: 2))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rows breathe, and stand still for less motion', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const AzLoadingRows()));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_app(const AzLoadingRows(), still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the turning mark takes the ink of the button it is in', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        FilledButton(
          style: FilledButton.styleFrom(foregroundColor: Colors.amber),
          onPressed: () {},
          child: const AzTurning(),
        ),
      ),
    );
    final mark = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(mark.color, Colors.amber);
    expect(mark.semanticsLabel, 'Loading');
  });
}
