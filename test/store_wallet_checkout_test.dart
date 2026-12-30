// Store checkout paid from the wallet (app side).
//   1. A store product goes into the cart (never the friend-chat deal form);
//      a priceless product is refused; another store's cart asks first.
//   2. The cart creates a held-payment order, shows the server's own total
//      and fee, asks for the second factor, then pays (fund).
//   3. A store that switched held payment off gets an honest direct order.
//   4. A short balance keeps the order and offers Add money.
//   5. My orders: Pay a saved order; "Got it" behind the second factor;
//      "Report a problem" with a reason.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/screens/storefront_order_history_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/restaurant_tray_rail.dart';
import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/security/second_factor.dart';

import 'support/money_access_test_support.dart';

Map<String, dynamic> _order({
  String status = 'AWAITING_PAYMENT',
  String escrowStatus = 'DRAFT',
  bool payerSatisfied = false,
  DateTime? expiresAt,
  DateTime? deliveredAt,
}) => {
  'id': 'ord-1',
  'orderRef': 'ORD-1A2B',
  'status': status,
  'amountUsdc': '12.5',
  'deliveredAt': deliveredAt?.toIso8601String(),
  'items': [
    {'id': 'i-1'},
    {'id': 'i-2'},
  ],
  'businessProfile': {'id': 'bp-1', 'businessName': 'Kofi Bakery'},
  'escrow': {
    'id': 'esc-1',
    'status': escrowStatus,
    'amountUsdc': '12.5',
    'feeUsdc': '0.125',
    'payerSatisfied': payerSatisfied,
    'expiresAt': (expiresAt ?? DateTime.now().add(const Duration(hours: 20)))
        .toIso8601String(),
  },
};

class _FakeStorefront extends StorefrontService {
  _FakeStorefront({
    this.escrowRefused = false,
    this.shortBalance = false,
    this.orders = const [],
    this.cediOff = false,
    this.testingStore = false,
  });
  // The server's refusal for one of Azaman's own testing businesses.
  final bool testingStore;
  Completer<void>? checkoutGate;
  final bool escrowRefused;
  // The admin has not switched cedi payment on.
  final bool cediOff;
  final currencies = <String?>[];
  final bool shortBalance;
  final List<Map<String, dynamic>> orders;
  final modes = <String>[];
  final funded = <Map<String, String?>>[];
  final confirmed = <Map<String, String?>>[];
  final reported = <List<String>>[];

  @override
  Future<Map<String, dynamic>> checkoutCart({
    required String businessProfileId,
    required List<Map<String, dynamic>> items,
    String? customerNotes,
    String? deliveryNotes,
    String? operationType,
    FinancialOperationRef? ref,
    String? idempotencyKey,
    String paymentMode = 'DIRECT',
    String? currency,
    String? fulfilment,
    String? addressId,
  }) async {
    modes.add(paymentMode);
    await checkoutGate?.future;
    currencies.add(currency);
    if (testingStore && paymentMode == 'ESCROW') {
      throw ApiException(
        message: 'This is a testing business. Nothing was charged.',
        statusCode: 403,
        code: 'TESTING_BUSINESS_NO_MONEY',
      );
    }
    if (currency == 'GHS' && cediOff) {
      throw ApiException(
        message:
            'Paying in cedis from the cedi wallet is switched off at the moment. Nothing was charged.',
        statusCode: 503,
        code: 'NATIVE_GHS_PURCHASE_DISABLED',
      );
    }
    if (currency == 'GHS') {
      final o = _order();
      return {
        'order': {
          ...o,
          'currency': 'GHS',
          'amountUsdc': null,
          'amountGhs': '151.00',
          'escrow': {
            ...(o['escrow'] as Map<String, dynamic>),
            'currency': 'GHS',
            'amountUsdc': null,
            'feeUsdc': null,
            'amountGhs': '151.00',
            'feeGhs': '1.51',
          },
        },
      };
    }
    if (paymentMode == 'ESCROW' && escrowRefused) {
      throw ApiException(
        message:
            'This store does not offer escrow protection. Choose direct payment instead.',
        statusCode: 403,
      );
    }
    if (paymentMode == 'DIRECT') {
      return {
        'order': {..._order(), 'escrow': null},
      };
    }
    return {'order': _order()};
  }

  @override
  Future<void> fundEscrow({
    required String escrowId,
    String? totpToken,
    String? password,
  }) async {
    funded.add({
      'escrowId': escrowId,
      'totpToken': totpToken,
      'password': password,
    });
    if (shortBalance) {
      throw ApiException(
        message: 'Insufficient balance. Required: 12.625000 USDC',
        statusCode: 400,
        code: 'INSUFFICIENT_BALANCE',
      );
    }
  }

  @override
  Future<Map<String, dynamic>> getMyOrders({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => {'orders': orders, 'nextCursor': null};

  @override
  Future<bool> confirmOrderReceived({
    required String escrowId,
    String? totpToken,
    String? password,
  }) async {
    confirmed.add({
      'escrowId': escrowId,
      'totpToken': totpToken,
      'password': password,
    });
    return true;
  }

  @override
  Future<void> reportOrderProblem({
    required String escrowId,
    required String reason,
  }) async {
    reported.add([escrowId, reason]);
  }
}

Future<SecondFactor?> _askCode({
  required SecondFactorKind kind,
  String? errorText,
}) async => const SecondFactor.authenticator('123456');

BusinessProfile _biz(String id, String name) => BusinessProfile.fromJson({
  'id': id,
  'bizId': 'BIZ-$id',
  'businessName': name,
  'category': 'RETAIL',
});

BusinessProduct _product({String id = 'p-1', double price = 6.25}) =>
    BusinessProduct.fromJson({
      'id': id,
      'businessProfileId': 'bp-1',
      'name': 'Sourdough',
      'slug': 'sourdough',
      'priceUsdc': price,
      'imageUrls': const [],
      'isActive': true,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
    SharedPreferences.setMockInitialValues({});
    ApiClient.operationAccountOverride = () async => 'acct-test';
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
    ApiClient.operationAccountOverride = null;
  });

  group('models', () {
    test('a saved order is payable with the server\'s numbers', () {
      final p = StoreOrderPayment.fromOrder(_order())!;
      expect(p.escrowId, 'esc-1');
      expect(p.amountUsdc, 12.5);
      expect(p.feeUsdc, 0.125);
      expect(p.totalUsdc, 12.625);
      expect(p.itemCount, 2);
      expect(storeUsdcLabel(p.totalUsdc), r'$12.625');
      // Paid, lapsed, or direct: nothing to pay here.
      expect(
        StoreOrderPayment.fromOrder(
          _order(status: 'PAID', escrowStatus: 'FUNDED'),
        ),
        isNull,
      );
      expect(
        StoreOrderPayment.fromOrder(
          _order(
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ),
        isNull,
      );
      expect(
        StoreOrderPayment.fromOrder({..._order(), 'escrow': null}),
        isNull,
      );
    });

    test('each order says what the buyer can do', () {
      expect(storeOrderStage(_order()), StoreOrderStage.pay);
      expect(
        storeOrderStage(_order(status: 'PAID', escrowStatus: 'FUNDED')),
        StoreOrderStage.heldUntilHandover,
      );
      expect(
        storeOrderStage(
          _order(status: 'DELIVERED', escrowStatus: 'PENDING_SETTLEMENT'),
        ),
        StoreOrderStage.confirm,
      );
      expect(
        storeOrderStage(
          _order(
            status: 'DELIVERED',
            escrowStatus: 'PENDING_SETTLEMENT',
            payerSatisfied: true,
          ),
        ),
        StoreOrderStage.none,
      );
      expect(
        storeOrderStage(_order(status: 'DISPUTED', escrowStatus: 'DISPUTED')),
        StoreOrderStage.reported,
      );
      expect(
        storeOrderStage(_order(status: 'COMPLETED', escrowStatus: 'SETTLED')),
        StoreOrderStage.none,
      );
    });
  });

  group('adding from a store page', () {
    Future<(WidgetRef, BuildContext)> host(WidgetTester tester) async {
      late WidgetRef r;
      late BuildContext c;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  r = ref;
                  c = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      return (r, c);
    }

    testWidgets('goes into the cart', (tester) async {
      final (ref, context) = await host(tester);
      final added = await addStoreProductToCart(
        context,
        ref,
        business: _biz('bp-1', 'Kofi Bakery'),
        product: _product(),
      );
      await tester.pump();
      expect(added, isTrue);
      final cart = ref.read(cartProvider);
      expect(cart.businessProfileId, 'bp-1');
      expect(cart.items.single.unitPrice, 6.25);
      expect(find.text('Sourdough added to your cart'), findsOneWidget);
      expect(find.text('View cart'), findsNothing);
    });

    for (final tapAction in [true, false]) {
      testWidgets(
        tapAction
            ? 'View cart works after the product page has closed'
            : 'the add notice clears the bag after two seconds even with an action',
        (tester) async {
          late BuildContext productContext;
          late WidgetRef productRef;
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const Scaffold(body: Text('Store')),
              ),
              GoRoute(
                path: '/product',
                builder: (_, _) => Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) {
                      productContext = context;
                      productRef = ref;
                      return const Text('Product');
                    },
                  ),
                ),
              ),
              GoRoute(
                path: AzRoutes.cart,
                builder: (_, _) => const Scaffold(body: Text('Open cart')),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(child: MaterialApp.router(routerConfig: router)),
          );
          await tester.pumpAndSettle();
          unawaited(router.push<void>('/product'));
          await tester.pumpAndSettle();
          expect(
            await addStoreProductToCart(
              productContext,
              productRef,
              business: _biz('bp-1', 'Kofi Bakery'),
              product: _product(),
            ),
            isTrue,
          );
          router.pop();
          await tester.pumpAndSettle();
          expect(productContext.mounted, isFalse);
          expect(find.text('Store'), findsOneWidget);
          expect(find.text('View cart'), findsOneWidget);
          if (tapAction) {
            await tester.tap(find.text('View cart'));
            await tester.pumpAndSettle();
            expect(find.text('Open cart'), findsOneWidget);
          } else {
            await tester.pump(const Duration(seconds: 2));
            await tester.pumpAndSettle();
            expect(find.byType(SnackBar), findsNothing);
            expect(find.text('Store'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'a pending replacement cannot clear a newer basket from the same shop',
      (tester) async {
        final (ref, context) = await host(tester);
        await addStoreProductToCart(
          context,
          ref,
          business: _biz('bp-1', 'Kofi Bakery'),
          product: _product(),
          announce: false,
        );
        final pending = addStoreProductToCart(
          context,
          ref,
          business: _biz('bp-2', 'Ama Shoes'),
          product: _product(id: 'p-2'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Start a new cart?'), findsOneWidget);
        expect(
          ref
              .read(cartProvider.notifier)
              .addItem(
                businessProfileId: 'bp-1',
                businessName: 'Kofi Bakery',
                productId: 'p-3',
                name: 'Bread',
                unitPrice: 4,
              ),
          isTrue,
        );
        final updated = ref.read(cartProvider);
        await tester.tap(find.byKey(const ValueKey('cart-start-new')));
        await tester.pumpAndSettle();
        expect(await pending, isFalse);
        expect(ref.read(cartProvider), same(updated));
        expect(updated.items, hasLength(2));
      },
    );

    testWidgets('a product with no price is refused', (tester) async {
      final (ref, context) = await host(tester);
      final added = await addStoreProductToCart(
        context,
        ref,
        business: _biz('bp-1', 'Kofi Bakery'),
        product: _product(price: 0),
      );
      expect(added, isFalse);
      expect(ref.read(cartProvider).items, isEmpty);
    });

    testWidgets('another store\'s cart asks before starting a new one', (
      tester,
    ) async {
      final (ref, context) = await host(tester);
      await addStoreProductToCart(
        context,
        ref,
        business: _biz('bp-1', 'Kofi Bakery'),
        product: _product(),
      );
      final pending = addStoreProductToCart(
        context,
        ref,
        business: _biz('bp-2', 'Ama Shoes'),
        product: _product(id: 'p-2'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Start a new cart?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cart-start-new')));
      await tester.pumpAndSettle();
      expect(await pending, isTrue);
      expect(ref.read(cartProvider).businessProfileId, 'bp-2');
      expect(ref.read(cartProvider).items.single.productId, 'p-2');
    });
  });

  group('cart checkout', () {
    Future<_FakeStorefront> pumpCart(
      WidgetTester tester,
      _FakeStorefront svc, {
      bool external = false,
      bool floating = false,
      double? unitPrice = 6.25,
      String? unitPriceGhs,
    }) async {
      await tester.binding.setSurfaceSize(const Size(430, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storefrontServiceProvider.overrideWithValue(svc),
            unlockedMoneyAccess(),
            launchEditionServerProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp(
            home: floating
                ? Scaffold(
                    body: Builder(
                      builder: (context) => RestaurantTrayRail(
                        floating: true,
                        onOpen: () => openStoreBag(context),
                      ),
                    ),
                  )
                : external
                ? const CartScreen.external()
                : const CartScreen(secondFactorPrompt: _askCode),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(floating ? RestaurantTrayRail : CartScreen)),
      );
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'bp-1',
            businessName: 'Kofi Bakery',
            productId: 'p-1',
            name: 'Sourdough',
            unitPrice: unitPrice,
            unitPriceGhs: unitPriceGhs,
            quantity: 2,
          );
      await tester.pumpAndSettle();
      return svc;
    }

    Future<void> checkout(WidgetTester tester) async {
      final button = find.byKey(const ValueKey('cart-checkout'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      // The checkout button spins while a dialog or sheet is up, so the
      // tree never settles: step through the frames instead.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    testWidgets(
      'floating bag reviews a single basket and guards a pending checkout',
      (tester) async {
        final gate = Completer<void>();
        final svc = await pumpCart(
          tester,
          _FakeStorefront()..checkoutGate = gate,
          floating: true,
          unitPriceGhs: '75.50',
        );
        final bag = find.byKey(
          const ValueKey('restaurant-tray-rail-collapsed'),
        );
        final title = find.byKey(const ValueKey('cart-title'));
        await tester.tap(bag);
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byType(CartScreen)), const Size(430, 1000));
        expect(find.text('Proceed to checkout'), findsOneWidget);
        expect(find.text('Sourdough'), findsWidgets);
        await checkout(tester);
        expect(svc.modes, isEmpty);
        await tester.drag(title, const Offset(0, 320));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cart-send-direct')), findsNothing);
        expect(find.byType(CartScreen), findsOneWidget);
        await checkout(tester);
        await tester.tap(find.byKey(const ValueKey('cart-send-direct')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(svc.modes, ['DIRECT']);
        await tester.drag(title, const Offset(0, 320));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CartScreen), findsOneWidget);
        expect(find.textContaining('Your order is unpaid'), findsNothing);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining('Your order is unpaid'), findsOneWidget);
        expect(svc.modes, ['DIRECT']);
      },
    );

    testWidgets(
      'external checkout requires confirmation and never funds escrow',
      (tester) async {
        final svc = await pumpCart(
          tester,
          _FakeStorefront(),
          external: true,
          unitPriceGhs: '75.50',
        );
        await checkout(tester);
        expect(svc.modes, isEmpty);
        await tester.tap(find.byKey(const ValueKey('cart-send-direct')));
        await tester.pumpAndSettle();
        expect(svc.modes, ['DIRECT']);
        expect(svc.currencies, ['GHS']);
        expect(find.textContaining('Your order is unpaid'), findsOneWidget);
      },
    );

    for (final marked in [true, false]) {
      testWidgets('a testing store takes the order and no money '
          '(${marked ? 'known from the store page' : 'told by the server'})', (
        tester,
      ) async {
        final svc = await pumpCart(
          tester,
          _FakeStorefront(testingStore: true),
          unitPriceGhs: '75.50',
        );
        if (marked) {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(CartScreen)),
            listen: false,
          );
          container
              .read(cartProvider.notifier)
              .markTestingStore(
                container.read(cartProvider).businessProfileId!,
                true,
              );
          await tester.pump();
          expect(find.text('Testing'), findsOneWidget);
        }
        await checkout(tester);
        expect(svc.modes, marked ? isEmpty : ['ESCROW']);
        expect(find.text('Send a test order?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('cart-send-direct')));
        await tester.pumpAndSettle();
        expect(svc.modes.last, 'DIRECT');
        expect(svc.funded, isEmpty);
        expect(find.textContaining('nothing to pay'), findsOneWidget);
      });
    }

    for (final replace in [true, false]) {
      testWidgets(
        replace
            ? 'an old checkout cannot clear a replacement basket'
            : 'a confirmed order clears its basket after leaving checkout',
        (tester) async {
          final gate = Completer<void>();
          final svc = await pumpCart(
            tester,
            _FakeStorefront()..checkoutGate = gate,
            external: true,
            unitPriceGhs: '75.50',
          );
          final context = tester.element(find.byType(CartScreen));
          final container = ProviderScope.containerOf(context, listen: false);
          final notifier = container.read(cartProvider.notifier);
          await checkout(tester);
          await tester.tap(find.byKey(const ValueKey('cart-send-direct')));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(svc.modes, ['DIRECT']);
          if (replace) {
            notifier.clearCart();
            notifier.addItem(
              businessProfileId: 'bp-2',
              businessName: 'Other shop',
              productId: 'p-2',
              name: 'Tea',
              unitPriceGhs: '15.00',
            );
          } else {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const Scaffold()),
            );
            await tester.pumpAndSettle();
            expect(context.mounted, isFalse);
          }
          gate.complete();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final current = container.read(cartProvider);
          expect(current.isCheckingOut, isFalse);
          if (replace) {
            expect(current.businessProfileId, 'bp-2');
            expect(current.items.single.productId, 'p-2');
          } else {
            expect(current.isEmpty, isTrue);
            expect(
              find.text('Order saved. Check My orders for payment and status.'),
              findsOneWidget,
            );
          }
          expect(svc.funded, isEmpty);
        },
      );
    }

    testWidgets('external checkout refuses a cart missing a cedi price', (
      tester,
    ) async {
      final svc = await pumpCart(tester, _FakeStorefront(), external: true);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('cart-checkout')),
      );
      expect(button.onPressed, isNull);
      expect(find.textContaining('USDC'), findsNothing);
      expect(svc.modes, isEmpty);
    });

    testWidgets(
      'creates a held-payment order, shows its numbers, pays with the second factor',
      (tester) async {
        final svc = await pumpCart(tester, _FakeStorefront());
        await checkout(tester);
        expect(svc.modes, ['ESCROW']);
        expect(find.text('Pay Kofi Bakery'), findsOneWidget);
        expect(find.text(r'$12.50'), findsOneWidget);
        expect(find.text(r'$0.125'), findsOneWidget);
        expect(find.text(r'$12.625 USDC'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('store-pay-held-note')),
          findsOneWidget,
        );
        expect(svc.funded, isEmpty);

        await tester.tap(find.byKey(const ValueKey('store-pay-confirm')));
        await tester.pumpAndSettle();
        expect(svc.funded, [
          {'escrowId': 'esc-1', 'totpToken': '123456', 'password': null},
        ]);
        expect(
          find.byKey(const ValueKey('order-outcome-paid')),
          findsOneWidget,
        );
        expect(find.text('Paid · held for you'), findsOneWidget);
      },
    );

    testWidgets('a cedi-only product is checked out and paid in cedis', (
      tester,
    ) async {
      final svc = await pumpCart(
        tester,
        _FakeStorefront(),
        unitPrice: null,
        unitPriceGhs: '75.50',
      );
      expect(find.textContaining('USDC'), findsNothing);
      await checkout(tester);
      expect(svc.currencies, ['GHS']);
      expect(find.textContaining('Paid from your cedi wallet'), findsOneWidget);
      expect(find.textContaining('USDC'), findsNothing);
    });

    testWidgets(
      'cedi payment not switched on: a cart priced both ways is paid in USDC',
      (tester) async {
        final svc = await pumpCart(
          tester,
          _FakeStorefront(cediOff: true),
          unitPriceGhs: '75.50',
        );
        await checkout(tester);
        expect(svc.currencies, ['GHS', 'USDC']);
        expect(find.text(r'$12.625 USDC'), findsOneWidget);
      },
    );

    testWidgets('cedi payment not switched on: a cedi-only cart is told so', (
      tester,
    ) async {
      final svc = await pumpCart(
        tester,
        _FakeStorefront(cediOff: true),
        unitPrice: null,
        unitPriceGhs: '75.50',
      );
      await checkout(tester);
      expect(svc.currencies, ['GHS']);
      expect(svc.funded, isEmpty);
      expect(find.textContaining('switched off at the moment'), findsOneWidget);
      // The cart is kept for another try.
      expect(find.text('Sourdough'), findsWidgets);
    });

    testWidgets('"Not now" keeps the order saved, not paid', (tester) async {
      final svc = await pumpCart(tester, _FakeStorefront());
      await checkout(tester);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(svc.funded, isEmpty);
      expect(find.byKey(const ValueKey('order-outcome-saved')), findsOneWidget);
      expect(find.text('Pay from My orders'), findsOneWidget);
    });

    testWidgets('a short balance keeps the order and offers Add money', (
      tester,
    ) async {
      await pumpCart(tester, _FakeStorefront(shortBalance: true));
      await checkout(tester);
      await tester.tap(find.byKey(const ValueKey('store-pay-confirm')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('order-outcome-shortBalance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('order-outcome-add-money')),
        findsOneWidget,
      );
    });

    testWidgets('a store without held payment gets an honest direct order', (
      tester,
    ) async {
      final svc = await pumpCart(tester, _FakeStorefront(escrowRefused: true));
      await checkout(tester);
      expect(find.text('Pay the store directly?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cart-send-direct')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(svc.modes, ['ESCROW', 'DIRECT']);
      expect(svc.funded, isEmpty);
      expect(
        find.byKey(const ValueKey('order-outcome-direct')),
        findsOneWidget,
      );
    });
  });

  group('My orders', () {
    Future<_FakeStorefront> pumpOrders(
      WidgetTester tester,
      List<Map<String, dynamic>> orders, {
      bool launch = false,
    }) async {
      final svc = _FakeStorefront(orders: orders);
      await tester.binding.setSurfaceSize(const Size(430, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storefrontServiceProvider.overrideWithValue(svc),
            unlockedMoneyAccess(),
            launchEditionServerProvider.overrideWith((ref) => launch),
          ],
          child: const MaterialApp(
            home: StorefrontOrderHistoryScreen(secondFactorPrompt: _askCode),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return svc;
    }

    testWidgets(
      'legacy unpaid orders cannot restart wallet checkout at launch',
      (tester) async {
        await pumpOrders(tester, [_order()], launch: true);
        expect(find.byKey(const ValueKey('order-pay-ord-1')), findsNothing);
        expect(
          find.text('Contact the store about this earlier order.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a cedi order shows GH₵, on the card and in its details', (
      tester,
    ) async {
      await pumpOrders(tester, [
        {
          ..._order(status: 'PAID', escrowStatus: 'NONE'),
          'escrow': null,
          'currency': 'GHS',
          'amountGhs': '120.5',
          'amountUsdc': null,
        },
      ]);
      final ghs = AzMoney.ghsExact('120.50')!;
      expect(find.text(ghs), findsOneWidget);
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.textContaining('0.00'), findsNothing);
      await tester.tap(find.text(ghs));
      await tester.pumpAndSettle();
      expect(find.text('Order Details'), findsOneWidget);
      expect(find.text(ghs), findsNWidgets(2));
    });

    for (final fee in ['0.32', '0.00', null]) {
      testWidgets('a pending cedi order explains its exact fee ($fee)', (
        tester,
      ) async {
        final original = _order();
        final value = AzMoney.ghsExact('32.00')!;
        final svc = await pumpOrders(tester, [
          {
            ...original,
            'currency': 'GHS',
            'amountUsdc': null,
            'amountGhs': '32.00',
            'escrowId': 'esc-1',
            'escrow': {
              ...original['escrow'] as Map<String, dynamic>,
              'currency': 'GHS',
              'amountUsdc': null,
              'amountGhs': '32.00',
              'feeUsdc': null,
              'feeGhs': fee,
            },
          },
        ]);
        expect(find.text(value), findsOneWidget);
        final pay = find.byKey(const ValueKey('order-pay-ord-1'));
        if (fee == null) {
          expect(
            find.text('Fee unavailable. Refresh to check the total.'),
            findsOneWidget,
          );
          expect(pay, findsNothing);
          (svc.orders.single['escrow'] as Map<String, dynamic>)['feeGhs'] =
              '0.32';
          await tester.tap(find.text('Check total'));
          await tester.pumpAndSettle();
          expect(find.text('Pay ${AzMoney.ghsExact('32.32')}'), findsOneWidget);
          expect(find.text('Check total'), findsNothing);
        } else {
          final total = fee == '0.00' ? value : AzMoney.ghsExact('32.32');
          expect(find.text('Pay $total'), findsOneWidget);
          expect(tester.getSize(pay).height, greaterThanOrEqualTo(48));
          expect(
            find.text('Azaman fee: ${AzMoney.ghsExact(fee)}'),
            fee == '0.00' ? findsNothing : findsOneWidget,
          );
        }
      });
    }

    testWidgets('a USDC order keeps its USDC line', (tester) async {
      await pumpOrders(tester, [
        {..._order(status: 'PAID', escrowStatus: 'NONE'), 'escrow': null},
      ]);
      expect(find.text('\$12.50 USDC'), findsOneWidget);
    });

    testWidgets('an order whose amount cannot be read shows a dash, not 0', (
      tester,
    ) async {
      await pumpOrders(tester, [
        {
          ..._order(status: 'PAID', escrowStatus: 'NONE'),
          'escrow': null,
          'currency': 'GHS',
          'amountGhs': null,
          'amountUsdc': null,
        },
      ]);
      expect(find.text('—'), findsOneWidget);
      expect(find.textContaining('0.00'), findsNothing);
    });

    testWidgets('a saved order can be paid', (tester) async {
      final svc = await pumpOrders(tester, [_order()]);
      expect(find.text('Not paid'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('order-pay-ord-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-pay-confirm')));
      await tester.pumpAndSettle();
      expect(svc.funded.single['escrowId'], 'esc-1');
    });

    testWidgets('"Got it" pays the store behind the second factor', (
      tester,
    ) async {
      final svc = await pumpOrders(tester, [
        _order(
          status: 'DELIVERED',
          escrowStatus: 'PENDING_SETTLEMENT',
          deliveredAt: DateTime.now(),
        ),
      ]);
      expect(find.text('Handed over'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('order-got-it-ord-1')));
      await tester.pumpAndSettle();
      expect(find.text('Got your order?'), findsOneWidget);
      expect(svc.confirmed, isEmpty);
      await tester.tap(find.byKey(const ValueKey('order-got-it-confirm')));
      await tester.pumpAndSettle();
      expect(svc.confirmed, [
        {'escrowId': 'esc-1', 'totpToken': '123456', 'password': null},
      ]);
      expect(find.text('Thanks. Kofi Bakery has been paid.'), findsOneWidget);
    });

    testWidgets('"Report a problem" needs a reason, then holds the payment', (
      tester,
    ) async {
      final svc = await pumpOrders(tester, [
        _order(
          status: 'DELIVERED',
          escrowStatus: 'PENDING_SETTLEMENT',
          deliveredAt: DateTime.now(),
        ),
      ]);
      await tester.tap(find.byKey(const ValueKey('order-report-ord-1')));
      await tester.pumpAndSettle();
      final send = find.byKey(const ValueKey('order-report-send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('order-report-reason')),
        'Two loaves missing',
      );
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(svc.reported, [
        ['esc-1', 'Two loaves missing'],
      ]);
    });

    testWidgets('a reported order says the payment is held', (tester) async {
      await pumpOrders(tester, [
        _order(status: 'DISPUTED', escrowStatus: 'DISPUTED'),
      ]);
      expect(
        find.text('Problem reported · payment held while Azaman reviews it.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('order-got-it-ord-1')), findsNothing);
    });
  });
}
