// =============================================================================
// MENU BOOK — phone-size screenshots of the restaurant's menu book.
//
// Not a golden comparison. Only runs when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/menu_book_capture_test.dart --update-goldens
//
// and writes PNGs to docs/screenshots/menu_book/. Photos are network images,
// so they render as their placeholders here.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_book.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');
final _now = DateTime(2026, 12, 8, 13, 0);

BusinessProduct _dish(
  String id,
  String name,
  String ghs,
  String about, {
  bool soldOut = false,
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'bp-1',
  'name': name,
  'slug': id,
  'description': about,
  'priceUsdc': 3,
  'priceGhs': ghs,
  'isActive': true,
  'soldOut': soldOut,
});

CatalogSection _section(
  String id,
  String name,
  List<BusinessProduct> p, {
  String? about,
  String? from,
  String? to,
}) => CatalogSection(
  id: id,
  businessProfileId: 'bp-1',
  name: name,
  description: about,
  displayOrder: 0,
  availableFrom: from,
  availableTo: to,
  isActive: true,
  products: p,
);

final _menu = MenuDocument.build(
  sections: [
    _section('grill', 'From the grill', [
      _dish('g1', 'Grilled tilapia', '120.00', 'Whole fish, banku and shito'),
      _dish('g2', 'Chicken kebab', '65.00', 'Suya spice, onions, pepper'),
      _dish('g3', 'Goat light soup', '80.00', 'With fufu or omo tuo'),
    ], about: 'Charcoal-grilled to order'),
    _section('rice', 'Rice', [
      _dish('r1', 'Jollof rice', '55.00', 'Smoky party jollof, fried plantain'),
      _dish('r2', 'Waakye', '45.00', 'Gari, spaghetti, egg, shito'),
      _dish('r3', 'Fried rice', '50.00', 'With grilled chicken', soldOut: true),
    ]),
    _section('drinks', 'Drinks', [
      _dish('d1', 'Sobolo', '15.00', 'Hibiscus, ginger, cloves'),
      _dish('d2', 'Asaana', '15.00', 'Caramelised corn drink'),
    ]),
  ],
  uncategorised: const [],
  dishesById: const {},
  now: _now,
);

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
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
}

Future<void> _shoot(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  final business = BusinessProfile.fromJson({
    'id': 'bp-1',
    'bizId': 'BIZ-1',
    'businessName': "Auntie Muni's Kitchen",
    'category': 'FOOD_BEVERAGE',
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [themeProvider.overrideWith((ref) => theme)],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: Consumer(
            builder: (context, ref, _) => EatMenuBook(
              config: EatPageConfig(
                business: business,
                data: EatMenuData.of(_menu),
                serving: EatServingState.of(
                  menu: _menu,
                  location: null,
                  now: _now,
                ),
                ordering: EatOrdering(
                  ref: ref,
                  business: business,
                  dishes: const {},
                  mode: RestaurantOrderMode.takeaway,
                  colors: theme.colors,
                ),
                mode: RestaurantOrderMode.takeaway,
                onMode: (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (shot == 'section') {
    await tester.tap(find.byKey(const Key('eat-book-contents-rice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('eat-book-dish-r1')));
    await tester.pumpAndSettle();
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/menu_book/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });
  for (final shot in ['cover', 'section']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Menu book, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
