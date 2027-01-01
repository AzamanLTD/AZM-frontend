// =============================================================================
// SHOP STORE — phone-size screenshots of a shop's store page and cart.
//
// Not a golden comparison: these render the REAL store page for a phone shop
// with stock the customer can see ("Only 2 left", sold out, back on a day),
// cedi-only prices, and the cart checking out in cedis. They only run when
// AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/shop_store_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/shop/.
// =============================================================================

import '../support/enter_store.dart';
import 'dart:convert';
import 'dart:io';
import 'catalogue_connection.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:azaman/storefront/widgets/shop_presentation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/marketplace/shop/shop_shelf_wall_screen.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

import '../goldens/golden_harness.dart';

final bool _capturing = Platform.environment.containsKey('AZ_CAPTURE');

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _item(
  String id,
  String name,
  String ghs, {
  String section = 's-phones',
  Map<String, dynamic> stock = const {'stockState': 'UNTRACKED'},
  int orders = 4,
  List<Map<String, dynamic>> variants = const [],
}) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'priceUsdc': null,
  'priceGhs': ghs,
  'imageUrls': const [],
  'isActive': true,
  'catalogSectionId': section,
  'totalOrders': orders,
  'variants': variants,
  'category': 'RETAIL',
  'soldOut': stock['stockState'] == 'SOLD_OUT',
  ...stock,
};

final _colours = [
  {
    'name': 'Colour',
    'options': [
      {'name': 'Black', 'priceDelta': 0, 'priceDeltaGhs': '0.00'},
      {'name': 'Gold', 'priceDelta': 0, 'priceDeltaGhs': '50.00'},
    ],
  },
];

final _products = [
  _item(
    'p1',
    'Tecno Spark 20',
    '1800.00',
    stock: {'stockState': 'LOW', 'stockLeft': 2},
    orders: 90,
    variants: _colours,
  ),
  _item(
    'p2',
    'Samsung Galaxy A15',
    '2600.00',
    stock: {'stockState': 'IN_STOCK'},
  ),
  _item(
    'p3',
    'Infinix Hot 40',
    '2100.00',
    stock: {
      'stockState': 'SOLD_OUT',
      'restockExpected': true,
      'restockEta': '2026-12-20',
    },
  ),
  _item(
    'p4',
    'itel A70',
    '950.00',
    stock: {'stockState': 'SOLD_OUT', 'restockExpected': false},
  ),
  _item('p5', 'Clear case', '45.00', section: 's-cases'),
  _item('p6', 'Fast charger 33W', '120.00', section: 's-chargers'),
];

class _Client extends ApiClient {
  int menuStatus = 200;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/storefront/biz-1/shelves') {
      Map<String, dynamic> shelf(
        String? id,
        String name,
        String section, {
        bool featured = false,
      }) {
        final items = _products
            .where((p) => p['catalogSectionId'] == section)
            .toList();
        return {
          'id': id,
          'name': name,
          'featured': featured,
          'productCount': items.length + (featured ? 8 : 0),
          'products': items,
        };
      }

      return _json(200, {
        'success': true,
        'data': {
          'featuredSectionId': 's-phones',
          'shelves': [
            shelf('s-phones', 'New phones', 's-phones', featured: true),
            shelf('s-cases', 'Cases', 's-cases'),
            shelf('s-chargers', 'Chargers', 's-chargers'),
          ],
        },
      });
    }
    if (endpoint.startsWith('/storefront/biz-1/shelves/s-phones')) {
      final items = _products
          .where((p) => p['catalogSectionId'] == 's-phones')
          .toList();
      return _json(200, {
        'success': true,
        'data': {
          'section': {'id': 's-phones', 'name': 'New phones'},
          'facets': {
            'colours': ['Black', 'Gold'],
            'sizes': ['128GB', '256GB'],
            'priceGhs': {'min': '950.00', 'max': '2600.00'},
          },
          'total': items.length,
          'products': items,
        },
      });
    }
    if (endpoint.startsWith('/storefront/biz-1/products')) {
      return _json(200, {
        'success': true,
        'data': {'products': _products},
      });
    }
    if (endpoint.startsWith('/business/BIZ-SHOP01/menu')) {
      if (menuStatus != 200) return _json(menuStatus, {'success': false});
      return _json(200, {
        'success': true,
        'sections': const [],
        'uncategorised': _products,
      });
    }
    if (endpoint.startsWith('/follows/check/')) {
      return _json(200, {'success': true, 'isFollowing': false});
    }
    if (endpoint.startsWith('/showcases/')) {
      return _json(200, {'success': true, 'items': const []});
    }
    return _json(404, {'success': false});
  }
}

class _Service extends BusinessService {
  _Service(ApiClient client) : super(apiClient: client);

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': 'biz-1',
        'bizId': 'BIZ-SHOP01',
        'businessName': 'Kwame Phones',
        'category': 'RETAIL',
        'isVerified': true,
        'isSuspended': false,
        'kybStatus': 'VERIFIED',
        'averageRating': 4.6,
        'reviewCount': 88,
      });

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async =>
      const [];

  @override
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => (invoices: <BusinessInvoice>[], hasMore: false, nextCursor: null);
}

Future<void> _fonts(WidgetTester tester) => tester.runAsync(() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('serif', kGoldenFontPath),
    ('Georgia', kGoldenFontPath),
    ('Inter', kGoldenFontPath),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
});

Future<void> _capture(
  WidgetTester tester, {
  required bool dark,
  required String shot,
  bool interrupt = false,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await _fonts(tester);
  final client = _Client();
  final cart = CartNotifier();
  if (shot == 'cart') {
    cart
      ..addItem(
        businessProfileId: 'biz-1',
        businessName: 'Kwame Phones',
        productId: 'p1',
        name: 'Tecno Spark 20',
        unitPriceGhs: '1850.00',
        variants: const {'Colour': 'Gold'},
      )
      ..addItem(
        businessProfileId: 'biz-1',
        businessName: 'Kwame Phones',
        productId: 'p5',
        name: 'Clear case',
        unitPriceGhs: '45.00',
        quantity: 2,
      );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (templates.contains(shot))
          storefrontExperienceProvider('biz-1').overrideWith(
            (_) async => {
              'presentation': {
                'version': 1,
                'template': shot,
                'heading': 'The weekly edit',
                'palette': 'forest',
                'density': 'airy',
                'media': 'square',
                'selection': [],
                'showDescription': true,
              },
            },
          ),
        apiClientProvider.overrideWithValue(client),
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: client),
        ),
        cartProvider.overrideWith((ref) => cart),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: templates.contains(shot) && dark
                ? Brightness.dark
                : Brightness.light,
            fontFamily: kGoldenFontFamily,
            useMaterial3: true,
          ),
          home: shot == 'cart'
              ? const CartScreen()
              : shot == 'wall'
              ? ShopShelfWallScreen(
                  businessProfileId: 'biz-1',
                  businessName: 'Kwame Phones',
                  shelfKey: 's-phones',
                  title: 'New phones',
                  retailOf: (p) => RetailProduct(
                    id: p.id,
                    name: p.name,
                    price: double.tryParse(p.priceGhs ?? ''),
                    currency: 'GHS',
                    priceGhs: p.priceGhs,
                    stock: p.stock,
                  ),
                )
              : BusinessProfileScreen(
                  bizId: 'BIZ-SHOP01',
                  service: _Service(client),
                ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await enterStoreIfOffered(tester);
  if (interrupt) {
    await checkCatalogueConnection(
      tester,
      'shop',
      find.byType(ShopPresentation),
      (status) => client.menuStatus = status,
    );
  }
  if (shot == 'shelf') {
    await tester.drag(
      find.byKey(const Key('storefront-scroll')),
      const Offset(0, -420),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  if (templates.contains(shot)) {
    expect(find.byType(ShopPresentation), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(ShopPresentation))).brightness,
      dark ? Brightness.dark : Brightness.light,
    );
    expect(
      find
              .textContaining('weekly edit', findRichText: true)
              .evaluate()
              .isNotEmpty ||
          find
              .textContaining('WEEKLY EDIT', findRichText: true)
              .evaluate()
              .isNotEmpty,
      isTrue,
    );
    if (const bool.fromEnvironment('STORE_CAPTURE')) {
      final b = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('capture-root')),
      );
      await tester.runAsync(() async {
        final img = await b.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          '.screenshots/templates/page-$shot${dark ? '-dark' : ''}.png',
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }
    return;
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/shop/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
}

const templates = [
  'lookbook',
  'drop',
  'catalogue',
  'boutique',
  'aisles',
  'spotlight',
];
void main() {
  testWidgets(
    'customer catalogue warns on failed resume and recovers on retry',
    (tester) =>
        _capture(tester, dark: false, shot: 'catalogue', interrupt: true),
  );
  for (final design in templates) {
    testWidgets(
      'customer profile loads $design',
      (tester) => _capture(tester, dark: false, shot: design),
    );
    testWidgets(
      'customer profile loads $design in dark mode',
      (tester) => _capture(tester, dark: true, shot: design),
    );
  }
  for (final shot in ['top', 'shelf', 'wall', 'cart']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Shop store, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _capture(tester, dark: dark, shot: shot),
        skip: !_capturing,
      );
    }
  }
}
