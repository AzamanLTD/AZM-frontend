// The restaurant menu book leads with the menu's cedi price (backend #447):
//   • priceGhs present → GH₵ first, the USDC charge second ("Charged as");
//   • an option with a stored priceDeltaGhs keeps the cedi total exact;
//   • an option without one, or no priceGhs → the USDC price, as before;
//   • the tray leads with the exact cedi subtotal and still says what is
//     paid in USDC; nothing implies a cedi charge.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_book_tab.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/book/flip_book.dart';
import 'package:azaman/widgets/marketplace/restaurant_tray_rail.dart';

AzamanColors get _colors => ThemeProvider.getColors(AzamanTheme.dark);

BusinessProduct _product({String? priceGhs}) => BusinessProduct(
  id: 'dish-1',
  businessProfileId: 'bp-1',
  name: 'Jollof Rice',
  slug: 'jollof-rice',
  priceUsdc: 12,
  priceGhs: priceGhs,
  totalRevenue: 0,
  imageUrls: const [],
  isActive: true,
  totalOrders: 0,
);

BusinessProfile _business() => BusinessProfile(
  id: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Test Restaurant',
  category: 'FOOD_BEVERAGE',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: 4.8,
  username: 'test-restaurant',
);

CatalogSection _section({String? priceGhs}) => CatalogSection(
  id: 'mains',
  businessProfileId: 'bp-1',
  name: 'Mains',
  description: null,
  displayOrder: 0,
  isActive: true,
  products: [_product(priceGhs: priceGhs)],
);

Future<CartNotifier> _pump(
  WidgetTester tester, {
  String? priceGhs,
  Object? optionDeltaGhs,
}) async {
  SharedPreferences.setMockInitialValues({});
  final cart = CartNotifier();
  final business = _business();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cartProvider.overrideWith((ref) => cart),
        storefrontExperienceProvider(business.id).overrideWith(
          (ref) async => {
            'preset': 'DINING_JOURNEY',
            'commit': {'style': 'PAPER_RIP', 'persistentTray': true},
          },
        ),
        storefrontProductsProvider(business.id).overrideWith(
          (ref) async => <String, dynamic>{
            'products': <dynamic>[
              <String, dynamic>{
                'id': 'dish-1',
                'name': 'Jollof Rice',
                'priceUsdc': 12,
                'modifierGroups': <dynamic>[
                  <String, dynamic>{
                    'id': 'extras',
                    'name': 'Extras',
                    'required': false,
                    'options': <dynamic>[
                      <String, dynamic>{
                        'id': 'opt-cheese',
                        'name': 'Extra cheese',
                        'priceDelta': 1.5,
                        'priceDeltaGhs': ?optionDeltaGhs,
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: BusinessBookTab(
            business: business,
            colors: _colors,
            onOrderProduct: (_) => fail('legacy ticket path should not run'),
            menuSections: [_section(priceGhs: priceGhs)],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final book = tester.state<FlipBookState>(find.byType(FlipBook));
  book.turnForward();
  await tester.pumpAndSettle();
  return cart;
}

Future<void> _openDish(WidgetTester tester) async {
  await tester.tap(find.text('Jollof Rice').first);
  await tester.pumpAndSettle();
}

String _ghs(String v) => AzMoney.ghsExact(v)!;

void main() {
  testWidgets('GH₵ first on the menu, the dish and the tray; USDC second', (
    tester,
  ) async {
    final cart = await _pump(
      tester,
      priceGhs: '150.00',
      optionDeltaGhs: '20.00',
    );

    // The menu row leads with the cedi price.
    expect(find.text('From ${_ghs('150.00')}'), findsOneWidget);

    await _openDish(tester);
    expect(find.text(_ghs('150.00')), findsWidgets);
    expect(find.text('Charged as 12.00 USDC'), findsOneWidget);

    await tester.tap(find.text('Build your dish'));
    await tester.pumpAndSettle();
    expect(find.text('+${_ghs('20.00')}'), findsOneWidget);
    await tester.tap(find.text('Extra cheese'));
    await tester.pump();
    expect(find.text('Done · ${_ghs('170.00')}'), findsOneWidget);
    await tester.tap(find.text('Done · ${_ghs('170.00')}'));
    await tester.pumpAndSettle();

    expect(find.text('Charged as 13.50 USDC'), findsOneWidget);
    expect(find.text('Add to tray · ${_ghs('170.00')}'), findsOneWidget);
    await tester.tap(find.textContaining('Add to tray').first);
    await tester.pump(const Duration(milliseconds: 500));

    final line = cart.state.items.single;
    expect(line.unitPrice, 13.5, reason: 'checkout still charges USDC');
    expect(line.unitPriceGhs, '170.00');
    expect(line.toCheckoutJson().containsKey('unitPriceGhs'), isFalse);
  });

  testWidgets('an option with no cedi delta falls back to USDC, unconverted', (
    tester,
  ) async {
    final cart = await _pump(tester, priceGhs: '150.00');
    await _openDish(tester);
    expect(find.text(_ghs('150.00')), findsWidgets);

    await tester.tap(find.text('Build your dish'));
    await tester.pumpAndSettle();
    expect(find.text('+1.50'), findsOneWidget);
    await tester.tap(find.text('Extra cheese'));
    await tester.pump();
    expect(find.text('Done · 13.50 USDC'), findsOneWidget);
    await tester.tap(find.text('Done · 13.50 USDC'));
    await tester.pumpAndSettle();

    expect(find.text('Add to tray · 13.50 USDC'), findsOneWidget);
    // Only the menu row behind keeps its cedi price; the dish as chosen
    // shows USDC alone (nothing converted, no "Charged as" line).
    expect(find.textContaining('Charged as'), findsNothing);
    expect(find.textContaining('Add to tray · GH₵'), findsNothing);
    await tester.tap(find.textContaining('Add to tray').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(cart.state.items.single.unitPriceGhs, isNull);
  });

  testWidgets('no priceGhs → the USDC price, as today', (tester) async {
    final cart = await _pump(tester);
    expect(find.text('From 12.00 USDC'), findsOneWidget);
    await _openDish(tester);
    expect(find.text('12.00 USDC'), findsOneWidget);
    expect(find.textContaining('Charged as'), findsNothing);
    expect(find.text('Add to tray · 12.00 USDC'), findsOneWidget);
    await tester.tap(find.textContaining('Add to tray').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(cart.state.items.single.unitPriceGhs, isNull);
  });

  group('tray rail', () {
    Future<void> pumpRail(WidgetTester tester, CartNotifier cart) =>
        tester.pumpWidget(
          ProviderScope(
            overrides: [cartProvider.overrideWith((ref) => cart)],
            child: MaterialApp(
              home: Scaffold(body: RestaurantTrayRail(onOpen: () {})),
            ),
          ),
        );

    testWidgets('every line in cedis: the cedi total, which checkout charges', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final cart = CartNotifier()
        ..addItem(
          businessProfileId: 'bp-1',
          businessName: 'R',
          productId: 'a',
          name: 'A',
          unitPrice: 12,
          unitPriceGhs: '150.00',
          quantity: 2,
        );
      await pumpRail(tester, cart);
      final subtotal = tester.widget<Text>(
        find.byKey(const ValueKey('tray-rail-subtotal')),
      );
      expect(subtotal.data, _ghs('300.00'));
      // The cart is checked out in cedis: no USDC figure beside it.
      expect(find.textContaining('USDC'), findsNothing);
    });

    testWidgets('any line without a cedi price → the USDC total only', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final cart = CartNotifier()
        ..addItem(
          businessProfileId: 'bp-1',
          businessName: 'R',
          productId: 'a',
          name: 'A',
          unitPrice: 12,
          unitPriceGhs: '150.00',
        )
        ..addItem(
          businessProfileId: 'bp-1',
          businessName: 'R',
          productId: 'b',
          name: 'B',
          unitPrice: 3,
        );
      await pumpRail(tester, cart);
      final subtotal = tester.widget<Text>(
        find.byKey(const ValueKey('tray-rail-subtotal')),
      );
      expect(subtotal.data, '15.00 USDC');
      expect(
        find.byKey(const ValueKey('tray-rail-subtotal-usdc')),
        findsNothing,
      );
    });
  });
}
