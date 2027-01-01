// The menu book: the restaurant's sections become printed pages (photo and
// words on a section's first page, long sections run on), the contents and
// the index jump to a section, one tap adds a dish exactly as on the store
// page, and a dish that can't be ordered now stays printed with the reason.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_book.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/visual/az_tier.dart';

final _lunch = DateTime(2026, 12, 7, 12, 40);

BusinessProduct _dish(
  String id, {
  bool soldOut = false,
  int orders = 0,
  String? image,
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'biz-1',
  'name': 'Dish $id',
  'slug': id,
  'description': 'Slow-cooked, served with pepper',
  'priceUsdc': 3.25,
  'priceGhs': '50.00',
  'isActive': true,
  'soldOut': soldOut,
  'totalOrders': orders,
  'imageUrls': ?image == null ? null : [image],
});

CatalogSection _section(
  String id,
  String name,
  List<BusinessProduct> products, {
  String? from,
  String? to,
  String? description,
  String? imageUrl,
}) => CatalogSection(
  id: id,
  businessProfileId: 'biz-1',
  name: name,
  description: description,
  imageUrl: imageUrl,
  displayOrder: 0,
  availableFrom: from,
  availableTo: to,
  isActive: true,
  products: products,
);

EatMenuData _data() => EatMenuData.of(
  MenuDocument.build(
    sections: [
      _section('mains', 'Mains', [
        for (var i = 1; i <= 7; i++) _dish('m$i', orders: 5),
      ], description: 'From the charcoal grill'),
      _section('drinks', 'Drinks', [_dish('d1'), _dish('d2', soldOut: true)]),
      _section('break', 'Breakfast', [_dish('b1')], from: '06:00', to: '10:00'),
    ],
    uncategorised: const [],
    dishesById: const {},
    now: _lunch,
  ),
);

void main() {
  group('pages', () {
    test(
      'sections become pages; long ones run on; most ordered is left out',
      () {
        final data = _data();
        expect(data.sections.first.id, eatMostOrderedId);
        final pages = EatBookPage.of(data);
        expect(
          [
            for (final p in pages)
              '${p.section.id}:${p.items.length}:${p.first}',
          ],
          ['mains:3:true', 'mains:4:false', 'drinks:2:true', 'break:1:true'],
        );
        expect(pages.first.section.description, 'From the charcoal grill');
      },
    );

    test('a section\'s photo is its own, else its first dish photo', () {
      final own = EatMenuData.of(
        MenuDocument.build(
          sections: [
            _section('a', 'A', [
              _dish('1', image: 'https://x/dish.jpg'),
            ], imageUrl: 'https://x/section.jpg'),
            _section('b', 'B', [
              _dish('2'),
              _dish('3', image: 'https://x/3.jpg'),
            ]),
            _section('c', 'C', [_dish('4')]),
          ],
          uncategorised: const [],
          dishesById: const {},
          now: _lunch,
        ),
      ).sections;
      expect(eatSectionPhoto(own[0]), 'https://x/section.jpg');
      expect(eatSectionPhoto(own[1]), 'https://x/3.jpg');
      expect(eatSectionPhoto(own[2]), isNull);
    });
  });

  group('the book', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<ProviderContainer> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          storefrontExperienceProvider.overrideWith((ref, id) async => null),
          storeFulfilmentOptionsProvider.overrideWith(
            (ref, id) async => const ShopFulfilmentOptions(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final business = BusinessProfile.fromJson({
        'id': 'biz-1',
        'bizId': 'BIZ-1',
        'businessName': 'Chop Bar',
        'category': 'FOOD_BEVERAGE',
      });
      final colors = ThemeProvider.getColors(AzamanTheme.light);
      final data = _data();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => EatMenuBook(
                config: EatPageConfig(
                  business: business,
                  data: data,
                  serving: EatServingState.of(
                    menu: MenuDocument.build(
                      sections: const [],
                      uncategorised: const [],
                      dishesById: const {},
                      now: _lunch,
                    ),
                    location: null,
                    now: _lunch,
                  ),
                  ordering: EatOrdering(
                    ref: ref,
                    business: business,
                    dishes: const {},
                    mode: RestaurantOrderMode.takeaway,
                    colors: colors,
                  ),
                  mode: RestaurantOrderMode.takeaway,
                  onMode: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return container;
    }

    testWidgets(
      'the index shares the restaurant pills and follows a contents jump',
      (tester) async {
        await pump(tester);
        final cover = find.byKey(const Key('eat-book-tab-cover'));
        expect(tester.getSize(cover).height, greaterThanOrEqualTo(48));
        await tester.tap(find.byKey(const Key('eat-book-contents-break')));
        await tester.pumpAndSettle();
        final tab = find.byKey(const Key('eat-book-tab-break'));
        expect(tab.hitTestable(), findsOneWidget);
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
        expect(tester.widget<EatSectionPill>(tab).selected, isTrue);
        expect(
          find.byKey(const ValueKey('eat-category-disc-break')),
          findsOneWidget,
        );
        await tester.ensureVisible(cover);
        await tester.tap(cover);
        await tester.pumpAndSettle();
        expect(tester.widget<EatSectionPill>(tab).selected, isFalse);
        expect(
          find.byKey(const Key('eat-book-contents-break')).hitTestable(),
          findsOneWidget,
        );
      },
    );

    testWidgets('Lite keeps the index usable without tilting the page', (
      tester,
    ) async {
      final container = await pump(tester);
      final motion = container.read(azTierControllerProvider.notifier);
      final prior = container.read(azTierControllerProvider).override;
      try {
        await motion.setOverride(AzTierOverride.lite);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('eat-book-leaf-tilt')), findsNothing);
        await tester.tap(find.byKey(const Key('eat-book-contents-drinks')));
        await tester.pumpAndSettle();
        expect(find.text('Page 3 of 4'), findsOneWidget);
        expect(
          find.byKey(const Key('eat-book-tab-drinks')).hitTestable(),
          findsOneWidget,
        );
      } finally {
        await motion.setOverride(prior);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the cover lists the contents; a section opens on its page', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Chop Bar'), findsWidgets);
      expect(find.byKey(const Key('eat-book-leaf-tilt')), findsWidgets);
      expect(find.byKey(const Key('eat-book-contents-drinks')), findsOneWidget);
      expect(
        find.byKey(const Key('eat-book-contents-__most_ordered')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('eat-book-contents-drinks')));
      await tester.pumpAndSettle();
      expect(find.text('Page 3 of 4'), findsOneWidget);
      expect(find.byKey(const Key('eat-book-dish-d1')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('eat-book-tab-mains')));
      await tester.tap(find.byKey(const Key('eat-book-tab-mains')));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 4'), findsOneWidget);
      expect(find.text('From the charcoal grill'), findsOneWidget);

      await tester.tap(find.byKey(const Key('eat-book-next')));
      await tester.pumpAndSettle();
      expect(find.text('Mains, continued'), findsOneWidget);
    });

    testWidgets('one tap adds; the bar then shows the basket in cedi', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('eat-book-tab-mains')));
      await tester.tap(find.byKey(const Key('eat-book-tab-mains')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('eat-book-dish-m1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('eat-book-dish-m1')));
      await tester.pump();
      final cart = container.read(cartProvider);
      expect(cart.businessProfileId, 'biz-1');
      expect(cart.items.single.quantity, 2);
      expect(find.text('2 in basket · GH₵ 100.00'), findsOneWidget);
    });

    testWidgets('the basket opens over the current page and returns to it', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const Key('eat-book-contents-drinks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('eat-book-dish-d1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('eat-book-basket')));
      await tester.pumpAndSettle();
      final bag = tester.widget<CartScreen>(find.byType(CartScreen));
      expect(bag.fromFloatingBag, isTrue);
      expect(bag.external, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CartScreen), findsNothing);
      expect(
        find.byKey(const Key('eat-book-dish-d1')).hitTestable(),
        findsOneWidget,
      );
      expect(container.read(cartProvider).items.single.productId, 'd1');
    });

    testWidgets('sold out and not-now dishes stay printed and do not add', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('eat-book-tab-drinks')));
      await tester.tap(find.byKey(const Key('eat-book-tab-drinks')));
      await tester.pumpAndSettle();
      expect(find.text('Sold out'), findsOneWidget);
      await tester.tap(find.byKey(const Key('eat-book-dish-d2')));
      await tester.pump();
      expect(container.read(cartProvider).isEmpty, isTrue);

      await tester.ensureVisible(find.byKey(const Key('eat-book-tab-break')));
      await tester.tap(find.byKey(const Key('eat-book-tab-break')));
      await tester.pumpAndSettle();
      expect(find.text('From 06:00'), findsWidgets);
      await tester.tap(find.byKey(const Key('eat-book-dish-b1')));
      await tester.pump();
      expect(container.read(cartProvider).isEmpty, isTrue);
    });

    testWidgets('reduced motion: jumps are instant and pages lie flat', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pump(tester);
      await tester.tap(find.byKey(const Key('eat-book-contents-break')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Page 4 of 4'), findsOneWidget);
      expect(find.byKey(const Key('eat-book-leaf-tilt')), findsNothing);
    });
  });
}
