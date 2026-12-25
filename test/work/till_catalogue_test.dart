import 'dart:convert';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _store = 'east';

class _Catalogue extends Fake implements ApiClient {
  _Catalogue(this.pages);
  final List<Map<String, dynamic>> pages;
  final paths = <Uri>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(headers?['x-azaman-business'], _store);
    paths.add(Uri.parse(endpoint));
    return http.Response(jsonEncode(pages.removeAt(0)), 200);
  }
}

void main() {
  final first = {
    'products': [
      for (var i = 0; i < 50; i++) {'id': 'p$i'},
    ],
    'hasMore': true,
    'nextCursor': 'a+b/c?',
  };
  test(
    'the till searches past the first fifty and keeps one tile per product',
    () async {
      final api = _Catalogue([
        first,
        {
          'products': [
            {'id': 'p49'},
            {'id': 'p50', 'name': 'Stew', 'priceGhs': '9.20'},
          ],
          'hasMore': false,
        },
      ]);
      final products = await TillService(
        api,
        workplaceId: _store,
      ).shelf(branchId: 'osu');
      expect(products, hasLength(51));
      expect(products.last.pesewas, 920);
      expect(api.paths.last.path, '/business-os/pos/products');
      expect(api.paths.last.queryParameters['cursor'], 'a+b/c?');
      expect(api.paths.first.queryParameters, {
        'limit': '50',
        'branchId': 'osu',
      });
    },
  );
  test(
    'a failed or stalled page never becomes an empty or partial catalogue',
    () async {
      for (final page in <Map<String, dynamic>>[
        {'success': false, 'products': []},
        {
          'hasMore': true,
          'products': [
            {'id': 'p51'},
          ],
        },
        {
          'hasMore': true,
          'products': [
            {'id': 'p51'},
          ],
          'nextCursor': 'a+b/c?',
        },
        {'hasMore': true, 'products': [], 'nextCursor': 'next'},
        {
          'products': [{}],
        },
        {},
      ]) {
        await expectLater(
          TillService(_Catalogue([first, page]), workplaceId: _store).shelf(),
          throwsFormatException,
        );
      }
    },
  );
}
