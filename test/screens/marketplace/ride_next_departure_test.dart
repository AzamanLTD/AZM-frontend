// Ride: the next departure with seats, asked for from the town picker.
//
//   1. The search looks over the server's own 21 days from the server's own
//      today, skips sold-out days and trips, and names a departure only from
//      that day's search.
//   2. Nothing in that window says so and until which day; a failure or an
//      answer without days is an error with a retry, never "none".
//   3. Days and times are Ghana's on a phone in any time zone.
//   4. A trip that moved between the two reads is looked for again; when the
//      reads keep disagreeing nothing is named.
//   5. An answer to an earlier route never shows under a later one.
//   6. The result opens the read-only departure page and the operator's public
//      page, never the seat booking page.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/ride_recent_searches.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/ride_service.dart';

final _day = DateTime(2026, 12, 24);

Map<String, dynamic> _trip(
  String id,
  String departureAt, {
  int left = 12,
  String origin = 'Accra Circle',
  String destination = 'Kumasi Asafo',
  bool seatMap = true,
}) => {
  'id': id,
  'businessProfileId': 'uuid-vip',
  'operator': {'id': 'uuid-vip', 'name': 'VIP Jeoun'},
  'routeName': '$origin - $destination',
  'origin': origin,
  'destination': destination,
  'departureAt': departureAt,
  'arrivalAt': null,
  'status': 'SCHEDULED',
  'vehicle': {'type': 'COACH', 'generic': true},
  'seats': {
    'total': 50,
    'left': left,
    'soldOut': left == 0,
    'nearlyFull': false,
  },
  'fare': {'currency': 'GHS', 'fromGhs': '150.00', 'tiers': []},
  'bookable': left > 0 && seatMap,
  'notBookableReason': left == 0
      ? 'SOLD_OUT'
      : (seatMap ? null : 'NO_SEAT_MAP'),
};

/// The search endpoints as the server answers them, from one list of trips.
class _Server extends ApiClient {
  _Server([this.trips = const []]);
  List<Map<String, dynamic>> trips;

  /// Replaces the answer to the 21-day read (its number, from 1).
  FutureOr<Map<String, dynamic>?> Function(int read, Uri uri)? onNextDays;

  final nextReads = <Uri>[];
  final searches = <Uri>[];

  Map<String, dynamic> days(int count) => {
    'success': true,
    'days': [
      for (var i = 0; i < count; i++)
        () {
          final key = rideDayKey(DateTime(_day.year, _day.month, _day.day + i));
          final on = trips.where((t) => '${t['departureAt']}'.startsWith(key));
          return {
            'date': key,
            'departures': on.length,
            'withSeats': on
                .where((t) => (t['seats'] as Map)['left'] > 0)
                .length,
            'fromGhs': null,
          };
        }(),
    ],
  };

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final uri = Uri.parse(endpoint);
    Map<String, dynamic> body;
    if (uri.path.endsWith('/places')) {
      body = {
        'places': [
          {'name': 'Accra', 'departures': 20},
          {'name': 'Kumasi', 'departures': 18},
        ],
      };
    } else if (uri.path.endsWith('/search/days')) {
      final count = int.parse(uri.queryParameters['days']!);
      Map<String, dynamic>? replaced;
      if (count == 21) {
        nextReads.add(uri);
        replaced = await onNextDays?.call(nextReads.length, uri);
      }
      body = replaced ?? days(count);
    } else if (uri.path.endsWith('/search')) {
      searches.add(uri);
      body = {
        'departures': [
          for (final t in trips)
            if ('${t['departureAt']}'.startsWith(uri.queryParameters['date']!))
              t,
        ],
      };
    } else {
      throw StateError('Unexpected request $endpoint');
    }
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }
}

final _route = RideQuery(from: 'Accra', to: 'Kumasi', day: _day);
ApiException _down() => ApiException(message: 'down', statusCode: 503);

class _Businesses extends BusinessService {
  _Businesses(this.found);
  final List<(String id, String bizId)> found;

  @override
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async => (
    businesses: [
      for (final (id, bizId) in found)
        BusinessProfile.fromJson({
          'id': id,
          'bizId': bizId,
          'businessName': 'VIP Jeoun',
          'category': 'LOGISTICS',
        }),
    ],
    hasMore: false,
    nextCursor: null,
  );
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<(GoRouter, List<String>)> _pump(
  WidgetTester tester,
  _Server server, {
  List<(String, String)> businesses = const [],
}) async {
  SharedPreferences.setMockInitialValues(const {'azaman_theme': 0});
  tester.view
    ..physicalSize = const Size(400, 900) * 2.0
    ..devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  Widget page(BuildContext _, GoRouterState state) {
    if (opened.isEmpty || opened.last != state.uri.path) {
      opened.add(state.uri.path);
    }
    return const Scaffold();
  }

  final theme = ThemeProvider();
  final router = GoRouter(
    initialLocation: '/board',
    routes: [
      GoRoute(
        path: '/board',
        builder: (_, _) => RideSearchScreen(initialDay: _day),
      ),
      GoRoute(path: '/ride/:id', builder: page),
      GoRoute(path: '/business/:id', builder: page),
      GoRoute(path: '/marketplace/transit/:id/seats', builder: page),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        rideServiceProvider.overrideWithValue(RideService(server)),
        businessServiceProvider.overrideWithValue(_Businesses(businesses)),
        rideRecentSearchesProvider.overrideWith(
          (ref) => RideRecentSearches(null),
        ),
      ],
      child: MaterialApp.router(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        routerConfig: router,
      ),
    ),
  );
  await _frames(tester);
  return (router, opened);
}

Future<void> _ask(WidgetTester tester, String from, String to) async {
  await _tap(tester, 'ride-from');
  await tester.enterText(
    find.byKey(const Key('ride-town-field')),
    'next bus from $from to $to',
  );
  await _frames(tester);
  await tester.tap(find.byKey(const Key('ride-next-request')));
  await _frames(tester);
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await _frames(tester);
  await tester.tap(finder);
  await _frames(tester);
}

final _panel = find.byKey(const Key('ride-next'));
Finder _inPanel(String text) =>
    find.descendant(of: _panel, matching: find.textContaining(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the search', () {
    test(
      'the board and assistant use the same Ghana service date and clock',
      () {
        final time = DateTime.parse('2027-01-01T01:15:00+03:00');
        expect(rideDayKey(rideToday(time)), '2026-12-31');
        expect(rideClock(time.toLocal()), '22:15');
        expect(rideGhanaTimeText(time), 'Thu 31 Dec, 22:15 Ghana time');
      },
    );

    test('missing or inconsistent days cannot mean no seats', () async {
      final day = {'date': '2026-12-24', 'departures': 1, 'withSeats': 0};
      for (final days in [
        [null],
        [
          {'date': '2026-12-24', 'departures': 1},
        ],
        [
          {...day, 'withSeats': 2},
        ],
        [
          {...day, 'date': '2026-12-32'},
        ],
        [day, day],
      ]) {
        final server = _Server()..onNextDays = (_, _) => {'days': days};
        await expectLater(
          RideService(server).nextDeparture(_route),
          throwsFormatException,
        );
      }
    });

    test(
      'the earliest valid departure wins even if rows arrive out of order',
      () async {
        final server = _Server([
          _trip('later', '2026-12-24T18:00:00.000Z'),
          _trip('earlier', '2026-12-24T06:00:00.000Z'),
        ]);
        expect(
          (await RideService(server).nextDeparture(_route)).departure!.id,
          'earlier',
        );
      },
    );

    test('names the first departure with seats across the days', () async {
      final server = _Server([
        _trip('full-day', '2026-12-24T06:00:00.000Z', left: 0),
        _trip('full', '2026-12-26T06:00:00.000Z', left: 0),
        _trip('next', '2026-12-26T09:00:00.000Z'),
        _trip('later', '2026-12-27T06:00:00.000Z'),
      ]);
      final next = await RideService(server).nextDeparture(
        RideQuery(
          from: 'Accra',
          to: 'Kumasi',
          day: _day,
          businessProfileId: 'uuid-vip',
        ),
      );
      expect(next.departure!.id, 'next');
      // No start day: the server's Ghana today, not the phone's.
      expect(server.nextReads.single.queryParameters, {
        'from': 'Accra',
        'to': 'Kumasi',
        'days': '21',
        'businessProfileId': 'uuid-vip',
      });
      expect(server.searches.single.queryParameters, {
        'from': 'Accra',
        'to': 'Kumasi',
        'date': '2026-12-26',
        'businessProfileId': 'uuid-vip',
      });
    });

    test('nothing with seats names no trip and the last day checked', () async {
      final server = _Server([
        _trip('full', '2026-12-26T06:00:00.000Z', left: 0),
      ]);
      final next = await RideService(server).nextDeparture(_route);
      expect(next.departure, isNull);
      expect(next.searchedTo, DateTime(2027, 1, 13));
      expect(server.searches, isEmpty);
    });

    test('a failure or an answer without days is never "none"', () async {
      final server = _Server()..onNextDays = (_, _) => throw _down();
      await expectLater(
        RideService(server).nextDeparture(_route),
        throwsA(isA<ApiException>()),
      );
      server.onNextDays = (_, _) => {'success': true};
      await expectLater(
        RideService(server).nextDeparture(_route),
        throwsFormatException,
      );
    });

    test(
      'a trip that moved between the reads is found on its new day',
      () async {
        final server = _Server([_trip('moved', '2026-12-27T06:00:00.000Z')]);
        // The first read still has it on the 24th.
        server.onNextDays = (read, _) => read > 1
            ? null
            : {
                'days': [
                  {'date': '2026-12-24', 'departures': 1, 'withSeats': 1},
                  {'date': '2026-12-27', 'departures': 0, 'withSeats': 0},
                ],
              };
        final next = await RideService(server).nextDeparture(_route);
        expect(next.departure!.id, 'moved');
        expect(server.nextReads, hasLength(2));
      },
    );

    test('reads that keep disagreeing name no departure', () async {
      final server = _Server([_trip('later', '2026-12-27T06:00:00.000Z')]);
      server.onNextDays = (_, _) => {
        'days': [
          {'date': '2026-12-24', 'departures': 1, 'withSeats': 1},
          {'date': '2026-12-27', 'departures': 1, 'withSeats': 1},
        ],
      };
      await expectLater(
        RideService(server).nextDeparture(_route),
        throwsA(isA<RideNextChanged>()),
      );
      expect(server.nextReads, hasLength(2));
    });

    test('Hohoe is not Ho, though the server matches part of a name', () async {
      final server = _Server([
        _trip('hohoe', '2026-12-24T06:00:00.000Z', origin: 'Hohoe'),
        _trip('ho', '2026-12-25T06:00:00.000Z', origin: 'Ho Main Station'),
      ]);
      final next = await RideService(
        server,
      ).nextDeparture(RideQuery(from: 'Ho', to: 'Kumasi', day: _day));
      expect(next.departure!.id, 'ho');
    });

    test('days and times read as Ghana time either side of midnight', () {
      String label(String at) =>
          rideGhanaTimeText(RideDeparture.fromJson(_trip('t', at)).departureAt);
      expect(label('2026-12-26T23:30:00.000Z'), 'Sat 26 Dec, 23:30 Ghana time');
      expect(label('2026-12-27T00:15:00.000Z'), 'Sun 27 Dec, 00:15 Ghana time');
    });
  });

  group('the board', () {
    testWidgets('answers only when asked, and views the trip read-only', (
      tester,
    ) async {
      final server = _Server([_trip('next', '2026-12-26T23:30:00.000Z')]);
      final (router, opened) = await _pump(tester, server);
      expect(_panel, findsNothing);
      expect(server.nextReads, isEmpty);

      await _ask(tester, 'Accra', 'Kumasi');
      expect(_inPanel('Sat 26 Dec, 23:30 Ghana time'), findsOneWidget);
      expect(_inPanel('Accra Circle to Kumasi Asafo'), findsOneWidget);
      expect(_inPanel('12 seats left'), findsOneWidget);
      expect(opened, isEmpty);

      await _tap(tester, 'ride-next-view');
      expect(opened, ['/ride/next']);

      // The operator moved it meanwhile: coming back asks again.
      server.trips = [_trip('next', '2026-12-28T07:00:00.000Z', left: 3)];
      router.pop();
      await _frames(tester);
      expect(server.nextReads, hasLength(2));
      expect(_inPanel('Mon 28 Dec, 07:00 Ghana time'), findsOneWidget);
      expect(_inPanel('Sat 26 Dec'), findsNothing);
    });

    testWidgets('says when nothing has seats, and until which day', (
      tester,
    ) async {
      await _pump(tester, _Server());
      await _ask(tester, 'Accra', 'Kumasi');
      expect(
        _inPanel(
          'No departures with seats from Accra to Kumasi up to Wed 13 Jan.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ride-next-view')), findsNothing);
      await _tap(tester, 'ride-next-close');
      expect(_panel, findsNothing);
    });

    testWidgets('a failure offers a retry that asks again', (tester) async {
      final server = _Server([_trip('next', '2026-12-26T09:00:00.000Z')])
        ..onNextDays = (read, _) => read == 1 ? throw _down() : null;
      await _pump(tester, server);
      await _ask(tester, 'Accra', 'Kumasi');
      expect(_inPanel('We could not check the coming days.'), findsOneWidget);
      expect(_inPanel('No departures'), findsNothing);
      await _tap(tester, 'ride-next-retry');
      expect(_inPanel('Sat 26 Dec, 09:00 Ghana time'), findsOneWidget);
    });

    testWidgets('a late answer never shows under another route', (
      tester,
    ) async {
      final slow = Completer<Map<String, dynamic>?>();
      final server = _Server([
        _trip(
          'back',
          '2026-12-25T08:00:00.000Z',
          origin: 'Kumasi Asafo',
          destination: 'Accra Circle',
        ),
      ]);
      server.onNextDays = (_, uri) =>
          uri.queryParameters['from'] == 'Accra' ? slow.future : null;
      await _pump(tester, server);
      await _ask(tester, 'Accra', 'Kumasi');
      expect(_inPanel('Checking the coming days'), findsOneWidget);

      await _tap(tester, 'ride-swap');
      expect(_panel, findsNothing);
      await _ask(tester, 'Kumasi', 'Accra');
      expect(_inPanel('Fri 25 Dec, 08:00 Ghana time'), findsOneWidget);

      slow.complete({
        'days': [
          {'date': '2026-12-24', 'departures': 0, 'withSeats': 0},
        ],
      });
      await _frames(tester);
      expect(_inPanel('Fri 25 Dec, 08:00 Ghana time'), findsOneWidget);
      expect(_inPanel('No departures'), findsNothing);
    });

    testWidgets('the contact is the public page of that exact operator', (
      tester,
    ) async {
      final (_, opened) = await _pump(
        tester,
        _Server([_trip('next', '2026-12-26T09:00:00.000Z', seatMap: false)]),
        businesses: [('uuid-twin', 'BIZ-TWIN'), ('uuid-vip', 'BIZ-VIP')],
      );
      await _ask(tester, 'Accra', 'Kumasi');
      // It has seats but no seat map: there is no departure page to open.
      expect(find.byKey(const Key('ride-next-view')), findsNothing);
      await _tap(tester, 'ride-next-contact');
      expect(opened, ['/business/BIZ-VIP']);
    });

    testWidgets('a similar name is never offered as the contact', (
      tester,
    ) async {
      final (_, opened) = await _pump(
        tester,
        _Server([_trip('next', '2026-12-26T09:00:00.000Z')]),
        businesses: [('uuid-twin', 'BIZ-TWIN')],
      );
      await _ask(tester, 'Accra', 'Kumasi');
      await _tap(tester, 'ride-next-contact');
      expect(opened, isEmpty);
      expect(
        find.text('This operator has no public contact page.'),
        findsOneWidget,
      );
    });
  });
}
