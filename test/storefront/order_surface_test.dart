// Placing an order stays on one surface: the basket page itself goes from
// review, to sending, to the server's answer. No dialog and no sheet opens on
// top of it, nothing is called done before the server says so, and an answer
// that never came is said to be unknown.

import 'dart:async';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/money_access_test_support.dart';

class _Service extends StorefrontService {
  Completer<void>? gate;
  Object? orderError;
  Object? payError;
  Completer<void>? payGate;
  final modes = <String>[];
  var payments = 0;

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
    await gate?.future;
    if (orderError != null) throw orderError!;
    return {
      'order': {
        'id': 'ord-1',
        'orderRef': 'ORD-1A2B',
        'status': 'AWAITING_PAYMENT',
        'currency': 'GHS',
        'amountGhs': '151.00',
        'escrow': paymentMode == 'DIRECT'
            ? null
            : {
                'id': 'esc-1',
                'status': 'DRAFT',
                'currency': 'GHS',
                'amountGhs': '151.00',
                'feeGhs': '1.51',
              },
      },
    };
  }

  @override
  Future<void> fundEscrow({
    required String escrowId,
    String? totpToken,
    String? password,
  }) async {
    payments++;
    await payGate?.future;
    if (payError != null) throw payError!;
  }
}

Future<SecondFactor?> _code({
  required SecondFactorKind kind,
  String? errorText,
}) async => const SecondFactor.authenticator('123456');

Finder _key(String key) => find.byKey(ValueKey(key));

/// The page is the only surface: nothing was opened on top of it.
void _expectOneSurface(WidgetTester tester) {
  expect(find.byType(Dialog), findsNothing);
  expect(find.byType(AlertDialog), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
  final route = ModalRoute.of(tester.element(find.byType(CartScreen)))!;
  expect(route.isCurrent, isTrue);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> open(
    WidgetTester tester,
    _Service service, {
    bool external = true,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storefrontServiceProvider.overrideWithValue(service),
          unlockedMoneyAccess(),
          launchEditionServerProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => external
                        ? const CartScreen.external()
                        : const CartScreen(secondFactorPrompt: _code),
                  ),
                ),
                child: const Text('Store page'),
              ),
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('Store page')),
    );
    container
        .read(cartProvider.notifier)
        .addItem(
          businessProfileId: 'bp-1',
          businessName: 'Example Bakery',
          productId: 'p-1',
          name: 'Sourdough',
          unitPriceGhs: '75.50',
          quantity: 2,
        );
    await tester.tap(find.text('Store page'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('review, sending and sent are one page', (tester) async {
    final service = _Service()..gate = Completer<void>();
    final container = await open(tester, service);

    await tap(tester, 'cart-checkout');
    // The note sits beside the button, with the basket still in view.
    expect(find.text('Send unpaid order?'), findsOneWidget);
    expect(find.text('Sourdough'), findsWidgets);
    expect(service.modes, isEmpty);
    _expectOneSurface(tester);

    await tap(tester, 'cart-send-direct');
    expect(service.modes, ['DIRECT']);
    expect(_key('order-step-sending'), findsOneWidget);
    expect(find.text('Order sent'), findsNothing);
    expect(container.read(cartProvider).isEmpty, isFalse);
    _expectOneSurface(tester);

    // Nobody leaves without the answer.
    await back(tester);
    expect(find.byType(CartScreen), findsOneWidget);
    expect(_key('order-step-sending'), findsOneWidget);

    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(_key('order-outcome-direct'), findsOneWidget);
    expect(find.text('Order sent'), findsOneWidget);
    expect(find.text('ORD-1A2B'), findsOneWidget);
    expect(_key('order-paid-seal'), findsNothing);
    expect(container.read(cartProvider).isEmpty, isTrue);
    _expectOneSurface(tester);

    await back(tester);
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsNothing);
    expect(find.text('Store page'), findsOneWidget);
  });

  testWidgets('back closes the note before it leaves the basket', (
    tester,
  ) async {
    final service = _Service();
    await open(tester, service);
    await tap(tester, 'cart-checkout');
    await back(tester);
    expect(_key('cart-direct-review'), findsNothing);
    expect(_key('cart-checkout'), findsOneWidget);
    await back(tester);
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsNothing);
    expect(service.modes, isEmpty);
  });

  testWidgets('a refusal stays on the page with its reason', (tester) async {
    final service = _Service()
      ..orderError = ApiException(
        message: 'Sourdough is sold out.',
        statusCode: 400,
      );
    final container = await open(tester, service);
    await tap(tester, 'cart-checkout');
    await tap(tester, 'cart-send-direct');
    await tester.pumpAndSettle();
    expect(_key('order-step-refused'), findsOneWidget);
    expect(find.textContaining('Sourdough is sold out.'), findsOneWidget);
    _expectOneSurface(tester);

    await tap(tester, 'order-back-to-basket');
    expect(_key('cart-checkout'), findsOneWidget);
    expect(container.read(cartProvider).items, hasLength(1));
  });

  testWidgets('a lost answer is unknown, and My orders comes first', (
    tester,
  ) async {
    final service = _Service()..orderError = http.ClientException('lost');
    final container = await open(tester, service);
    await tap(tester, 'cart-checkout');
    await tap(tester, 'cart-send-direct');
    await tester.pumpAndSettle();
    expect(_key('order-step-unknown'), findsOneWidget);
    expect(find.text('No answer yet'), findsOneWidget);
    expect(find.text('Your order was not placed'), findsNothing);
    expect(find.text('Order sent'), findsNothing);
    expect(
      find.descendant(
        of: _key('order-check-orders'),
        matching: find.text('Check My orders'),
      ),
      findsOneWidget,
    );
    _expectOneSurface(tester);

    // Back returns to the basket, which is kept.
    await back(tester);
    expect(_key('cart-checkout'), findsOneWidget);
    expect(container.read(cartProvider).items, hasLength(1));
  });

  testWidgets('the payment is approved on the same page', (tester) async {
    final service = _Service()..payGate = Completer<void>();
    await open(tester, service, external: false);
    await tap(tester, 'cart-checkout');
    expect(find.text('Pay Example Bakery'), findsOneWidget);
    expect(service.payments, 0);
    _expectOneSurface(tester);

    await tap(tester, 'store-pay-confirm');
    expect(service.payments, 1);
    expect(_key('order-step-paying'), findsOneWidget);
    expect(find.text('Paid · held for you'), findsNothing);
    expect(_key('order-paid-seal'), findsNothing);
    await back(tester);
    expect(_key('order-step-paying'), findsOneWidget);

    service.payGate!.complete();
    await tester.pumpAndSettle();
    expect(_key('order-outcome-paid'), findsOneWidget);
    expect(_key('order-paid-seal'), findsOneWidget);
    // What was paid, with the fee: the total the buyer approved.
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text(AzMoney.ghsExact('152.51')!), findsWidgets);
    expect(find.text(AzMoney.ghsExact('1.51')!), findsOneWidget);
    _expectOneSurface(tester);
  });

  testWidgets('back on the payment keeps the order, not paid', (tester) async {
    final service = _Service();
    await open(tester, service, external: false);
    await tap(tester, 'cart-checkout');
    await back(tester);
    await tester.pumpAndSettle();
    expect(service.payments, 0);
    expect(_key('order-outcome-saved'), findsOneWidget);
  });

  testWidgets('a lost payment answer never says paid or not placed', (
    tester,
  ) async {
    final service = _Service()..payError = http.ClientException('lost');
    final container = await open(tester, service, external: false);
    await tap(tester, 'cart-checkout');
    await tap(tester, 'store-pay-confirm');
    await tester.pumpAndSettle();
    expect(_key('order-outcome-payUnknown'), findsOneWidget);
    expect(find.text('Payment not confirmed'), findsOneWidget);
    expect(find.textContaining('may have gone through'), findsOneWidget);
    expect(_key('order-paid-seal'), findsNothing);
    // The order exists: the basket is done, so it is not ordered twice.
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  testWidgets('a refused payment says why and keeps the order', (tester) async {
    final service = _Service()
      ..payError = ApiException(
        message: 'This store is not taking payments now.',
        statusCode: 400,
      );
    await open(tester, service, external: false);
    await tap(tester, 'cart-checkout');
    await tap(tester, 'store-pay-confirm');
    await tester.pumpAndSettle();
    expect(_key('order-outcome-saved'), findsOneWidget);
    expect(
      find.textContaining('This store is not taking payments now.'),
      findsOneWidget,
    );
  });

  testWidgets('large text fits on a small phone', (tester) async {
    final service = _Service();
    await open(tester, service);
    await tester.binding.setSurfaceSize(const Size(320, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tap(tester, 'cart-checkout');
    expect(tester.takeException(), isNull);
    await tap(tester, 'cart-send-direct');
    await tester.pumpAndSettle();
    expect(_key('order-outcome-direct'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
