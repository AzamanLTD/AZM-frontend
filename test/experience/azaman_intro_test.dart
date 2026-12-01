import 'dart:ui' as ui;

import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(platformBrightness: brightness),
          child: Scaffold(body: child),
        ),
      ),
    );

const _ms = Duration(milliseconds: 1);

void main() {
  setUp(resetLaunchPlayGuard);

  group('the entrance', () {
    testWidgets('reports settled once, and only after the whole entrance', (
      tester,
    ) async {
      var settled = 0;
      await tester.pumpWidget(_host(AzamanLaunch(onSettled: () => settled++)));

      await tester.pump(AzamanIntro.total - _ms * 20);
      expect(settled, 0, reason: 'the glint has not finished yet');

      await tester.pump(_ms * 40);
      expect(settled, 1);

      await tester.pump(const Duration(seconds: 2));
      expect(settled, 1, reason: 'settled must not fire twice');
    });

    testWidgets('a second launch in the same process never replays it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(AzamanLaunch(key: const ValueKey('first'), onSettled: () {})),
      );
      await tester.pump(AzamanIntro.total + _ms * 10);

      // A rebuild of the splash route mounts a new launch. It shows the
      // finished lockup and lets the caller move on straight away.
      var settled = 0;
      await tester.pumpWidget(
        _host(
          AzamanLaunch(
            key: const ValueKey('second'),
            onSettled: () => settled++,
          ),
        ),
      );
      await tester.pump();
      expect(settled, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the exit plays once and completes', (tester) async {
      final key = GlobalKey<AzamanLaunchState>();
      await tester.pumpWidget(_host(AzamanLaunch(key: key)));
      await tester.pump(AzamanIntro.total);

      var done = false;
      key.currentState!.exit().then((_) => done = true);
      await tester.pump();
      await tester.pump(AzamanIntro.exit - _ms * 20);
      expect(done, isFalse, reason: 'the blur-out is still playing');
      await tester.pump(_ms * 40);
      expect(done, isTrue);

      // A second call has nothing left to play.
      var again = false;
      key.currentState!.exit().then((_) => again = true);
      await tester.pump();
      expect(again, isTrue);
    });

    testWidgets('a second exit while one plays does not cut it short', (
      tester,
    ) async {
      final key = GlobalKey<AzamanLaunchState>();
      await tester.pumpWidget(_host(AzamanLaunch(key: key)));
      await tester.pump(AzamanIntro.total);

      var first = false, second = false;
      key.currentState!.exit().then((_) => first = true);
      await tester.pump();
      await tester.pump(_ms * 100);
      key.currentState!.exit().then((_) => second = true);
      await tester.pump(_ms * 100);
      expect(first, isFalse, reason: 'the blur-out has not finished');
      expect(second, isFalse);

      await tester.pump(AzamanIntro.exit);
      expect(first, isTrue);
      expect(second, isTrue);
    });

    testWidgets('an exit asked for mid-entrance still completes', (
      tester,
    ) async {
      // The deadman floor can release the splash before the entrance ends.
      final key = GlobalKey<AzamanLaunchState>();
      await tester.pumpWidget(_host(AzamanLaunch(key: key)));
      await tester.pump(const Duration(milliseconds: 600));

      var done = false;
      key.currentState!.exit().then((_) => done = true);
      await tester.pump();
      await tester.pump(AzamanIntro.exit + _ms * 20);
      expect(done, isTrue);
    });

    testWidgets('unmounting mid-exit does not leave the caller waiting', (
      tester,
    ) async {
      final key = GlobalKey<AzamanLaunchState>();
      await tester.pumpWidget(_host(AzamanLaunch(key: key)));
      await tester.pump(AzamanIntro.total);
      var done = false;
      key.currentState!.exit().then((_) => done = true);
      await tester.pump(_ms * 100);
      await tester.pumpWidget(_host(const SizedBox()));
      await tester.pump();
      expect(done, isTrue);
    });

    testWidgets('reduced motion cross-fades and settles quickly', (
      tester,
    ) async {
      var settled = 0;
      await tester.pumpWidget(
        _host(AzamanLaunch(reduceMotion: true, onSettled: () => settled++)),
      );
      await tester.pump(AzamanIntro.reducedFade + _ms * 10);
      expect(settled, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('the look', () {
    testWidgets('follows the device brightness, as the native screen does', (
      tester,
    ) async {
      for (final (brightness, chrome) in <(Brightness, LaunchChrome)>[
        (Brightness.dark, LaunchChrome.dark),
        (Brightness.light, LaunchChrome.light),
      ]) {
        resetLaunchPlayGuard();
        await tester.pumpWidget(
          _host(AzamanLaunch(key: UniqueKey()), brightness: brightness),
        );
        // Every stage paints without error.
        for (var t = 0; t <= AzamanIntro.total.inMilliseconds; t += 120) {
          await tester.pump(const Duration(milliseconds: 120));
        }
        expect(tester.takeException(), isNull);
        final box = tester.widget<ColoredBox>(
          find.descendant(
            of: find.byType(AzamanLaunch),
            matching: find.byType(ColoredBox),
          ),
        );
        expect(box.color, chrome.background);
      }
      // The native launch backgrounds (android values/colors.xml and
      // values-night/colors.xml, and the iOS launch background) are these.
      expect(LaunchChrome.dark.background, const Color(0xFF000000));
      expect(LaunchChrome.light.background, const Color(0xFFF4F4F7));
    });

    test('dark shows the silver mark, light the gunmetal one', () {
      expect(LaunchChrome.dark.metal, MarkMaterial.silver);
      expect(LaunchChrome.light.metal, MarkMaterial.graphite);
    });
  });

  group('the layout', () {
    const sizes = <Size>[
      Size(320, 568),
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(800, 1280),
      Size(844, 390),
    ];
    const wordEm = 2.95;

    test('frame 0 is the native launch screen: the mark, centred, 96 wide', () {
      for (final size in sizes) {
        final l = LaunchLayout.of(size, wordEm);
        expect(l.heroInk.width, AzamanIntro.markWidth);
        expect(l.heroInk.center.dx, closeTo(size.width / 2, 0.001));
        expect(l.heroInk.center.dy, closeTo(size.height / 2, 0.001));
      }
    });

    test('the lockup is centred and fits the screen', () {
      for (final size in sizes) {
        final l = LaunchLayout.of(size, wordEm);
        final b = l.lockupBounds;
        expect(b.center.dx, closeTo(size.width / 2, 0.001), reason: '$size');
        expect(b.left, greaterThan(16), reason: '$size');
        expect(b.right, lessThan(size.width - 16), reason: '$size');
      }
    });

    test('the mark stands on the baseline as the A', () {
      for (final size in sizes) {
        final l = LaunchLayout.of(size, wordEm);
        // A hair below the baseline (round feet overshoot), never above it.
        expect(l.lockInk.bottom, greaterThanOrEqualTo(l.baseline));
        expect(l.lockInk.bottom - l.baseline, lessThan(0.02 * l.fontSize));
        // Taller than the lowercase letters beside it.
        expect(l.lockInk.height, greaterThan(0.7 * l.fontSize));
        // The word starts just after the mark.
        expect(l.wordLeft, greaterThan(l.lockInk.right));
        expect(l.wordLeft - l.lockInk.right, lessThan(0.05 * l.fontSize));
      }
    });
  });

  group('the mark', () {
    test('the declared ink box is the true extent of the three tiers', () {
      var minX = double.infinity, minY = double.infinity;
      var maxX = -double.infinity, maxY = -double.infinity;
      for (final tier in AzamanMarkGeometry.tiers) {
        for (final metric in tier.computeMetrics()) {
          for (var d = 0.0; d <= metric.length; d += 0.25) {
            final p = metric.getTangentForOffset(d)!.position;
            if (p.dx < minX) minX = p.dx;
            if (p.dy < minY) minY = p.dy;
            if (p.dx > maxX) maxX = p.dx;
            if (p.dy > maxY) maxY = p.dy;
          }
        }
      }
      const ink = AzamanMarkGeometry.ink;
      expect(minX, closeTo(ink.left, 0.1));
      expect(minY, closeTo(ink.top, 0.1));
      expect(maxX, closeTo(ink.right, 0.1));
      expect(maxY, closeTo(ink.bottom, 0.1));
    });

    test('the Ghana mark is red, gold and green, crown to foundation', () {
      Color mid(MarkGradient g) => g.colors[1];
      expect(mid(MarkMaterial.ghana.crown), const Color(0xFFED4249));
      expect(mid(MarkMaterial.ghana.middle), const Color(0xFFF3CB3B));
      expect(mid(MarkMaterial.ghana.foundation), const Color(0xFF4AAB75));
    });

    testWidgets('renders to an image at the screen density', (tester) async {
      final raster = MarkRaster.render(
        MarkMaterial.silver,
        maxInkWidth: 100,
        pixelRatio: 3,
      );
      addTearDown(raster.dispose);
      // 100 wide plus room for the shadow, at 3x.
      expect(raster.image.width, greaterThan(300));
      expect(
        raster.image.height,
        greaterThan((100 * AzamanMarkGeometry.aspect * 3).floor()),
      );

      // And it is not blank: the middle of the foundation band is metal.
      final bytes = await tester.runAsync(
        () => raster.image.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final ink = raster.inkInImage;
      final x = (ink.center.dx * 3).round();
      final y = ((ink.top + ink.height * 0.70) * 3).round();
      final alpha = bytes!.getUint8((y * raster.image.width + x) * 4 + 3);
      expect(alpha, greaterThan(200));
    });
  });
}
