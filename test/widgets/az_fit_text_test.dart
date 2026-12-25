// Words stay whole at large text, and nothing changes at ordinary text.

import 'package:azaman/widgets/az_fit_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<RenderParagraph> _pump(
  WidgetTester tester,
  String text, {
  required double scale,
  double width = 240,
  int maxLines = 1,
  int largeLines = 2,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Center(
          child: SizedBox(
            width: width,
            child: AzFitText(
              text,
              maxLines: maxLines,
              largeLines: largeLines,
              style: const TextStyle(fontSize: 15, height: 1),
            ),
          ),
        ),
      ),
    ),
  );
  return tester.renderObject<RenderParagraph>(
    find.descendant(
      of: find.byType(AzFitText),
      matching: find.byType(RichText),
    ),
  );
}

void main() {
  testWidgets('ordinary text is left alone', (tester) async {
    final p = await _pump(tester, 'A long title that is cut', scale: 1);
    expect(p.textScaler, TextScaler.noScaling);
    expect(p.maxLines, 1);
    expect(find.byType(LayoutBuilder), findsNothing);
  });

  testWidgets('large text that fits keeps its full size', (tester) async {
    final p = await _pump(tester, 'Shop', scale: 2);
    expect(p.textScaler.scale(10), 20);
  });

  testWidgets('a figure shrinks on one line and is never broken', (
    tester,
  ) async {
    // The test font draws every letter as wide as it is tall.
    final p = await _pump(tester, '1,940.00', scale: 3, largeLines: 1);
    expect(p.didExceedMaxLines, isFalse);
    expect(p.size.height, lessThan(15 * 3));
    expect(p.textScaler.scale(10), inInclusiveRange(13, 20.01));
  });

  testWidgets('a title takes a second line before it gets small', (
    tester,
  ) async {
    final p = await _pump(tester, 'Loyalty Cards', scale: 2);
    expect(p.didExceedMaxLines, isFalse);
    // "Loyalty" and "Cards" whole, one under the other, at full size.
    expect(p.textScaler.scale(10), 20);
    expect(p.size.height, closeTo(60, 1));
  });

  testWidgets('it never goes below the design size', (tester) async {
    final p = await _pump(tester, 'Extraordinarily', scale: 2, width: 60);
    expect(p.textScaler.scale(10), 10);
  });
}
