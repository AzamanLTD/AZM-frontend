// =============================================================================
// RETAIL SHELF — what a shop's shelf shows and what it lets into the bag.
//
//   • prices are the server's: cedi first, else USDC, never a made-up 0;
//   • a product's flat-priced sizes/colours become swatches in its dossier;
//   • a product whose choices change the price (or need an add-on) opens the
//     store's order sheet instead, which prices every option.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/marketplace_vertical_experience_stage.dart';

AzamanColors get _colors => ThemeProvider.getColors(AzamanTheme.light);

const _sizes = ProductOptionGroup(
  name: 'Size',
  required: true,
  maxSelection: 1,
  isVariant: true,
  options: [
    ProductOption(name: 'S'),
    ProductOption(name: 'M'),
    ProductOption(name: 'L'),
  ],
);

const _pricedSizes = ProductOptionGroup(
  name: 'Size',
  required: true,
  maxSelection: 1,
  isVariant: true,
  options: [
    ProductOption(name: 'Regular'),
    ProductOption(name: 'Large', priceDelta: 2),
  ],
);

const _giftWrap = ProductOptionGroup(
  name: 'Gift wrap',
  required: false,
  maxSelection: 1,
  isVariant: false,
  options: [ProductOption(name: 'Wrap it', priceDelta: 1)],
);

BusinessProduct _product(
  String id,
  String name, {
  double usdc = 10,
  String? ghs,
  List<ProductOptionGroup> options = const [],
}) => BusinessProduct(
  id: id,
  businessProfileId: 'bp-1',
  name: name,
  slug: id,
  priceUsdc: usdc,
  priceGhs: ghs,
  totalRevenue: 0,
  imageUrls: const [],
  isActive: true,
  totalOrders: 0,
  optionGroups: options,
);

BusinessProfile _shop(List<BusinessProduct> products) => BusinessProfile(
  id: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Makola Threads',
  category: 'RETAIL',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: 4.6,
  username: 'makola',
  products: products,
);

Future<void> _pump(
  WidgetTester tester,
  List<BusinessProduct> products, {
  void Function(BusinessProduct)? onOrder,
  ThemeProvider? theme,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (theme != null) themeProvider.overrideWith((ref) => theme),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MarketplaceVerticalExperienceStage(
              business: _shop(products),
              colors: _colors,
              onOpenCatalogView: () {},
              onOrderProduct: onOrder,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('swatches', () {
    test('flat-priced required sizes become swatches', () {
      final p = _product('p1', 'Kente shirt', options: [_sizes, _giftWrap]);
      expect(retailSwatchVariants(p), {
        'Size': ['S', 'M', 'L'],
      });
      expect(retailSwatchesCoverOptions(p), isTrue);
    });

    test('a size that costs more is not a swatch', () {
      final p = _product('p1', 'Kente shirt', options: [_pricedSizes]);
      expect(retailSwatchVariants(p), isEmpty);
      expect(retailSwatchesCoverOptions(p), isFalse);
    });
  });

  testWidgets('the shelf shows cedi first, else USDC, never 0', (tester) async {
    await _pump(tester, [
      _product('p1', 'Kente shirt', usdc: 30, ghs: '450.00'),
      _product('p2', 'Tote bag', usdc: 10),
    ]);
    expect(find.byType(RetailCollectionBox), findsOneWidget);
    expect(find.text('GH₵ 450.00'), findsOneWidget);
    expect(find.text('10.00 USDC'), findsOneWidget);
    expect(find.text('Price unavailable'), findsNothing);
  });

  testWidgets('a product with priced choices opens the order sheet', (
    tester,
  ) async {
    BusinessProduct? ordered;
    await _pump(tester, [
      _product('p1', 'Kente shirt', options: [_pricedSizes]),
    ], onOrder: (p) => ordered = p);
    await tester.tap(find.text('Kente shirt'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(ordered?.id, 'p1');
  });

  testWidgets('a plain product opens its dossier with swatches', (
    tester,
  ) async {
    BusinessProduct? ordered;
    await _pump(tester, [
      _product('p1', 'Kente shirt', options: [_sizes]),
    ], onOrder: (p) => ordered = p);
    await tester.tap(find.text('Kente shirt'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(ordered, isNull);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('Add to bag'), findsOneWidget);
  });

  testWidgets('one header: the shelf and its count, on a ledge', (
    tester,
  ) async {
    await _pump(tester, [
      _product('p1', 'Kente shirt'),
      _product('p2', 'Tote bag'),
    ]);
    expect(find.text('Shelf'), findsOneWidget);
    expect(find.text('2 items'), findsOneWidget);
    expect(find.text('Shop this store'), findsNothing);
    expect(find.text('Shop the shelf'), findsNothing);
    expect(find.byKey(const Key('retail-shelf-ledge')), findsOneWidget);
  });

  testWidgets('in dark mode the tiles are a lifted tone of the lower fill', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'azaman_theme': 1});
    final theme = (await tester.runAsync(() async {
      final p = ThemeProvider();
      var guard = 0;
      while (!p.isLoaded && guard++ < 200) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      return p;
    }))!;
    expect(theme.colors.isDark, isTrue);
    await _pump(tester, [_product('p1', 'Kente shirt')], theme: theme);
    final fill = homeLowerFill(true, theme.cardVariant);
    final tile = tester
        .widgetList<Material>(
          find.descendant(
            of: find.byType(RetailProductCard),
            matching: find.byType(Material),
          ),
        )
        .first
        .color!;
    expect(tile, isNot(theme.colors.card));
    expect(tile, isNot(fill));
    expect(
      tile.computeLuminance(),
      greaterThan(fill.computeLuminance()),
      reason: 'the tile is lifted above the ground it stands on',
    );
  });
}
