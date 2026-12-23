import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

class _StudioService extends StorefrontService {
  _StudioService(this.forms);
  final Map<String, String> forms;
  @override
  Future<Map<String, dynamic>?> getPublicExperience(String id) async => {
    'sections': {
      'version': 1,
      'blocks': StoreSections.base,
      'flow': 'rail',
      'price': 'below',
      'accent': null,
      'paper': null,
      'forms': forms,
    },
  };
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
    return {
      'order': {'currency': 'GHS', 'amountGhs': '28.00', 'orderRef': 'EXAMPLE'},
    };
  }
}

void main() {
  for (final i in [0, 1, 2]) {
    final forms = {
      for (final key in ['basket', 'checkout', 'receipt'])
        key: StoreSections.choices[key]![i],
    };
    testWidgets('published order styles retain the unpaid state $forms', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({});
      t.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(
        overrides: [
          storefrontServiceProvider.overrideWithValue(_StudioService(forms)),
        ],
      );
      addTearDown(container.dispose);
      final cart = container.read(cartProvider.notifier);
      cart.startNewCart(businessProfileId: 'biz', businessName: 'Daybreak');
      cart.addItem(
        businessProfileId: 'biz',
        businessName: 'Daybreak',
        productId: 'p1',
        name: 'Pepper burger',
        unitPriceGhs: '28.00',
      );
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: CartScreen.external()),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.text('Pepper burger'), findsOneWidget);
      await t.tap(find.byKey(const Key('cart-checkout')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      await t.tap(find.text('Send order'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.text('Order sent'), findsOneWidget);
      expect(find.textContaining('unpaid'), findsOneWidget);
      expect(
        find.text('Thank you from Daybreak'),
        i == 2 ? findsOneWidget : findsNothing,
      );
      expect(find.byKey(const Key('order-paid-seal')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
