import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AzTier resolve({
  AzTierOverride o = AzTierOverride.auto,
  AzTier? b = AzTier.full,
  bool rm = false,
  bool lp = false,
}) => resolveAzTier(override: o, benchmark: b, reducedMotion: rm, lowPower: lp);

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('resolveAzTier', () {
    test('auto follows what the frames said', () {
      expect(resolve(b: AzTier.full), AzTier.full);
      expect(resolve(b: AzTier.lite), AzTier.lite);
    });
    test('a phone that was not judged yet is Full', () {
      expect(resolve(b: null), AzTier.full);
    });
    test('reduced motion forces Still, even over an explicit Full', () {
      expect(resolve(rm: true), AzTier.still);
      expect(resolve(rm: true, o: AzTierOverride.full), AzTier.still);
      expect(resolve(rm: true, o: AzTierOverride.lite), AzTier.still);
    });
    test('low power downgrades auto Full to Lite only', () {
      expect(resolve(lp: true, b: AzTier.full), AzTier.lite);
      expect(resolve(lp: true, b: AzTier.lite), AzTier.lite);
    });
    test('an explicit override beats the benchmark and low power', () {
      expect(resolve(o: AzTierOverride.full, b: AzTier.lite), AzTier.full);
      expect(resolve(o: AzTierOverride.full, lp: true), AzTier.full);
      expect(resolve(o: AzTierOverride.lite), AzTier.lite);
      expect(resolve(o: AzTierOverride.still), AzTier.still);
    });
  });

  group('AzTierOverride.parse', () {
    test('known, unknown and missing values', () {
      expect(AzTierOverride.parse('full'), AzTierOverride.full);
      expect(AzTierOverride.parse('lite'), AzTierOverride.lite);
      expect(AzTierOverride.parse('still'), AzTierOverride.still);
      expect(AzTierOverride.parse('auto'), AzTierOverride.auto);
      expect(AzTierOverride.parse('nonsense'), AzTierOverride.auto);
      expect(AzTierOverride.parse(null), AzTierOverride.auto);
    });
  });

  group('AzTierController', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a new install starts at Full and stays there', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(azTierControllerProvider).override, AzTierOverride.full);
      expect(c.read(azBaseTierProvider), AzTier.full);
      await settle();
      expect(c.read(azBaseTierProvider), AzTier.full);
      expect(c.read(azTierControllerProvider).override, AzTierOverride.full);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(AzTierStore.overrideKey), isFalse);
      expect(prefs.containsKey(SensoryProvider.kReduceOverride), isFalse);
    });

    test('Lite from the old guess at the first launch is forgotten', () async {
      SharedPreferences.setMockInitialValues({
        'azaman_visual_tier_benchmark': 'lite',
        'azaman_visual_tier_slow_launches': 2,
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(azTierControllerProvider);
      await settle();
      expect(c.read(azBaseTierProvider), AzTier.full);
    });

    test('frames are not judged while the opening plays', () async {
      AzSensory.opening.value = true;
      addTearDown(() => AzSensory.opening.value = false);
      var watching = 0;
      final c = ProviderContainer(
        overrides: [
          azFrameWatcherProvider.overrideWithValue((_) => watching++),
        ],
      );
      addTearDown(c.dispose);
      c.read(azTierControllerProvider);
      await settle();
      expect(watching, 0);
      AzSensory.opening.value = false;
      expect(watching, 1);
      AzSensory.opening.value = true;
      AzSensory.opening.value = false;
      expect(watching, 1);
    });

    test('the override is stored under azaman_visual_tier_override', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(azTierControllerProvider);
      await settle();
      await c
          .read(azTierControllerProvider.notifier)
          .setOverride(AzTierOverride.still);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('azaman_visual_tier_override'), 'still');
      expect(c.read(azBaseTierProvider), AzTier.still);
    });

    test('a stored override is read on start', () async {
      SharedPreferences.setMockInitialValues({
        'azaman_visual_tier_override': 'lite',
        AzTierStore.benchmarkKey: 'full',
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(azTierControllerProvider);
      await settle();
      expect(c.read(azTierControllerProvider).override, AzTierOverride.lite);
      expect(c.read(azBaseTierProvider), AzTier.lite);
    });

    test('low power downgrades an auto Full tier', () async {
      SharedPreferences.setMockInitialValues({
        AzTierStore.overrideKey: 'auto',
        AzTierStore.benchmarkKey: 'full',
      });
      final c = ProviderContainer(
        overrides: [azLowPowerProvider.overrideWithValue(true)],
      );
      addTearDown(c.dispose);
      c.read(azTierControllerProvider);
      await settle();
      expect(c.read(azBaseTierProvider), AzTier.lite);
    });

    test('a choice made during an initial read wins', () async {
      SharedPreferences.setMockInitialValues({AzTierStore.overrideKey: 'lite'});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c
          .read(azTierControllerProvider.notifier)
          .setOverride(AzTierOverride.full);
      await settle();
      expect(c.read(azTierControllerProvider).override, AzTierOverride.full);
      expect(c.read(azBaseTierProvider), AzTier.full);
    });
  });

  group('AzTierBuilder', () {
    setUp(
      () => SharedPreferences.setMockInitialValues({
        AzTierStore.benchmarkKey: 'full',
      }),
    );

    Future<AzTier> tierUnder(
      WidgetTester tester, {
      required bool disableAnimations,
    }) async {
      AzTier? seen;
      await tester.pumpWidget(
        ProviderScope(
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: AzTierBuilder(
                builder: (context, tier) {
                  seen = tier;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(settle);
      await tester.pump();
      return seen!;
    }

    testWidgets('gives Full when nothing limits it', (tester) async {
      expect(await tierUnder(tester, disableAnimations: false), AzTier.full);
    });

    testWidgets('gives Still under reduced motion', (tester) async {
      expect(await tierUnder(tester, disableAnimations: true), AzTier.still);
    });
  });
}
