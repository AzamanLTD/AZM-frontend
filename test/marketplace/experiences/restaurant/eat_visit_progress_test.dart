import 'package:azaman/marketplace/experiences/restaurant/eat_visit_art.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_visit_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _courses = ['Table', 'Guests', 'Mains', 'Drinks', 'Review'];

Future<void> _show(
  WidgetTester tester, {
  required int current,
  required int furthest,
  required ValueChanged<int> onStep,
  bool still = false,
  List<String> labels = _courses,
}) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            disableAnimations: still,
            textScaler: const TextScaler.linear(1.7),
          ),
          child: SizedBox(
            width: 260,
            child: EatVisitProgress(
              labels: labels,
              current: current,
              furthest: furthest,
              onStep: onStep,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a locked course cannot advance past table confirmation', (
    tester,
  ) async {
    final taps = <int>[];
    await _show(tester, current: 0, furthest: 0, onStep: taps.add);
    await tester.pumpAndSettle();
    expect(find.text('Table'), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.tick02), findsNothing);
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.userGroup), findsOneWidget);
    await tester.tap(find.byTooltip('Next: Guests'));
    expect(taps, isEmpty);
  });

  testWidgets('only adjacent steps show and the prior one gets a check', (
    tester,
  ) async {
    final taps = <int>[];
    await _show(tester, current: 1, furthest: 3, onStep: taps.add);
    await tester.pumpAndSettle();
    await _show(tester, current: 2, furthest: 3, onStep: taps.add);
    await tester.pumpAndSettle();
    expect(find.byType(IconButton), findsNWidgets(2));
    expect(find.byIcon(HugeIconsStroke.tick02), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.restaurantTable), findsNothing);
    expect(find.byIcon(HugeIconsStroke.invoice01), findsNothing);
    expect(find.bySemanticsLabel('Mains, step 3 of 5'), findsOneWidget);
    final art = tester.widgetList<EatVisitArt>(find.byType(EatVisitArt));
    expect(art.singleWhere((w) => w.active).label, 'Mains');
    expect(art.singleWhere((w) => !w.active).label, 'Drinks');
    expect(tester.widget<Text>(find.text('Mains')).style!.color, Colors.white);
    expect(
      tester.widget<Icon>(find.byIcon(HugeIconsStroke.tick02)).color,
      const Color(0xffffcf70),
    );
    expect(tester.getSize(find.byType(LinearProgressIndicator)).width, 60);
    expect(
      find.ancestor(
        of: find.byType(LinearProgressIndicator),
        matching: find.byType(ClipPath),
      ),
      findsWidgets,
    );
    final previous = find.byTooltip('Back to Guests');
    final next = find.byTooltip('Next: Drinks');
    for (final button in [previous, next]) {
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(button);
    }
    expect(taps, [1, 3]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion updates a custom course immediately', (
    tester,
  ) async {
    const labels = ['Starters', 'The special lunch menu of the day'];
    for (final i in [0, 1]) {
      await _show(
        tester,
        current: i,
        furthest: i,
        onStep: (_) {},
        still: true,
        labels: labels,
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        (i + 1) / labels.length,
      );
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.tick02), findsOneWidget);
  });
}
