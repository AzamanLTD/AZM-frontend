// Ride service, app side: what goes on the wire and what comes back.
//
//   1. search asks for one day between two places (and one operator when
//      asked); departures keep their cedi fares as exact strings.
//   2. The date strip and the towns parse.
//   3. A hold is POSTed with the seats; the server's refusal (409 SEATS_HELD,
//      naming the seats) becomes a RideHoldRefused that says the seat went
//      to someone else, and the gateway turns it into a "pick again".
//   4. Release DELETEs the hold and never throws.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/experiences/transit/server_transit_hold_gateway.dart';
import 'package:azaman/marketplace/experiences/transit/transit_experience.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_service.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

final _departure = {
  'id': 'trip-6am',
  'businessProfileId': 'biz-1',
  'operator': {'id': 'biz-1', 'name': 'VIP Jeoun', 'logoUrl': null},
  'routeName': 'Accra - Kumasi 6am',
  'origin': 'Accra Circle',
  'destination': 'Kumasi Asafo',
  'departureAt': '2026-12-24T06:00:00.000Z',
  'arrivalAt': '2026-12-24T10:30:00.000Z',
  'durationMins': 270,
  'status': 'DELAYED',
  'delayReason': 'Tyre change',
  'vehicle': {'type': 'COACH', 'make': null, 'model': null},
  'seats': {'total': 50, 'left': 4, 'soldOut': false, 'nearlyFull': true},
  'fare': {
    'currency': 'GHS',
    'fromGhs': '150.00',
    'tiers': [
      {'tier': 'STANDARD', 'fareGhs': '150.00'},
      {'tier': 'VIP', 'fareGhs': '220.00'},
    ],
  },
  'bookable': true,
  'notBookableReason': null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  late List<http.Request> sent;
  late List<http.Response> script;

  RideService svc() => RideService(
    ApiClient(
      client: MockClient((r) async {
        sent.add(r);
        return script.removeAt(0);
      }),
    ),
  );

  setUp(() {
    sent = [];
    script = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  test(
    'search asks for one day between two places and keeps cedis exact',
    () async {
      script.add(
        _json(200, {
          'success': true,
          'departures': [_departure],
        }),
      );
      final list = await svc().search(
        RideQuery(
          from: 'Accra',
          to: 'Kumasi',
          day: DateTime(2026, 12, 24),
          businessProfileId: 'biz-1',
        ),
      );
      final uri = sent.single.url;
      expect(uri.path, endsWith('/marketplace/transit/search'));
      expect(uri.queryParameters, {
        'from': 'Accra',
        'to': 'Kumasi',
        'date': '2026-12-24',
        'businessProfileId': 'biz-1',
      });
      final d = list.single;
      expect(d.fromGhs, '150.00');
      expect(rideFareText(d.fromGhs), 'GH₵ 150.00');
      expect(d.tierFaresGhs, [('STANDARD', '150.00'), ('VIP', '220.00')]);
      expect(d.seats.nearlyFull, isTrue);
      expect(d.seats.left, 4);
      expect(d.isDelayed, isTrue);
      expect(d.delayReason, 'Tyre change');
      expect(d.vehicleLabel, 'Coach');
      expect(rideDurationText(d.durationMins), '4h 30m');
      expect(d.departureAt.isUtc, isFalse, reason: 'shown in local time');
    },
  );

  test('a trip still priced in USDC has no cedi fare on the board', () async {
    script.add(
      _json(200, {
        'success': true,
        'departures': [
          {
            ..._departure,
            'fare': {'currency': 'USDC', 'fromUsdc': 9.5, 'tiers': []},
          },
        ],
      }),
    );
    final d = (await svc().search(
      RideQuery(day: DateTime(2026, 12, 24)),
    )).single;
    expect(d.fromGhs, isNull);
    expect(sent.single.url.queryParameters, {'date': '2026-12-24'});
  });

  test('the date strip and the towns parse', () async {
    script
      ..add(
        _json(200, {
          'success': true,
          'days': [
            {
              'date': '2026-12-24',
              'departures': 3,
              'withSeats': 2,
              'fromGhs': '150.00',
            },
            {
              'date': '2026-12-25',
              'departures': 0,
              'withSeats': 0,
              'fromGhs': null,
            },
          ],
        }),
      )
      ..add(
        _json(200, {
          'success': true,
          'places': [
            {'name': 'Accra', 'departures': 12},
          ],
        }),
      );
    final s = svc();
    final days = await s.days(
      RideQuery(from: 'Accra', day: DateTime(2026, 12, 24)),
      start: DateTime(2026, 12, 24),
    );
    expect(sent.last.url.queryParameters['start'], '2026-12-24');
    expect(sent.last.url.queryParameters['days'], '14');
    expect(days.first.fromGhs, '150.00');
    expect(days.last.departures, 0);
    expect(days.last.date, DateTime(2026, 12, 25));
    final places = await s.places();
    expect(places.single.name, 'Accra');
  });

  test(
    'a hold is POSTed with the seats and comes back with its window',
    () async {
      script.add(
        _json(201, {
          'success': true,
          'hold': {
            'id': 'hold-1',
            'tripId': 'trip-6am',
            'seatIds': ['3A', '3B', '3C'],
            'expiresAt': '2026-12-24T05:08:00.000Z',
            'minutes': 8,
          },
        }),
      );
      final hold = await svc().hold(
        tripId: 'trip-6am',
        seatIds: ['3A', '3B', '3C'],
      );
      expect(sent.single.method, 'POST');
      expect(
        sent.single.url.path,
        endsWith('/marketplace/transit/trips/trip-6am/holds'),
      );
      expect(jsonDecode(sent.single.body), {
        'seatIds': ['3A', '3B', '3C'],
      });
      expect(hold.id, 'hold-1');
      expect(hold.window, const Duration(minutes: 8));
    },
  );

  test(
    'a seat someone else holds: the gateway says pick again and names it',
    () async {
      script.add(
        _json(409, {
          'success': false,
          'code': 'SEATS_HELD',
          'message': 'Seat 3B is being held by another passenger.',
          'seats': ['3B'],
        }),
      );
      final gateway = ServerTransitHoldGateway(svc());
      final result = await gateway.hold(
        TransitSeatSelection(
          trip: TransitExperienceTrip(
            id: 'trip-6am',
            origin: 'Accra',
            destination: 'Kumasi',
            departure: DateTime(2026, 12, 24, 6),
            arrival: DateTime(2026, 12, 24, 10),
            availableSeats: 4,
          ),
          seatIds: const ['3A', '3B'],
        ),
      );
      expect(result, isA<TransitHoldFailure>());
      final failure = result as TransitHoldFailure;
      expect(failure.seatGone, isTrue);
      expect(failure.seats, ['3B']);
      expect(failure.message, contains('3B'));
      expect(failure.retryable, isFalse);
    },
  );

  test('release DELETEs the hold and never throws', () async {
    script.add(_json(200, {'success': true, 'released': 3}));
    await svc().release('hold-1');
    expect(sent.single.method, 'DELETE');
    expect(sent.single.url.path, endsWith('/marketplace/transit/holds/hold-1'));

    script.add(_json(500, {'success': false, 'message': 'boom'}));
    await svc().release('hold-2'); // expires on the server by itself
  });
}
