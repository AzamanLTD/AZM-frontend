import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/widgets/az_category_pill.dart';
import '../../../support/chat_server_fake.dart' show SignedInMember;
import 'package:azaman/marketplace/experiences/restaurant/eat_visit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_table_join.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/providers/theme_provider.dart';

class _Diner extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

BusinessProduct _dish(
  String id, {
  int? prep,
  bool soldOut = false,
  int orders = 0,
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'biz-1',
  'name': 'Dish $id',
  'slug': id,
  'priceUsdc': 3.25,
  'priceGhs': '50.00',
  'isActive': true,
  'soldOut': soldOut,
  'preparationMins': prep,
  'totalOrders': orders,
});

CatalogSection _section(
  String id,
  String name,
  List<BusinessProduct> products, {
  String? from,
  String? to,
  int order = 0,
}) => CatalogSection(
  id: id,
  businessProfileId: 'biz-1',
  name: name,
  displayOrder: order,
  availableFrom: from,
  availableTo: to,
  isActive: true,
  products: products,
);

BusinessLocation _location(String hours) => BusinessLocation.fromJson({
  'id': 'loc-1',
  'businessProfileId': 'biz-1',
  'label': 'Osu',
  'address': 'Osu',
  'latitude': 0,
  'longitude': 0,
  'isPrimary': true,
  'operatingHours': {
    for (final d in ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']) d: hours,
  },
});

MenuDocument _menu(DateTime now) => MenuDocument.build(
  sections: [
    _section(
      'b',
      'Breakfast',
      [_dish('1', prep: 10)],
      from: '07:00',
      to: '11:00',
      order: 1,
    ),
    _section(
      'l',
      'Lunch',
      [_dish('2', prep: 20), _dish('3', prep: 30, soldOut: true)],
      from: '11:00',
      to: '16:00',
      order: 2,
    ),
    _section('d', 'Drinks', [_dish('4')], order: 3),
  ],
  uncategorised: const [],
  dishesById: const {},
  now: now,
);

void main() {
  final lunchtime = DateTime(2026, 12, 7, 12, 40);

  group('EatServingState', () {
    test('names the section being served and when it ends', () {
      final state = EatServingState.of(
        menu: _menu(lunchtime),
        location: _location('07:00-22:00'),
        now: lunchtime,
      );
      expect(state.headline, 'Lunch');
      expect(state.detail, 'until 16:00 · food in about 20 min');
    });

    test('a closed restaurant says so, with today\'s hours', () {
      final late = DateTime(2026, 12, 7, 23, 30);
      final state = EatServingState.of(
        menu: _menu(late),
        location: _location('07:00-22:00'),
        now: late,
      );
      expect(state.headline, 'Closed');
      expect(state.detail, 'Today 07:00 – 22:00');
    });

    test('no prep times and no hours means no invented detail', () {
      final menu = MenuDocument.build(
        sections: [
          _section('d', 'Drinks', [_dish('4')]),
        ],
        uncategorised: const [],
        dishesById: const {},
        now: lunchtime,
      );
      final state = EatServingState.of(
        menu: menu,
        location: null,
        now: lunchtime,
      );
      expect(state.headline, 'Menu');
      expect(state.detail, isNull);
    });
  });

  group('MenuDocument', () {
    test('a sold-out dish stays on the menu, marked, and not orderable', () {
      final item = _menu(lunchtime).byId('3')!;
      expect(item.availableNow, isFalse);
      expect(item.unavailableReason('11:00 – 16:00'), 'Sold out today');
    });

    test('a dish outside its serving window says when it is served', () {
      final item = _menu(lunchtime).byId('1')!;
      expect(item.availableNow, isFalse);
      expect(item.unavailableReason('07:00 – 11:00'), 'Served 07:00 – 11:00');
    });

    test('counts sold-out dishes per section', () {
      final lunch = _menu(lunchtime).chapters.firstWhere((c) => c.id == 'l');
      expect(lunch.soldOutCount, 1);
      expect(lunch.servingNow, isTrue);
    });
  });

  group('section icons', () {
    test('match whole words, so "Steaks" is meat and not tea', () {
      expect(eatSectionIcon('Steaks'), HugeIconsStroke.steak);
      expect(eatSectionIcon('Tea & coffee'), HugeIconsStroke.coffee02);
      expect(eatSectionIcon('Breakfast'), HugeIconsStroke.sun03);
      expect(eatSectionIcon('Grills'), HugeIconsStroke.bbqGrill);
      expect(eatSectionIcon('Chef\'s table'), HugeIconsStroke.spoonAndFork);
      expect(eatSectionIcon('', id: eatMostOrderedId), HugeIconsStroke.fire02);
    });
  });

  group('EatMenuData', () {
    MenuDocument menuWith(List<BusinessProduct> lunch) => MenuDocument.build(
      sections: [
        _section(
          'b',
          'Breakfast',
          [_dish('1', orders: 900)],
          from: '07:00',
          to: '11:00',
          order: 1,
        ),
        _section('l', 'Lunch', lunch, from: '11:00', to: '16:00', order: 2),
      ],
      uncategorised: const [],
      dishesById: const {},
      now: lunchtime,
    );

    test('leads with the most ordered dishes that can be ordered now', () {
      final data = EatMenuData.of(
        menuWith([
          _dish('2', orders: 40),
          _dish('3', orders: 340),
          _dish('4', orders: 120),
          _dish('5', orders: 500, soldOut: true),
        ]),
      );
      final top = data.sections.first;
      expect(top.id, eatMostOrderedId);
      expect(top.caption, 'Available now');
      // Breakfast's 900 orders and the sold-out dish are left out.
      expect([for (final i in top.items) i.id], ['3', '4', '2']);
    });

    test('no most-ordered row without three real ordered dishes', () {
      final data = EatMenuData.of(
        menuWith([_dish('2', orders: 40), _dish('3'), _dish('4', orders: 2)]),
      );
      expect(data.sections.map((s) => s.id), ['b', 'l']);
    });

    test('captions and short tile tags say when a section is served', () {
      final data = EatMenuData.of(
        menuWith([_dish('2'), _dish('3', soldOut: true)]),
      );
      final breakfast = data.sections.firstWhere((s) => s.id == 'b');
      final lunch = data.sections.firstWhere((s) => s.id == 'l');
      expect(breakfast.caption, 'From 07:00');
      expect(lunch.caption, 'Now · until 16:00');
      expect(breakfast.tileTag(breakfast.items.single), 'From 07:00');
      expect(lunch.tileTag(lunch.items.last), 'Sold out');
      expect(lunch.tileTag(lunch.items.first), isNull);
    });
  });

  group('table codes', () {
    const token = 'k3Jd9_xQ-7pLm2Rt8vWy4ZaB';
    test('reads the printed link and the app link', () {
      expect(eatTableToken('https://azaman.tech/t/$token'), token);
      expect(eatTableToken('https://azaman.me/t/$token'), token);
      expect(eatTableToken('https://www.azaman.me/t/$token'), token);
      // Codes printed before 24 Dec 2026.
      expect(eatTableToken('https://azaman.app/t/$token'), token);
      expect(eatTableToken('azaman://table/$token'), token);
    });

    test('refuses anything that is not an Azaman table code', () {
      expect(eatTableToken('https://evil.example/t/$token'), isNull);
      expect(eatTableToken('https://azaman.app/pay/$token'), isNull);
      expect(eatTableToken('https://azaman.app/t/short'), isNull);
      expect(eatTableToken('hello'), isNull);
    });

    test('a refused table is explained in plain words', () {
      expect(
        eatTableJoinRefusal('TABLE_OCCUPIED', 'Conflict'),
        'Someone is already seated at that table. Please ask a waiter.',
      );
      expect(
        eatTableJoinRefusal('SELF_SERVICE_OFF', 'Forbidden'),
        contains('ask a waiter'),
      );
      expect(eatTableJoinRefusal(null, 'Server says no'), 'Server says no');
    });
  });

  group('baskets kept for later', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    CartState cartFor(String biz, String name, int qty) => CartState(
      businessProfileId: biz,
      businessName: name,
      items: [
        CartItem(
          productId: 'p-$biz',
          name: 'Dish',
          unitPrice: 2,
          quantity: qty,
        ),
      ],
    );

    test('one per store, newest first, and taken back out once', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final baskets = container.read(savedBasketsProvider.notifier);
      expect(baskets.save(const CartState()), isFalse);
      baskets.save(cartFor('a', 'A', 1), now: DateTime(2026, 12, 7, 9));
      baskets.save(cartFor('b', 'B', 1), now: DateTime(2026, 12, 7, 10));
      baskets.save(cartFor('a', 'A', 3), now: DateTime(2026, 12, 7, 11));
      final saved = container.read(savedBasketsProvider);
      expect(saved.map((b) => b.businessProfileId), ['a', 'b']);
      expect(saved.first.cart.items.single.quantity, 3);
      expect(baskets.take('a')?.cart.businessName, 'A');
      expect(baskets.take('a'), isNull);
    });
  });

  group('ordering from the menu', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final business = BusinessProfile.fromJson({
      'id': 'biz-1',
      'bizId': 'BIZ-1',
      'businessName': 'Kitchen',
      'category': 'FOOD_BEVERAGE',
    });

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      RestaurantOrderMode? guided,
      bool nearby = false,
      bool testing = false,
    }) async {
      final container = ProviderContainer(
        overrides: [
          storeFulfilmentOptionsProvider.overrideWith(
            (ref, id) async => const ShopFulfilmentOptions(pickup: true),
          ),
          if (nearby) ...[
            authProvider.overrideWith((_) => _Diner()),
            presenceScannerProvider.overrideWithValue(FakePresenceScanner()),
            presenceApiGatewayProvider.overrideWithValue(
              FakePresenceGateway(
                session: PresenceSession(
                  id: 'visit',
                  role: PresenceRole.customer,
                  method: PresenceMatchMethod.beacon,
                  signal: PresenceSignal.beacon,
                  businessId: business.id,
                  bizId: 'BIZ-1',
                  businessName: 'Kitchen',
                  locationId: 'restaurant',
                  expiresAt: DateTime.now().add(const Duration(minutes: 3)),
                ),
                enforceConsent: true,
              ),
            ),
          ],
        ],
      );
      if (nearby) {
        final access = container.read(moneyAccessProvider);
        access.finishUnlock(access.beginUnlock());
      }
      addTearDown(container.dispose);
      final colors = ThemeProvider.getColors(AzamanTheme.dark);
      final data = EatMenuData.of(
        MenuDocument.build(
          sections: [
            _section(
              'l',
              'Lunch',
              [_dish('2', prep: 20)],
              from: '11:00',
              to: '16:00',
            ),
          ],
          uncategorised: const [],
          dishesById: const {},
          now: lunchtime,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final config = EatPageConfig(
                    business: testing
                        ? BusinessProfile.fromJson({
                            'id': 'biz-1',
                            'bizId': 'BIZ-1',
                            'businessName': 'Kitchen',
                            'category': 'FOOD_BEVERAGE',
                            'isTesting': true,
                          })
                        : business,
                    data: data,
                    serving: EatServingState.of(
                      menu: MenuDocument.build(
                        sections: const [],
                        uncategorised: const [],
                        dishesById: const {},
                        now: lunchtime,
                      ),
                      location: null,
                      now: lunchtime,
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
                  );
                  if (guided != null) {
                    return EatVisit(page: config, mode: guided);
                  }
                  return EatSectionBlock(
                    section: data.sections.single,
                    config: config,
                    colors: colors,
                  );
                },
              ),
            ),
          ),
        ),
      );
      return container;
    }

    testWidgets(
      'a diner can save a course before verification without adding to the bill',
      (t) async {
        final container = await pump(t, guided: RestaurantOrderMode.dineIn);
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap(find.text('Browse the menu'));
        await tap(find.text('Save'));
        expect(find.byKey(const Key('eat-dish-add')), findsNothing);
        final plus = find.byKey(const Key('eat-qty-plus'));
        if (plus.evaluate().isEmpty) {
          await t.drag(
            find.byKey(const Key('eat-dish-sheet-2')),
            const Offset(0, -300),
          );
          await t.pumpAndSettle();
        }
        await tap(plus);
        await tap(find.byKey(const Key('eat-save-dish')));
        expect(find.text('Qty 2'), findsOneWidget);
        expect(find.text('Shortlist (1)'), findsOneWidget);
        await tap(find.text('Edit'));
        await tap(find.byKey(const Key('eat-remove-dish')));
        expect(find.text('Shortlist (1)'), findsNothing);
        expect(container.read(cartProvider).items, isEmpty);
        expect(
          find.text('Confirm your table before adding dishes.'),
          findsOneWidget,
        );
      },
    );
    testWidgets(
      'the course shows the saved total for both portions before adding',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await pump(t, guided: RestaurantOrderMode.takeaway);
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap(find.text('Continue to Lunch'));
        await tap(find.text('Full menu'));
        await tap(find.text('Dish 2'));
        await tap(find.byKey(const Key('eat-qty-plus')));
        await tap(find.byKey(const Key('eat-save-dish')));
        expect(find.textContaining('100.00'), findsOneWidget);
        await tap(find.text('Done'));
        expect(find.text('Saved · Qty 2'), findsOneWidget);
        expect(find.textContaining('100.00'), findsOneWidget);
        expect(find.text('Preview order'), findsOneWidget);
      },
    );
    testWidgets(
      'saved dishes return to their course before tray confirmation',
      (t) async {
        await pump(t, guided: RestaurantOrderMode.takeaway);
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap(find.text('Continue to Lunch'));
        await tap(find.text('Skip Lunch'));
        expect(find.text('Skipped'), findsOneWidget);
        await tap(find.text('Choose dishes'));
        await tap(find.text('Dish 2'));
        expect(find.byKey(const Key('eat-start-order')), findsNothing);
        await tap(find.byKey(const Key('eat-save-dish')));
        expect(find.text('Shortlist (1)'), findsOneWidget);
        expect(find.byType(Badge), findsWidgets);
        await tap(find.text('Done'));
        expect(find.text('Saved · Qty 1'), findsOneWidget);
        await tap(find.text('Preview order'));
        expect(find.textContaining('Saved only · Dish 2'), findsOneWidget);
        expect(find.text('Your tray is empty.'), findsOneWidget);
        await tap(find.byKey(const ValueKey('review-course-l')));
        await tap(find.text('Dish 2'));
        await tap(find.byKey(const Key('eat-dish-add')));
        await tap(find.text('Continue to Review'));
        expect(find.text('1 added'), findsOneWidget);
        expect(find.textContaining('Dish subtotal · '), findsOneWidget);
        expect(
          find.textContaining('Longest listed prep · 20 min'),
          findsOneWidget,
        );
      },
    );
    testWidgets(
      'guided pickup revisits courses and keeps the menu in the same flow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pump(tester, guided: RestaurantOrderMode.takeaway);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('One more guest'));
        await tester.pump();
        final forward = find.widgetWithText(
          AzCategoryPill,
          'Continue to Lunch',
        );
        expect(tester.widget<AzCategoryPill>(forward).action, isTrue);
        expect(tester.getSize(forward).width, lessThan(284));
        await tester.tap(find.text('Continue to Lunch'));
        await tester.pumpAndSettle();
        expect(find.text('Dish 2'), findsOneWidget);
        await tester.tap(find.text('Skip Lunch'));
        await tester.pumpAndSettle();
        expect(find.text('Your tray is empty.'), findsOneWidget);
        await tester.tap(find.text('Choose dishes'));
        await tester.pumpAndSettle();
        expect(find.text('Dish 2'), findsOneWidget);
        await tester.tap(find.text('Back to Review'));
        await tester.pumpAndSettle();
        expect(find.text('Your tray is empty.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'Presence unlocks table choices but never advances without a confirmed table',
      (t) async {
        AppConfig.setPresenceOverrideForTest(true);
        addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await pump(t, guided: RestaurantOrderMode.dineIn, nearby: true);
        await t.pumpAndSettle();
        expect(find.text('Scan table QR'), findsNothing);
        for (final label in ['Scan', 'Turn on and scan']) {
          await t.tap(find.text(label));
          await t.pumpAndSettle();
        }
        expect(find.text('Scan table QR'), findsOneWidget);
        await t.tap(find.text('Enter table number'));
        await t.pumpAndSettle();
        AzCategoryPill confirm() => t.widget<AzCategoryPill>(
          find.widgetWithText(AzCategoryPill, 'Confirm my table'),
        );
        expect(confirm().onTap, isNull);
        await t.enterText(find.byType(TextField), '4');
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(confirm().onTap, isNotNull);
        expect(find.text('How many at the table?'), findsNothing);
        expect(find.text('Continue'), findsNothing);
      },
    );
    testWidgets('practice is local and requires a test restaurant and table', (
      t,
    ) async {
      await pump(t, guided: RestaurantOrderMode.dineIn, testing: true);
      await t.pumpAndSettle();
      final simulate = find.textContaining('Simulate Presence');
      await t.ensureVisible(simulate);
      await t.pumpAndSettle();
      await t.tap(simulate);
      await t.pumpAndSettle();
      expect(find.text('Continue'), findsNothing);
      await t.enterText(find.byType(TextField), '7');
      await t.tap(find.text('Use practice table'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('How many at the table?'), findsOneWidget);
      expect(find.text('Azaman Presence detected'), findsNothing);
    });
    testWidgets('dine in cannot skip the branch check from the menu', (
      tester,
    ) async {
      await pump(tester, guided: RestaurantOrderMode.dineIn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Simulate Presence'), findsNothing);
      await tester.ensureVisible(find.text('Browse the menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse the menu'));
      await tester.pumpAndSettle();
      expect(
        find.text('Confirm your table before adding dishes.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Dish 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dish 2'));
      await tester.pumpAndSettle();
      expect(find.text('Browse the menu'), findsOneWidget);
      expect(find.text('Scan table QR'), findsNothing);
      expect(find.text('Enter table number'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('eat-visit-step-1')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('How many at the table?'), findsNothing);
      expect(find.text('Send to kitchen'), findsNothing);
    });
    testWidgets('one tap puts the dish in the basket', (tester) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const Key('eat-dish-2')));
      await tester.pump();
      final cart = container.read(cartProvider);
      expect(cart.businessProfileId, 'biz-1');
      expect(cart.items.single.productId, '2');
      expect(cart.items.single.unitPriceGhs, '50.00');
      await tester.tap(find.byKey(const Key('eat-dish-2')));
      await tester.pump();
      expect(container.read(cartProvider).items.single.quantity, 2);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('another store\'s basket is kept for later, never lost', (
      tester,
    ) async {
      final container = await pump(tester);
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'other',
            businessName: 'Chop Bar',
            productId: 'x',
            name: 'Kenkey',
            unitPrice: 1,
          );
      await tester.tap(find.byKey(const Key('eat-dish-2')));
      await tester.pumpAndSettle();
      expect(find.text('Your basket is from Chop Bar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('eat-basket-save-and-start')));
      await tester.pumpAndSettle();
      expect(container.read(cartProvider).businessProfileId, 'biz-1');
      final saved = container.read(savedBasketsProvider);
      expect(saved.single.businessProfileId, 'other');
      expect(saved.single.cart.items.single.name, 'Kenkey');
    });
  });
}
