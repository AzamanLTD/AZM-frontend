import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_motion_host.dart';
import 'package:azaman/theme/az_opening.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/entry/less_movement_link.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';

/// The owner, 26 Dec 2026: the app must not start on reduced motion, or people
/// miss the first pages and the sign-in as they were designed.
void main() {
  void calm() {
    AzSensory.apply(const SensoryPreferences());
    AzSensory.stillChosen = false;
    AzSensory.opening.value = false;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calm();
  });
  tearDown(calm);

  late AzTier tier;
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, page) => AzMotionHost(child: page!),
          home: Scaffold(
            body: Column(
              children: [
                AzTierBuilder(
                  builder: (context, now) {
                    tier = now;
                    return const SizedBox();
                  },
                ),
                const LessMovementLink(color: Colors.black),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void phone(WidgetTester tester, FakeAccessibilityFeatures asks) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = asks;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  const noAnimations = FakeAccessibilityFeatures(disableAnimations: true);

  for (final (choice, expected) in <(String?, AzTier)>[
    (null, AzTier.full),
    ('auto', AzTier.lite),
    ('full', AzTier.full),
    ('lite', AzTier.lite),
    ('still', AzTier.still),
  ]) {
    testWidgets(
      'the first opening frame honours ${choice ?? 'the Full default'}',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          if (choice != null) AzTierStore.overrideKey: choice,
          AzTierStore.benchmarkKey: 'lite',
        });
        await AzOpening.prepare();
        final seen = <AzTier>[];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              builder: (context, page) => AzMotionHost(child: page!),
              home: AzTierBuilder(
                builder: (_, tier) {
                  seen.add(tier);
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        expect(seen.first, expected);
        await tester.pumpAndSettle();
        expect(seen, everyElement(expected));
      },
    );
  }

  testWidgets('a phone that says nothing sees Full and no extra words', (
    tester,
  ) async {
    await AzOpening.prepare();
    await open(tester);
    expect(tier, AzTier.full);
    expect(find.byKey(const ValueKey('less-movement')), findsNothing);
  });

  testWidgets('an Android phone without animations still sees the opening, '
      'then is followed', (tester) async {
    phone(tester, noAnimations);
    await AzOpening.prepare();
    await open(tester);
    expect(tier, AzTier.full);
    AzOpening.endAtHome();
    await tester.pump();
    expect(tier, AzTier.still);
    // Signing out brings the sign-in page back, moving.
    AzOpening.begin();
    await tester.pump();
    expect(tier, AzTier.full);
  });

  testWidgets('one tap asks for less movement, and it is kept', (tester) async {
    phone(tester, noAnimations);
    await AzOpening.prepare();
    await open(tester);
    await tester.tap(find.text('Less movement'));
    await tester.pumpAndSettle();
    expect(tier, AzTier.still);
    expect(find.text('Show movement'), findsOneWidget);

    // The next cold start knows it before its first frame.
    AzSensory.stillChosen = false;
    AzSensory.apply(const SensoryPreferences());
    await AzOpening.prepare();
    expect(AzSensory.reducesMotion(false), isTrue);

    await tester.tap(find.text('Show movement'));
    await tester.pumpAndSettle();
    expect(tier, AzTier.full);
  });

  testWidgets('an iPhone with Reduce Motion is always followed', (
    tester,
  ) async {
    phone(tester, const FakeAccessibilityFeatures(reduceMotion: true));
    await AzOpening.prepare();
    await open(tester);
    expect(tier, AzTier.still);
    await tester.tap(find.text('Show movement'));
    await tester.pumpAndSettle();
    expect(tier, AzTier.full);
  });

  testWidgets('a phone that changes its mind while the app is open', (
    tester,
  ) async {
    await open(tester);
    expect(tier, AzTier.full);
    phone(tester, const FakeAccessibilityFeatures(reduceMotion: true));
    await tester.pumpAndSettle();
    expect(tier, AzTier.still);
  });

  testWidgets('the opening waits for a card on its way home', (tester) async {
    await AzOpening.prepare();
    await open(tester);
    WelcomeCardFlight.launch(
      overlay: tester.state<NavigatorState>(find.byType(Navigator)).overlay!,
      from: const Rect.fromLTWH(20, 20, 200, 120),
      variant: BalanceCardVariant.night,
      face: const SizedBox(),
    );
    await tester.pump();
    AzOpening.endAtHome();
    expect(AzSensory.opening.value, isTrue);
    WelcomeCardFlight.claim()!.landAt(
      () => const Rect.fromLTWH(40, 300, 300, 180),
      () {},
    );
    await tester.pump();
    await tester.pump(WelcomeCardFlight.travel);
    await tester.pump(const Duration(milliseconds: 50));
    expect(WelcomeCardFlight.travelling.value, isFalse);
    expect(AzSensory.opening.value, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(AzSensory.opening.value, isFalse);
  });
}
