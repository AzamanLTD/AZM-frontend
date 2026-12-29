import 'dart:ui' as ui;

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _capture = ValueKey('surface');
const _tide = ValueKey('tide');
const _upper = Color(0xffffffff), _lower = Color(0xff0066cc);

Widget surface(double height, {VoidCallback? tap}) => RepaintBoundary(
  key: _capture,
  child: Stack(
    fit: StackFit.expand,
    children: [
      Column(
        children: [
          SizedBox(
            height: height,
            child: const ColoredBox(color: _upper, child: SizedBox.expand()),
          ),
          const Expanded(
            child: ColoredBox(color: _lower, child: SizedBox.expand()),
          ),
        ],
      ),
      ToneTide(
        key: _tide,
        upper: _upper,
        lower: _lower,
        fromTop: height,
        anchor: true,
      ),
      if (tap != null)
        Align(
          alignment: Alignment.bottomCenter,
          child: TextButton(onPressed: tap, child: const Text('Switch')),
        ),
    ],
  ),
);

Future<int> pixel(WidgetTester tester, int y) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  final rgba = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final red = bytes!.getUint8((image.width * y + 42) * 4);
    image.dispose();
    return red;
  });
  return rgba!;
}

void main() {
  test(
    'travel builds smoothly and reaches the new level before its small return',
    () {
      final start = TideFrame.flat(400);
      double travel(int ms) {
        final frame = start.towards(
          200,
          ms / ToneTideHost.duration.inMilliseconds,
          1,
        );
        final sum = frame.front.reduce((a, b) => a + b);
        return 400 - sum / frame.front.length;
      }

      expect(travel(16).abs(), lessThan(6));
      expect(travel(100), inInclusiveRange(42, 98));
      expect(travel(180), inInclusiveRange(122, 173));
      expect(travel(350), inInclusiveRange(190, 214));
      expect(travel(660), 200);
    },
  );

  test(
    'two offset waves cross and settle, including a mid-motion reversal',
    () {
      final start = TideFrame.flat(425);
      final moving = start.towards(210, .38, 1);
      final delta = [
        for (var i = 0; i < moving.back.length; i++)
          moving.front[i] - moving.back[i],
      ];
      expect(delta.any((d) => d > 8), isTrue);
      expect(delta.any((d) => d < 0), isTrue);
      final echo = start.towards(210, .76, 1);
      expect(echo.back.toSet().length, greaterThan(4));
      expect(moving.towards(425, 0, -1), same(moving));
      for (final layer in [
        moving.towards(425, 1, -1).front,
        moving.towards(425, 1, -1).back,
      ]) {
        expect(layer, everyElement(425.0));
      }
    },
  );

  for (final mode in ['full', 'lite', 'reduced']) {
    testWidgets(
      'a $mode tab change preserves hit targets and resting colours',
      (t) async {
        var height = 400.0;
        await t.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: mode == 'reduced'),
              child: ToneTideHost(enabled: mode != 'lite', child: child!),
            ),
            home: Material(
              child: StatefulBuilder(
                builder: (context, update) => surface(
                  height,
                  tap: () {
                    ToneTideHost.switchTab(context, height == 400 ? 1 : -1);
                    update(() {
                      height = height == 400 ? 180 : 400;
                    });
                  },
                ),
              ),
            ),
          ),
        );
        final button = find.text('Switch');
        final position = t.getCenter(button);
        await t.tap(button);
        await t.pump();
        expect(await pixel(t, 300), mode == 'full' ? 255 : 0);
        await t.pump(const Duration(milliseconds: 150));
        expect(t.getCenter(button), position);
        await t.tap(button);
        await t.pump();
        expect(await pixel(t, 300), mode == 'full' ? 0 : 255);
        await t.pumpAndSettle();
        expect(await pixel(t, 300), 255);
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }
  testWidgets('a push and a pop carry the last measured height across pages', (
    t,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [ToneTideObserver()],
        builder: (_, child) => ToneTideHost(enabled: true, child: child!),
        home: surface(400),
      ),
    );
    nav.currentState!.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, a, b) => surface(180),
      ),
    );
    await t.pump();
    await t.pump();
    expect(await pixel(t, 300), 255);
    await t.pumpAndSettle();
    expect(await pixel(t, 300), 0);
    nav.currentState!.pop();
    await t.pump();
    await t.pump();
    expect(await pixel(t, 300), 0);
    await t.pumpAndSettle();
    expect(await pixel(t, 300), 255);
  });
}
