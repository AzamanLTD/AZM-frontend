// The shop's aisles: one per catalogue section in the server's order, product
// slots with the cut-out first, the shop's cedi price or "—", sold-out slots
// greyed and labelled, "Only N left" only when the server sent the figure,
// and the tote: pulled into with a long press and drag (Full, Lite) or filled
// with an Add button (Still). The tote says "Not ordered yet" and holds only
// this phone's selection.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_aisles_screen.dart';
import 'package:azaman/marketplace/shop/shop_shelves.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';

class _FixedTier extends AzTierController {
  _FixedTier(this.choice);
  final AzTierOverride choice;
  @override
  AzTierState build() => AzTierState(override: choice, loaded: true);
}

BusinessProduct _p(
  String id, {
  String? priceGhs = '120.00',
  Map<String, dynamic> extra = const {},
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'biz-1',
  'name': 'Item $id',
  'slug': id,
  'priceUsdc': priceGhs == null ? null : 8.0,
  'priceGhs': priceGhs,
  'isActive': true,
  ...extra,
});

RetailProduct _retailOf(BusinessProduct b) => RetailProduct(
  id: b.id,
  name: b.name,
  price: b.priceGhs == null ? null : double.tryParse(b.priceGhs!),
  currency: b.priceGhs == null ? null : 'GHS',
  priceUsdc: b.knownPriceUsdc,
  priceGhs: b.priceGhs,
  imageUrls: b.imageUrls,
  stock: b.stock,
  cutoutUrl: b.cutoutUrl,
  available: b.isActive,
);

ShopShelf _shelf(
  String? id,
  String name,
  List<BusinessProduct> products, {
  bool featured = false,
  int? count,
}) => ShopShelf(
  id: id,
  name: name,
  featured: featured,
  productCount: count ?? products.length,
  products: products,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ThemeProvider> theme() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return p;
  }

  Future<ProviderContainer> pump(
    WidgetTester t, {
    required Future<List<ShopShelf>?> Function() shelves,
    AzTierOverride tier = AzTierOverride.full,
    double textScale = 1,
  }) async {
    final tp = (await t.runAsync(theme))!;
    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        azTierControllerProvider.overrideWith(() => _FixedTier(tier)),
        shopShelvesProvider.overrideWith((ref, id) => shelves()),
      ],
    );
    addTearDown(container.dispose);
    await t.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: ShopAislesScreen(
            businessProfileId: 'biz-1',
            businessName: 'Kojo Mobile',
            retailOf: _retailOf,
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    return container;
  }

  testWidgets('aisles keep the server order, the featured one marked', (
    t,
  ) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s2', 'New phones', [_p('a')], featured: true),
        _shelf('s1', 'Chargers', [_p('b')]),
        _shelf(null, 'More', [_p('c')]),
      ],
    );
    final order = [
      for (final k in ['s2', 's1', 'more'])
        t.getTopLeft(find.byKey(Key('shop-aisle-$k'))).dy,
    ];
    expect(order, [...order]..sort());
    expect(find.byKey(const Key('shop-aisle-featured-s2')), findsOneWidget);
    expect(find.byKey(const Key('shop-aisle-featured-s1')), findsNothing);
  });

  testWidgets('a failed read says so; it never claims an empty shop', (
    t,
  ) async {
    await pump(t, shelves: () async => null);
    expect(find.byKey(const Key('shop-aisles-failed')), findsOneWidget);
    expect(find.byKey(const Key('shop-aisles-empty')), findsNothing);
  });

  testWidgets('a shop with no products says so', (t) async {
    await pump(t, shelves: () async => const []);
    expect(find.byKey(const Key('shop-aisles-empty')), findsOneWidget);
  });

  testWidgets('price is the shop\'s cedi price, or a dash, never USDC', (
    t,
  ) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s', 'Phones', [
          _p('priced', priceGhs: '1800.00'),
          _p('free', priceGhs: null, extra: {'priceUsdc': 5.0}),
        ]),
      ],
    );
    expect(
      t.widget<Text>(find.byKey(const Key('shop-slot-price-priced'))).data,
      contains('1,800.00'),
    );
    expect(
      t.widget<Text>(find.byKey(const Key('shop-slot-price-free'))).data,
      '—',
    );
    expect(find.textContaining('USDC'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('the cut-out leads, then the first photo', (t) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s', 'Phones', [
          _p(
            'cut',
            extra: {
              'imageUrls': ['https://img.test/photo.jpg'],
              'media': {'cutoutUrl': 'https://img.test/cut.png'},
            },
          ),
          _p(
            'photo',
            extra: {
              'imageUrls': ['https://img.test/photo2.jpg'],
            },
          ),
        ]),
      ],
    );
    String urlIn(String id) => t
        .widget<AzamanNetworkImage>(
          find.descendant(
            of: find.byKey(Key('shop-slot-$id')),
            matching: find.byType(AzamanNetworkImage),
          ),
        )
        .imageUrl!;
    expect(urlIn('cut'), 'https://img.test/cut.png');
    expect(urlIn('photo'), 'https://img.test/photo2.jpg');
  });

  testWidgets('sold out is labelled and cannot be picked up', (t) async {
    await pump(
      t,
      tier: AzTierOverride.still,
      shelves: () async => [
        _shelf('s', 'Phones', [
          _p('gone', extra: {'stockState': 'SOLD_OUT', 'soldOut': true}),
          _p('ok'),
        ]),
      ],
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('shop-slot-gone')),
        matching: find.byKey(const Key('eat-dish-unavailable-label')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('shop-add-gone')), findsNothing);
    expect(find.byKey(const Key('shop-add-ok')), findsOneWidget);
  });

  testWidgets('low stock shows only when the server sent a figure', (t) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s', 'Phones', [
          _p('few', extra: {'stockState': 'LOW', 'stockLeft': 2}),
          _p('nofigure', extra: {'stockState': 'LOW'}),
        ]),
      ],
    );
    expect(find.byKey(const Key('shop-slot-low-few')), findsOneWidget);
    expect(find.text('Only 2 left'), findsOneWidget);
    expect(find.byKey(const Key('shop-slot-low-nofigure')), findsNothing);
    expect(find.textContaining('0 left'), findsNothing);
  });

  testWidgets('Still: no drag, an Add button fills the tote, not ordered yet', (
    t,
  ) async {
    final c = await pump(
      t,
      tier: AzTierOverride.still,
      shelves: () async => [
        _shelf('s', 'Phones', [_p('a'), _p('b')]),
      ],
    );
    expect(find.byKey(const Key('shop-drag-a')), findsNothing);
    expect(
      t.widget<Text>(find.byKey(const Key('shop-tote-title'))).data,
      'Your tote is empty',
    );
    await t.tap(find.byKey(const Key('shop-add-a')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(c.read(cartProvider).itemCount, 1);
    expect(
      t.widget<Text>(find.byKey(const Key('shop-tote-title'))).data,
      '1 in your tote',
    );
    final note = t.widget<Text>(find.byKey(const Key('shop-tote-note'))).data!;
    expect(note, startsWith('Not ordered yet'));
    expect(note, contains('120.00'));
  });

  for (final tier in [AzTierOverride.full, AzTierOverride.lite]) {
    testWidgets('${tier.name}: hold and pull a product into the tote', (
      t,
    ) async {
      final c = await pump(
        t,
        tier: tier,
        shelves: () async => [
          _shelf('s', 'Phones', [_p('a')]),
        ],
      );
      expect(find.byKey(const Key('shop-add-a')), findsNothing);
      final from = t.getCenter(find.byKey(const Key('shop-slot-a')));
      final to = t.getCenter(find.byKey(const Key('shop-tote')));
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 400));
      await g.moveTo(to);
      await t.pump();
      expect(
        t.widget<Text>(find.byKey(const Key('shop-tote-title'))).data,
        'Let go to add',
      );
      await g.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(c.read(cartProvider).itemCount, 1);
      expect(find.byKey(const Key('shop-tote-review')), findsOneWidget);
    });
  }

  testWidgets('a product with sizes opens the sheet instead of adding blind', (
    t,
  ) async {
    final c = await pump(
      t,
      tier: AzTierOverride.still,
      shelves: () async => [
        _shelf('s', 'Shoes', [
          _p(
            'sized',
            extra: {
              'variants': [
                {
                  'name': 'Size',
                  'options': ['40', '41'],
                },
              ],
            },
          ),
        ]),
      ],
    );
    await t.tap(find.byKey(const Key('shop-add-sized')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('shop-product-sheet')), findsOneWidget);
    expect(c.read(cartProvider).itemCount, 0);
  });

  testWidgets('tapping a slot opens its sheet with the cedi price', (t) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s', 'Phones', [_p('a', priceGhs: '99.50')]),
      ],
    );
    await t.tap(find.byKey(const Key('shop-slot-a')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(
      t.widget<Text>(find.byKey(const Key('shop-sheet-price'))).data,
      contains('99.50'),
    );
  });

  testWidgets('aisle signs jump; "See all" only when the shelf holds more', (
    t,
  ) async {
    await pump(
      t,
      shelves: () async => [
        _shelf('s1', 'Phones', [_p('a')], count: 14),
        _shelf('s2', 'Chargers', [_p('b')]),
      ],
    );
    expect(find.byKey(const Key('shop-aisle-all-s1')), findsOneWidget);
    expect(find.byKey(const Key('shop-aisle-all-s2')), findsNothing);
    expect(find.byKey(const Key('shop-aisle-sign-s2')), findsOneWidget);
  });

  testWidgets('large text does not overflow', (t) async {
    await pump(
      t,
      textScale: 2,
      tier: AzTierOverride.still,
      shelves: () async => [
        _shelf('s', 'Phones and other long named things', [
          _p('a', extra: {'stockState': 'LOW', 'stockLeft': 2}),
        ]),
      ],
    );
    expect(t.takeException(), isNull);
  });
}
