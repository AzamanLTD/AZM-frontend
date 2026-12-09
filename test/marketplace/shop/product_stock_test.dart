import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('what a shelf says about stock', () {
    test('a product the shop does not count says nothing', () {
      final stock = ProductStock.fromJson(const {'stockState': 'UNTRACKED'});
      expect(stock.state, StockState.untracked);
      expect(stock.shelfNote, isNull);
      expect(ProductStock.fromJson(const {}).shelfNote, isNull);
    });

    test('plenty says nothing; low says how many', () {
      expect(
        ProductStock.fromJson(const {'stockState': 'IN_STOCK'}).shelfNote,
        isNull,
      );
      final low = ProductStock.fromJson(const {
        'stockState': 'LOW',
        'stockLeft': 2,
      });
      expect(low.left, 2);
      expect(low.shelfNote, 'Only 2 left');
      expect(
        ProductStock.fromJson(const {'stockState': 'LOW'}).shelfNote,
        'Few left',
      );
    });

    test('sold out, back soon, back on a day', () {
      expect(
        ProductStock.fromJson(const {
          'stockState': 'SOLD_OUT',
          'soldOut': true,
          'restockExpected': false,
        }).shelfNote,
        'Sold out',
      );
      expect(
        ProductStock.fromJson(const {
          'stockState': 'SOLD_OUT',
          'restockExpected': true,
        }).shelfNote,
        'Back soon',
      );
      expect(
        ProductStock.fromJson(const {
          'stockState': 'SOLD_OUT',
          'restockExpected': true,
          'restockEta': '2026-12-20',
        }).shelfNote,
        'Back 20 Dec',
      );
    });

    test('the server soldOut flag wins (marked unavailable, older server)', () {
      final stock = ProductStock.fromJson(const {
        'stockState': 'IN_STOCK',
        'soldOut': true,
      });
      expect(stock.soldOut, isTrue);
      expect(stock.left, isNull);
      expect(ProductStock.fromJson(const {'soldOut': true}).soldOut, isTrue);
    });

    test('a count is never shown unless low', () {
      final stock = ProductStock.fromJson(const {
        'stockState': 'IN_STOCK',
        'stockLeft': 40,
      });
      expect(stock.left, isNull);
    });
  });

  group('the cart checks out in the currency every line has', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a cedi-only product can be added and the cart pays in cedis', () {
      final cart = CartNotifier();
      final added = cart.addItem(
        businessProfileId: 'shop',
        businessName: 'Phone shop',
        productId: 'p1',
        name: 'Phone case',
        unitPrice: null,
        unitPriceGhs: '75.50',
        quantity: 2,
      );
      expect(added, isTrue);
      expect(cart.state.checkoutCurrency, 'GHS');
      expect(cart.state.subtotalGhs, '151.00');
      expect(cart.state.subtotalUsdc, isNull);
      expect(cart.state.totalLabel, contains('151.00'));
      expect(cart.state.totalLabel, isNot(contains('USDC')));
    });

    test('every line priced both ways: cedis lead', () {
      final cart = CartNotifier()
        ..addItem(
          businessProfileId: 'shop',
          businessName: 'Phone shop',
          productId: 'p1',
          name: 'Charger',
          unitPrice: 5,
          unitPriceGhs: '60.00',
        );
      expect(cart.state.checkoutCurrency, 'GHS');
    });

    test('one line with no cedi price: the cart pays in USDC', () {
      final cart = CartNotifier()
        ..addItem(
          businessProfileId: 'shop',
          businessName: 'Phone shop',
          productId: 'p1',
          name: 'Charger',
          unitPrice: 5,
          unitPriceGhs: '60.00',
        )
        ..addItem(
          businessProfileId: 'shop',
          businessName: 'Phone shop',
          productId: 'p2',
          name: 'Cable',
          unitPrice: 2,
        );
      expect(cart.state.checkoutCurrency, 'USDC');
      expect(cart.state.totalLabel, '7.00 USDC');
    });

    test(
      'a USDC-only line cannot join a cedi-only line: one order, one currency',
      () {
        final cart = CartNotifier()
          ..addItem(
            businessProfileId: 'shop',
            businessName: 'Phone shop',
            productId: 'p1',
            name: 'Case',
            unitPrice: null,
            unitPriceGhs: '75.50',
          );
        final added = cart.addItem(
          businessProfileId: 'shop',
          businessName: 'Phone shop',
          productId: 'p2',
          name: 'Cable',
          unitPrice: 2,
        );
        expect(added, isFalse);
        expect(cart.state.items, hasLength(1));
        expect(cart.state.checkoutCurrency, 'GHS');
      },
    );

    test('a product with no price at all is refused', () {
      final cart = CartNotifier();
      expect(
        cart.addItem(
          businessProfileId: 'shop',
          businessName: 'Phone shop',
          productId: 'p1',
          name: 'Mystery',
          unitPrice: null,
        ),
        isFalse,
      );
      expect(cart.state.isEmpty, isTrue);
    });
  });
}
