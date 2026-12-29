import 'dart:convert';

import 'package:azaman/marketplace/experiences/restaurant/eat_repeat_order.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Member extends AuthProvider {
  @override
  final User user = User.fromJson({
    'id': 'a',
    'username': 'a',
    'role': 'USER',
    'token': 'test',
  });
}

class _Read extends ApiClient {
  int orders = 0;
  final menus = <String>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/me/shop-orders/old') {
      orders++;
      return http.Response(
        jsonEncode({
          'success': true,
          'order': {
            'id': 'old',
            'status': 'COMPLETED',
            'store': {'id': 'cafe'},
            'items': [
              {'productId': 'milk', 'quantity': 2, 'options': []},
            ],
          },
        }),
        200,
      );
    }
    menus.add(endpoint);
    return http.Response(
      jsonEncode({
        'success': true,
        'data': {
          'business': {
            'id': 'cafe',
            'category': 'FOOD_BEVERAGE',
            'isPausedByOwner': false,
            'name': 'Cafe',
          },
          'products': [
            {
              'id': 'milk',
              'name': 'Milk',
              'priceGhs': '9.00',
              'isAvailable': true,
            },
          ],
        },
      }),
      200,
    );
  }
}

void main() {
  for (final changed in [false, true]) {
    testWidgets(
      'a repeat needs review and respects a concurrent edit ($changed)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final api = _Read();
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith((ref) => _Member()),
            apiClientProvider.overrideWithValue(api),
            storefrontServiceProvider.overrideWithValue(
              StorefrontService(apiClient: api),
            ),
          ],
        );
        addTearDown(container.dispose);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => RepeatMealButton(
                        orderId: 'old',
                        storeId: 'cafe',
                        onMenu: () {},
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
            GoRoute(
              path: AzRoutes.cart,
              builder: (context, state) => const Scaffold(body: Text('Cart')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final press = tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Order again'),
            )
            .onPressed!;
        press();
        press();
        await tester.pump();
        await tester.pumpAndSettle();
        final rendered = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' | ');
        expect(api.orders, 1);
        expect(api.menus, ['/storefront/cafe/products'], reason: rendered);
        expect(
          find.byKey(const ValueKey('meal-repeat-confirm')),
          findsOneWidget,
          reason: rendered,
        );
        expect(container.read(cartProvider).items, isEmpty);
        expect(find.textContaining('18.00'), findsWidgets);
        if (changed) {
          container
              .read(cartProvider.notifier)
              .addItem(
                businessProfileId: 'other',
                businessName: 'Other',
                productId: 'bread',
                name: 'Bread',
                unitPriceGhs: '6.00',
              );
        }
        await tester.tap(find.text('Add to bag'));
        await tester.pumpAndSettle();
        final item = container.read(cartProvider).items.single;
        expect(item.productId, changed ? 'bread' : 'milk');
        expect(item.quantity, changed ? 1 : 2);
        expect(find.text('Cart'), changed ? findsNothing : findsOneWidget);
      },
    );
  }
}
