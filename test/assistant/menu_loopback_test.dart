import 'package:azaman/assistant/menu_lookup.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const lab = bool.fromEnvironment('MENU_LAB');
const step = String.fromEnvironment('MENU_STEP');

void main() {
  final network = lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(() => network?.close());
  test(
    'restaurant service choices follow the owner independently of stock',
    () async {
      expect(step, isIn(['soldout', 'restore']));
      const path = '/api/storefront/menu-lab/fulfilment-options';
      final api = ApiClient(
        client: MockClient((req) async {
          expect(req.method, 'GET');
          expect(req.url.path, path);
          expect(req.headers.containsKey('Authorization'), isFalse);
          expect(req.headers.containsKey('x-azaman-business'), isFalse);
          final request = http.Request(
            'GET',
            Uri.parse('http://127.0.0.1:53128$path'),
          )..followRedirects = false;
          return http.Response.fromStream(await network!.send(request));
        }),
      );
      final options = await ShopFulfilmentApi(api).confirmedOptions('menu-lab');
      expect(options.pickup, step == 'restore');
      expect(options.delivery, isFalse);
    },
    skip: !lab,
  );

  test('the public menu follows the kitchen at both scopes', () async {
    expect(step, isIn(['soldout', 'restore']));
    final api = ApiClient(
      client: MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.headers.containsKey('x-azaman-business'), isFalse);
        expect(req.headers.containsKey('Authorization'), isFalse);
        expect(req.url.path, '/api/business/BIZ-MENU-LAB/menu');
        expect(req.url.queryParameters.keys, everyElement('locationId'));
        final request = http.Request(
          'GET',
          Uri.parse('http://127.0.0.1:53128').replace(
            path: req.url.path,
            query: req.url.hasQuery ? req.url.query : null,
          ),
        )..followRedirects = false;
        return http.Response.fromStream(await network!.send(request));
      }),
    );
    for (final branch in [null, 'menu-lab-branch']) {
      final target = MenuTarget(
        bizId: 'BIZ-MENU-LAB',
        businessId: 'menu-lab',
        label: 'Test kitchen',
        locationId: branch,
        tableId: null,
        open: (_) => fail('No navigation'),
      );
      final rows = await target.read(api);
      final rice = searchDishes(
        rows,
        dishQuery('Do they have fried rice?')!,
      ).single;
      expect(rice.item.priceGhs, '45.00');
      expect(
        rice.status,
        step == 'soldout' ? 'Sold out' : 'Available on the menu',
      );
      expect(rice.canReview, step == 'restore');
      expect(searchDishes(rows, 'light soup').single.canReview, isTrue);
    }
  }, skip: !lab);
}
