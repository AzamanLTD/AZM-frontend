// Serve yourself: the restaurant's sections as tables, its dishes as plates.
// One plate is in front and is put together with the restaurant's own
// choices; the cedi price follows; it goes into the real basket. Required
// choices are asked for, never skipped; a dish that can't be ordered stays
// on the table and says why. Every tier works with the buttons alone.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serve_yourself.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/utils/az_money.dart';

final _lunch = DateTime(2026, 12, 7, 12, 40);

const _variants = [
  {'id': 's', 'name': 'Small', 'priceDelta': 0, 'priceDeltaGhs': '0.00'},
  {'id': 'l', 'name': 'Large', 'priceDelta': 1, 'priceDeltaGhs': '15.00'},
];

const _groups = [
  {
    'id': 'side',
    'name': 'Side',
    'required': true,
    'maxSelection': 1,
    'options': [
      {'id': 'plantain', 'name': 'Plantain', 'priceDelta': 0},
      {'id': 'salad', 'name': 'Salad', 'priceDelta': 0},
    ],
  },
  {
    'id': 'extras',
    'name': 'Extras',
    'maxSelection': 2,
    'options': [
      {'id': 'egg', 'name': 'Egg', 'priceDelta': 1, 'priceDeltaGhs': '5.00'},
      {'id': 'fish', 'name': 'Fish', 'priceDelta': 1, 'priceDeltaGhs': '10.00'},
      {'id': 'meat', 'name': 'Meat', 'priceDelta': 1, 'priceDeltaGhs': '12.00'},
    ],
  },
];

Map<String, dynamic> _json(
  String id, {
  String? ghs = '50.00',
  bool soldOut = false,
  bool choices = false,
}) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': 'Dish $id',
  'slug': id,
  'priceGhs': ghs,
  'isActive': true,
  'soldOut': soldOut,
  if (choices) 'variants': _variants,
  if (choices) 'modifierGroups': _groups,
};

final _jollof = _json('jollof', choices: true);
final _waakye = _json('waakye');
final _fufu = _json('fufu', soldOut: true);
final _noPrice = _json('mystery', ghs: null);
final _sobolo = _json('sobolo', ghs: '15.00');

CatalogSection _section(
  String id,
  String name,
  int order,
  List<Map<String, dynamic>> dishes, {
  String? from,
  String? to,
}) => CatalogSection(
  id: id,
  businessProfileId: 'biz-1',
  name: name,
  displayOrder: order,
  availableFrom: from,
  availableTo: to,
  isActive: true,
  products: [for (final d in dishes) BusinessProduct.fromJson(d)],
);

EatMenuData _data() => EatMenuData.of(
  MenuDocument.build(
    sections: [
      _section(
        'grill',
        'Evening grill',
        1,
        [_json('kebab')],
        from: '17:00',
        to: '22:00',
      ),
      _section('mains', 'Mains', 2, [_fufu, _jollof, _waakye, _noPrice]),
      _section('drinks', 'Drinks', 3, [_sobolo]),
    ],
    uncategorised: const [],
    dishesById: const {},
    now: _lunch,
  ),
);

final _business = BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': 'BIZ-1',
  'businessName': 'Chop Bar',
  'category': 'FOOD_BEVERAGE',
});

final _serving = EatServingState.of(
  menu: MenuDocument.empty,
  location: null,
  now: _lunch,
);

final _tab = DineInTab.fromJson({
  'id': 'tab-1',
  'status': 'OPEN',
  'openedAt': '2026-12-07T12:05:00Z',
  'currency': 'GHS',
  'subtotalGhs': '150.00',
  'taxTotalGhs': '0.00',
  'tipGhs': '0.00',
  'grandTotalGhs': '150.00',
  'businessProfile': {
    'id': 'biz-1',
    'bizId': 'BIZ-1',
    'businessName': 'Chop Bar',
  },
  'table': {'id': 't-4', 'label': '4'},
  'items': const [],
});

String _g(String v) => AzMoney.ghsExact(v)!;

EatPageConfig _config(
  WidgetRef ref, {
  RestaurantOrderMode mode = RestaurantOrderMode.takeaway,
  DineInTab? tab,
}) => EatPageConfig(
  business: _business,
  data: _data(),
  serving: _serving,
  ordering: EatOrdering(
    ref: ref,
    business: _business,
    dishes: const {},
    mode: mode,
    colors: ThemeProvider.getColors(AzamanTheme.light),
    tab: tab,
  ),
  mode: mode,
  onMode: (_) {},
  tab: tab,
);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  String? tier = 'lite',
  bool reduced = false,
  String? sectionId,
  Size size = const Size(390, 844),
  double textScale = 1,
  Future<Map<String, dynamic>> Function()? products,
  RestaurantOrderMode mode = RestaurantOrderMode.takeaway,
  DineInTab? tab,
  Widget Function(EatPageConfig config)? child,
}) async {
  SharedPreferences.setMockInitialValues({
    if (tier != null) 'azaman_visual_tier_override': tier,
  });
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      storefrontProductsProvider.overrideWith(
        (ref, id) => products != null
            ? products()
            : Future.value({
                'products': [_fufu, _jollof, _waakye, _noPrice, _sobolo],
              }),
      ),
      myDineInTabsProvider.overrideWith((ref) async => [?tab]),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(textScale),
          ),
          child: app!,
        ),
        home: Consumer(
          builder: (context, ref, _) {
            final config = _config(ref, mode: mode, tab: tab);
            return child?.call(config) ??
                EatServeYourself(config: config, sectionId: sectionId);
          },
        ),
      ),
    ),
  );
  // The stored tier is read off the frame.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
  return container;
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a merchant photo keeps its frame and cutouts stand on the table',
    (tester) async {
      Future<void> serve(Map<String, dynamic> media) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Center(
                child: EatPlate(
                  product: BusinessProduct.fromJson({..._sobolo, ...media}),
                  icon: Icons.local_drink,
                  colors: ThemeProvider.getColors(AzamanTheme.light),
                  diameter: 160,
                ),
              ),
            ),
          ),
        );
      }

      await serve({
        'imageUrls': ['https://example.org/drink.jpg'],
      });
      expect(
        find.byKey(const ValueKey('serve-merchant-photo')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('serve-table-base')), findsNothing);
      await serve({
        'imageUrls': ['https://example.org/drink.jpg'],
        'media': {'cutoutUrl': 'https://example.org/drink.png'},
      });
      expect(find.byKey(const ValueKey('serve-merchant-photo')), findsNothing);
      expect(find.byKey(const ValueKey('serve-table-base')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('EatPlateChoice', () {
    final dish = RestaurantDish.fromJson(_jollof);

    test('asks for the size, then the required group, then nothing', () {
      final choice = EatPlateChoice();
      expect(choice.missing(dish), eatSizeGroupId);
      choice.size = 'Small';
      expect(choice.missing(dish), 'side');
      expect(choice.toggle(dish.optionGroups.first, 'salad'), isTrue);
      expect(choice.missing(dish), isNull);
      expect(EatPlateChoice().missing(null), isNull);
    });

    test('a required single choice swaps and never empties', () {
      final side = dish.optionGroups.first;
      final choice = EatPlateChoice()..toggle(side, 'salad');
      expect(choice.toggle(side, 'salad'), isFalse);
      expect(choice.toggle(side, 'plantain'), isTrue);
      expect(choice.options['side'], {'plantain'});
    });

    test('a group stops at its limit', () {
      final extras = dish.optionGroups.last;
      final choice = EatPlateChoice()
        ..toggle(extras, 'egg')
        ..toggle(extras, 'fish');
      expect(choice.toggle(extras, 'meat'), isFalse);
      expect(choice.options['extras'], {'egg', 'fish'});
      expect(choice.toggle(extras, 'egg'), isTrue);
      expect(choice.toggle(extras, 'meat'), isTrue);
    });
  });

  test('only dishes with a price that can be ordered now count', () {
    expect(
      [for (final d in eatDishesNow(_data())) d.$1.id],
      ['jollof', 'waakye', 'sobolo'],
    );
  });

  testWidgets('opens on what is being served, past a sold-out dish', (
    tester,
  ) async {
    await _pump(tester);
    expect(_text(tester, 'serve-dish-name'), 'Dish jollof');
    expect(find.text('2 of 4 · See all'), findsOneWidget);
    expect(_text(tester, 'serve-dish-price'), 'From ${_g('50.00')}');
  });

  testWidgets('puts a dish together and on the real basket', (tester) async {
    final container = await _pump(tester);
    // The button asks for what is missing instead of adding.
    expect(find.text('Choose: size'), findsOneWidget);
    await _tap(tester, 'serve-put');
    expect(container.read(cartProvider).isEmpty, isTrue);

    await _tap(tester, 'serve-size-l');
    expect(find.text('Choose: Side'), findsOneWidget);
    await _tap(tester, 'serve-option-side-salad');
    await _tap(tester, 'serve-option-extras-egg');
    await _tap(tester, 'serve-qty-more');
    expect(_text(tester, 'serve-dish-price'), _g('70.00'));
    expect(find.text('Put on tray · ${_g('140.00')}'), findsOneWidget);

    await _tap(tester, 'serve-put');
    final line = container.read(cartProvider).items.single;
    expect(line.productId, 'jollof');
    expect(line.quantity, 2);
    expect(line.unitPriceGhs, '70.00');
    expect(line.variants, {'size': 'Large', 'Side': 'Salad', 'Extras': 'Egg'});
    expect(find.text('2 on your tray'), findsOneWidget);
    expect(_text(tester, 'serve-qty'), '1');
  });

  testWidgets('turning the table away and back keeps the choices', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, 'serve-size-l');
    await _tap(tester, 'serve-next');
    expect(_text(tester, 'serve-dish-name'), 'Dish waakye');
    expect(find.text('Put on tray · ${_g('50.00')}'), findsOneWidget);
    await _tap(tester, 'serve-prev');
    expect(_text(tester, 'serve-dish-name'), 'Dish jollof');
    expect(find.text('Choose: Side'), findsOneWidget);
  });

  testWidgets('a swipe turns the table; the list goes straight to a dish', (
    tester,
  ) async {
    await _pump(tester);
    await tester.fling(
      find.byKey(const Key('serve-table')),
      const Offset(-160, 0),
      800,
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'serve-dish-name'), 'Dish waakye');
    await _tap(tester, 'serve-see-all');
    await tester.tap(find.byKey(const Key('serve-pick-fufu')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'serve-dish-name'), 'Dish fufu');
  });

  testWidgets('sold out, not served now and unpriced dishes do not add', (
    tester,
  ) async {
    await _pump(tester);
    FilledButton button() =>
        tester.widget<FilledButton>(find.byKey(const Key('serve-put')));

    await _tap(tester, 'serve-prev');
    expect(_text(tester, 'serve-dish-price'), 'Sold out today');
    expect(button().onPressed, isNull);

    await _tap(tester, 'serve-section-grill');
    expect(_text(tester, 'serve-dish-price'), 'Served 17:00 – 22:00');
    expect(button().onPressed, isNull);

    await _tap(tester, 'serve-section-mains');
    await _tap(tester, 'serve-next');
    await _tap(tester, 'serve-next');
    expect(_text(tester, 'serve-dish-price'), 'Price unavailable');
    expect(button().onPressed, isNull);
  });

  testWidgets('a dish whose choices have not loaded waits, then can retry', (
    tester,
  ) async {
    var calls = 0;
    final first = Completer<Map<String, dynamic>>();
    final container = await _pump(
      tester,
      products: () => calls++ == 0
          ? first.future
          : Future.value({
              'products': [_jollof],
            }),
    );
    expect(find.text('Loading its choices'), findsOneWidget);
    first.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    await _tap(tester, 'serve-put');
    expect(calls, 2);
    expect(find.text('Choose: size'), findsOneWidget);
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  testWidgets('the tray changes the basket and says how payment works', (
    tester,
  ) async {
    final container = await _pump(tester, sectionId: 'drinks');
    expect(_text(tester, 'serve-dish-name'), 'Dish sobolo');
    expect(find.text('Your tray is empty'), findsOneWidget);
    await _tap(tester, 'serve-put');
    await _tap(tester, 'serve-tray');
    expect(find.textContaining('outside Azaman'), findsOneWidget);
    expect(find.text('Review order · ${_g('15.00')}'), findsOneWidget);
    await _tap(tester, 'serve-line-qty-sobolo-more');
    expect(container.read(cartProvider).itemCount, 2);
    expect(find.text('Review order · ${_g('30.00')}'), findsOneWidget);
    await _tap(tester, 'serve-line-qty-sobolo-less');
    await _tap(tester, 'serve-line-qty-sobolo-less');
    expect(container.read(cartProvider).isEmpty, isTrue);
    expect(find.byKey(const Key('serve-review')), findsNothing);
  });

  testWidgets('at a table the foot is the bill and the kitchen is named', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      sectionId: 'drinks',
      mode: RestaurantOrderMode.dineIn,
      tab: _tab,
    );
    expect(find.text('Serve yourself · Table 4'), findsOneWidget);
    expect(find.byKey(const Key('serve-bill')), findsOneWidget);
    expect(find.byKey(const Key('serve-tray')), findsNothing);
    expect(find.text('Send to the kitchen · ${_g('15.00')}'), findsOneWidget);
    await _tap(tester, 'serve-put');
    // Nothing is sent before the customer confirms.
    expect(find.byKey(const Key('eat-send-to-table')), findsOneWidget);
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  group('tiers', () {
    testWidgets('Full carries the plate to the tray, then rests', (
      tester,
    ) async {
      await _pump(tester, tier: 'full', sectionId: 'drinks');
      await tester.tap(find.byKey(const Key('serve-put')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('serve-flying-plate')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('serve-flying-plate')), findsNothing);
    });

    testWidgets('Lite adds with no flight', (tester) async {
      await _pump(tester, sectionId: 'drinks');
      await tester.tap(find.byKey(const Key('serve-put')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('serve-flying-plate')), findsNothing);
      await tester.pumpAndSettle();
    });

    for (final (name, tier, reduced) in [
      ('Still', 'still', false),
      ('reduced motion over Full', 'full', true),
    ]) {
      testWidgets('$name swaps plates with the buttons, no sliding', (
        tester,
      ) async {
        await _pump(tester, tier: tier, reduced: reduced);
        expect(find.byKey(const Key('serve-table')), findsNothing);
        await _tap(tester, 'serve-next');
        expect(_text(tester, 'serve-dish-name'), 'Dish waakye');
        await _tap(tester, 'serve-put');
        expect(find.byKey(const Key('serve-flying-plate')), findsNothing);
        expect(find.text('1 on your tray'), findsOneWidget);
      });
    }
  });

  testWidgets('controls are at least 48dp', (tester) async {
    await _pump(tester);
    for (final key in [
      'serve-close',
      'serve-prev',
      'serve-next',
      'serve-see-all',
      'serve-section-mains',
      'serve-size-s',
      'serve-option-side-salad',
      'serve-qty-more',
      'serve-put',
      'serve-tray',
    ]) {
      final size = tester.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
  });

  testWidgets('a small phone with large text lays out without overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 640), textScale: 1.6);
    await _tap(tester, 'serve-option-extras-egg');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the store page opens it, from the card and from a section', (
    tester,
  ) async {
    final controller = EatMenuController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      size: const Size(390, 2400),
      child: (config) => Scaffold(
        body: CustomScrollView(
          controller: controller.scrollController,
          slivers: eatMenuSlivers(
            config: config,
            controller: controller,
            colors: ThemeProvider.getColors(AzamanTheme.light),
          ),
        ),
      ),
    );
    expect(find.text('3 dishes you can order now'), findsOneWidget);
    await _tap(tester, 'eat-serve-yourself');
    expect(_text(tester, 'serve-dish-name'), 'Dish jollof');
    await _tap(tester, 'serve-close');
    await _tap(tester, 'eat-section-drinks');
    expect(_text(tester, 'serve-dish-name'), 'Dish sobolo');
  });
}
