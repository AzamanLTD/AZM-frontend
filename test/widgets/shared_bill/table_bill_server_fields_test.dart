// The table bill reads the server's per-line kitchen state, "since" time and
// paid parts (shared-bill read: kitchenState, kitchenStateSince, paidBy) and
// keeps the join by line id only as the fallback for an older server.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/shared_bill/table_bill_view.dart';

import '../../fixtures/shared_bill_fixtures.dart';

final _now = DateTime.utc(2026, 12, 14, 20, 0);

Map<String, dynamic> _who(int id, String name) => {
  'id': id,
  'username': name,
  'profilePictureUrl': null,
};

/// The exact shape the server sends on each item (sharedBillService).
Map<String, dynamic> _serverBill({
  required Map<String, Map<String, dynamic>> extra,
}) {
  final json = tableBillJson(stage: 'open');
  for (final item in json['items'] as List) {
    final more = extra[(item as Map)['id']];
    if (more != null) item.addAll(more);
  }
  return json;
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    TableBill bill, {
    Map<String, KitchenState?>? kitchen,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = const Size(420, 3200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: TableBillView(
              bill: bill,
              colors: ThemeProvider().colors,
              kitchenByLine: kitchen,
              now: _now,
            ),
          ),
        ),
      ),
    );
  }

  String since(int minutesAgo) =>
      _now.subtract(Duration(minutes: minutesAgo)).toIso8601String();

  group('the server shape parses', () {
    test('kitchenState, kitchenStateSince and paidBy', () {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {
              'kitchenState': 'PREPARING',
              'kitchenStateSince': since(12),
              'paidBy': [
                {
                  'person': _who(7, 'ama'),
                  'payer': _who(9, 'kofi'),
                  'paidByFriend': true,
                  'amountGhs': '85.00',
                  'paidAt': '2026-12-07T13:01:00Z',
                },
              ],
            },
            'i2': {
              'kitchenState': 'NOT_SENT',
              'kitchenStateSince': null,
              'paidBy': [],
            },
          },
        ),
      );
      final i1 = t.items.firstWhere((l) => l.id == 'i1');
      expect(i1.kitchenState, KitchenState.preparing);
      expect(i1.kitchenStateSince, isNotNull);
      expect(i1.paidBy.single.person?.name, 'ama');
      expect(i1.paidBy.single.payer?.name, 'kofi');
      expect(i1.paidBy.single.paidByFriend, isTrue);
      expect(i1.paidBy.single.amountGhs, '85.00');
      expect(i1.paidBy.single.paidAt, isNotNull);
      final i2 = t.items.firstWhere((l) => l.id == 'i2');
      expect(i2.kitchenState, KitchenState.notSent);
      expect(i2.kitchenStateSince, isNull);
      expect(i2.paidBy, isEmpty);
    });

    test('an older server sends none of them', () {
      final t = TableBill.fromJson(tableBillJson(stage: 'open'));
      for (final l in t.items) {
        expect(l.kitchenState, isNull);
        expect(l.kitchenStateSince, isNull);
        expect(l.paidBy, isEmpty);
      }
    });
  });

  group('kitchen from the server', () {
    testWidgets('the server state wins over the join; time from "since"', (
      tester,
    ) async {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {'kitchenState': 'PREPARING', 'kitchenStateSince': since(12)},
            'i2': {'kitchenState': 'READY', 'kitchenStateSince': since(3)},
          },
        ),
      );
      // The join says the opposite for i1; the server's field must win.
      await pump(
        tester,
        t,
        kitchen: {'i1': KitchenState.served, 'i2': KitchenState.served},
      );
      final pill = find.byKey(const ValueKey('kitchen-state-i1'));
      expect(
        find.descendant(of: pill, matching: find.text('Preparing')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('bill-line-in-kitchen-i1')))
            .data,
        'In kitchen for 12 min',
      );
      // A ready dish is no longer "in the kitchen".
      expect(find.byKey(const Key('bill-line-in-kitchen-i2')), findsNothing);
    });

    testWidgets('no "since": the time reads "—", never 0', (tester) async {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {'kitchenState': 'PREPARING', 'kitchenStateSince': null},
          },
        ),
      );
      await pump(tester, t);
      final text = tester
          .widget<Text>(find.byKey(const Key('bill-line-in-kitchen-i1')))
          .data!;
      expect(text, 'In kitchen for —');
      expect(text, isNot(contains('0')));
    });

    testWidgets('under a minute never reads 0 min', (tester) async {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {
              'kitchenState': 'SENT',
              'kitchenStateSince': _now
                  .subtract(const Duration(seconds: 20))
                  .toIso8601String(),
            },
          },
        ),
      );
      await pump(tester, t);
      final text = tester
          .widget<Text>(find.byKey(const Key('bill-line-in-kitchen-i1')))
          .data!;
      expect(text, 'In kitchen for under 1 min');
    });

    testWidgets('an older server: the join still drives the status', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson(stage: 'open'));
      await pump(
        tester,
        t,
        kitchen: {
          'i1': KitchenState.ready,
          'i2': KitchenState.preparing,
          'i3': null,
          'i4': null,
        },
      );
      expect(find.text('Ready'), findsWidgets);
      expect(find.text('Preparing'), findsOneWidget);
      // No time is known on an older server.
      expect(
        tester
            .widget<Text>(find.byKey(const Key('bill-line-in-kitchen-i2')))
            .data,
        'In kitchen for —',
      );
      expect(find.byKey(const Key('bill-line-in-kitchen-i1')), findsNothing);
    });

    testWidgets('a large text scale does not overflow', (tester) async {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {'kitchenState': 'PREPARING', 'kitchenStateSince': since(12)},
          },
        ),
      );
      await pump(tester, t, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('who paid, from the server only', () {
    Map<String, dynamic> part({
      Map<String, dynamic>? payer,
      bool friend = false,
      String? amount = '85.00',
    }) => {
      'person': _who(7, 'ama'),
      'payer': payer,
      'paidByFriend': friend,
      'amountGhs': amount,
      'paidAt': '2026-12-07T13:01:00Z',
    };

    testWidgets('a named friend paid a part', (tester) async {
      final t = TableBill.fromJson(
        _serverBill(
          extra: {
            'i1': {
              'paidBy': [part(payer: _who(9, 'kofi'), friend: true)],
            },
          },
        ),
      );
      await pump(tester, t);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('bill-line-paid-by-i1-0')))
            .data,
        'Your part: Paid by Kofi · GH₵ 85.00',
      );
    });

    testWidgets(
      'an unnamed friend reads "a friend"; unknown amount is dropped',
      (tester) async {
        final t = TableBill.fromJson(
          _serverBill(
            extra: {
              'i1': {
                'paidBy': [part(friend: true, amount: null)],
              },
            },
          ),
        );
        await pump(tester, t);
        final text = tester
            .widget<Text>(find.byKey(const Key('bill-line-paid-by-i1-0')))
            .data!;
        expect(text, endsWith('Paid by a friend'));
        expect(text, isNot(contains('GH₵')));
      },
    );

    testWidgets('an older server shows no "Paid by" on any line', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson(stage: 'open'));
      await pump(tester, t);
      expect(find.byKey(const Key('bill-line-paid-by-i1-0')), findsNothing);
      expect(find.textContaining('Paid by'), findsNothing);
    });
  });
}
