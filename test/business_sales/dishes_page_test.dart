// What a restaurant sells most and least, for the days the Sales page showed:
// a dish nobody ordered says so, and what is not known is a dash.

import 'package:azaman/business_sales/dishes_screen.dart';
import 'package:azaman/business_sales/sales_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

class _Server extends BusinessServer {
  _Server({
    super.rights,
    super.owner,
    this.kind = 'FOOD_BEVERAGE',
    this.more = const {},
  });

  @override
  final String kind;
  final Json more;
  int status = 200;
  final asked = <Map<String, String>>[];

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/finance/takings') {
      return (
        200,
        {
          'success': true,
          'takings': {
            'to': query['date'],
            'days': int.parse(query['days']!),
            'inProgress': true,
            'takenGhs': '10.00',
            'payments': 1,
          },
        },
      );
    }
    if (path != '/dine-in/reports') return (404, const {});
    asked.add(query);
    if (status != 200) return (status, {'message': 'Not for you.'});
    return (
      200,
      {
        'success': true,
        'report': {
          'bills': 31,
          'salesGhs': '3720.00',
          'billsNotInCedi': 0,
          'truncated': false,
          'covers': 86,
          'averageBillGhs': '120.00',
          'turns': {'tables': 12, 'perTable': 2.58, 'averageMinutes': 72},
          'sellers': {
            'best': [
              {
                'name': 'Jollof rice',
                'quantity': 40,
                'salesGhs': '1600.00',
                'unpricedQuantity': 0,
              },
              {
                'name': 'Banku',
                'quantity': 22,
                'salesGhs': '600.00',
                'unpricedQuantity': 3,
              },
            ],
            'worst': [
              {
                'name': 'Fruit salad',
                'quantity': 0,
                'salesGhs': '0.00',
                'unpricedQuantity': 0,
              },
            ],
          },
          'waiters': [
            {
              'userId': 4,
              'name': 'ama',
              'bills': 1,
              'covers': 1,
              'salesGhs': '80.00',
              'billsWithoutCediAmount': 0,
            },
            {
              'userId': null,
              'name': null,
              'bills': 30,
              'covers': 85,
              'salesGhs': '3640.00',
              'billsWithoutCediAmount': 0,
            },
          ],
          ...more,
        },
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) => (404, const {});
}

final _week = (business: 'b1', day: DateTime.utc(2026, 12, 25), days: 7);

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  Widget? page,
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  server,
  page ?? DishesScreen(of: _week, days: 'Last 7 days'),
  text: text,
  size: size,
  more: [
    azClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 25, 12)),
  ],
);

void main() {
  testWidgets('the same days as the Sales page, whole Ghana days', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    expect(server.asked.single, {
      'from': '2026-12-19T00:00:00.000Z',
      'to': '2026-12-26T00:00:00.000Z',
    });
    expect(find.text('86 guests'), findsOneWidget);
    expect(find.textContaining('31 bills, GH₵'), findsOneWidget);
    expect(find.text('1 h 12 min'), findsOneWidget);
    expect(find.text('2.6'), findsOneWidget);
    expect(find.text('1 bill, 1 guest'), findsOneWidget);
    expect(find.text('No waiter'), findsOneWidget);
  });

  testWidgets('not ordered is said; a part without a price is a dash', (
    tester,
  ) async {
    await _open(tester, _Server());
    expect(find.text('Not ordered'), findsOneWidget);
    expect(find.text('22 sold'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('0.00'), findsWidgets);
    expect(find.textContaining(RegExp(r'\b0\.00')), findsNothing);
  });

  testWidgets('nothing paid is one line, not a list of dishes', (tester) async {
    await _open(
      tester,
      _Server(more: {'bills': 0, 'covers': 0, 'averageBillGhs': null}),
    );
    expect(find.text('No table has paid a bill.'), findsOneWidget);
    expect(find.text('Jollof rice'), findsNothing);
  });

  testWidgets('a refusal is said on the page', (tester) async {
    await _open(tester, _Server()..status = 403);
    expect(find.text('Jollof rice'), findsNothing);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('it opens from Sales, only for a restaurant and who may see it', (
    tester,
  ) async {
    const sales = SalesScreen(businessId: 'b1');
    final server = _Server();
    await _open(tester, server, page: sales);
    await tapKey(tester, 'sales-dishes');
    expect(server.asked.single['from'], '2026-12-25T00:00:00.000Z');
    expect(find.text('86 guests'), findsOneWidget);
    for (final other in [
      _Server(kind: 'RETAIL'),
      _Server(owner: false, rights: const ['finance.view']),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _open(tester, other, page: sales);
      expect(byKey('sales-month'), findsOneWidget);
      expect(byKey('sales-dishes'), findsNothing);
    }
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await _open(tester, _Server(), text: 2, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });
}
