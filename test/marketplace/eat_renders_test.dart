import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String? tier,
  bool reduced = false,
}) async {
  SharedPreferences.setMockInitialValues({
    if (tier != null) 'azaman_visual_tier_override': tier,
  });
  Widget app = MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 360, child: child)),
    ),
  );
  app = MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: app,
  );
  await tester.pumpWidget(tier == null ? app : ProviderScope(child: app));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}

void main() {
  test('section titles map to a dish, unknown words to none', () {
    expect(eatDishKindFor('Jollof & Rice'), EatDishKind.rice);
    expect(eatDishKindFor('From the grill'), EatDishKind.grill);
    expect(eatDishKindFor('Soups'), EatDishKind.soup);
    expect(eatDishKindFor('Drinks'), EatDishKind.drink);
    expect(eatDishKindFor('Breakfast'), EatDishKind.breakfast);
    expect(eatDishKindFor('Chef specials'), isNull);
    expect(eatDishAsset(EatDishKind.pizza), endsWith('dish_pizza.webp'));
  });

  test('party size picks the table kinds, unknown picks none', () {
    expect(eatSlotsForParty(2), ['t2a', 't2b']);
    expect(eatSlotsForParty(4), ['t4a', 't4b']);
    expect(eatSlotsForParty(6), ['t6']);
    expect(eatSlotsForParty(9), ['t8']);
    expect(eatSlotsForParty(null), isEmpty);
    expect(eatSlotsForParty(0), isEmpty);
    expect(eatTableKindWords(null), '—');
  });

  testWidgets('dining room says what seats the party, "—" when unknown', (
    tester,
  ) async {
    await _pump(tester, const EatDiningRoom(partySize: 4));
    expect(find.text('A four-seat table seats 4'), findsOneWidget);
    expect(find.byKey(const ValueKey('eat-dining-room')), findsOneWidget);
    await _pump(tester, const EatDiningRoom(partySize: null));
    expect(find.text('Tables: —'), findsOneWidget);
  });

  testWidgets('dining room and dish hero build on every tier', (tester) async {
    for (final tier in ['full', 'lite', 'still']) {
      await _pump(
        tester,
        const Column(
          children: [
            EatDiningRoom(partySize: 2),
            EatDishHero(kind: EatDishKind.rice),
          ],
        ),
        tier: tier,
      );
      expect(find.byKey(const ValueKey('eat-dish-rice')), findsOneWidget);
    }
  });

  testWidgets('reduced motion stops the steam and the pulse', (tester) async {
    await _pump(
      tester,
      const EatDishHero(kind: EatDishKind.soup),
      tier: 'full',
      reduced: true,
    );
    // Nothing repeats: the frame queue empties.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  });

  testWidgets('a dish hero names the kind of food for screen readers', (
    tester,
  ) async {
    final h = tester.ensureSemantics();
    await _pump(tester, const EatDishHero(kind: EatDishKind.burger));
    expect(find.bySemanticsLabel('Illustration of a burger'), findsOneWidget);
    h.dispose();
  });
}
