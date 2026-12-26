import 'dart:async';
import 'dart:math' as math;

import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime at(int h, [int m = 0]) => DateTime.utc(2026, 12, 13, h, m);

double warmth(Color c) => c.r - c.b;

void main() {
  group('lightForTime', () {
    test('direction is always a unit vector', () {
      for (var m = 0; m < 24 * 60; m += 7) {
        final l = lightForTime(at(m ~/ 60, m % 60));
        expect(l.direction.length, closeTo(1, 1e-9), reason: 'minute $m');
      }
    });

    test('morning light comes from the east (screen right)', () {
      final l = lightForTime(at(7, 30));
      expect(l.direction.x, greaterThan(0.3));
    });

    test('noon light is overhead', () {
      final l = lightForTime(at(12));
      expect(l.direction.z, greaterThan(0.9));
      expect(l.direction.x.abs(), lessThan(0.1));
      expect(l.intensity, closeTo(1, 1e-9));
    });

    test('afternoon light comes from the west and is lower than noon', () {
      final noon = lightForTime(at(12));
      final late = lightForTime(at(17));
      expect(late.direction.x, lessThan(-0.3));
      expect(late.direction.z, lessThan(noon.direction.z));
    });

    test('light warms from 16:30 and is warmer than midday', () {
      final noon = lightForTime(at(12));
      final warm = lightForTime(at(16, 30));
      final amber = lightForTime(at(18));
      expect(warmth(warm.color), greaterThan(warmth(noon.color)));
      expect(warmth(amber.color), greaterThan(warmth(warm.color)));
    });

    test('night is cool blue and dim', () {
      for (final h in [0, 2, 22, 23]) {
        final l = lightForTime(at(h));
        expect(l.color.b, greaterThan(l.color.r), reason: 'hour $h');
        expect(l.intensity, lessThan(0.4), reason: 'hour $h');
      }
    });

    test('is continuous across the day (no jumps between nearby minutes)', () {
      var prev = lightForTime(at(0));
      for (var m = 1; m < 24 * 60; m++) {
        final cur = lightForTime(at(m ~/ 60, m % 60));
        final dx = (cur.direction.x - prev.direction.x).abs();
        final dy = (cur.direction.y - prev.direction.y).abs();
        final dz = (cur.direction.z - prev.direction.z).abs();
        expect(
          math.max(dx, math.max(dy, dz)),
          lessThan(0.06),
          reason: 'minute $m',
        );
        expect((cur.intensity - prev.intensity).abs(), lessThan(0.02));
        prev = cur;
      }
    });

    test('midnight wraps cleanly', () {
      final a = lightForTime(DateTime.utc(2026, 12, 13, 23, 59, 59));
      final b = lightForTime(DateTime.utc(2026, 12, 14, 0, 0, 0));
      expect(a.color, b.color);
      expect((a.direction.x - b.direction.x).abs(), lessThan(1e-6));
    });

    test('Accra time is UTC: a non-UTC input is converted, not shifted', () {
      final utc = lightForTime(at(12));
      final local = lightForTime(DateTime.utc(2026, 12, 13, 12).toLocal());
      expect(local, utc);
    });

    test('harmattan warms and softens', () {
      final plain = lightForTime(at(12));
      final haze = lightForTime(at(12), harmattan: true);
      expect(haze.softness, greaterThan(plain.softness));
      expect(haze.intensity, lessThan(plain.intensity));
      expect(warmth(haze.color), greaterThan(warmth(plain.color)));
    });
  });

  group('tilt', () {
    test('AzTilt clamps to +-8 degrees', () {
      final t = AzTilt(30, -30);
      expect(t.xDeg, 8);
      expect(t.yDeg, -8);
      expect(AzTilt(3, -2).xDeg, 3);
    });

    test('zero tilt leaves the light untouched', () {
      final l = lightForTime(at(10));
      expect(identical(l.withTilt(AzTilt.zero), l), isTrue);
    });

    test('tilt moves the direction by a small bounded angle', () {
      final l = lightForTime(at(12));
      final t = l.withTilt(AzTilt(8, 8));
      expect(t.direction.length, closeTo(1, 1e-9));
      final dot =
          l.direction.x * t.direction.x +
          l.direction.y * t.direction.y +
          l.direction.z * t.direction.z;
      final deg = math.acos(dot.clamp(-1.0, 1.0)) * 180 / math.pi;
      expect(deg, lessThan(14));
      expect(deg, greaterThan(0));
    });
  });

  group('smoothing', () {
    test('azLowPass moves a fraction of the way', () {
      expect(azLowPass(0, 10, 0.5), 5);
      expect(azLowPass(0, 10, 0), 0);
      expect(azLowPass(0, 10, 1), 10);
      expect(azLowPass(0, 10, 7), 10); // alpha is clamped
    });

    test('azAlphaFor grows with dt and is 1 with no time constant', () {
      const tau = Duration(milliseconds: 200);
      final a1 = azAlphaFor(const Duration(milliseconds: 16), tau);
      final a2 = azAlphaFor(const Duration(milliseconds: 160), tau);
      expect(a1, inInclusiveRange(0, 1));
      expect(a2, greaterThan(a1));
      expect(azAlphaFor(const Duration(milliseconds: 16), Duration.zero), 1);
      expect(azAlphaFor(Duration.zero, tau), 0);
    });

    test('a step input is approached smoothly and never overshoots', () {
      final s = AzTiltSmoother();
      var prev = 0.0;
      for (var i = 0; i < 120; i++) {
        final v = s.step(AzTilt(6, 0), const Duration(milliseconds: 16)).xDeg;
        expect(v, greaterThanOrEqualTo(prev));
        expect(v, lessThanOrEqualTo(6));
        prev = v;
      }
      expect(prev, closeTo(6, 0.05));
    });

    test('a single noisy spike is mostly absorbed', () {
      final s = AzTiltSmoother();
      final v = s.step(AzTilt(8, 0), const Duration(milliseconds: 16)).xDeg;
      expect(v, lessThan(1));
    });

    test('the mapper reads a steady hold as zero tilt', () {
      final m = AzTiltMapper();
      AzTilt last = AzTilt.zero;
      // Phone held at a constant angle, 60 samples.
      for (var i = 0; i < 60; i++) {
        last = m.map(0.5, 6.0, 7.5, const Duration(milliseconds: 16));
      }
      expect(last.xDeg.abs(), lessThan(0.01));
      expect(last.yDeg.abs(), lessThan(0.01));
    });

    test('the mapper reports a roll away from the baseline, within +-8', () {
      final m = AzTiltMapper();
      for (var i = 0; i < 60; i++) {
        m.map(0, 6.0, 7.5, const Duration(milliseconds: 16));
      }
      final t = m.map(4.0, 6.0, 7.5, const Duration(milliseconds: 16));
      expect(t.xDeg, greaterThan(1));
      expect(t.xDeg, lessThanOrEqualTo(8));
    });
  });

  group('tier gating', () {
    test('tilt only in Full', () {
      expect(azTiltAllowed(AzTier.full), isTrue);
      expect(azTiltAllowed(AzTier.lite), isFalse);
      expect(azTiltAllowed(AzTier.still), isFalse);
    });

    test('azLightForTier ignores tilt in Lite and Still', () {
      final base = lightForTime(at(10));
      final tilt = AzTilt(8, 8);
      expect(azLightForTier(base, tilt, AzTier.lite), base);
      expect(azLightForTier(base, tilt, AzTier.still), base);
      expect(azLightForTier(base, tilt, AzTier.full), isNot(base));
    });
  });

  group('providers', () {
    testWidgets('the base light ticks every 60 seconds', (tester) async {
      var now = at(12);
      final seen = <AzLight>[];
      late WidgetRef capture;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [azClockProvider.overrideWithValue(() => now)],
          child: Consumer(
            builder: (context, ref, _) {
              capture = ref;
              seen.add(ref.watch(azBaseLightProvider));
              return const SizedBox();
            },
          ),
        ),
      );
      expect(capture.read(azBaseLightProvider), lightForTime(at(12)));
      final n = seen.length;

      now = at(16, 30);
      await tester.pump(const Duration(seconds: 59));
      expect(seen.length, n); // not yet
      await tester.pump(const Duration(seconds: 2));
      expect(seen.last, lightForTime(at(16, 30)));
    });

    test('harmattan flag changes the light', () {
      final c = ProviderContainer(
        overrides: [azClockProvider.overrideWithValue(() => at(12))],
      );
      addTearDown(c.dispose);
      final plain = c.read(azBaseLightProvider);
      c.read(azHarmattanProvider.notifier).state = true;
      final haze = c.read(azBaseLightProvider);
      expect(haze.softness, greaterThan(plain.softness));
    });
  });

  group('the sensor', () {
    late StreamController<AzTilt> sensor;
    late ProviderContainer container;
    late List<AzTilt> heard;

    void open() {
      sensor = StreamController<AzTilt>.broadcast(sync: true);
      heard = [];
      container = ProviderContainer(
        overrides: [
          azTiltSourceProvider.overrideWithValue(_FakeTilt(sensor.stream)),
        ],
      );
      container.listen(azTiltProvider, (_, next) {
        final tilt = next.valueOrNull;
        if (tilt != null) heard.add(tilt);
      });
      addTearDown(() {
        container.dispose();
        // Not awaited: its end never comes inside a widget test's clock.
        unawaited(sensor.close());
      });
    }

    testWidgets('a hand that only trembles draws nothing', (tester) async {
      open();
      await tester.pump(const Duration(milliseconds: 1));
      for (var i = 0; i < 50; i++) {
        sensor.add(AzTilt(i.isEven ? .2 : -.2, .1));
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(heard, isEmpty);
    });

    testWidgets('nothing listens to it while the app is in the background', (
      tester,
    ) async {
      open();
      await tester.pump(const Duration(milliseconds: 1));
      expect(sensor.hasListener, isTrue);
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump(const Duration(milliseconds: 1));
      expect(sensor.hasListener, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 1));
      expect(sensor.hasListener, isTrue);
    });
  });

  group('AzLightBuilder', () {
    final controller = StreamController<AzTilt>.broadcast();
    tearDownAll(controller.close);

    setUp(
      () => SharedPreferences.setMockInitialValues({
        'azaman_visual_tier_override': 'full',
      }),
    );

    Future<void> pumpBuilder(
      WidgetTester tester, {
      required bool reduced,
      required void Function(AzLight, AzTier) onBuild,
      String override = 'full',
    }) async {
      SharedPreferences.setMockInitialValues({
        'azaman_visual_tier_override': override,
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            azClockProvider.overrideWithValue(() => at(12)),
            azTiltSourceProvider.overrideWithValue(
              _FakeTilt(controller.stream),
            ),
          ],
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: AzLightBuilder(
                builder: (context, light, tier) {
                  onBuild(light, tier);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    testWidgets('Full tier follows tilt', (tester) async {
      AzLight? last;
      AzTier? tier;
      await pumpBuilder(
        tester,
        reduced: false,
        onBuild: (l, t) {
          last = l;
          tier = t;
        },
      );
      expect(tier, AzTier.full);
      final base = lightForTime(at(12));
      await tester.runAsync(() async {
        controller.add(AzTilt(8, 0));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(last, isNot(base));
    });

    testWidgets('reduced motion gets a fixed light and no sensor', (
      tester,
    ) async {
      AzLight? last;
      AzTier? tier;
      await pumpBuilder(
        tester,
        reduced: true,
        onBuild: (l, t) {
          last = l;
          tier = t;
        },
      );
      expect(tier, AzTier.still);
      await tester.runAsync(() async {
        controller.add(AzTilt(8, 0));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(last, lightForTime(at(12)));
      expect(controller.hasListener, isFalse);
    });

    testWidgets('Lite tier gets a fixed light and no sensor', (tester) async {
      AzLight? last;
      AzTier? tier;
      await pumpBuilder(
        tester,
        reduced: false,
        override: 'lite',
        onBuild: (l, t) {
          last = l;
          tier = t;
        },
      );
      // Every app starts at Full until the stored choice is read; the sensor is
      // let go in the frame after.
      await tester.pump();
      expect(tier, AzTier.lite);
      expect(last, lightForTime(at(12)));
      expect(controller.hasListener, isFalse);
    });
  });
}

class _FakeTilt implements AzTiltSource {
  _FakeTilt(this.stream);
  @override
  final Stream<AzTilt> stream;
}
