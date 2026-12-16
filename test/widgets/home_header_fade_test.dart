// The Home header's scroll surface is a soft vertical fade: no blur, no border,
// solid behind the controls and transparent at the bottom edge.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/home/home_persistent_header.dart';

Widget _host(Color color, double tint) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: 390,
        height: 60 + kHomeHeaderFade,
        child: HomeHeaderFade(color: color, tint: tint),
      ),
    ),
  ),
);

LinearGradient _gradient(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(HomeHeaderFade),
      matching: find.byType(DecoratedBox),
    ),
  );
  final d = box.decoration as BoxDecoration;
  expect(d.border, isNull, reason: 'no hard edge');
  return d.gradient! as LinearGradient;
}

void main() {
  for (final color in [const Color(0xFFFCFCFD), const Color(0xFF0A0A0A)]) {
    testWidgets('fade is solid at the top and clear at the bottom '
        '(${color.toARGB32().toRadixString(16)})', (tester) async {
      await tester.pumpWidget(_host(color, 1));
      final g = _gradient(tester);
      expect(g.colors.first.a, closeTo(0.94, 0.01));
      expect(g.colors.last.a, 0);
      // Monotonic ramp, same hue throughout.
      for (var i = 1; i < g.colors.length; i++) {
        expect(g.colors[i].a, lessThanOrEqualTo(g.colors[i - 1].a + 1e-9));
        expect(g.colors[i].r, closeTo(color.r, 0.01));
      }
      // The ramp covers the last kHomeHeaderFade dp of the box.
      final h = 60 + kHomeHeaderFade;
      final rampStart = g.stops![1] * h;
      expect(rampStart, closeTo(60, 0.5));
      expect(g.stops!.last, 1.0);
    });
  }

  testWidgets('tint scales the strength; no blur is mounted', (tester) async {
    await tester.pumpWidget(_host(const Color(0xFFFFFFFF), 0.5));
    expect(_gradient(tester).colors.first.a, closeTo(0.47, 0.01));
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
