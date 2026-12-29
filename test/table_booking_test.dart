// Booking a table from the Eat page: the "Book a table" row shows only when
// the restaurant takes bookings, the screen shows the free times the server
// gives for the party and day, a booking names the table the server chose,
// and the waitlist can be joined and left from the app.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/screens/marketplace/table_booking_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/table_booking_service.dart';

final _now = DateTime.utc(2026, 12, 8, 13, 0);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _slot(String hhmm, {bool free = true}) {
  final start = DateTime.parse('2026-12-08T$hhmm:00Z');
  return {
    'startsAt': start.toIso8601String(),
    'endsAt': start.add(const Duration(minutes: 90)).toIso8601String(),
    'available': free,
  };
}

Map<String, dynamic> _booking(String id, {String at = '19:00'}) => {
  'id': id,
  'ref': 'TB-$id',
  'business': {'id': 'bp-1', 'bizId': 'BIZ-1', 'name': 'Chop Bar'},
  'table': {'id': 'tbl-2', 'label': 'Table 2'},
  'partySize': 2,
  'startsAt': '2026-12-08T$at:00.000Z',
  'endsAt': '2026-12-08T20:30:00.000Z',
  'status': 'BOOKED',
};

class _Server {
  final requests = <String>[];
  final bookings = <Map<String, dynamic>>[];
  Map<String, dynamic>? waitlist;
  int largest = 6;
  bool waitlistDown = false;

  late final client = MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    requests.add(
      '${req.method} $path${req.url.hasQuery ? '?${req.url.query}' : ''}',
    );
    final body = req.body.isEmpty ? const {} : jsonDecode(req.body) as Map;
    if (req.method == 'GET' && path == '/dine-in/bookings/slots') {
      final party = int.parse(req.url.queryParameters['partySize']!);
      final booked = bookings.map((b) => b['startsAt']).toSet();
      return _json({
        'success': true,
        'date': req.url.queryParameters['date'],
        'partySize': party,
        'bookingMinutes': 90,
        'largestTable': largest,
        'tooLarge': party > largest,
        'defaultHours': false,
        'slots': party > largest
            ? []
            : [
                for (final t in ['18:00', '18:30', '19:00', '19:30'])
                  _slot(
                    t,
                    free:
                        t != '18:30' &&
                        !booked.contains('2026-12-08T$t:00.000Z'),
                  ),
              ],
      });
    }
    if (req.method == 'GET' && path == '/dine-in/bookings/me') {
      return _json({'success': true, 'bookings': bookings});
    }
    if (req.method == 'POST' && path == '/dine-in/bookings') {
      final at = (body['startsAt'] as String).substring(11, 16);
      final b = _booking('b${bookings.length + 1}', at: at);
      bookings.add(b);
      return _json({'success': true, 'booking': b}, 201);
    }
    if (req.method == 'POST' && path.endsWith('/cancel')) {
      final id = path.split('/')[3];
      bookings.removeWhere((b) => b['id'] == id);
      return _json({
        'success': true,
        'booking': {..._booking(id), 'status': 'CANCELLED'},
      });
    }
    if (req.method == 'GET' && path == '/dine-in/bookings/waitlist/me') {
      if (waitlistDown) return _json({'success': false}, 503);
      return _json({
        'success': true,
        'entries': [?waitlist],
      });
    }
    if (req.method == 'POST' && path == '/dine-in/bookings/waitlist') {
      waitlist = {
        'id': 'w1',
        'business': {'id': 'bp-1', 'name': 'Chop Bar'},
        'partySize': body['partySize'],
        'status': 'WAITING',
        'position': 3,
        'quotedWaitMinutes': 20,
      };
      return _json({'success': true, 'entry': waitlist}, 201);
    }
    if (req.method == 'POST' && path.endsWith('/leave')) {
      final left = {...?waitlist, 'status': 'LEFT'};
      waitlist = null;
      return _json({'success': true, 'entry': left});
    }
    return http.Response('{}', 404);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _pumpScreen(WidgetTester tester, _Server server) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        apiClientProvider.overrideWithValue(ApiClient(client: server.client)),
      ],
      child: MaterialApp(
        home: TableBookingScreen(
          bizId: 'BIZ-1',
          businessName: 'Chop Bar',
          businessProfileId: 'bp-1',
          clock: () => _now,
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  group('reading the server', () {
    test('a day of slots, a booking and a waitlist place', () {
      final day = BookingDay.fromJson({
        'date': '2026-12-08',
        'partySize': 2,
        'bookingMinutes': 90,
        'largestTable': 6,
        'slots': [_slot('18:00', free: false), _slot('19:00')],
      });
      expect(day.anyFree, isTrue);
      expect(day.slots.first.available, isFalse);
      expect(day.slots.last.startsAt, DateTime.utc(2026, 12, 8, 19));

      final b = TableBooking.fromJson(_booking('b1'));
      expect(b.tableLabel, 'Table 2');
      expect(b.businessProfileId, 'bp-1');
      expect(b.isBooked, isTrue);

      final w = WaitlistPlace.fromJson({
        'id': 'w1',
        'status': 'WAITING',
        'partySize': 4,
        'position': 2,
        'notifiedAt': '2026-12-08T13:00:00Z',
      });
      expect(w.called, isTrue);
      expect(
        TableBookingService.dayKey(DateTime.utc(2026, 1, 5, 23)),
        '2026-01-05',
      );
    });

    test('refusals read as the guest needs them', () {
      expect(
        bookingErrorText(
          ApiException(message: 'x', statusCode: 409, code: 'SLOT_FULL'),
        ),
        'That time has just gone. Choose another.',
      );
      expect(
        bookingErrorText(Exception('offline')),
        startsWith('Bookings could not be reached'),
      );
    });
  });

  for (final scenario in [
    'saved',
    'other restaurant',
    'no status',
    'ambiguous',
    'wrong party',
    'refused',
  ]) {
    test('booking recovery after a lost response: $scenario', () async {
      final calls = <String>[];
      final client = MockClient((req) async {
        calls.add(req.method);
        if (req.method == 'POST') {
          if (scenario == 'refused') {
            return _json({'code': 'NO_TABLE', 'message': 'Full'}, 409);
          }
          return _json({'success': false}, 503);
        }
        final row = _booking('saved');
        if (scenario == 'other restaurant') {
          row['business'] = {'bizId': 'BIZ-2'};
        }
        if (scenario == 'no status') row.remove('status');
        if (scenario == 'wrong party') row['partySize'] = 3;
        return _json({
          'success': true,
          'bookings': [row, if (scenario == 'ambiguous') _booking('another')],
        });
      });
      final result = TableBookingService(ApiClient(client: client)).book(
        bizId: 'BIZ-1',
        startsAt: DateTime.utc(2026, 12, 8, 19),
        partySize: 2,
      );
      if (scenario == 'saved') {
        expect((await result).id, 'saved');
      } else {
        await expectLater(
          result,
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              scenario == 'refused' ? 'NO_TABLE' : 'BOOKING_UNKNOWN',
            ),
          ),
        );
      }
      expect(calls, ['POST', if (scenario != 'refused') 'GET']);
    });
  }

  group('the booking screen', () {
    testWidgets('a waitlist outage leaves the confirmed booking visible', (
      tester,
    ) async {
      final server = _Server()
        ..waitlistDown = true
        ..bookings.add(_booking('b1'));
      await _pumpScreen(tester, server);
      expect(find.byKey(const Key('my-bookings')), findsOneWidget);
    });

    testWidgets('free times for the party, a booking names its table', (
      tester,
    ) async {
      final server = _Server();
      await _pumpScreen(tester, server);
      final controls = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
      final options = find.byWidgetPredicate(
        (w) => w is ToneTide && w.fromTop == 0,
      );
      final seam = tester.getBottomLeft(controls);
      expect(seam, tester.getTopLeft(options));
      expect(
        seam.dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const Key('party-size'))).dy,
        ),
      );
      expect(
        seam.dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('slot-18:00'))).dy),
      );
      expect(find.text('2 people'), findsOneWidget);
      expect(
        server.requests,
        contains(
          'GET /dine-in/bookings/slots?bizId=BIZ-1&date=2026-12-08&partySize=2',
        ),
      );
      expect(find.byKey(const Key('slot-18:00')), findsOneWidget);

      // A taken time cannot be tapped.
      await tester.tap(find.byKey(const Key('slot-18:30')));
      await _settle(tester);
      expect(find.byKey(const Key('confirm-booking')), findsNothing);

      await tester.tap(find.byKey(const Key('slot-19:00')));
      await tester.pumpAndSettle();
      expect(find.text('A table for 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-booking')));
      await tester.pumpAndSettle();
      await _settle(tester);

      expect(server.requests, contains('POST /dine-in/bookings'));
      expect(find.byKey(const Key('just-booked')), findsOneWidget);
      expect(find.text('Booked: Table 2'), findsOneWidget);
      expect(find.byKey(const Key('my-bookings')), findsOneWidget);

      await tester.tap(find.byKey(const Key('cancel-b1')));
      await _settle(tester);
      expect(server.bookings, isEmpty);
      expect(find.byKey(const Key('my-bookings')), findsNothing);
      expect(find.byKey(const Key('just-booked')), findsNothing);
    });

    testWidgets('a larger party asks again; too large points to the waitlist', (
      tester,
    ) async {
      final server = _Server()..largest = 3;
      await _pumpScreen(tester, server);
      await tester.tap(find.byKey(const Key('party-more')));
      await tester.tap(find.byKey(const Key('party-more')));
      await _settle(tester);
      expect(find.text('4 people'), findsOneWidget);
      expect(server.requests.last, endsWith('partySize=4'));
      expect(find.byKey(const Key('too-large')), findsOneWidget);

      await tester.tap(find.byKey(const Key('day-2026-12-09')));
      await _settle(tester);
      expect(server.requests.last, contains('date=2026-12-09'));
    });

    testWidgets('the waitlist: join, see the place, leave', (tester) async {
      final server = _Server();
      await _pumpScreen(tester, server);
      await tester.tap(find.byKey(const Key('join-waitlist')));
      await _settle(tester);
      expect(server.requests, contains('POST /dine-in/bookings/waitlist'));
      expect(
        find.text('You are number 3 in line, party of 2.'),
        findsOneWidget,
      );
      expect(find.text('About 20 minutes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('leave-waitlist')));
      await _settle(tester);
      expect(server.waitlist, isNull);
      expect(find.byKey(const Key('join-waitlist')), findsOneWidget);
    });

    testWidgets('a place already held shows when the screen opens', (
      tester,
    ) async {
      final server = _Server()
        ..waitlist = {
          'id': 'w9',
          'business': {'id': 'bp-1', 'name': 'Chop Bar'},
          'partySize': 5,
          'status': 'WAITING',
          'position': 1,
          'notifiedAt': '2026-12-08T12:59:00Z',
        }
        ..bookings.add({
          ..._booking('other'),
          'business': {'id': 'bp-2', 'name': 'Elsewhere'},
        });
      await _pumpScreen(tester, server);
      expect(find.text('Your table is ready. Go to the host.'), findsOneWidget);
      // Another restaurant's booking stays off this page.
      expect(find.byKey(const Key('my-bookings')), findsNothing);
    });
  });

  group('the Eat page row', () {
    Future<void> pumpTop(
      WidgetTester tester, {
      required bool canBook,
      VoidCallback? onBook,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final business = BusinessProfile.fromJson({
        'id': 'bp-1',
        'bizId': 'BIZ-1',
        'businessName': 'Chop Bar',
        'category': 'FOOD_BEVERAGE',
        'acceptsReservations': canBook,
      });
      expect(business.acceptsReservations, canBook);
      final colors = ThemeProvider.getColors(AzamanTheme.dark);
      final menu = MenuDocument.build(
        sections: const [],
        uncategorised: const [],
        dishesById: const {},
        now: _now,
      );
      final controller = EatMenuController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final config = EatPageConfig(
                    business: business,
                    data: EatMenuData.of(menu),
                    serving: EatServingState.of(
                      menu: menu,
                      location: null,
                      now: _now,
                    ),
                    ordering: EatOrdering(
                      ref: ref,
                      business: business,
                      dishes: const {},
                      mode: RestaurantOrderMode.takeaway,
                      colors: colors,
                    ),
                    mode: RestaurantOrderMode.takeaway,
                    onMode: (_) {},
                    canBookTable: business.acceptsReservations,
                    onBookTable: onBook,
                  );
                  return CustomScrollView(
                    controller: controller.scrollController,
                    slivers: eatMenuSlivers(
                      config: config,
                      controller: controller,
                      colors: colors,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows only when the restaurant takes bookings', (
      tester,
    ) async {
      var opened = 0;
      await pumpTop(tester, canBook: true, onBook: () => opened++);
      expect(find.text('Book a table'), findsOneWidget);
      await tester.tap(find.byKey(const Key('eat-book-row')));
      expect(opened, 1);

      await pumpTop(tester, canBook: false, onBook: () => opened++);
      expect(find.byKey(const Key('eat-book-row')), findsNothing);
    });
  });
}
