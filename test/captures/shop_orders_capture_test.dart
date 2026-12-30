// =============================================================================
// SHOP ORDERS — phone-size screenshots of pickup and delivery.
//
// Not a golden comparison: these render the real cart with delivery to a
// saved address, the customer's order with its steps and pickup QR, the
// staff orders board, and a wrong code refused at handover. They only run
// when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/shop_orders_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/shop-orders/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import '../support/pickup_staff.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';

import '../goldens/golden_harness.dart';

final bool _capturing = Platform.environment.containsKey('AZ_CAPTURE');

Map<String, dynamic> _order(
  String id,
  String ref, {
  String? stage,
  String fulfilment = 'PICKUP',
  String payment = 'PAID',
  List<String> next = const [],
  bool canHandOver = true,
  List<(String, int)> items = const [('Tecno Spark 20 · Gold', 1)],
  String amount = '1850.00',
  String customer = 'Ama Owusu',
  bool withCode = false,
}) {
  final last = fulfilment == 'DELIVERY' ? 'OUT_FOR_DELIVERY' : 'READY';
  const order = ['ACCEPTED', 'PACKED', 'READY', 'OUT_FOR_DELIVERY'];
  final reached = stage == null ? -1 : order.indexOf(stage);
  bool done(String s) => reached >= order.indexOf(s) && reached >= 0;
  return {
    'id': id,
    'orderRef': ref,
    'status': 'PAID',
    'payment': payment,
    'fulfilment': fulfilment,
    'stage': stage,
    'steps': [
      {'stage': 'PLACED', 'done': true},
      {'stage': 'ACCEPTED', 'done': done('ACCEPTED')},
      {'stage': 'PACKED', 'done': done('PACKED')},
      {'stage': last, 'done': stage == last},
      {'stage': 'HANDED_OVER', 'done': false},
    ],
    'nextStages': next,
    'canHandOver': canHandOver,
    'items': [
      for (final (name, qty) in items) {'name': name, 'quantity': qty},
    ],
    'currency': 'GHS',
    'amount': amount,
    'customer': {'id': 7, 'displayName': customer},
    'store': {'id': 'biz-1', 'name': 'Kwame Phones'},
    if (fulfilment == 'DELIVERY')
      'deliveryAddress': {
        'line1': '12 Oxford St',
        'area': 'Osu',
        'city': 'Accra',
        'landmark': 'Opposite the Vodafone office',
        'phone': '024 555 0123',
      },
    if (withCode) 'pickupCode': '246810',
    if (withCode) 'pickupQr': 'azaman-pickup:v1:$id:246810',
  };
}

class _Api extends ShopFulfilmentApi {
  _Api() : super(ApiClient());

  @override
  Future<List<SavedAddress>> addresses() async => const [
    SavedAddress(
      id: 'ad-1',
      label: 'Home',
      line1: '12 Oxford St',
      area: 'Osu',
      city: 'Accra',
      isDefault: true,
    ),
    SavedAddress(
      id: 'ad-2',
      label: 'Work',
      line1: '3 Independence Ave',
      area: 'Ridge',
      city: 'Accra',
    ),
  ];

  @override
  Future<ShopFulfilmentOptions> storeOptions(String businessProfileId) async =>
      const ShopFulfilmentOptions();

  @override
  Future<ShopOrderView> myOrder(String orderId) async => ShopOrderView.fromJson(
    _order(
      'o-1',
      'ORD-7K2Q',
      stage: 'PACKED',
      items: const [('Tecno Spark 20 · Gold', 1), ('Clear case', 2)],
      amount: '1940.00',
      withCode: true,
    ),
  );

  @override
  Future<List<ShopOrderView>> staffOrders({bool done = false}) async => [
    for (final o in [
      _order(
        'a1',
        'ORD-9F3M',
        next: const ['ACCEPTED'],
        canHandOver: false,
        items: const [('Samsung Galaxy A15', 1)],
        amount: '2600.00',
        customer: 'Kojo Mensah',
      ),
      _order(
        'b2',
        'ORD-4T8D',
        fulfilment: 'DELIVERY',
        stage: 'ACCEPTED',
        next: const ['PACKED'],
        items: const [('Fast charger 33W', 1), ('Clear case', 1)],
        amount: '165.00',
        customer: 'Efua Asante',
      ),
      _order(
        'c3',
        'ORD-2W6P',
        stage: 'PACKED',
        payment: 'AT_STORE',
        next: const ['READY'],
        items: const [('itel A70', 1)],
        amount: '950.00',
        customer: 'Yaw Boateng',
      ),
      _order('d4', 'ORD-7K2Q', stage: 'READY'),
    ])
      ShopOrderView.fromJson(o),
  ];

  @override
  Future<ShopOrderView> handOver({
    String? orderId,
    required String code,
    bool collected = false,
  }) async => throw ApiException(
    message: 'Wrong code',
    statusCode: 403,
    code: 'PICKUP_CODE_MISMATCH',
  );
}

Future<void> _fonts(WidgetTester tester) => tester.runAsync(() async {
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
});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _capture(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await _fonts(tester);
  final cart = CartNotifier();
  if (shot == 'cart_delivery') {
    cart
      ..addItem(
        businessProfileId: 'biz-1',
        businessName: 'Kwame Phones',
        productId: 'p1',
        name: 'Tecno Spark 20',
        unitPriceGhs: '1850.00',
        variants: const {'Colour': 'Gold'},
        experiencePreset: 'SHOP_FLOOR',
      )
      ..addItem(
        businessProfileId: 'biz-1',
        businessName: 'Kwame Phones',
        productId: 'p5',
        name: 'Clear case',
        unitPriceGhs: '45.00',
        quantity: 2,
        experiencePreset: 'SHOP_FLOOR',
      );
  }
  final Widget home = switch (shot) {
    'cart_delivery' => const CartScreen(),
    'order' => const ShopOrderScreen(orderId: 'o-1'),
    _ => const ShopStaffOrdersScreen(
      canWork: true,
      storeName: 'Kwame Phones',
      poll: Duration.zero,
    ),
  };
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shopFulfilmentApiProvider.overrideWithValue(_Api()),
        if (shot == 'handover') authProvider.overrideWith((_) => PickupStaff()),
        cartProvider.overrideWith((ref) => cart),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          darkTheme: ThemeData(
            fontFamily: kGoldenFontFamily,
            useMaterial3: true,
            brightness: Brightness.dark,
          ),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: home,
        ),
      ),
    ),
  );
  await _settle(tester);
  if (shot == 'cart_delivery') {
    await tester.tap(find.byKey(const ValueKey('cart-fulfilment-delivery')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('cart-addresses')));
    await _settle(tester);
  }
  if (shot == 'handover') {
    final button = find.byKey(const ValueKey('shop-order-handover-c3'));
    await tester.ensureVisible(button);
    await _settle(tester);
    await tester.tap(button);
    await _settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('handover-code')),
      '135790',
    );
    await tester.tap(find.byKey(const ValueKey('handover-confirm')));
    await _settle(tester);
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/shop-orders/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  ); // Let the sheet's and the buzz's timers run out before the test ends.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

void main() {
  for (final shot in ['cart_delivery', 'order', 'staff', 'handover']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Shop orders, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _capture(tester, dark: dark, shot: shot),
        skip: !_capturing,
      );
    }
  }
}
