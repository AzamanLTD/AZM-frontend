import 'package:azaman/marketplace/shop/shop_shelves.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a listing takes its seller from the public shelf response', () {
    const data = {
      'business': {'id': 'shop'},
      'products': [
        {'id': 'p'},
      ],
    };
    expect(
      ShopWall.fromJson(
        data,
        expectedOwner: 'shop',
      ).products.single.businessProfileId,
      'shop',
    );
    expect(
      ShopShelf.fromJson(data, owner: 'shop').products.single.businessProfileId,
      'shop',
    );
    expect(
      () => ShopWall.fromJson(data, expectedOwner: 'other'),
      throwsFormatException,
    );
    expect(
      () => ShopShelf.fromJson(const {
        'products': [
          {'id': 'p', 'businessProfileId': 'other'},
        ],
      }, owner: 'shop'),
      throwsFormatException,
    );
  });
  test(
    'a shelf from the server: its products carry cedi price, stock and cut-out',
    () {
      final shelf = ShopShelf.fromJson(const {
        'id': 's-phones',
        'name': 'New phones',
        'featured': true,
        'productCount': 14,
        'products': [
          {
            'id': 'p1',
            'businessProfileId': 'b',
            'name': 'Tecno Spark 20',
            'slug': 'p1',
            'priceUsdc': null,
            'priceGhs': '1800.00',
            'cutoutUrl': 'https://res.cloudinary.com/demo/spark.png',
            'stockState': 'LOW',
            'stockLeft': 2,
            'soldOut': false,
          },
        ],
      });
      expect(shelf.featured, isTrue);
      expect(shelf.productCount, 14);
      expect(shelf.wallKey, 's-phones');
      final p = shelf.products.single;
      expect(p.priceGhs, '1800.00');
      expect(p.cutoutUrl, 'https://res.cloudinary.com/demo/spark.png');
      expect(p.stock.shelfNote, 'Only 2 left');
      expect(
        ShopShelf.fromJson(const {'id': null, 'name': 'More'}).wallKey,
        'more',
      );
    },
  );

  test('a cut-out that is not https is not shown', () {
    final shelf = ShopShelf.fromJson(const {
      'id': 's',
      'name': 'S',
      'products': [
        {'id': 'p', 'name': 'P', 'cutoutUrl': 'http://x/y.png'},
      ],
    });
    expect(shelf.products.single.cutoutUrl, isNull);
  });

  test('the wall: its filters, and the query it sends', () {
    final wall = ShopWall.fromJson(const {
      'section': {'name': 'New phones'},
      'facets': {
        'colours': ['Black', 'Gold'],
        'sizes': ['128GB'],
        'priceGhs': {'min': '950.00', 'max': '2600.00'},
      },
      'total': 3,
      'products': [],
    });
    expect(wall.name, 'New phones');
    expect(wall.colours, ['Black', 'Gold']);
    expect(wall.minGhs, '950.00');
    const f = ShopWallFilters(
      query: ' spark ',
      colours: {'black'},
      inStockOnly: true,
      sort: 'price_asc',
    );
    expect(f.toQuery(), {
      'q': 'spark',
      'colour': 'black',
      'inStock': 'true',
      'sort': 'price_asc',
      'limit': '100',
    });
    expect(
      f,
      const ShopWallFilters(
        query: ' spark ',
        colours: {'black'},
        inStockOnly: true,
        sort: 'price_asc',
      ),
    );
  });
}
