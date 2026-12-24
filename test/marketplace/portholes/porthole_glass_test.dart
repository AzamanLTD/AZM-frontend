import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/portholes/porthole_dive_route.dart';
import 'package:azaman/marketplace/portholes/porthole_glass.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_tier.dart';

const _noon = AzLight(
  direction: AzVec3(0, .2, .98),
  color: Color(0xFFFFFBF2),
  intensity: 1,
);

Future<void> _pumpRow(
  WidgetTester tester, {
  AzTier? tier,
  bool disableAnimations = false,
  Offset shift = Offset.zero,
  bool illustrated = false,
  AzTiltSource tilt = const NoTiltSource(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(360, 640)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [azTiltSourceProvider.overrideWithValue(tilt)],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 640),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: Transform.translate(
              offset: shift,
              child: Align(
                alignment: Alignment.topCenter,
                child: PortholeRow(
                  tierOverride: tier,
                  illustrated: illustrated,
                  ink: Colors.black,
                  mutedInk: Colors.black54,
                  accent: Colors.blue,
                  isDark: false,
                  onOpen: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Finder get _shaderGlass => find.byKey(const ValueKey('porthole-glass-shader'));
Finder get _gradientGlass =>
    find.byKey(const ValueKey('porthole-glass-gradient'));

class _CountedTilt implements AzTiltSource {
  int listeners = 0;

  @override
  Stream<AzTilt> get stream {
    listeners++;
    return const Stream.empty();
  }
}

void main() {
  setUp(PortholeShaders.reset);
  tearDown(PortholeShaders.reset);

  testWidgets('pictures have no glass to light, so the sensor stays off', (
    tester,
  ) async {
    final glass = _CountedTilt();
    await _pumpRow(tester, tier: AzTier.full, tilt: glass);
    expect(glass.listeners, 1);
    await tester.pumpWidget(const SizedBox());
    final pictures = _CountedTilt();
    await _pumpRow(
      tester,
      tier: AzTier.full,
      tilt: pictures,
      illustrated: true,
    );
    expect(pictures.listeners, 0);
  });

  group('the glint', () {
    test('tilt moves it in Full', () {
      final still = portholeGlintFor(
        base: _noon,
        tilt: AzTilt.zero,
        tier: AzTier.full,
      );
      final tilted = portholeGlintFor(
        base: _noon,
        tilt: AzTilt(6, -6),
        tier: AzTier.full,
      );
      expect(tilted.x, greaterThan(still.x));
      expect(tilted.y, lessThan(still.y));
    });

    test('Lite and Still ignore tilt: the highlight is fixed', () {
      for (final tier in [AzTier.lite, AzTier.still]) {
        final a = portholeGlintFor(base: _noon, tilt: AzTilt.zero, tier: tier);
        final b = portholeGlintFor(base: _noon, tilt: AzTilt(8, 8), tier: tier);
        expect(b, a);
      }
    });

    test('with no sensor Full sits where the sun puts it, and stays', () {
      final a = portholeGlintFor(
        base: _noon,
        tilt: AzTilt.zero,
        tier: AzTier.full,
      );
      final b = portholeGlintFor(
        base: _noon,
        tilt: AzTilt.zero,
        tier: AzTier.full,
      );
      expect(a, b);
      expect(a.y, lessThan(0)); // always on the upper half of the glass
    });

    test('stays on the glass at the extremes', () {
      for (final tx in [-8.0, 8.0]) {
        for (final ty in [-8.0, 8.0]) {
          final g = portholeGlintFor(
            base: lightForTime(DateTime.utc(2026, 12, 15, 7)),
            tilt: AzTilt(tx, ty),
            tier: AzTier.full,
          );
          expect(g.x.abs(), lessThanOrEqualTo(.8));
          expect(g.y, inInclusiveRange(-.8, -.05));
        }
      }
    });
  });

  group('the lens', () {
    test('mode: shader only in Full with a program and a capable engine', () {
      PortholeLensMode m(AzTier t, bool ready, bool ok) =>
          portholeLensMode(tier: t, programReady: ready, filterSupported: ok);
      expect(m(AzTier.full, true, true), PortholeLensMode.shader);
      expect(m(AzTier.full, false, true), PortholeLensMode.scale);
      expect(m(AzTier.full, true, false), PortholeLensMode.scale);
      expect(m(AzTier.lite, true, true), PortholeLensMode.none);
      expect(m(AzTier.still, true, true), PortholeLensMode.none);
    });

    test('strength is zero at both ends and peaks half-way', () {
      expect(portholeLensStrength(0), 0);
      expect(portholeLensStrength(1), 0);
      expect(portholeLensStrength(.5), 1);
      expect(
        portholeLensStrength(.25),
        closeTo(portholeLensStrength(.75), 1e-9),
      );
      expect(portholeLensStrength(.25), inExclusiveRange(0, 1));
      expect(portholeLensStrength(-1), 0);
      expect(portholeLensStrength(2), 0);
    });
  });

  group('shaders', () {
    test('both programs compile and load', () async {
      final glass = await ui.FragmentProgram.fromAsset(portholeGlassAsset);
      final lens = await ui.FragmentProgram.fromAsset(portholeLensAsset);
      expect(glass.fragmentShader, isNotNull);
      expect(lens.fragmentShader, isNotNull);
    });

    test('a failed load is null, not an error, and is not retried', () async {
      var calls = 0;
      PortholeShaders.loader = (_) async {
        calls++;
        throw StateError('no shader');
      };
      expect(await PortholeShaders.glass(), isNull);
      expect(await PortholeShaders.glass(), isNull);
      expect(await PortholeShaders.lens(), isNull);
      expect(PortholeShaders.glassIfReady, isNull);
      expect(PortholeShaders.lensIfReady, isNull);
      expect(calls, 2);
    });

    testWidgets('a loaded program is remembered', (tester) async {
      await tester.runAsync(() async {
        expect(await PortholeShaders.lens(), isNotNull);
      });
      expect(PortholeShaders.lensIfReady, isNotNull);
    });
  });

  group('the glass on the row', () {
    testWidgets('Full with the shader loaded draws the shader glass', (
      tester,
    ) async {
      await tester.runAsync(() => PortholeShaders.glass());
      await _pumpRow(tester, tier: AzTier.full);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(PortholeShaders.glassIfReady, isNotNull);
      expect(_shaderGlass, findsNWidgets(5));
      expect(_gradientGlass, findsNothing);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Full falls back to the Lite glass when the shader is broken', (
      tester,
    ) async {
      PortholeShaders.loader = (_) async => throw StateError('broken');
      await _pumpRow(tester, tier: AzTier.full);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(_shaderGlass, findsNothing);
      expect(_gradientGlass, findsNWidgets(5));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Lite is a static gradient highlight and never loads shaders', (
      tester,
    ) async {
      var loads = 0;
      PortholeShaders.loader = (a) {
        loads++;
        return ui.FragmentProgram.fromAsset(a);
      };
      await _pumpRow(tester, tier: AzTier.lite);
      expect(_gradientGlass, findsNWidgets(5));
      expect(_shaderGlass, findsNothing);
      expect(loads, 0);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Still has no glass layer', (tester) async {
      await tester.runAsync(() => PortholeShaders.glass());
      await _pumpRow(tester, tier: AzTier.still);
      expect(_shaderGlass, findsNothing);
      expect(_gradientGlass, findsNothing);
    });

    testWidgets('reduced motion gives Still: no glass layer', (tester) async {
      await tester.runAsync(() => PortholeShaders.glass());
      await _pumpRow(tester, disableAnimations: true);
      expect(_shaderGlass, findsNothing);
      expect(_gradientGlass, findsNothing);
    });

    testWidgets('a row scrolled off screen does not run its clock', (
      tester,
    ) async {
      await _pumpRow(tester, tier: AzTier.full, shift: const Offset(0, 3000));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a visible row does run its clock', (tester) async {
      await _pumpRow(tester, tier: AzTier.full);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });
  });

  group('the dive', () {
    Future<BuildContext> host(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold(body: Text('marketplace'));
            },
          ),
        ),
      );
      return ctx;
    }

    testWidgets('without a lens shader Full keeps the scale hint', (
      tester,
    ) async {
      PortholeShaders.loader = (_) async => throw StateError('broken');
      final ctx = await host(tester);
      openPortholeVertical(
        ctx,
        vertical: PortholeVertical.fuel,
        origin: const Rect.fromLTWH(300, 200, 56, 56),
        tier: AzTier.full,
        isDark: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      final scales = tester
          .widgetList<Transform>(find.byType(Transform))
          .map((t) => t.transform.getMaxScaleOnAxis());
      expect(scales.any((s) => s > 1.0 && s <= 1.03), isTrue);
      expect(find.byType(ImageFiltered), findsNothing);
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('Lite has no lens at all', (tester) async {
      final ctx = await host(tester);
      openPortholeVertical(
        ctx,
        vertical: PortholeVertical.fuel,
        origin: const Rect.fromLTWH(300, 200, 56, 56),
        tier: AzTier.lite,
        isDark: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 190));
      expect(find.byType(ImageFiltered), findsNothing);
      final scales = tester
          .widgetList<Transform>(find.byType(Transform))
          .map((t) => t.transform.getMaxScaleOnAxis());
      expect(scales.any((s) => s > 1.0 && s <= 1.03), isFalse);
      await tester.pump(const Duration(milliseconds: 600));
    });

    test('the dive duration is unchanged', () {
      expect(portholeDiveDuration(AzTier.full).inMilliseconds, 520);
      expect(portholeDiveDuration(AzTier.lite).inMilliseconds, 380);
      expect(portholeDiveDuration(AzTier.still).inMilliseconds, 160);
    });
  });
}
