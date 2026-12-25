// What came in: one figure with the same time a week before beside it, bars
// that tell "not yet" from "nothing", and a dash for what is not known.

import 'package:azaman/business_kit/business_api.dart' show pesewasOf;
import 'package:azaman/business_sales/sales_data.dart';
import 'package:azaman/business_sales/sales_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

/// A Friday, at noon in Ghana.
final _now = DateTime.utc(2026, 12, 25, 12);

class _Server extends BusinessServer {
  _Server({this.more = const {}});

  Json more;
  int status = 200;
  final asked = <Map<String, String>>[];

  @override
  String get kind => 'FOOD_BEVERAGE';

  @override
  Answer read(String path, Map<String, String> query) {
    if (path != '/finance/takings') return (404, {'message': 'Not here'});
    asked.add(query);
    if (status != 200) return (status, {'success': false, 'message': 'No.'});
    final last = DateTime.parse('${query['date']}T00:00:00Z');
    final days = int.parse(query['days']!);
    final running = query['date'] == '2026-12-25';
    return (
      200,
      {
        'success': true,
        'takings': {
          'from': query['date'],
          'to': query['date'],
          'days': days,
          'inProgress': running,
          'currency': 'GHS',
          'takenGhs': '1240.50',
          'payments': 14,
          'before': {'takenGhs': '1000.00', 'payments': 10},
          'correctedGhs': '0.00',
          'givenBackGhs': '0.00',
          'spentGhs': '0.00',
          'parts': [
            {'kind': 'TABLE', 'amountGhs': '900.00', 'count': 9},
            {'kind': 'TILL', 'amountGhs': '340.50', 'count': 1},
          ],
          'methods': [
            {'method': 'CASH', 'amountGhs': '700.00', 'count': 8},
            {'method': 'MOMO', 'amountGhs': '540.50', 'count': 6},
          ],
          'steps': [
            if (days == 1)
              for (var h = 0; h < 24; h++)
                {
                  'at': last.add(Duration(hours: h)).toIso8601String(),
                  'amountGhs': running && h > 12
                      ? null
                      : h == 9
                      ? '340.50'
                      : h == 11
                      ? '900.00'
                      : '0.00',
                }
            else
              for (var d = 6; d >= 0; d--)
                {
                  'at': last.subtract(Duration(days: d)).toIso8601String(),
                  'amountGhs': '${100 + d}.00',
                },
          ],
          'notInCedis': 0,
          ...more,
        },
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) => (404, const {});
}

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  server,
  const SalesScreen(businessId: 'b1'),
  text: text,
  size: size,
  more: [azClockProvider.overrideWithValue(() => _now)],
);

String _words(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data!.replaceAll('\u00a0', ' ');

void main() {
  testWidgets('today stands beside the same weekday, up to the same moment', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    expect(server.asked.single, {'date': '2026-12-25', 'days': '1'});
    expect(_words(tester, 'sales-title'), 'Today');
    expect(_words(tester, 'sales-taken'), 'GH₵ 1,240.50');
    expect(
      _words(tester, 'sales-beside'),
      '14 payments\n'
      'GH₵ 240.50 more than last Friday by this time',
    );
    expect(find.text('Tables'), findsOneWidget);
    expect(find.text('9 payments'), findsOneWidget);
    expect(find.text('1 payment'), findsOneWidget);
    expect(find.text('Mobile money'), findsOneWidget);
    // Nothing went out, so nothing is said about it.
    expect(find.text('Money out'), findsNothing);
  });

  testWidgets('a bar says its hour; a time that has not come says nothing', (
    tester,
  ) async {
    await _open(tester, _Server());
    await tapKey(tester, 'bar-2026-12-25T11:00:00.000Z');
    expect(_words(tester, 'sales-beside'), '11:00 to 12:00: GH₵ 900.00');
    await tapKey(tester, 'bar-2026-12-25T15:00:00.000Z');
    expect(_words(tester, 'sales-beside'), '11:00 to 12:00: GH₵ 900.00');
    await tapKey(tester, 'bar-2026-12-25T11:00:00.000Z');
    expect(_words(tester, 'sales-beside'), startsWith('14 payments'));
  });

  testWidgets('earlier days and seven days, never a day to come', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tapKey(tester, 'sales-after');
    expect(server.asked, hasLength(1));

    await tapKey(tester, 'sales-before');
    expect(server.asked.last, {'date': '2026-12-24', 'days': '1'});
    expect(_words(tester, 'sales-title'), 'Yesterday');
    expect(
      _words(tester, 'sales-beside'),
      endsWith('GH₵ 240.50 more than the Thursday before'),
    );

    await tapKey(tester, 'sales-days-7');
    expect(server.asked.last, {'date': '2026-12-24', 'days': '7'});
    expect(_words(tester, 'sales-title'), '18 to 24 Dec');
    // Seven days on would be past today: it stops there.
    await tapKey(tester, 'sales-after');
    expect(server.asked.last, {'date': '2026-12-25', 'days': '7'});
    expect(_words(tester, 'sales-title'), 'Last 7 days');
    expect(_words(tester, 'sales-beside'), contains('the 7 days before'));
  });

  testWidgets('less, nothing, and not known are three different things', (
    tester,
  ) async {
    final server = _Server(
      more: {
        'takenGhs': '900.00',
        'before': {'takenGhs': '1000.00'},
      },
    );
    await _open(tester, server);
    expect(_words(tester, 'sales-beside'), contains('GH₵ 100.00 less than'));

    server.more = {
      'takenGhs': '0.00',
      'payments': 0,
      'parts': <Json>[],
      'methods': <Json>[],
    };
    await tapKey(tester, 'sales-before');
    expect(_words(tester, 'sales-taken'), 'GH₵ 0.00');
    expect(find.text('Nothing came in.'), findsOneWidget);

    server.more = {
      'takenGhs': null,
      'payments': null,
      'before': {'takenGhs': null},
      'parts': <Json>[],
      'methods': <Json>[],
    };
    await tapKey(tester, 'sales-before');
    expect(_words(tester, 'sales-taken'), '—');
    expect(_words(tester, 'sales-beside'), 'You were not on Azaman yet');
  });

  testWidgets('money that went out is there once it did', (tester) async {
    await _open(
      tester,
      _Server(
        more: {
          'takenGhs': '-20.00',
          'correctedGhs': '-50.00',
          'givenBackGhs': '30.00',
          'spentGhs': '120.00',
          'notInCedis': 2,
        },
      ),
    );
    expect(_words(tester, 'sales-taken'), '−GH₵ 20.00');
    expect(byKey('sales-corrected'), findsOneWidget);
    expect(byKey('sales-given-back'), findsOneWidget);
    expect(byKey('sales-spent'), findsOneWidget);
    expect(find.textContaining('2 payments were not written'), findsOneWidget);
  });

  testWidgets('what could not be read says so and can be asked again', (
    tester,
  ) async {
    final server = _Server()..status = 500;
    await _open(tester, server);
    expect(_words(tester, 'sales-taken'), '—');
    expect(find.text('We could not load this'), findsOneWidget);
    server.status = 200;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(_words(tester, 'sales-taken'), 'GH₵ 1,240.50');
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await _open(tester, _Server(), text: 2, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'sales-days-7');
    expect(tester.takeException(), isNull);
  });

  test('amounts are compared digit for digit', () {
    expect(pesewasOf('1240.50'), 124050);
    expect(pesewasOf('-0.05'), -5);
    expect(pesewasOf(null), isNull);
    expect(pesewasOf('12'), isNull);
    // Late in the evening in Accra it is still the same day there, whatever
    // the phone says.
    expect(
      ghanaDay(DateTime.utc(2026, 12, 25, 23, 59).toLocal()),
      DateTime.utc(2026, 12, 25),
    );
  });
}
