import 'dart:ui' as ui;

import 'package:azaman/router/transitions.dart';

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _first = ValueKey('first-surface');
const _second = ValueKey('second-surface');
const _travel = Duration(milliseconds: 500);
const _overlap = Duration(milliseconds: 230);

Widget _surface(Key key, double height) => RepaintBoundary(
  key: key,
  child: Stack(
    fit: StackFit.expand,
    children: [
      Column(
        children: [
          SizedBox(
            height: height,
            width: double.infinity,
            child: const ColoredBox(color: Colors.white),
          ),
          const Expanded(
            child: ColoredBox(color: Colors.black, child: SizedBox.expand()),
          ),
        ],
      ),
      ToneTide(
        upper: Colors.white,
        lower: Colors.black,
        fromTop: height,
        anchor: true,
      ),
    ],
  ),
);

// Capture the two layers independently during a real crossfade. A composite
// alone could hide the stale seam of the page underneath the incoming one.
Future<List<int>> _seam(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final heights = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final pixels = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final result = <int>[];
      for (var x = 10; x < image.width; x += 25) {
        var y = 0;
        while (y < image.height &&
            pixels.getUint8((y * image.width + x) * 4) > 64) {
          y++;
        }
        result.add(y);
      }
      return result;
    } finally {
      image.dispose();
    }
  });
  return heights!;
}

PageRoute<void> _route(Widget page) => PageRouteBuilder<void>(
  transitionDuration: _travel,
  reverseTransitionDuration: _travel,
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

Future<NavigatorState> _mount(WidgetTester tester) async {
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [ToneTideObserver()],
      builder: (_, child) => ToneTideHost(enabled: true, child: child!),
      onGenerateRoute: (_) => _route(_surface(_first, 420)),
    ),
  );
  await tester.pumpAndSettle();
  return nav.currentState!;
}

Future<void> _expectSharedWave(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(_overlap);
  final first = await _seam(tester, _first);
  final second = await _seam(tester, _second);
  expect(first.toSet().length, greaterThan(4), reason: 'visible ripple');
  expect(second, orderedEquals(first), reason: 'one surface during overlap');
}

double _paintedOpacity(WidgetTester tester, Key key) {
  RenderObject? node = tester.renderObject(find.byKey(key));
  var alpha = 1.0;
  while (node != null) {
    if (node is RenderAnimatedOpacity) alpha *= node.opacity.value;
    if (node is RenderOpacity) alpha *= node.opacity;
    node = node.parent;
  }
  return alpha;
}

void main() {
  testWidgets(
    'a narrow navigator inside a wide window keeps its own waterline',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [ToneTideObserver()],
          builder: (_, child) => Center(
            child: SizedBox(
              width: 390,
              height: 550,
              child: ToneTideHost(enabled: true, child: child!),
            ),
          ),
          onGenerateRoute: (_) => _route(_surface(_first, 420)),
        ),
      );
      await tester.pumpAndSettle();
      nav.currentState!.push(_route(_surface(_second, 160)));
      await _expectSharedWave(tester);
      await tester.pumpAndSettle();
      expect(await _seam(tester, _second), everyElement(160));
    },
  );
  for (final vertical in [false, true]) {
    testWidgets(
      'a measured ${vertical ? "rise" : "traverse"} holds the viewport still while the tones move',
      (tester) async {
        final nav = await _mount(tester);
        const key = ValueKey('destination');
        final surface = _surface(_second, 160);
        final page = vertical
            ? risePage<void>(key: key, child: surface)
            : traversePage<void>(key: key, child: surface);
        nav.push(page.createRoute(nav.context));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        final box = tester.renderObject(find.byKey(_second));
        expect(
          _paintedOpacity(tester, _second),
          1.0,
          reason: 'The opaque new ground prevents two sets of labels showing.',
        );
        expect(tester.getTopLeft(find.byKey(_second)), Offset.zero);
        await tester.pump(const Duration(milliseconds: 70));
        expect(tester.getTopLeft(find.byKey(_second)), Offset.zero);
        await tester.pumpAndSettle();
        expect(tester.renderObject(find.byKey(_second)), same(box));
        expect(await _seam(tester, _second), everyElement(160));
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        expect(
          _paintedOpacity(tester, _second),
          0.0,
          reason:
              'The covering page retires when the previous border is ready.',
        );
        expect(tester.getTopLeft(find.byKey(_second)), Offset.zero);
        await tester.pumpAndSettle();
        expect(await _seam(tester, _first), everyElement(420));
      },
    );
  }

  testWidgets('replacement keeps the measured level and stops its ticker', (
    tester,
  ) async {
    final nav = await _mount(tester);
    nav.pushReplacement(_route(_surface(_second, 160)));
    await _expectSharedWave(tester);
    await tester.pumpAndSettle();
    expect(await _seam(tester, _second), everyElement(160));
    expect(tester.binding.transientCallbackCount, 0);
  });
  testWidgets('both routes paint the same moving edge on push and pop', (
    tester,
  ) async {
    final nav = await _mount(tester);
    expect(await _seam(tester, _first), everyElement(420));
    nav.push(_route(_surface(_second, 160)));
    await _expectSharedWave(tester);
    await tester.pumpAndSettle();
    expect(await _seam(tester, _second), everyElement(160));
    nav.pop();
    await _expectSharedWave(tester);
    await tester.pumpAndSettle();
    expect(await _seam(tester, _first), everyElement(420));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('plain destinations leave the outgoing surface alone', (
    tester,
  ) async {
    final nav = await _mount(tester);
    nav.push(_route(const ColoredBox(color: Colors.green)));
    await tester.pump();
    await tester.pump(_overlap);
    expect(await _seam(tester, _first), everyElement(420));
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pump();
    await tester.pump(_overlap);
    expect(await _seam(tester, _first), everyElement(420));
    await tester.pumpAndSettle();
  });
}
