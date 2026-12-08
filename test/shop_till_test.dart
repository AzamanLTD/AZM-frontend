// Shop stage 5, app side: the counter till on the phone (scan, cash with
// change and a receipt, an Azaman QR the customer pays, the till's own
// switches) and the customer paying a till QR from their cedi wallet.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/marketplace/shop/shop_till.dart';
import 'package:azaman/marketplace/shop/shop_till_screen.dart';
import 'package:azaman/marketplace/shop/till_pay_sheet.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/qr_scanner_screen.dart' show scannedTillToken;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/security/second_factor.dart';

import 'support/money_access_test_support.dart';

const _token = 'tK9xQ2mZ7vB4nL8pR3sW6yC1';

TillProduct _phone({int? stock = 5}) => TillProduct(
  id: 'p1',
  name: 'Tecno Spark 20',
  priceGhs: '1850.00',
  stockQty: stock,
  barcode: '6941059612345',
  sku: 'TEC-S20',
);

const _case = TillProduct(
  id: 'p2',
  name: 'Clear case',
  priceGhs: '45.00',
  barcode: '5012345678900',
);

Map<String, dynamic> _qrJson({
  String status = 'WAITING',
  String? customerName,
  DateTime? expiresAt,
}) => {
  'id': 'qs-1',
  'orderRef': 'POS-QR7K2',
  'status': status,
  'amountGhs': '1940.00',
  'lines': [
    {
      'productId': 'p1',
      'name': 'Tecno Spark 20',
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
  ],
  'taxGhs': '0.00',
  'expiresAt': (expiresAt ?? DateTime.now().add(const Duration(minutes: 10)))
      .toUtc()
      .toIso8601String(),
  'qrText': 'azaman-till:v1:$_token',
  'customerName': ?customerName,
};

/// The till's server, recorded: what each call sent and what it answers.
class _FakeTill extends ShopTillApi {
  _FakeTill({
    this.methods = const ['CASH', 'AZAMAN_QR'],
    this.why = const {'cash': null, 'qr': null},
  }) : super(ApiClient());

  List<String> methods;
  Map<String, String?> why;
  final codes = <String, TillProduct>{
    '6941059612345': _phone(),
    'TEC-S20': _phone(),
    '5012345678900': _case,
  };
  final lookups = <String>[];
  final cashCalls = <Map<String, Object?>>[];
  final qrCreates = <Map<String, Object?>>[];
  final settingsPatches = <Map<String, bool?>>[];
  int qrReads = 0;
  int cancels = 0;
  Object? cashError;

  /// What GET /pos/qr-sale/:id answers, in turn (the last one repeats).
  List<Map<String, dynamic>> qrAnswers = [_qrJson()];
  TillSettings settingsNow = const TillSettings(
    cash: true,
    qr: true,
    cashAllowed: true,
    qrAllowed: false,
  );

  @override
  Future<TillSettlement> settlement() async => TillSettlement.fromJson({
    'available': methods.isNotEmpty,
    'currency': 'GHS',
    'methods': methods,
    'why': why,
  });

  @override
  Future<TillSettings> settings() async => settingsNow;

  @override
  Future<TillSettings> saveSettings({bool? cash, bool? qr}) async {
    settingsPatches.add({'cash': cash, 'qr': qr});
    settingsNow = TillSettings(
      cash: cash ?? settingsNow.cash,
      qr: qr ?? settingsNow.qr,
      cashAllowed: settingsNow.cashAllowed,
      qrAllowed: settingsNow.qrAllowed,
    );
    return settingsNow;
  }

  @override
  Future<TillProduct?> lookup(String code) async {
    lookups.add(code);
    return codes[code];
  }

  @override
  Future<List<TillProduct>> products(String bizId) async => [
    _phone(),
    _case,
    const TillProduct(id: 'p3', name: 'Charger 33W', priceGhs: null),
  ];

  @override
  Future<TillReceipt> cashSale({
    required List<Map<String, Object>> items,
    required String cashGivenGhs,
    required String idempotencyKey,
  }) async {
    cashCalls.add({
      'items': items,
      'cashGivenGhs': cashGivenGhs,
      'idempotencyKey': idempotencyKey,
    });
    final error = cashError;
    if (error != null) throw error;
    return TillReceipt.fromCashSale({
      'success': true,
      'order': {
        'id': 'o-9',
        'orderRef': 'POS-MK3Q-7HD2A',
        'amountGhs': '1940.00',
      },
      'duplicate': false,
      'currency': 'GHS',
      'computedSubtotal': '1940.00',
      'computedTax': '0.00',
      'computedGrand': '1940.00',
      'change': '60.00',
      'lines': [
        {
          'productId': 'p1',
          'name': 'Tecno Spark 20',
          'quantity': 1,
          'unitPrice': '1850.00',
          'lineTotal': '1850.00',
        },
        {
          'productId': 'p2',
          'name': 'Clear case',
          'quantity': 2,
          'unitPrice': '45.00',
          'lineTotal': '90.00',
        },
      ],
    }, cashGivenGhs: cashGivenGhs);
  }

  @override
  Future<TillQrSale> createQrSale({
    required List<Map<String, Object>> items,
    required String idempotencyKey,
  }) async {
    qrCreates.add({'items': items, 'idempotencyKey': idempotencyKey});
    return TillQrSale.fromJson(_qrJson());
  }

  @override
  Future<TillQrSale> qrSale(String id) async {
    final i = qrReads < qrAnswers.length ? qrReads : qrAnswers.length - 1;
    qrReads++;
    return TillQrSale.fromJson({...qrAnswers[i], 'qrText': null});
  }

  @override
  Future<TillQrSale> cancelQrSale(String id) async {
    cancels++;
    return TillQrSale.fromJson(_qrJson(status: 'CANCELLED'));
  }
}

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

var _keys = 0;

Future<_FakeTill> _pumpTill(
  WidgetTester tester,
  _FakeTill api, {
  List<String> scans = const [],
  bool canSettings = false,
  Duration poll = const Duration(seconds: 2),
  List<({bool added, String message})>? results,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [shopTillApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: ShopTillScreen(
          storeName: 'Kwame Phones',
          bizId: 'BIZ-1',
          canChangeSettings: canSettings,
          poll: poll,
          mintKey: () => 'key-${++_keys}',
          scanner: (context, onCode) async {
            for (final code in scans) {
              final r = await onCode(code);
              results?.add(r);
            }
          },
        ),
      ),
    ),
  );
  await _frames(tester);
  return api;
}

Future<void> _scan(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('till-scan')));
  await _frames(tester);
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('reading', () {
    test('a till QR gives its token; other text does not', () {
      expect(tillPayToken('azaman-till:v1:$_token'), _token);
      expect(tillPayToken('  azaman-till:v1:$_token\n'), _token);
      expect(tillPayToken('azaman-till:v1:short'), isNull);
      expect(tillPayToken('azaman-till:v2:$_token'), isNull);
      expect(tillPayToken('azaman-pickup:v1:o-1:246810'), isNull);
      expect(tillPayToken('azaman-till:v1:../../etc/passwd/xxxxxxx'), isNull);
    });

    test('the general scanner routes a till QR only in its default mode', () {
      expect(scannedTillToken('azaman-till:v1:$_token'), _token);
      expect(
        scannedTillToken('azaman-till:v1:$_token', pickUsername: true),
        isNull,
      );
      expect(
        scannedTillToken('azaman-till:v1:$_token', pickTable: true),
        isNull,
      );
      expect(scannedTillToken('azaman://user/ama'), isNull);
      expect(scannedTillToken('https://azaman.app/t/abc'), isNull);
    });

    test('the settlement says why a method is off, in plain words', () {
      final s = TillSettlement.fromJson({
        'available': true,
        'methods': ['AZAMAN_QR'],
        'why': {'cash': 'OFF_ADMIN', 'qr': null},
      });
      expect(s.cash, isFalse);
      expect(s.qr, isTrue);
      expect(
        s.offWords(cash: true),
        'Azaman has turned Cash off for this store.',
      );
      final platform = TillSettlement.fromJson({
        'available': false,
        'methods': [],
        'why': {'cash': 'OFF_PLATFORM', 'qr': 'OFF_BUSINESS'},
      });
      expect(platform.offWords(cash: true), contains('not switched on'));
      expect(platform.offWords(cash: false), contains('till settings'));
    });

    test('the cart sums in pesewas and keeps one key per sale', () {
      var cart = const TillCart().add(_phone()).add(_case).add(_case);
      expect(cart.itemCount, 3);
      expect(cart.totalGhs, '1940.00');
      expect(cart.wireItems, [
        {'productId': 'p1', 'quantity': 1},
        {'productId': 'p2', 'quantity': 2},
      ]);
      cart = cart.setQuantity('p2', 0);
      expect(cart.lines.single.product.id, 'p1');

      var n = 0;
      final key = TillSaleKey(mint: () => 'k${++n}');
      expect(key.keyFor('a'), 'k1');
      expect(key.keyFor('a'), 'k1', reason: 'a retry keeps its key');
      expect(key.keyFor('b'), 'k2', reason: 'a changed sale is a new one');
      key.reset();
      expect(key.keyFor('b'), 'k3');
    });

    test('an item that cannot go on says why', () {
      expect(
        tillCannotAdd(_phone(stock: 0)),
        'Tecno Spark 20 is out of stock.',
      );
      expect(
        tillCannotAdd(_phone(stock: 2), already: 2),
        'Only 2 of Tecno Spark 20 are in stock.',
      );
      expect(
        tillCannotAdd(const TillProduct(id: 'x', name: 'Charger')),
        contains('no cedi price'),
      );
      expect(tillCannotAdd(_phone()), isNull);
    });

    test('a held-up barcode is taken once, then again after a pause', () {
      final d = TillScanDebouncer();
      final t = DateTime(2026, 12, 8, 10);
      expect(d.accept('A', t), isTrue);
      expect(d.accept('A', t.add(const Duration(milliseconds: 500))), isFalse);
      expect(d.accept('B', t.add(const Duration(milliseconds: 200))), isFalse);
      expect(d.accept('B', t.add(const Duration(milliseconds: 600))), isTrue);
      expect(d.accept('A', t.add(const Duration(milliseconds: 1000))), isTrue);
      expect(d.accept('A', t.add(const Duration(milliseconds: 1400))), isFalse);
      expect(d.accept('A', t.add(const Duration(milliseconds: 2600))), isTrue);
    });

    test('the API sends the cash sale the server expects', () async {
      final sent = <(String, Map<String, dynamic>?)>[];
      final api = ShopTillApi(_RecordingClient(sent));
      final receipt = await api.cashSale(
        items: const [
          {'productId': 'p1', 'quantity': 2},
        ],
        cashGivenGhs: '4000.00',
        idempotencyKey: 'sale-1',
      );
      expect(sent.single.$1, '/business-os/pos/order');
      expect(sent.single.$2, {
        'items': [
          {'productId': 'p1', 'quantity': 2},
        ],
        'paymentMethod': 'CASH',
        'cashGiven': '4000.00',
        'idempotencyKey': 'sale-1',
      });
      expect(receipt.orderRef, 'POS-1');
      expect(receipt.changeGhs, '300.00');
    });
  });

  group('the till', () {
    testWidgets('each scan adds one; a second scan counts the line up', (
      tester,
    ) async {
      final results = <({bool added, String message})>[];
      final api = await _pumpTill(
        tester,
        _FakeTill(),
        scans: ['6941059612345', '5012345678900', '5012345678900'],
        results: results,
      );
      expect(_text(tester, 'till-count'), 'No items yet');
      await _scan(tester);
      expect(results.every((r) => r.added), isTrue);
      expect(results.last.message, 'Clear case × 2');
      expect(_text(tester, 'till-count'), '3 items');
      expect(_text(tester, 'till-total'), AzMoney.ghsExact('1940.00'));
      expect(_text(tester, 'till-qty-p2'), '2');
      // The case's second scan is answered from the sale, not the server.
      expect(api.lookups, ['6941059612345', '5012345678900']);

      await tester.tap(find.byKey(const ValueKey('till-plus-p1')));
      await _frames(tester);
      expect(_text(tester, 'till-qty-p1'), '2');
      await tester.tap(find.byKey(const ValueKey('till-minus-p1')));
      await tester.tap(find.byKey(const ValueKey('till-remove-p2')));
      await _frames(tester);
      expect(_text(tester, 'till-count'), '1 item');
      expect(find.byKey(const ValueKey('till-line-p2')), findsNothing);
    });

    testWidgets(
      'an unknown code and an out-of-stock item are refused plainly',
      (tester) async {
        final api = _FakeTill()..codes['000111'] = _phone(stock: 0);
        final results = <({bool added, String message})>[];
        await _pumpTill(
          tester,
          api,
          scans: ['999999', '000111'],
          results: results,
        );
        await _scan(tester);
        expect(results[0].added, isFalse);
        expect(
          results[0].message,
          'No product in this store has the code 999999.',
        );
        expect(results[1].message, 'Tecno Spark 20 is out of stock.');
        expect(_text(tester, 'till-count'), 'No items yet');
      },
    );

    testWidgets('cash: change shows, the sale is sent, the receipt follows', (
      tester,
    ) async {
      final api = await _pumpTill(
        tester,
        _FakeTill(),
        scans: ['6941059612345', '5012345678900', '5012345678900'],
      );
      await _scan(tester);
      await tester.tap(find.byKey(const ValueKey('till-pay-cash')));
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('till-cash-given')),
        '2000',
      );
      await _frames(tester);
      expect(_text(tester, 'till-cash-change'), AzMoney.ghsExact('60.00'));
      await tester.tap(find.byKey(const ValueKey('till-cash-confirm')));
      await _frames(tester, 12);

      expect(api.cashCalls.single, {
        'items': [
          {'productId': 'p1', 'quantity': 1},
          {'productId': 'p2', 'quantity': 2},
        ],
        'cashGivenGhs': '2000.00',
        'idempotencyKey': 'key-$_keys',
      });
      expect(_text(tester, 'till-receipt-ref'), 'POS-MK3Q-7HD2A');
      expect(_text(tester, 'till-receipt-total'), AzMoney.ghsExact('1940.00'));
      expect(_text(tester, 'till-receipt-change'), AzMoney.ghsExact('60.00'));
      expect(find.text('Paid in cash'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('till-new-sale')));
      await _frames(tester, 12);
      expect(_text(tester, 'till-count'), 'No items yet');
    });

    testWidgets('cash short of the total cannot be taken', (tester) async {
      final api = await _pumpTill(
        tester,
        _FakeTill(),
        scans: ['6941059612345'],
      );
      await _scan(tester);
      await tester.tap(find.byKey(const ValueKey('till-pay-cash')));
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('till-cash-given')),
        '1000',
      );
      await _frames(tester);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('till-cash-confirm')),
      );
      expect(button.onPressed, isNull);
      expect(api.cashCalls, isEmpty);
    });

    testWidgets(
      'out of stock at the server is said plainly; a retry keeps the key',
      (tester) async {
        final api = _FakeTill()
          ..cashError = ApiException(
            message: 'Insufficient stock for product: Tecno Spark 20',
            statusCode: 409,
            code: 'POS_INSUFFICIENT_STOCK',
            body: {'productId': 'p1', 'name': 'Tecno Spark 20'},
          );
        await _pumpTill(tester, api, scans: ['6941059612345']);
        await _scan(tester);
        await tester.tap(find.byKey(const ValueKey('till-pay-cash')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('till-cash-quick-185000')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('till-cash-confirm')));
        await _frames(tester);
        expect(
          _text(tester, 'till-cash-error'),
          'Not enough Tecno Spark 20 in stock. Change the quantity and try again.',
        );
        await tester.tap(find.byKey(const ValueKey('till-cash-confirm')));
        await _frames(tester);
        expect(api.cashCalls, hasLength(2));
        expect(
          api.cashCalls[0]['idempotencyKey'],
          api.cashCalls[1]['idempotencyKey'],
        );
      },
    );

    testWidgets('cash off: no Cash button, and the till says why', (
      tester,
    ) async {
      await _pumpTill(
        tester,
        _FakeTill(
          methods: const ['AZAMAN_QR'],
          why: const {'cash': 'OFF_BUSINESS', 'qr': null},
        ),
      );
      expect(find.byKey(const ValueKey('till-pay-cash')), findsNothing);
      expect(find.byKey(const ValueKey('till-pay-qr')), findsOneWidget);
      expect(
        _text(tester, 'till-cash-off'),
        'Cash is turned off in this store’s till settings.',
      );
    });

    testWidgets('both off: no payment buttons, two plain reasons', (
      tester,
    ) async {
      await _pumpTill(
        tester,
        _FakeTill(
          methods: const [],
          why: const {'cash': 'OFF_PLATFORM', 'qr': 'OFF_PLATFORM'},
        ),
      );
      expect(find.byKey(const ValueKey('till-pay-cash')), findsNothing);
      expect(find.byKey(const ValueKey('till-pay-qr')), findsNothing);
      expect(find.byKey(const ValueKey('till-cash-off')), findsOneWidget);
      expect(find.byKey(const ValueKey('till-qr-off')), findsOneWidget);
    });

    testWidgets('Azaman QR: waiting, then paid by polling, then the receipt', (
      tester,
    ) async {
      final api = _FakeTill()
        ..qrAnswers = [
          _qrJson(),
          _qrJson(status: 'PAID', customerName: 'Ama Owusu'),
        ];
      await _pumpTill(tester, api, scans: ['6941059612345']);
      await _scan(tester);
      await tester.tap(find.byKey(const ValueKey('till-pay-qr')));
      await _frames(tester);
      expect(api.qrCreates.single['items'], [
        {'productId': 'p1', 'quantity': 1},
      ]);
      expect(find.byKey(const ValueKey('till-qr-waiting')), findsOneWidget);
      expect(_text(tester, 'till-qr-amount'), AzMoney.ghsExact('1940.00'));
      expect(find.text('Kwame Phones'), findsWidgets);
      expect(_text(tester, 'till-qr-countdown'), contains('expires in 9:'));

      await tester.pump(const Duration(seconds: 2));
      await _frames(tester);
      expect(api.qrReads, 1);
      expect(find.byKey(const ValueKey('till-qr-waiting')), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await _frames(tester);
      expect(api.qrReads, 2);
      expect(find.text('Paid by Ama Owusu'), findsOneWidget);

      // Polling stops once it is paid.
      await tester.pump(const Duration(seconds: 6));
      expect(api.qrReads, 2);

      await tester.tap(find.byKey(const ValueKey('till-qr-done')));
      await _frames(tester, 12);
      expect(_text(tester, 'till-receipt-title'), 'Paid by Ama Owusu');
      expect(_text(tester, 'till-receipt-total'), AzMoney.ghsExact('1940.00'));
      await tester.tap(find.byKey(const ValueKey('till-new-sale')));
      await _frames(tester, 12);
      expect(_text(tester, 'till-count'), 'No items yet');
    });

    testWidgets('Azaman QR expired: a new QR is a new sale with a new key', (
      tester,
    ) async {
      final api = _FakeTill()..qrAnswers = [_qrJson(status: 'EXPIRED')];
      await _pumpTill(tester, api, scans: ['6941059612345']);
      await _scan(tester);
      await tester.tap(find.byKey(const ValueKey('till-pay-qr')));
      await _frames(tester);
      await tester.pump(const Duration(seconds: 2));
      await _frames(tester);
      expect(find.text('This QR has expired'), findsOneWidget);

      api.qrAnswers = [_qrJson()];
      api.qrReads = 0;
      await tester.tap(find.byKey(const ValueKey('till-qr-renew')));
      await _frames(tester, 12);
      expect(api.qrCreates, hasLength(2));
      expect(
        api.qrCreates[0]['idempotencyKey'],
        isNot(api.qrCreates[1]['idempotencyKey']),
      );
      expect(find.byKey(const ValueKey('till-qr-waiting')), findsOneWidget);
      // Close it so its timers stop.
      await tester.tap(find.byKey(const ValueKey('till-qr-cancel')));
      await _frames(tester, 12);
    });

    testWidgets('Azaman QR cancelled: back to the same sale', (tester) async {
      final api = await _pumpTill(
        tester,
        _FakeTill(),
        scans: ['6941059612345'],
      );
      await _scan(tester);
      await tester.tap(find.byKey(const ValueKey('till-pay-qr')));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('till-qr-cancel')));
      await _frames(tester, 12);
      expect(api.cancels, 1);
      expect(find.byKey(const ValueKey('till-qr-waiting')), findsNothing);
      expect(_text(tester, 'till-count'), '1 item');
    });

    testWidgets('settings: only with the right; shows what Azaman allows', (
      tester,
    ) async {
      await _pumpTill(tester, _FakeTill());
      expect(find.byKey(const ValueKey('till-settings')), findsNothing);
    });

    testWidgets('settings: cash switches off; QR not allowed by Azaman', (
      tester,
    ) async {
      final api = await _pumpTill(tester, _FakeTill(), canSettings: true);
      await tester.tap(find.byKey(const ValueKey('till-settings')));
      await _frames(tester);
      final qr = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('till-settings-qr')),
      );
      expect(qr.onChanged, isNull);
      expect(
        find.text('Azaman QR at the till is not switched on by Azaman yet.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('till-settings-cash')));
      await _frames(tester);
      expect(api.settingsPatches.single, {'cash': false, 'qr': null});
    });

    testWidgets('add by name: the shelf, an unpriced item cannot be chosen', (
      tester,
    ) async {
      await _pumpTill(tester, _FakeTill());
      await tester.tap(find.byKey(const ValueKey('till-add-by-name')));
      await _frames(tester);
      expect(find.text('No cedi price yet'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('till-find-field')),
        'case',
      );
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('till-find-p2')));
      await _frames(tester, 12);
      expect(_text(tester, 'till-count'), '1 item');
      expect(_text(tester, 'till-total'), AzMoney.ghsExact('45.00'));
    });
  });

  group('staff rights', () {
    StaffAccess access(Set<String> perms) => StaffAccess(
      business: BusinessProfile.fromJson({
        'id': 'bp-1',
        'bizId': 'BIZ-1',
        'userId': 20,
        'businessName': 'Kwame Phones',
        'category': 'RETAIL',
      }),
      permissions: perms,
    );

    test('the till needs orders.manage; its settings a settings right', () {
      expect(access({'orders.view'}).canUseTill, isFalse);
      expect(access({'orders.manage'}).canUseTill, isTrue);
      expect(access({'orders.manage'}).canSetTill, isFalse);
      expect(access({'retail.manage'}).canSetTill, isTrue);
      expect(access({'settings.manage'}).canSetTill, isTrue);
      expect(access({'*'}).canSetTill, isTrue);
    });
  });

  group('the customer pays a till QR', () {
    Future<_PayFake> pumpPay(
      WidgetTester tester,
      _PayFake api, {
      List<SecondFactor?> factors = const [],
      List<String>? asked,
      VoidCallback? onAddMoney,
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var i = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            shopTillApiProvider.overrideWithValue(api),
            unlockedMoneyAccess(),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showTillPaySheet(
                      context,
                      _token,
                      onAddMoney: onAddMoney,
                      ask: ({required kind, errorText}) async {
                        asked?.add('${kind.name}:${errorText ?? ''}');
                        return i < factors.length ? factors[i++] : null;
                      },
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _frames(tester, 12);
      return api;
    }

    testWidgets(
      'shows the store, lines, total and expiry; pays with the factor',
      (tester) async {
        final asked = <String>[];
        final api = await pumpPay(
          tester,
          _PayFake(),
          factors: const [SecondFactor.password('right')],
          asked: asked,
        );
        expect(_text(tester, 'till-pay-store'), 'Pay Kwame Phones');
        expect(find.text('2 × Clear case'), findsOneWidget);
        expect(_text(tester, 'till-pay-total'), AzMoney.ghsExact('1940.00'));
        expect(_text(tester, 'till-pay-expiry'), contains('expires in'));

        await tester.tap(find.byKey(const ValueKey('till-pay-confirm')));
        await _frames(tester, 12);
        expect(asked, ['password:']);
        expect(api.pays.single, {'totpToken': null, 'password': 'right'});
        expect(find.byKey(const ValueKey('till-pay-paid')), findsOneWidget);
      },
    );

    testWidgets('a wrong factor asks again, the same way as store payments', (
      tester,
    ) async {
      final asked = <String>[];
      final api = _PayFake()..rightPassword = 'right';
      await pumpPay(
        tester,
        api,
        factors: [
          const SecondFactor.password('wrong'),
          const SecondFactor.password('right'),
        ],
        asked: asked,
      );
      await tester.tap(find.byKey(const ValueKey('till-pay-confirm')));
      await _frames(tester, 12);
      expect(asked, hasLength(2));
      expect(asked[1], contains('did not match'));
      expect(find.byKey(const ValueKey('till-pay-paid')), findsOneWidget);
    });

    testWidgets('a short balance offers Add money', (tester) async {
      var addMoney = 0;
      final api = _PayFake()
        ..payError = ApiException(
          message: 'Insufficient cedi balance',
          statusCode: 400,
          code: 'INSUFFICIENT_GHS_BALANCE',
        );
      await pumpPay(
        tester,
        api,
        factors: const [SecondFactor.password('right')],
        onAddMoney: () => addMoney++,
      );
      await tester.tap(find.byKey(const ValueKey('till-pay-confirm')));
      await _frames(tester, 12);
      expect(
        _text(tester, 'till-pay-short'),
        'Not enough in your cedi wallet for this sale.',
      );
      await tester.tap(find.byKey(const ValueKey('till-pay-add-money')));
      await _frames(tester, 12);
      expect(addMoney, 1);
      expect(find.byKey(const ValueKey('till-pay-store')), findsNothing);
    });

    testWidgets('an expired QR says so and offers no payment', (tester) async {
      final api = _PayFake()
        ..loadError = ApiException(
          message: 'Expired',
          statusCode: 410,
          code: 'TILL_SALE_EXPIRED',
        );
      await pumpPay(tester, api);
      expect(
        _text(tester, 'till-pay-closed'),
        'This QR has expired. Ask the cashier for a new one.',
      );
      expect(find.byKey(const ValueKey('till-pay-confirm')), findsNothing);
    });

    testWidgets('an already-paid sale says so', (tester) async {
      final api = _PayFake()..status = 'PAID';
      await pumpPay(tester, api);
      expect(_text(tester, 'till-pay-closed'), 'This sale is already paid.');
    });

    testWidgets('paid by someone else meanwhile: plain words', (tester) async {
      final api = _PayFake()
        ..payError = ApiException(
          message: 'Paid',
          statusCode: 409,
          code: 'TILL_SALE_ALREADY_PAID',
        );
      await pumpPay(
        tester,
        api,
        factors: const [SecondFactor.password('right')],
      );
      await tester.tap(find.byKey(const ValueKey('till-pay-confirm')));
      await _frames(tester, 12);
      expect(_text(tester, 'till-pay-closed'), 'This sale is already paid.');
    });
  });
}

class _PayFake extends ShopTillApi {
  _PayFake() : super(ApiClient());

  String status = 'WAITING';
  String? rightPassword;
  Object? loadError;
  Object? payError;
  final pays = <Map<String, String?>>[];

  @override
  Future<TillPaySale> tillPaySale(String token) async {
    expect(token, _token);
    final error = loadError;
    if (error != null) throw error;
    return TillPaySale.fromJson({
      ..._qrJson(status: status),
      'storeName': 'Kwame Phones',
      'storeId': 'bp-1',
    });
  }

  @override
  Future<void> payTillSale(
    String token, {
    String? totpToken,
    String? password,
  }) async {
    pays.add({'totpToken': totpToken, 'password': password});
    if (rightPassword != null && password != rightPassword) {
      throw ApiException(message: 'Invalid password', statusCode: 401);
    }
    final error = payError;
    if (error != null) throw error;
  }
}

/// An ApiClient that records the POST and answers a cash sale.
class _RecordingClient extends ApiClient {
  _RecordingClient(this.sent);
  final List<(String, Map<String, dynamic>?)> sent;

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    sent.add((endpoint, body));
    return http.Response(
      jsonEncode({
        'success': true,
        'order': {'id': 'o-1', 'orderRef': 'POS-1'},
        'computedGrand': '3700.00',
        'computedTax': '0.00',
        'change': '300.00',
        'lines': [
          {
            'productId': 'p1',
            'name': 'Tecno Spark 20',
            'quantity': 2,
            'unitPrice': '1850.00',
            'lineTotal': '3700.00',
          },
        ],
      }),
      201,
    );
  }
}
