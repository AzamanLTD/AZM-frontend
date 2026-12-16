import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/top_edge_fade.dart';

void main() {
  test('the ramp is smooth, monotonic, 0 at the edge and 1 past the fade', () {
    expect(TopEdgeFade.alphaAt(0), 0);
    expect(TopEdgeFade.alphaAt(1), 1);
    var last = -1.0;
    for (var i = 0; i <= 20; i++) {
      final a = TopEdgeFade.alphaAt(i / 20);
      expect(a, greaterThanOrEqualTo(last));
      last = a;
    }
  });

  testWidgets('taps reach content under the fade and it is a plain mask', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 200,
          child: TopEdgeFade(
            child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tapAt(const Offset(100, 5));
    expect(taps, 1);
  });

  testWidgets('a child shorter than the fade is left untouched', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(height: 10, child: TopEdgeFade(child: SizedBox())),
        ),
      ),
    );
    expect(find.byType(ShaderMask), findsNothing);
  });
}
