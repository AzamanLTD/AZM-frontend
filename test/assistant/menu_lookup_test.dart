import 'dart:async';
import 'package:azaman/assistant/assistant_actions.dart';
import 'package:azaman/assistant/assistant_sheet.dart';
import 'package:azaman/assistant/menu_lookup.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MenuTarget target({String? branch = 'east'}) => MenuTarget(
  businessId: 'b',
  bizId: 'BIZ-X',
  locationId: branch,
  tableId: null,
  label: 'Kitchen',
  open: (_) => fail('Read only'),
);

Map<String, dynamic> dish({
  String id = 'x',
  String name = 'Chicken fried rice',
  bool sold = false,
}) => {
  'id': id,
  'name': name,
  'businessProfileId': 'b',
  'soldOut': sold,
  'isActive': true,
  'priceGhs': '45.00',
};

Map<String, dynamic> body(Map<String, dynamic> item, {bool? open = true}) => {
  'success': true,
  'locationId': 'east',
  'sections': [
    {
      'businessProfileId': 'b',
      'name': 'Lunch',
      'isActive': true,
      'availableNow': open,
      'products': [item],
    },
  ],
  'uncategorised': [dish(id: 'y', name: 'Light soup')],
};

void main() {
  test('menu names cannot settle dietary restrictions', () {
    for (final input in [
      'no peanuts',
      'peanut allergy',
      'vegetarian fried rice',
      'without chicken',
      'nut-free',
      'does it contain milk?',
    ]) {
      expect(dietaryQuestion(input), isTrue);
    }
    expect(dietaryQuestion('fried rice'), isFalse);
  });
  test('matches words across the menu including items outside sections', () {
    final rows = target().decodeMenu(body(dish()));
    expect(
      searchDishes(rows, dishQuery('Do they have fried rice?')!).single.details,
      contains('45.00'),
    );
    expect(searchDishes(rows, 'rice fried').single.canReview, isTrue);
    expect(searchDishes(rows, 'soup').single.item.name, 'Light soup');
    expect(searchDishes(rows, 'ice'), isEmpty);
    expect(target().samePlace(target(branch: 'west')), isFalse);
  });
  test('wrong restaurant, branch, duplicate or failed read cannot be used', () {
    for (final data in [
      body(dish()..['businessProfileId'] = 'other'),
      body(dish()..['locationId'] = 'west'),
      body(dish(id: 'y')),
      body(dish())..['success'] = false,
      body(dish())..remove('sections'),
      body(dish())..['locationId'] = 'west',
    ]) {
      expect(() => target().decodeMenu(data), throwsFormatException);
    }
  });
  test('sold out, unpriced, unknown and outside hours stay distinct', () {
    final menu = target();
    expect(menu.decodeMenu(body(dish(sold: true))).first.status, 'Sold out');
    expect(
      menu.decodeMenu(body(dish(), open: false)).first.status,
      'Outside serving hours',
    );
    for (final data in [
      body(dish(), open: null),
      body(dish()..remove('soldOut')),
      body(dish()..['isAvailable'] = false),
    ]) {
      expect(menu.decodeMenu(data).first.status, 'Availability unconfirmed');
    }
    final missing = menu.decodeMenu(body(dish()..remove('priceGhs'))).first;
    expect(missing.details, contains('—'));
    expect(missing.canReview, isFalse);
  });

  Future<void> panel(
    WidgetTester t,
    Future<List<MenuHit>> Function() load, {
    void Function(Object?)? result,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async {
                final value = await showModalBottomSheet<Object>(
                  context: c,
                  isScrollControlled: true,
                  builder: (_) => AssistantPanel(
                    page: assistantPageFor('/business/BIZ-X'),
                    tier: AzTier.still,
                    menuLabel: 'Kitchen',
                    loadMenu: load,
                  ),
                );
                result?.call(value);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Do they have fried rice?');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  testWidgets('price or availability changing during review prevents handoff', (
    t,
  ) async {
    int reads = 0;
    await panel(
      t,
      () async => target().decodeMenu(body(dish(sold: ++reads == 2))),
    );
    await t.tap(find.text('Chicken fried rice'));
    await t.pumpAndSettle();
    expect(reads, 2);
    expect(find.textContaining('Sold out'), findsOneWidget);
    expect(find.textContaining('Review dish'), findsNothing);
    expect(find.byType(AssistantPanel), findsOneWidget);
  });
  testWidgets(
    'only an explicit tap and a matching fresh read return the dish',
    (t) async {
      int reads = 0;
      Object? selected;
      await panel(t, () async {
        reads++;
        return target().decodeMenu(body(dish()));
      }, result: (v) => selected = v);
      expect(reads, 1);
      expect(selected, isNull);
      await t.tap(find.text('Chicken fried rice'));
      await t.pumpAndSettle();
      expect(reads, 2);
      expect((selected as MenuHit).item.id, 'x');
    },
  );
  testWidgets('editing the question discards a late result', (t) async {
    final pending = Completer<List<MenuHit>>();
    await panel(t, () => pending.future);
    await t.enterText(find.byType(TextField), 'soup');
    pending.complete(target().decodeMenu(body(dish())));
    await t.pumpAndSettle();
    expect(find.text('Chicken fried rice'), findsNothing);
  });
  testWidgets('failed read never means an empty menu', (t) async {
    await panel(t, () async => throw const FormatException());
    expect(find.textContaining('Could not check'), findsOneWidget);
    expect(find.textContaining('No matching'), findsNothing);
  });

  testWidgets('open results follow sold out, failed refresh and restoration', (
    t,
  ) async {
    int reads = 0;
    await panel(t, () async {
      reads++;
      if (reads == 3) throw const FormatException();
      return target().decodeMenu(body(dish(sold: reads == 2)));
    });
    Future<void> tick() async {
      await t.pump(const Duration(seconds: 30));
      await t.pump();
    }

    expect(find.textContaining('Review dish'), findsOneWidget);
    await tick();
    expect(find.textContaining('Sold out'), findsOneWidget);
    await tick();
    expect(find.textContaining('Could not refresh'), findsOneWidget);
    expect(find.textContaining('Sold out'), findsNothing);
    await tick();
    expect(find.textContaining('Review dish'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'soup');
    await tick();
    expect(reads, 4);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'background pauses and resume rechecks without overlapping requests',
    (t) async {
      final pending = Completer<List<MenuHit>>();
      int reads = 0;
      await panel(t, () async {
        if (++reads > 1) return pending.future;
        return target().decodeMenu(body(dish()));
      });
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 60));
      expect(reads, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 60));
      expect(reads, 2);
      await t.enterText(find.byType(TextField), 'tea');
      pending.complete(target().decodeMenu(body(dish(sold: true))));
      await t.pumpAndSettle();
      expect(find.textContaining('Sold out'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
