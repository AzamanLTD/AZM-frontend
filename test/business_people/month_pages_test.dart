// Wages, the guest book and the visitors: only what the server knows, and a
// total with an unknown part is never a smaller number.

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_page/visitors_screen.dart';
import 'package:azaman/business_people/guests_screen.dart';
import 'package:azaman/business_people/wages_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _wage(String id, String name, Json more) => {
  'id': id,
  'status': 'PENDING',
  'employee': {
    'user': {'username': name},
  },
  'pay': {
    'base': '1800.00',
    'overtime': '0.00',
    'gross': '1800.00',
    'net': '1800.00',
    'takenEarly': '0.00',
    'approximate': false,
  },
  ...more,
};

class _Server extends BusinessServer {
  @override
  String get kind => 'FOOD_BEVERAGE';

  int status = 200;
  final asked = <String>[];
  List<Json> wages = [
    _wage('w1', 'kofi', const {}),
    _wage('w2', 'ama', {
      'status': 'PROCESSED',
      'breakdown': {
        'paidByHand': {'how': 'MOMO'},
      },
      'pay': {
        'base': '1000.00',
        'overtime': '120.50',
        'gross': '1120.50',
        'net': '1100.50',
        'takenEarly': '0.00',
        'approximate': false,
      },
    }),
  ];
  Json summary = const {
    'totalViews': 1284,
    'uniqueVisitors': 17,
    'totalCTAClicks': 5,
    'totalProductTaps': 9,
  };
  String usdc = '0.00000000';

  @override
  Answer read(String path, Map<String, String> query) {
    asked.add('$path ${query.values.join()}'.trim());
    if (status != 200) return (status, {'message': 'Not for you.'});
    return switch (path) {
      '/payroll' => (
        200,
        {
          'success': true,
          'records': query['period'] == '2026-12' ? wages : const [],
        },
      ),
      '/dine-in/guests' => (
        200,
        {
          'success': true,
          'guests': [
            {
              'id': 1,
              'username': 'esi',
              'displayName': 'Esi Mensah',
              'azamanId': 'AZM-11',
            },
            {'id': 2, 'username': 'yaw', 'azamanId': 'AZM-22'},
          ],
        },
      ),
      '/dine-in/guests/search' => (200, {'success': true, 'guests': const []}),
      '/storefront/me/analytics' => (
        200,
        {
          'success': true,
          'data': {
            'summary': summary,
            'trafficSources': {'direct': 12, 'whatsapp': 30},
            'orderStats': {
              'totalOrders': 3,
              'totalOrderValueByCurrency': {'USDC': usdc, 'GHS': '240.00'},
            },
          },
        },
      ),
      _ => (404, const {}),
    };
  }

  @override
  Answer act(String method, String path, Json body) => (404, const {});
}

Future<void> _open(
  WidgetTester tester,
  _Server server,
  Widget page, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  server,
  page,
  text: text,
  size: size,
  more: [
    azClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 27, 12)),
  ],
);

String? _said(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data;

void main() {
  group('wages', () {
    const page = WagesScreen(businessId: 'b1');

    testWidgets('the sum, who is paid, and how', (tester) async {
      final server = _Server();
      await _open(tester, server, page);
      expect(server.asked.single, '/payroll 2026-12');
      expect(_said(tester, 'wages-total'), cedis('2900.50'));
      expect(find.text('1 of 2 people are paid'), findsOneWidget);
      expect(find.text('Paid by mobile money'), findsOneWidget);
      expect(find.text('Not paid yet'), findsOneWidget);
    });

    testWidgets('one person: how it was worked out, no row for a zero', (
      tester,
    ) async {
      await _open(tester, _Server(), page);
      await tapKey(tester, 'wage-w2');
      expect(_said(tester, 'wage-net'), cedis('1100.50'));
      expect(find.text('Extra hours'), findsOneWidget);
      expect(find.text('Taken off'), findsOneWidget);
      expect(find.text(cedis('20.00')), findsOneWidget);
      expect(find.text('Taken early'), findsNothing);
    });

    testWidgets('a wage nobody knows leaves the total unknown', (tester) async {
      final server = _Server();
      server.wages = [
        ...server.wages,
        _wage('w3', 'kwame', {'pay': null}),
      ];
      await _open(tester, server, page);
      expect(_said(tester, 'wages-total'), cedis(null));
    });

    testWidgets('a figure at today\'s rate says about', (tester) async {
      final server = _Server()
        ..wages = [
          _wage('w1', 'kofi', {
            'pay': {
              'base': '500.00',
              'overtime': '0.00',
              'gross': '500.00',
              'net': '500.00',
              'takenEarly': '0.00',
              'approximate': true,
            },
          }),
        ];
      await _open(tester, server, page);
      expect(_said(tester, 'wages-total'), 'About ${cedis('500.00')}');
    });

    testWidgets('a month not worked out says so, and no month to come', (
      tester,
    ) async {
      await _open(tester, _Server(), page);
      expect(tester.widget<IconButton>(byKey('wages-after')).onPressed, isNull);
      await tapKey(tester, 'wages-before');
      expect(find.text('November'), findsOneWidget);
      expect(find.textContaining('are not worked out'), findsOneWidget);
    });
  });

  group('guest book', () {
    const page = GuestsScreen(businessId: 'b1');

    testWidgets('names people as they call themselves', (tester) async {
      await _open(tester, _Server(), page);
      expect(find.text('Esi Mensah'), findsOneWidget);
      expect(find.text('yaw'), findsOneWidget);
      expect(find.text('AZM-22'), findsOneWidget);
    });

    testWidgets('asks the server once typing stops, from two letters', (
      tester,
    ) async {
      final server = _Server();
      await _open(tester, server, page);
      await typeIn(tester, 'guests-search', 'k');
      await settle(tester);
      expect(server.asked, hasLength(1));
      await typeIn(tester, 'guests-search', 'ko');
      await typeIn(tester, 'guests-search', 'ko & co');
      await settle(tester);
      expect(server.asked, hasLength(2));
      expect(server.asked.last, '/dine-in/guests/search ko & co');
      expect(find.text('No guest here has that name or ID.'), findsOneWidget);
    });
  });

  group('visitors', () {
    const page = VisitorsScreen(businessId: 'b1');

    testWidgets('the figures, and the most used way first', (tester) async {
      final server = _Server();
      await _open(tester, server, page);
      expect(_said(tester, 'visitors-views'), '1,284');
      expect(find.text('17'), findsOneWidget);
      expect(find.text('Worth ${cedis('240.00')}'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('WhatsApp')).dy,
        lessThan(tester.getTopLeft(find.text('Opened directly')).dy),
      );
      await tapKey(tester, 'visitors-days-30');
      expect(server.asked.last, '/storefront/me/analytics 30');
    });

    testWidgets('people nobody could tell apart are not zero people', (
      tester,
    ) async {
      final server = _Server()
        ..summary = const {'totalViews': 4, 'uniqueVisitors': 0}
        ..usdc = '12.50000000';
      await _open(tester, server, page);
      expect(find.text('0'), findsNothing);
      expect(find.textContaining('were not in cedis'), findsOneWidget);
    });
  });

  for (final (name, page) in const [
    ('wages', WagesScreen(businessId: 'b1')),
    ('guests', GuestsScreen(businessId: 'b1')),
    ('visitors', VisitorsScreen(businessId: 'b1')),
  ]) {
    testWidgets('$name: a refusal is said, and it fits large text', (
      tester,
    ) async {
      await _open(tester, _Server()..status = 403, page);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('kofi'), findsNothing);
      expect(find.text('Esi Mensah'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _open(tester, _Server(), page, text: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
    });
  }
}
