import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/services/api_client.dart';

Future<Map<String, dynamic>> _json(Future<dynamic> f) async =>
    jsonDecode((await f).body) as Map<String, dynamic>;

Future<double> _balance() async {
  final b = await _json(DemoServer.get('/auth/me/1'));
  return (b['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('the board lists departures in cedis and the date strip fills', () async {
    final day = DateTime.now().add(const Duration(days: 3));
    final key = day.toIso8601String().substring(0, 10);
    final board = await _json(
      DemoServer.get(
        '/marketplace/transit/search?from=Accra&to=Kumasi&date=$key',
      ),
    );
    final deps = (board['departures'] as List)
        .map((d) => RideDeparture.fromJson(d as Map<String, dynamic>))
        .toList();
    expect(deps, isNotEmpty);
    // This five-row Sprinter has only VIP and standard seats. The route
    // base of 120 is not a fare on this particular vehicle.
    expect(deps.first.fromGhs, '144.00');
    final map = SeatAvailability.fromJson(
      await _json(
        DemoServer.get('/marketplace/transit/trips/${deps.first.id}/seats'),
      ),
    );
    final fares = map.seats
        .where((s) => !s.isSpace)
        .map((s) => double.parse(s.fareGhs!));
    expect(
      fares.reduce((a, b) => a < b ? a : b).toStringAsFixed(2),
      deps.first.fromGhs,
    );
    expect(deps.first.bookable, isTrue);
    final raw = (board['departures'] as List).first as Map<String, dynamic>;
    RideDeparture colored(String hex) => RideDeparture.fromJson({
      ...raw,
      'operator': {'accentColor': hex},
    });
    expect(colored('#1272BE').operatorAccent?.toARGB32(), 0xff1272be);
    expect(colored('invalid').operatorAccent, isNull);

    final days = await _json(
      DemoServer.get(
        '/marketplace/transit/search/days?from=Accra&to=Kumasi&start=$key&days=5',
      ),
    );
    expect((days['days'] as List), hasLength(5));
    expect(days['days'].first['fromGhs'], deps.first.fromGhs);
    final places = await _json(DemoServer.get('/marketplace/transit/places'));
    expect((places['places'] as List).length, 5);
  });

  test(
    'hold, book, pay: seat taken and wallet charged after the answer',
    () async {
      final before = await _balance();
      final seats = SeatAvailability.fromJson(
        await _json(
          DemoServer.get('/marketplace/transit/trips/trip-001/seats'),
        ),
      );
      expect(seats.currency, 'GHS');
      final free = seats.seats.firstWhere(
        (s) => s.status == SeatStatus.available,
      );

      final hold = await _json(
        DemoServer.post('/marketplace/transit/trips/trip-001/holds', {
          'seatIds': [free.seatId],
        }),
      );
      expect(hold['hold']['minutes'], 8);

      final q = TransitPaymentQuote.fromJson(
        await _json(
          DemoServer.get(
            '/marketplace/transit/trips/trip-001/quote?seats=${free.seatId}',
          ),
        ),
      );
      expect(q.canPay, isTrue);
      expect(await _balance(), before);

      final res = BookSeatResult.fromJson(
        await _json(
          DemoServer.post('/marketplace/transit/trips/trip-001/book', {
            'seatIds': [free.seatId],
            'payWith': 'WALLET',
            'expectedTotalGhs': q.totalGhs,
          }),
        ),
      );
      expect(res.paid, isTrue);
      expect(await _balance(), lessThan(before));

      final mine = await _json(DemoServer.get('/transit/bookings'));
      final b = TransitBookingSummary.fromJson(
        (mine['bookings'] as List).first as Map<String, dynamic>,
      );
      expect(b.origin, 'Accra');
      expect(b.isCedi, isTrue);

      await expectLater(
        DemoServer.post('/marketplace/transit/trips/trip-001/holds', {
          'seatIds': [free.seatId],
        }),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test('cancelling a paid ticket returns the fare', () async {
    final before = await _balance();
    final q = TransitPaymentQuote.fromJson(
      await _json(
        DemoServer.get('/marketplace/transit/trips/trip-001-d4/quote?seats=9B'),
      ),
    );
    final res = await _json(
      DemoServer.post('/marketplace/transit/trips/trip-001-d4/book', {
        'seatIds': ['9B'],
        'payWith': 'WALLET',
        'expectedTotalGhs': q.totalGhs,
      }),
    );
    final id = res['booking']['id'] as String;
    await DemoServer.delete('/marketplace/transit/bookings/$id');
    expect(await _balance(), closeTo(before - 1.2 / 15.42, 0.05));
  });

  test(
    'each vehicle has the seats it really has, so 3D is drawn only where a body fits',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final cat = await Seat3dCatalogue.load();
      Future<(int, String?)> pick(
        String trip,
        String make,
        String model,
      ) async {
        final seats = SeatAvailability.fromJson(
          await _json(DemoServer.get('/marketplace/transit/trips/$trip/seats')),
        );
        final n = seats.seats.where((s) => !s.isSpace).length;
        final body = cat.bodyFor(make: make, model: model, passengerSeats: n);
        return (n, body?.key);
      }

      // Sprinter and HiAce get their own body; the Urvan and the Yutong coach
      // have none, so they show the top view alone (never another vehicle).
      expect(await pick('trip-001', 'Mercedes-Benz', 'Sprinter 450'), (
        20,
        'van_sprinter',
      ));
      expect(await pick('trip-002', 'Toyota', 'HiAce'), (12, 'van_hiace'));
      expect(await pick('trip-003', 'Nissan', 'Urvan'), (24, null));
      expect(await pick('trip-004', 'Yutong', 'ZK6122'), (40, null));
    },
  );
}
