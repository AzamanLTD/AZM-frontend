import 'dart:convert';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Map<String, dynamic>> _get(String path) async =>
    jsonDecode((await DemoServer.get(path))!.body) as Map<String, dynamic>;

void main() {
  setUp(() => DemoState.instance.reset());

  test(
    'Shop previews, the unconfigured product and checkout agree on cedis',
    () async {
      final discovery = await _get('/discovery/items?category=RETAIL');
      final items = (discovery['items'] as List).cast<Map<String, dynamic>>();
      final prices = {
        for (final item in items) item['id']: item['pricing']['amount'],
      };
      expect(prices['prod-tshirt'], '25.50');
      expect(prices, hasLength(4));

      for (final surface in ['carousel', 'feed']) {
        final page = await _get('/discovery/$surface?category=RETAIL');
        final cards = (page['items'] as List).cast<Map<String, dynamic>>();
        expect({
          for (final card in cards) card['id']: card['pricing']['amount'],
        }, prices);
      }

      for (final item in items) {
        final id = item['id'] as String;
        final price = prices[id];
        final data = await _get('/business/products/$id');
        final product = BusinessProduct.fromJson(
          data['product'] as Map<String, dynamic>,
        );
        expect(product.businessProfileId, item['businessId']);
        expect(product.priceGhs, price, reason: id);
        expect(
          configuredUnitPriceGhs(product.priceGhs, product.optionGroups, {}),
          price,
          reason: id,
        );

        final menu = await _get('/business/${item['bizId']}/menu');
        final shelf = (menu['sections'] as List)
            .expand((section) => section['products'] as List)
            .singleWhere((row) => row['id'] == id);
        expect(shelf['priceGhs'], price, reason: id);

        final response = await DemoServer.post(
          '/storefront/${item['businessId']}/checkout',
          {
            'currency': 'GHS',
            'paymentMode': 'ESCROW',
            'items': [
              {'productId': id, 'quantity': 1},
            ],
          },
        );
        final order = jsonDecode(response!.body)['data']['order'];
        expect(order['amountGhs'], price, reason: id);
        expect(
          (order['items'] as List).single['unitPriceGhs'],
          price,
          reason: id,
        );
      }
    },
  );
}
