import 'package:azaman/business_sales/owner_today.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/business_page_harness.dart';

final day = DateTime.utc(2026, 12, 29);
Json total(int n, String value) => {'count': n, 'amountGhs': value};
Json snapshot() => {
  'from': '2026-12-29',
  'to': '2026-12-29',
  'days': 1,
  'currency': 'GHS',
  'asOf': '2026-12-29T13:44:00Z',
  'testing': false,
  'takenGhs': '150.25',
  'spentGhs': '32.70',
  'givenBackGhs': '3.10',
  'payments': 5,
  'receiptReview': [
    {
      'outlet': 'branch-99',
      'waiting': total(1, '12.40'),
      'problem': total(1, '30.12'),
      'confirmed': total(2, '121.00'),
      'unmatchedBills': total(1, '41.00'),
    },
    {
      'outlet': null,
      'waiting': total(0, '0.00'),
      'problem': total(0, '0.00'),
      'confirmed': total(0, '0.00'),
      'unmatchedBills': total(0, '0.00'),
    },
  ],
};

class _Owner extends AuthProvider {
  @override
  User? user = User.fromJson({'id': '4', 'username': 'test'});
  void change() {
    user = null;
    notifyListeners();
  }
}

class _Desk extends BusinessServer {
  @override
  String get kind => 'RETAIL';
  int status = 200;
  int lookups = 0;
  final queries = <Map<String, String>>[];
  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/business/locations') {
      lookups++;
      return (
        200,
        {
          'success': true,
          'locations': [
            {'id': 'branch-99', 'label': 'North'},
          ],
        },
      );
    }
    expect(path, '/finance/takings');
    queries.add(query);
    return (status, {'success': status == 200, 'takings': snapshot()});
  }

  @override
  Answer act(String path, String target, Json body) =>
      throw StateError('Unexpected write');
}

Future<void> _open(
  WidgetTester t,
  _Desk api,
  _Owner owner, {
  int id = 4,
  DateTime Function()? clock,
}) => showPage(
  t,
  api,
  Scaffold(
    body: SingleChildScrollView(
      child: OwnerToday(business: 'biz1', owner: id),
    ),
  ),
  size: const Size(320, 568),
  text: 2,
  more: [
    authProvider.overrideWith((_) => owner),
    azClockProvider.overrideWithValue(clock ?? () => day),
  ],
);
void main() {
  testWidgets('an overnight shift cannot show yesterday as today', (t) async {
    final api = _Desk();
    var now = day.add(const Duration(hours: 23, minutes: 59));
    await _open(t, api, _Owner(), clock: () => now);
    expect(find.textContaining('150.25'), findsOneWidget);
    now = day.add(const Duration(days: 1));
    await t.pump(const Duration(minutes: 1));
    await settle(t);
    expect(api.queries.map((query) => query['date']), [
      '2026-12-29',
      '2026-12-30',
    ]);
    // The test server still returns yesterday's statement.
    expect(find.textContaining('150.25'), findsNothing);
  });
  test(
    'the owner statement rejects a stale day, unsupported currency or incomplete outlet amounts',
    () {
      for (final patch in [
        {'currency': 'USD'},
        {'to': '2026-12-28'},
        {'days': 7},
        {
          'receiptReview': [{}],
        },
        {'testing': null},
      ]) {
        expect(
          () => OwnerDay.read({
            'takings': {...snapshot(), ...patch},
          }, day),
          throwsFormatException,
        );
      }
      final data = OwnerDay.read({
        'takings': snapshot()..remove('spentGhs'),
      }, day);
      expect(data.sales.spent, isNull);
      expect(data.sales.taken, '150.25');
      expect(data.outlets.first.waiting.amount, '12.40');
    },
  );
  testWidgets(
    'review shows distinct bill evidence without double counting, then disappears on logout',
    (t) async {
      final api = _Desk();
      final owner = _Owner();
      await _open(t, api, owner);
      expect(api.queries, [
        {'date': '2026-12-29', 'days': '1', 'reconcile': '1'},
      ]);
      expect(find.textContaining('150.25'), findsOneWidget);
      expect(find.textContaining('32.70'), findsOneWidget);
      expect(find.textContaining('3.10'), findsOneWidget);
      expect(find.text('North'), findsNothing);
      expect(api.lookups, 0);
      await tapKey(t, 'owner-review');
      expect(api.lookups, 1);
      expect(find.textContaining('branch-99'), findsNothing);
      expect(find.text('North'), findsOneWidget);
      expect(find.text('No outlet assigned'), findsOneWidget);
      expect(find.text('Confirmed without a match (1)'), findsOneWidget);
      expect(find.textContaining('150.25'), findsOneWidget);
      owner.change();
      await settle(t);
      expect(find.text('North'), findsNothing);
      expect(find.textContaining('150.25'), findsNothing);
    },
  );
  testWidgets('a different owner sees no totals and sends no request', (
    t,
  ) async {
    final api = _Desk();
    await _open(t, api, _Owner(), id: 5);
    expect(api.queries, isEmpty);
    expect(find.textContaining('150.25'), findsNothing);
  });
  testWidgets(
    'refused daily read shows no invented amounts and can be retried',
    (t) async {
      final api = _Desk()..status = 403;
      await _open(t, api, _Owner());
      expect(find.textContaining('150.25'), findsNothing);
      api.status = 200;
      await t.tap(find.textContaining('Retry'));
      await settle(t);
      expect(find.textContaining('150.25'), findsOneWidget);
    },
  );
}
