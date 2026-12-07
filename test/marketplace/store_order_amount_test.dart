// A store order's amount is read in the order's own currency: a cedi order
// shows GH₵, a USDC or legacy order keeps its USDC line, and an amount that
// cannot be read is a dash, never 0.

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/az_money.dart';

String _usdc(double v) => '${v.toStringAsFixed(2)} USDC';

void main() {
  group('StoreOrderAmount', () {
    test('a GHS order shows its cedi amount, not its empty USDC column', () {
      final a = StoreOrderAmount.fromOrder({
        'currency': 'GHS',
        'amountGhs': '120.50',
        'amountUsdc': null,
      });
      expect(a, isNotNull);
      expect(a!.isGhs, isTrue);
      expect(a.label(_usdc), AzMoney.ghsExact('120.50'));
      expect(a.label(_usdc), contains('GH₵'));
    });

    test('a Decimal the server sent without trailing zeros is padded', () {
      expect(
        StoreOrderAmount.labelFor({
          'currency': 'GHS',
          'amountGhs': '120.5',
        }, _usdc),
        AzMoney.ghsExact('120.50'),
      );
      expect(
        StoreOrderAmount.labelFor({'currency': 'GHS', 'amountGhs': '7'}, _usdc),
        AzMoney.ghsExact('7.00'),
      );
      expect(
        StoreOrderAmount.labelFor({'currency': 'GHS', 'amountGhs': 45}, _usdc),
        AzMoney.ghsExact('45.00'),
      );
    });

    test('a USDC order keeps the screen\'s USDC format', () {
      expect(
        StoreOrderAmount.labelFor({
          'currency': 'USDC',
          'amountUsdc': '12.5',
        }, _usdc),
        '12.50 USDC',
      );
    });

    test('a legacy order without a currency is USDC', () {
      expect(StoreOrderAmount.labelFor({'amountUsdc': 3}, _usdc), '3.00 USDC');
      expect(
        StoreOrderAmount.labelFor({'currency': null, 'amountUsdc': '8'}, _usdc),
        '8.00 USDC',
      );
    });

    test('an amount that cannot be read is a dash, never 0', () {
      for (final order in <Map<String, dynamic>>[
        {'currency': 'GHS', 'amountGhs': null, 'amountUsdc': '0'},
        {'currency': 'GHS', 'amountGhs': 'abc'},
        {'currency': 'GHS', 'amountGhs': '1.005'},
        {'currency': 'GHS', 'amountGhs': '-5.00'},
        {'currency': 'USDC', 'amountUsdc': null},
        {'amountUsdc': 'n/a'},
        {},
        {'currency': 'EUR', 'amountUsdc': '5'},
      ]) {
        expect(StoreOrderAmount.fromOrder(order), isNull, reason: '$order');
        expect(
          StoreOrderAmount.labelFor(order, _usdc),
          StoreOrderAmount.unknown,
          reason: '$order',
        );
      }
    });
  });

  group('BusinessOrder.fromJson', () {
    Map<String, dynamic> base(Map<String, dynamic> money) => {
      'id': 'ord-1',
      'businessProfileId': 'bp-1',
      'orderRef': 'ORD-1',
      'title': 'Jollof',
      'customerId': 7,
      'status': 'PAID',
      'createdAt': '2026-12-01T10:00:00.000Z',
      ...money,
    };

    test('reads a cedi order\'s currency and amount', () {
      final o = BusinessOrder.fromJson(
        base({'currency': 'GHS', 'amountGhs': '64', 'amountUsdc': null}),
      );
      expect(o.currency, 'GHS');
      expect(o.amountGhs, '64');
      expect(o.amount?.label(_usdc), AzMoney.ghsExact('64.00'));
    });

    test('a legacy order still reads as USDC', () {
      final o = BusinessOrder.fromJson(base({'amountUsdc': '25'}));
      expect(o.currency, isNull);
      expect(o.amountUsdc, 25);
      expect(o.amount?.label(_usdc), '25.00 USDC');
    });

    test('an order built in code reads its own currency fields', () {
      final usdc = BusinessOrder(
        id: 'o1',
        businessProfileId: 'bp-1',
        orderRef: 'ORD-1',
        title: 'Bread',
        customerId: 7,
        status: BusinessOrderStatus.paid,
        amountUsdc: 9.5,
        createdAt: DateTime(2026, 12, 1),
      );
      expect(usdc.amount?.label(_usdc), '9.50 USDC');
      final ghs = BusinessOrder(
        id: 'o2',
        businessProfileId: 'bp-1',
        orderRef: 'ORD-2',
        title: 'Kenkey',
        customerId: 7,
        status: BusinessOrderStatus.paid,
        amountUsdc: 0,
        currency: 'GHS',
        amountGhs: '30.00',
        createdAt: DateTime(2026, 12, 1),
      );
      expect(ghs.amount?.label(_usdc), AzMoney.ghsExact('30.00'));
    });

    test('an order with no readable amount has none', () {
      final o = BusinessOrder.fromJson(base({'currency': 'GHS'}));
      expect(o.amount, isNull);
    });
  });
}
