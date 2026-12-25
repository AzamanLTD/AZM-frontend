import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  testWidgets('over one flat colour the strip draws the same picture as the '
      'mask, without a mask', (tester) async {
    const ground = Color(0xFFF3EFE6);
    Future<List<int>> picture(Widget Function(Widget) fade) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 60,
                height: 100,
                child: ColoredBox(
                  color: ground,
                  child: fade(
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: Color(0xFF102040))),
                        Expanded(child: SizedBox()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await box.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      });
      return bytes!;
    }

    for (final bottom in [false, true]) {
      final masked = await picture(
        (c) => bottom ? TopEdgeFade.bottom(child: c) : TopEdgeFade(child: c),
      );
      expect(find.byType(ShaderMask), findsOneWidget);
      final strip = await picture(
        (c) => bottom
            ? TopEdgeFade.bottom(ground: ground, child: c)
            : TopEdgeFade(ground: ground, child: c),
      );
      expect(find.byType(ShaderMask), findsNothing);
      var worst = 0;
      for (var i = 0; i < masked.length; i++) {
        final d = (masked[i] - strip[i]).abs();
        if (d > worst) worst = d;
      }
      // Rounding only: nobody can see 3 steps in 255.
      expect(worst, lessThanOrEqualTo(3), reason: 'bottom: $bottom');
    }
  });

  testWidgets('taps reach content under the strip', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 200,
          child: TopEdgeFade(
            ground: Colors.white,
            child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(100, 5));
    expect(taps, 1);
  });
}
