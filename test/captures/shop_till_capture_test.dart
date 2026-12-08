// =============================================================================
// SHOP TILL — phone-size screenshots of the counter till.
//
// Not a golden comparison: these render the till with scanned lines, the
// cash change and receipt, the Azaman QR waiting and paid, and the
// customer's pay sheet. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/shop_till_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/shop-till/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_till.dart';
import 'package:azaman/marketplace/shop/shop_till_screen.dart';
import 'package:azaman/marketplace/shop/till_pay_sheet.dart';
import 'package:azaman/services/api_client.dart';

import '../goldens/golden_harness.dart';
import '../support/money_access_test_support.dart';

final bool _capturing = Platform.environment.containsKey('AZ_CAPTURE');

final _now = DateTime(2026, 12, 8, 11, 0, 0);
const _token = 'tK9xQ2mZ7vB4nL8pR3sW6yC1';

const _lines = [
  {
    'productId': 'p1',
    'name': 'Tecno Spark 20 · Gold',
    'quantity': 1,
    'unitPriceGhs': '1850.00',
    'lineTotalGhs': '1850.00',
  },
  {
    'productId': 'p2',
    'name': 'Clear case',
    'quantity': 2,
    'unitPriceGhs': '45.00',
    'lineTotalGhs': '90.00',
  },
  {
    'productId': 'p3',
    'name': 'Fast charger 33W',
    'quantity': 1,
    'unitPriceGhs': '120.00',
    'lineTotalGhs': '120.00',
  },
];

Map<String, dynamic> _sale(String status) => {
  'id': 'qs-1',
  'orderRef': 'POS-MK3Q-7HD2A',
  'status': status,
  'amountGhs': '2060.00',
  'lines': _lines,
  'taxGhs': '0.00',
  'expiresAt': _now
      .add(const Duration(minutes: 9, seconds: 12))
      .toUtc()
      .toIso8601String(),
  'qrText': 'azaman-till:v1:$_token',
  if (status == 'PAID') 'customerName': 'Ama Owusu',
};

class _Api extends ShopTillApi {
  _Api({this.paid = false}) : super(ApiClient());
  final bool paid;

  final _shelf = <String, TillProduct>{
    '1': const TillProduct(
      id: 'p1',
      name: 'Tecno Spark 20 · Gold',
      priceGhs: '1850.00',
      stockQty: 6,
    ),
    '2': const TillProduct(
      id: 'p2',
      name: 'Clear case',
      priceGhs: '45.00',
      stockQty: 40,
    ),
    '3': const TillProduct(
      id: 'p3',
      name: 'Fast charger 33W',
      priceGhs: '120.00',
    ),
  };

  @override
  Future<TillSettlement> settlement() async => TillSettlement.fromJson({
    'available': true,
    'methods': ['CASH', 'AZAMAN_QR'],
    'why': {'cash': null, 'qr': null},
  });

  @override
  Future<TillProduct?> lookup(String code) async => _shelf[code];

  @override
  Future<TillReceipt> cashSale({
    required List<Map<String, Object>> items,
    required String cashGivenGhs,
    required String idempotencyKey,
  }) async => TillReceipt.fromCashSale({
    'order': {'id': 'o-9', 'orderRef': 'POS-MK3Q-7HD2A'},
    'computedGrand': '2060.00',
    'computedTax': '0.00',
    'change': '40.00',
    'lines': [
      for (final l in _lines)
        {
          'name': l['name'],
          'quantity': l['quantity'],
          'lineTotal': l['lineTotalGhs'],
        },
    ],
  }, cashGivenGhs: cashGivenGhs);

  @override
  Future<TillQrSale> createQrSale({
    required List<Map<String, Object>> items,
    required String idempotencyKey,
  }) async => TillQrSale.fromJson(_sale('WAITING'));

  @override
  Future<TillQrSale> qrSale(String id) async =>
      TillQrSale.fromJson(_sale(paid ? 'PAID' : 'WAITING'));

  @override
  Future<TillPaySale> tillPaySale(String token) async =>
      TillPaySale.fromJson({..._sale('WAITING'), 'storeName': 'Kwame Phones'});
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

Future<void> _settle(WidgetTester tester, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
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
  final api = _Api(paid: shot == 'qr_paid');
  final Widget home = shot == 'customer_pay'
      ? Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () =>
                    showTillPaySheet(context, _token, now: () => _now),
                child: const Text('open'),
              ),
            ),
          ),
        )
      : ShopTillScreen(
          storeName: 'Kwame Phones',
          bizId: 'BIZ-1',
          canChangeSettings: true,
          poll: shot == 'qr_paid'
              ? const Duration(milliseconds: 200)
              : Duration.zero,
          now: () => _now,
          scanner: (context, onCode) async {
            for (final code in ['1', '2', '2', '3']) {
              await onCode(code);
            }
          },
        );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shopTillApiProvider.overrideWithValue(api),
        unlockedMoneyAccess(),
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
  if (shot == 'customer_pay') {
    await tester.tap(find.text('open'));
    await _settle(tester);
  } else {
    await tester.tap(find.byKey(const ValueKey('till-scan')));
    await _settle(tester);
  }
  if (shot == 'cash_change' || shot == 'receipt') {
    await tester.tap(find.byKey(const ValueKey('till-pay-cash')));
    await _settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('till-cash-given')),
      '2100',
    );
    await _settle(tester);
    if (shot == 'receipt') {
      await tester.tap(find.byKey(const ValueKey('till-cash-confirm')));
      await _settle(tester);
    }
  }
  if (shot == 'qr_waiting' || shot == 'qr_paid') {
    await tester.tap(find.byKey(const ValueKey('till-pay-qr')));
    await _settle(tester);
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/shop-till/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  // Let the page's timers run out before the test ends.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

void main() {
  for (final shot in [
    'till',
    'cash_change',
    'receipt',
    'qr_waiting',
    'qr_paid',
    'customer_pay',
  ]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Shop till, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _capture(tester, dark: dark, shot: shot),
        skip: !_capturing,
      );
    }
  }
}
