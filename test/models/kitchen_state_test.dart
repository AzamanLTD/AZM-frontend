// Kitchen states on a customer's table bill: the wire values the backend
// sends, the words the customer reads, and the tab_kitchen_updated payload.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/marketplace_extensions_models.dart';

void main() {
  group('KitchenState.parse and labels', () {
    test('every wire value maps to its customer words', () {
      const expected = {
        'NOT_SENT': 'Not sent yet',
        'AWAITING_CONFIRMATION': 'Waiting for the waiter',
        'HELD': 'Waiting for the kitchen',
        'SENT': 'Sent to the kitchen',
        'PREPARING': 'Preparing',
        'READY': 'Ready',
        'SERVED': 'Served',
        'UNAVAILABLE': 'Not available',
      };
      expect(KitchenState.values, hasLength(expected.length));
      expected.forEach((wire, label) {
        final state = KitchenState.parse(wire);
        expect(state, isNotNull, reason: wire);
        expect(state!.wire, wire);
        expect(state.customerLabel, label);
      });
    });

    test('missing or unknown values give no state (older backends)', () {
      expect(KitchenState.parse(null), isNull);
      expect(KitchenState.parse(''), isNull);
      expect(KitchenState.parse('COOKING'), isNull);
      expect(KitchenState.parse(3), isNull);
    });

    test('tolerates case and spacing', () {
      expect(KitchenState.parse(' ready '), KitchenState.ready);
    });
  });

  group('TabKitchenUpdate.fromPayload', () {
    test('reads the tab and each line', () {
      final update = TabKitchenUpdate.fromPayload({
        'tabId': 'tab-1',
        'lines': [
          {
            'tabItemId': 'i-1',
            'name': 'Jollof',
            'quantity': 2,
            'kitchenState': 'PREPARING',
          },
          {'tabItemId': 7, 'kitchenState': 'WHATEVER'},
          {'name': 'no id'},
          'junk',
        ],
      })!;
      expect(update.tabId, 'tab-1');
      expect(update.lines, hasLength(2));
      expect(update.lines[0].tabItemId, 'i-1');
      expect(update.lines[0].kitchenState, KitchenState.preparing);
      expect(update.lines[1].tabItemId, '7');
      expect(update.lines[1].kitchenState, isNull);
    });

    test('no tab id is no update; missing lines is an empty picture', () {
      expect(TabKitchenUpdate.fromPayload({'lines': []}), isNull);
      expect(TabKitchenUpdate.fromPayload({'tabId': 't'})!.lines, isEmpty);
    });
  });

  test('matchKitchenLines flags a line the bill does not hold', () {
    const lines = [
      TabKitchenLine(tabItemId: 'a', kitchenState: KitchenState.ready),
      TabKitchenLine(tabItemId: 'b', kitchenState: KitchenState.served),
    ];
    final both = matchKitchenLines(['a', 'b'], lines);
    expect(both.hasUnknownLine, isFalse);
    expect(both.states, {
      'a': KitchenState.ready,
      'b': KitchenState.served,
    });

    final partial = matchKitchenLines(['a'], lines);
    expect(partial.hasUnknownLine, isTrue);
    expect(partial.states, {'a': KitchenState.ready});
  });

  test('a tab line reads its kitchen state, or none when absent', () {
    Map<String, dynamic> line([String? state]) => {
      'id': 'i-1',
      'name': 'Waakye',
      'quantity': 1,
      'unitPriceGhs': '20.00',
      'lineTotalGhs': '20.00',
      'addedAt': '2026-12-07T12:00:00Z',
      'kitchenState': ?state,
    };
    expect(
      DineInTabItem.fromJson(line('HELD'), ghs: true).kitchenState,
      KitchenState.held,
    );
    expect(DineInTabItem.fromJson(line(), ghs: true).kitchenState, isNull);
    final moved = DineInTabItem.fromJson(
      line('SENT'),
      ghs: true,
    ).withKitchenState(KitchenState.ready);
    expect(moved.kitchenState, KitchenState.ready);
    expect(moved.lineTotal, 20.0);
  });
}
