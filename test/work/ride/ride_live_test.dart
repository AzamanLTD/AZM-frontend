// Work mode, Ride, against the routes the backend really has: the rights each
// view asks for, the cash counter, a sale with no answer, boarding a paper
// ticket, and the trip summary. Nothing reads as sold or boarded before the
// server has said so.
import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'package:azaman/business_ride/trip_data.dart' show TripApi;
import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/checkin_qr_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:azaman/work/ride/ride_live_data.dart';
import 'package:azaman/work/ride/ride_live_section.dart';
import 'package:azaman/work/ride/work_ride_tab.dart';
import 'package:azaman/work/work_ui.dart';

import '../../support/ride_crew_fakes.dart';

StaffAccess _access(Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'b1',
    'bizId': 'AZB-RIDE01',
    'businessName': 'Accra Coach Lines',
    'category': 'LOGISTICS',
  }),
  permissions: rights,
);

// The backend's own role templates.
const _driver = {
  'transit.trips.view',
  'transit.manifests.view',
  'transit.manifests.manage',
};
const _clerk = {'transit.counter.sell'};
const _both = {..._driver, ..._clerk};

/// The backend's counter, as far as these routes go.
class _Server {
  final requests = <http.Request>[];

  /// Seats sold here, with who bought them.
  final sold = <String, String>{};

  /// How the next sale answers: null sells it, 'lost' sells it and gives no
  /// answer, 'dead' gives no answer and sells nothing, 'taken' refuses.
  String? sale;
  String? firstSeat = 'AVAILABLE';
  String seatFare = '150.00';
  Object? counterCash = '300.00';
  String reportId = 'trip-1';
  bool legacyReport = false;
  String currency = 'GHS';
  int notBoarded = 3;
  List<Map<String, dynamic>> reservations = [];

  late final api = ApiClient(client: MockClient(_answer));
  late final service = RideLiveService(api, workplaceId: 'biz-2');

  Iterable<http.Request> to(String end) =>
      requests.where((r) => r.url.path.endsWith(end));

  http.Response _json(int status, Object body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, dynamic> ticketChanges = {};
  Map<String, dynamic> _ticket(List<String> seats, String name) => {
    'bookingId': 'bk-1',
    'bookingRef': 'TRN-1A2B3C4D',
    'code': 'K7PQ2M',
    'qr': 'AZT1.TRN-1A2B3C4D.K7PQ2M',
    'status': 'CONFIRMED',
    'origin': 'Accra',
    'destination': 'Kumasi',
    'departureAt': '2026-12-24T06:00:00.000Z',
    'seats': [
      for (final s in seats) {'seatId': s, 'passengerName': null},
    ],
    'buyerName': name,
    'totalGhs': '${150 * seats.length}.00',
    ...ticketChanges,
  };

  Future<http.Response> _answer(http.Request req) async {
    requests.add(req);
    final path = req.url.path;
    if (path.endsWith('/transit/manifests')) {
      return _json(200, {
        'success': true,
        'manifests': [crewTrip().toJson()],
      });
    }
    if (path.endsWith('/transit/counter/trips')) {
      return _json(200, {
        'success': true,
        'trips': [
          {
            'id': 'trip-1',
            'origin': 'Accra',
            'destination': 'Kumasi',
            'departureAt': '2026-12-24T06:00:00.000Z',
            'status': 'SCHEDULED',
            'availableSeats': 3,
            'capacity': 5,
            'vehicle': {
              'id': 'coach-1',
              'licensePlate': 'GR 4521-21',
              'type': 'BUS',
            },
            'fareGhs': '150.00',
            'sellable': true,
          },
          {
            'id': 'trip-2',
            'origin': 'Accra',
            'destination': 'Ho',
            'departureAt': '2026-12-24T09:00:00.000Z',
            'status': 'SCHEDULED',
            'availableSeats': 5,
            'capacity': 5,
            'vehicle': null,
            'fareGhs': null,
            'sellable': false,
          },
        ],
      });
    }
    if (path.endsWith('/transit/counter/trips/trip-1/seats')) {
      Map<String, dynamic> seat(String id, int col, String status) => {
        'seatId': id,
        'row': 1,
        'col': col,
        'status': sold.containsKey(id) ? 'OCCUPIED' : status,
        'fareGhs': seatFare,
      };
      return _json(200, {
        'success': true,
        'seats': [
          // Not the A to D pattern: the operator names its own seats.
          if (firstSeat != null) seat('W1', 1, firstSeat!),
          seat('W2', 2, 'AVAILABLE'),
          {'seatId': 'gap', 'row': 1, 'col': 3, 'status': 'SPACE'},
          seat('W3', 4, 'OCCUPIED'),
          seat('W4', 5, 'HELD'),
        ],
      });
    }
    if (path.endsWith('/transit/counter/sales')) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final seats = (body['seatIds'] as List).cast<String>();
      final name = '${body['buyerName']}';
      final how = sale;
      sale = null;
      if (how == 'dead') throw http.ClientException('no answer');
      if (how == 'taken' || seats.any(sold.containsKey)) {
        for (final s in seats) {
          sold[s] = 'Someone else';
        }
        return _json(409, {
          'success': false,
          'code': 'SEATS_TAKEN',
          'message': 'Seat ${seats.first} is already sold.',
        });
      }
      for (final s in seats) {
        sold[s] = name;
      }
      if (how == 'lost') throw http.ClientException('no answer');
      return _json(201, {
        'success': true,
        'booking': {'id': 'bk-1'},
        'ticket': _ticket(seats, name),
        'sms': {'status': 'NOT_ASKED'},
      });
    }
    if (path.endsWith('/transit/manifests/trip-1')) {
      return _json(200, {
        'success': true,
        'manifest': {
          'passengers': [
            if (sold.isNotEmpty)
              {
                'id': 'bk-1',
                'status': 'CONFIRMED',
                'channel': 'COUNTER',
                'buyerName': sold.values.first,
                'seats': [
                  for (final s in sold.keys) {'seatId': s},
                ],
              },
          ],
        },
      });
    }
    if (path.endsWith('/transit/counter/sales/bk-1/ticket')) {
      return _json(200, {
        'success': true,
        'ticket': _ticket(sold.keys.toList(), sold.values.first),
      });
    }
    if (path.endsWith('/transit/manifests/board-ticket')) {
      return _json(200, {
        'success': true,
        'seats': [
          {'seatId': '7D'},
        ],
      });
    }
    if (path.endsWith('/transit/reservations')) {
      return _json(200, {
        'success': true,
        'currency': 'GHS',
        'reservations': reservations,
      });
    }
    if (path.endsWith('/report')) {
      return _json(200, {
        'success': true,
        'report': {
          'trip': {
            'id': reportId,
            'status': 'DEPARTED',
            'departureAt': '2026-12-24T06:00:00Z',
            'departedAt': '2026-12-24T06:15:00Z',
          },
          'bookings': {'noShow': 1},
          'direct': {
            'currency': currency,
            'paid': '150.00',
            'toCollect': legacyReport ? '120.00' : '80.00',
            if (!legacyReport) 'partialReceived': '40.00',
          },
          'seats': {
            'capacity': 5,
            'sold': 4,
            'app': 2,
            'counter': 2,
            'boarded': 1,
            'notBoarded': notBoarded,
            'cancelled': 2,
          },
          'money': {
            'currency': 'GHS',
            'sold': counterCash == null ? null : '570.00',
            'held': '0.00',
            'released': '0.00',
            'counterCash': counterCash,
            'amountUnknown': counterCash == null ? 1 : 0,
          },
        },
      });
    }
    return _json(404, {'success': false, 'message': 'Not found'});
  }
}

void main() {
  for (final rights in [
    {'transit.trips.view'},
    {'transit.trips.manage'},
    {'transit.trips.view', 'transit.trips.manage'},
  ]) {
    testWidgets('fleet trip changes require both planning rights: $rights', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => Scaffold(
              body: RideFleetView(mayMaintain: false, access: _access(rights)),
            ),
          ),
          GoRoute(
            path: '/business-trips',
            builder: (_, state) => Scaffold(
              body: Text('Trips for ${state.uri.queryParameters['business']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rideFleetProvider.overrideWith((ref) async => <FleetVehicle>[]),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('live-fleet-trips')),
        rights.length == 2 ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('business portal'), findsNothing);
      if (rights.length == 2) {
        await tester.tap(find.byKey(const ValueKey('live-fleet-trips')));
        await tester.pumpAndSettle();
        expect(find.text('Trips for b1'), findsOneWidget);
      }
    });
  }

  test('Counter-only staff can reach Work without gaining boarding rights', () {
    expect(_access(_clerk).hasWorkInApp, isTrue);
    expect(_access(_clerk).canRunTrips, isFalse);
    expect(
      _access({
        'transit.fleet.manage',
        'transit.drivers.manage',
        'transit.fleet.view',
      }).hasWorkInApp,
      isTrue,
    );
    expect(_access({'transit.fleet.view'}).hasWorkInApp, isFalse);
  });
  test('Only a walk-up ticket uses its buyer as the name fallback', () {
    expect(CrewPassenger.fromJson({'buyerName': ' Nana '}).name, 'Nana');
    expect(
      CrewPassenger.fromJson({
        'buyerName': 'Ama',
        'passenger': {'displayName': 'Joe'},
      }).name,
      'Joe',
    );
    expect(CrewPassenger.fromJson({'buyerName': '  '}).name, isNull);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;

  setUp(() {
    server = _Server();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });

  group('rights', () {
    test('each view asks for the right its route checks', () {
      // A driver may board and read the summary, but not sell.
      expect(rideLiveViewsFor(_access(_driver)), [
        RideLiveView.trip,
        RideLiveView.summary,
      ]);
      // A counter clerk sells and sees no passenger list.
      expect(rideLiveViewsFor(_access(_clerk)), [RideLiveView.seats]);
      expect(rideLiveViewsFor(_access({'shifts.view'})), isEmpty);
      // Reading trips alone is not a Ride job on the phone.
      expect(rideLiveViewsFor(_access({'transit.trips.view'})), isEmpty);
      expect(
        rideLiveViewsFor(
          _access({'transit.fleet.manage', 'transit.drivers.manage'}),
        ),
        isEmpty,
      );
      expect(
        rideLiveViewsFor(
          _access({
            'transit.fleet.view',
            'transit.fleet.manage',
            'transit.drivers.manage',
          }),
        ),
        [RideLiveView.vehicle],
      );
    });

    test('the Work tab uses them outside demo mode', () {
      expect(rideViewsFor(_access(_driver), demo: false), [
        RideView.trip,
        RideView.counter,
      ]);
    });
  });

  group('the server', () {
    test(
      'every call names the workplace; a sale sends what was agreed',
      () async {
        await server.service.counterTrips(DateTime(2026, 12, 24));
        expect(server.requests.single.url.query, 'date=2026-12-24');
        final t = await server.service.sellForCash(
          tripId: 'trip-1',
          seats: ['W1', 'W2'],
          buyerName: 'Esi Owusu',
          buyerPhone: '',
          total: 30000,
        );
        expect(t.bookingRef, 'TRN-1A2B3C4D');
        expect(t.total, 30000);
        expect(jsonDecode(server.to('/counter/sales').single.body), {
          'tripId': 'trip-1',
          'seatIds': ['W1', 'W2'],
          'buyerName': 'Esi Owusu',
          'expectedTotalGhs': '300.00',
        });
        for (final r in server.requests) {
          expect(r.headers['x-azaman-business'], 'biz-2');
        }
      },
    );

    test('a seat status this app does not know is never for sale', () {
      expect(CounterSeat.fromJson({'seatId': '1A'}).free, isFalse);
      expect(
        CounterSeat.fromJson({'seatId': '1A', 'status': 'NEW'}).free,
        isFalse,
      );
    });

    test('a seat with no cedi fare makes the total unknown, not lower', () {
      const map = CounterSeatMap([
        CounterSeat(id: '1A', status: 'AVAILABLE', fare: 15000),
        CounterSeat(id: '1B', status: 'AVAILABLE'),
      ]);
      expect(map.totalFor(['1A']), 15000);
      expect(map.totalFor(['1A', '1B']), isNull);
    });

    test('a QR is kept only from a confirmed sale and for its own ticket', () {
      CounterTicket read(Map<String, dynamic> change) =>
          CounterTicket.fromJson({
            ...server._ticket(['W1'], 'Esi'),
            ...change,
          });
      expect(read({}).qr, 'AZT1.TRN-1A2B3C4D.K7PQ2M');
      for (final change in <Map<String, dynamic>>[
        {'qr': null},
        {'qr': 'K7PQ2M'},
        {'qr': 'AZT1.TRN-99999999.K7PQ2M'},
        {'qr': 'AZT1.TRN-1A2B3C4D.AAAAAA'},
        {'status': 'CANCELLED'},
        {'status': null},
      ]) {
        final t = read(change);
        expect(t.qr, isNull, reason: '$change');
        expect(t.code, 'K7PQ2M');
      }
    });

    test('phone numbers follow the server', () {
      expect(ridePhoneOk('024 400 0111'), isTrue);
      expect(ridePhoneOk('+233244000111'), isTrue);
      expect(ridePhoneOk('12345'), isFalse);
    });
  });

  group('a sale at the counter', () {
    Future<RideCounterDesk> sell(String? how) async {
      server.sale = how;
      final desk = RideCounterDesk();
      addTearDown(desk.dispose);
      await desk.sell(
        server.service,
        tripId: 'trip-1',
        seats: ['W1'],
        buyerName: 'Esi Owusu',
        buyerPhone: '',
        total: 15000,
      );
      return desk;
    }

    test('a refusal sells nothing and says why', () async {
      final desk = await sell('taken');
      expect(desk.ticket, isNull);
      expect(desk.unsure, isNull);
      expect(desk.problem, contains('already sold'));
      expect(desk.problem, contains('Nothing was sold'));
    });

    for (final mismatch in <String, dynamic>{
      'bookingId': 'other',
      'buyerName': 'Another passenger',
      'status': 'CANCELLED',
      'currency': 'USD',
      'seats': [
        {'seatId': 'W2'},
      ],
      'totalGhs': '160.00',
      'departureAt': '2026-12-24T07:00:00.000Z',
    }.entries) {
      test(
        'a different ${mismatch.key} needs reconciliation before issuing a ticket',
        () async {
          server.ticketChanges = {mismatch.key: mismatch.value};
          final desk = RideCounterDesk();
          addTearDown(desk.dispose);
          await desk.sell(
            server.service,
            tripId: 'trip-1',
            seats: ['W1'],
            buyerName: 'Esi Owusu',
            buyerPhone: '',
            total: 15000,
            departureAt: DateTime.utc(2026, 12, 24, 6),
          );
          expect(desk.ticket, isNull);
          expect(desk.unsure, isNotNull);
          await desk.check(server.service, canSeeManifest: true);
          expect(desk.ticket, isNull);
          expect(desk.unsure, isNotNull);
          server.ticketChanges = {};
          await desk.check(server.service, canSeeManifest: true);
          expect(desk.ticket?.seats, ['W1']);
          expect(desk.unsure, isNull);
          expect(server.to('/counter/sales'), hasLength(1));
        },
      );
    }

    test('no answer is not known; the check finds the ticket', () async {
      final desk = await sell('lost');
      expect(desk.ticket, isNull);
      expect(desk.problem, isNull);
      expect(desk.unsure, isNotNull);
      // It cannot be closed, or sold over, before it is checked.
      desk.next();
      expect(desk.unsure, isNotNull);
      await desk.sell(
        server.service,
        tripId: 'trip-1',
        seats: ['W2'],
        buyerName: 'Kojo',
        buyerPhone: '',
        total: 15000,
      );
      expect(server.to('/counter/sales'), hasLength(1));
      await desk.check(server.service, canSeeManifest: true);
      expect(desk.unsure, isNull);
      expect(desk.ticket!.code, 'K7PQ2M');
    });

    test(
      'incomplete or inconclusive seat maps never clear an uncertain sale',
      () async {
        final desk = await sell('dead');
        for (final status in [null, 'HELD', 'UNKNOWN']) {
          server.firstSeat = status;
          await desk.check(server.service, canSeeManifest: false);
          desk.next();
          expect(desk.unsure, isNotNull);
          expect(desk.checkNote, contains('every seat'));
        }
      },
    );
    test('no answer and still free: it may be sold again', () async {
      final desk = await sell('dead');
      await desk.check(server.service, canSeeManifest: true);
      expect(desk.unsure, isNull);
      expect(desk.ticket, isNull);
      expect(desk.problem, contains('no sale'));
    });

    test('a clerk without the passenger list is never told it sold', () async {
      final desk = await sell('lost');
      await desk.check(server.service, canSeeManifest: false);
      expect(desk.ticket, isNull);
      expect(desk.unsure, isNotNull);
      expect(desk.unsureSold, isTrue);
      expect(desk.checkNote, contains('Ask a manager'));
      expect(server.to('/manifests/trip-1'), isEmpty);
      desk.next();
      expect(desk.unsure, isNull);
    });
  });

  group('on the phone', () {
    late FakeCrewService crew;
    late RideCrewController controller;

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(
      WidgetTester tester,
      Set<String> rights, {
      String workplace = 'b1',
      StateProvider<String?>? selection,
    }) async {
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      crew = FakeCrewService([crewTrip()]);
      controller = RideCrewController(
        crew,
        store: MemoryStore(),
        now: () => crewNow,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(server.api),
            if (selection == null)
              rideWorkplaceProvider.overrideWithValue(workplace)
            else
              rideWorkplaceProvider.overrideWith((ref) => ref.watch(selection)),
            rideCrewProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkRideSection(
                  access: _access(rights),
                  tone: WorkTone.of(null),
                  demo: false,
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await settle(tester);
    }

    String text(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    testWidgets('a mismatched workplace never reads the passenger list', (
      tester,
    ) async {
      await pump(tester, {'transit.manifests.view'}, workplace: 'biz-2');
      expect(find.byKey(const ValueKey('manifest-error')), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets(
      'a manifest viewer reads the selected workplace without the crew queue',
      (tester) async {
        const grants = {'transit.manifests.view'};
        expect(_access(grants).canRunTrips, isFalse);
        expect(_access(grants).hasWorkInApp, isTrue);
        await pump(tester, grants, workplace: 'b1');
        expect(find.textContaining('3A'), findsOneWidget);
        expect(find.byKey(const ValueKey('live-open-trip')), findsNothing);
        expect(find.byKey(const ValueKey('live-sell')), findsNothing);
        expect(server.requests.single.headers['x-azaman-business'], 'b1');
        expect(server.requests.single.method, 'GET');
        expect(controller.state.downloadedAt, isNull);
        expect(crew.sent, isEmpty);
      },
    );

    testWidgets('a driver sees the day’s trip and no selling', (tester) async {
      await pump(tester, _driver);
      expect(text(tester, 'live-trip-title'), 'Accra to Kumasi · 06:00');
      expect(text(tester, 'live-boarded'), '0 of 4 booked seats boarded');
      expect(find.byKey(const ValueKey('live-view-seats')), findsNothing);
      expect(find.byKey(const ValueKey('live-sell')), findsNothing);
      expect(server.requests, isEmpty);
    });

    testWidgets('a scan without a signal is waiting, not boarded', (
      tester,
    ) async {
      await pump(tester, _driver);
      crew.online = false;
      await controller.scan(crewPass('b-mother'), onTripId: 'trip-1');
      await settle(tester);
      expect(text(tester, 'live-boarded'), '0 of 4 booked seats boarded');
      expect(text(tester, 'live-boarded-waiting'), startsWith('3 more'));
      expect(find.textContaining('not sent yet'), findsOneWidget);
      crew.online = true;
      await tap(tester, 'live-send-now');
      expect(text(tester, 'live-boarded'), '3 of 4 booked seats boarded');
      expect(find.byKey(const ValueKey('live-boarded-waiting')), findsNothing);
    });

    testWidgets('a paper ticket for another trip is never sent', (
      tester,
    ) async {
      await pump(tester, _driver);
      await tester.enterText(
        find.byKey(const ValueKey('paper-ref')),
        '1a2b3c4d',
      );
      await tester.enterText(
        find.byKey(const ValueKey('paper-code')),
        'k7pq2m',
      );
      await tester.pump();
      await tap(tester, 'paper-board');
      expect(find.textContaining('Nobody was boarded'), findsOneWidget);
      expect(server.to('/board-ticket'), isEmpty);
    });

    testWidgets('a clerk cannot open the counter of a different operator', (
      tester,
    ) async {
      await pump(tester, _clerk, workplace: 'biz-2');
      expect(
        find.byKey(const ValueKey('live-workplace-error')),
        findsOneWidget,
      );
      expect(server.requests, isEmpty);
    });

    for (final change in ['operator', 'held seat', 'fare']) {
      testWidgets('cash confirmation is void after a change of $change', (
        tester,
      ) async {
        final selection = StateProvider<String?>((ref) => 'b1');
        await pump(tester, _clerk, selection: selection);
        await tap(tester, 'live-seat-W1');
        await tester.enterText(
          find.byKey(const ValueKey('live-name')),
          'Esi Owusu',
        );
        await tester.pump();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(RideLiveSection)),
          listen: false,
        );
        await tap(tester, 'live-cash');
        if (change == 'operator') {
          container.read(selection.notifier).state = 'biz-2';
        } else {
          if (change == 'held seat') server.firstSeat = 'HELD';
          if (change == 'fare') server.seatFare = '165.00';
          container.invalidate(
            counterSeatsProvider((
              container.read(rideLiveServiceProvider),
              'trip-1',
            )),
          );
        }
        await settle(tester);
        await tap(tester, 'live-cash-yes');
        expect(server.to('/counter/sales'), isEmpty);
        expect(find.byKey(const ValueKey('live-sold')), findsNothing);
        if (change == 'operator') {
          expect(
            find.byKey(const ValueKey('live-workplace-error')),
            findsOneWidget,
          );
          expect(
            server.requests.every(
              (r) => r.headers['x-azaman-business'] == 'b1',
            ),
            isTrue,
            reason: server.requests
                .map(
                  (r) => '${r.url.path} at ${r.headers["x-azaman-business"]}',
                )
                .join(', '),
          );
        } else {
          expect(
            find.byKey(const ValueKey('live-sale-problem')),
            findsOneWidget,
          );
        }
      });
    }

    testWidgets('a cash sale: asks first, then shows the server’s ticket', (
      tester,
    ) async {
      await pump(tester, _both);
      await tap(tester, 'live-view-seats');
      expect(find.byKey(const ValueKey('live-seat-gap')), findsNothing);
      // A sold seat and a held one cannot be picked.
      await tap(tester, 'live-seat-W3');
      await tap(tester, 'live-seat-W4');
      expect(find.text('No seat picked'), findsOneWidget);
      expect(text(tester, 'live-total'), '—');
      await tap(tester, 'live-seat-W1');
      expect(text(tester, 'live-total'), 'GH\u20b5\u00a0150.00');
      expect(find.textContaining('MoMo'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('live-name')),
        'Esi Owusu',
      );
      await tester.pump();
      await tap(tester, 'live-cash');
      expect(server.to('/counter/sales'), isEmpty);
      await tap(tester, 'live-cash-yes');
      expect(find.byKey(const ValueKey('live-sold')), findsOneWidget);
      expect(find.text('K7PQ2M'), findsOneWidget);
      final qr = find.byKey(const ValueKey('live-ticket-qr'));
      expect(
        tester.widget<CheckInCode>(qr).payload,
        'AZT1.TRN-1A2B3C4D.K7PQ2M',
      );
      // Changing tab does not lose the ticket.
      final body = jsonDecode(server.to('/counter/sales').single.body);
      expect(body['expectedVehicleId'], 'coach-1');
      expect(body['expectedSeats'], [
        {'seatId': 'W1', 'row': 1, 'col': 1, 'fareGhs': '150.00'},
      ]);
      expect(body['expectedDepartureAt'], '2026-12-24T06:00:00.000Z');
      await tap(tester, 'live-view-trip');
      await tap(tester, 'live-view-seats');
      expect(find.text('K7PQ2M'), findsOneWidget);
      await tap(tester, 'live-next');
      expect(find.text('No seat picked'), findsOneWidget);
    });

    testWidgets('a sale with no answer never reads as sold', (tester) async {
      await pump(tester, _clerk);
      await tap(tester, 'live-seat-W1');
      await tester.enterText(find.byKey(const ValueKey('live-name')), 'Esi');
      await tester.pump();
      server.sale = 'lost';
      await tap(tester, 'live-cash');
      await tap(tester, 'live-cash-yes');
      expect(find.byKey(const ValueKey('live-unsure')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-sold')), findsNothing);
      expect(find.byKey(const ValueKey('live-ticket-qr')), findsNothing);
      expect(find.byKey(const ValueKey('live-cash')), findsNothing);
    });

    testWidgets('a trip with no cedi fare cannot be sold', (tester) async {
      await pump(tester, _clerk);
      await tap(tester, 'live-trip-trip-2');
      expect(find.byKey(const ValueKey('live-no-fare')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-cash')), findsNothing);
    });

    test(
      'the summary refuses a different trip, currency, or contradictory boarding count',
      () async {
        server.reportId = 'trip-2';
        await expectLater(
          server.service.report('trip-1'),
          throwsFormatException,
        );
        server.reportId = 'trip-1';
        server.currency = 'USD';
        await expectLater(
          server.service.report('trip-1'),
          throwsFormatException,
        );
        server.currency = 'GHS';
        server.notBoarded = 4;
        await expectLater(
          server.service.report('trip-1'),
          throwsFormatException,
        );
      },
    );

    test('a departure review rejects a mixed reservation list', () async {
      server.reservations = [
        {
          'id': 'r1',
          'trip': {'id': 'trip-1'},
        },
        {
          'id': 'r2',
          'trip': {'id': 'trip-2'},
        },
      ];
      await expectLater(
        TripApi(server.api, 'b1').unpaid(tripId: 'trip-1'),
        throwsFormatException,
      );
    });

    testWidgets(
      'the clerk reviews direct totals and only this departure’s unpaid reservations',
      (tester) async {
        await pump(tester, _both);
        await tap(tester, 'live-view-summary');
        expect(text(tester, 'live-report-direct'), contains('150.00'));
        expect(text(tester, 'live-report-outstanding'), contains('80.00'));
        expect(text(tester, 'live-report-partial'), contains('40.00'));
        expect(find.text('Remaining fare balance'), findsOneWidget);
        expect(find.text('Partial receipts'), findsOneWidget);
        expect(find.text('Still to collect'), findsNothing);
        expect(text(tester, 'live-report-cash'), contains('300.00'));
        await tap(tester, 'live-report-unpaid');
        await settle(tester);
        final read = server.to('/transit/reservations').single;
        expect(read.url.queryParameters, {
          'unpaid': 'true',
          'tripId': 'trip-1',
        });
        expect(read.headers['x-azaman-business'], 'b1');
        expect(find.textContaining('No unpaid reservations'), findsOneWidget);
        expect(find.textContaining('Every seat is paid'), findsNothing);
      },
    );

    testWidgets(
      'a legacy report cannot label the full fare as a remaining balance',
      (tester) async {
        server.legacyReport = true;
        await pump(tester, _both);
        await tap(tester, 'live-view-summary');
        expect(text(tester, 'live-report-outstanding'), '—');
        expect(text(tester, 'live-report-partial'), '—');
        expect(text(tester, 'live-report-direct'), contains('150.00'));
      },
    );

    testWidgets('summary: the server’s counts, and unknown cash is a dash', (
      tester,
    ) async {
      server.counterCash = null;
      await pump(tester, _driver);
      await tap(tester, 'live-view-summary');
      expect(text(tester, 'live-report-sold'), '4 of 5');
      expect(text(tester, 'live-report-boarded'), '1');
      expect(text(tester, 'live-report-cancelled'), '2');
      expect(text(tester, 'live-report-no-shows'), '1');
      expect(text(tester, 'live-report-departed'), contains('06:15'));
      expect(text(tester, 'live-report-arrived'), '—');
      expect(find.byKey(const ValueKey('live-report-direct')), findsNothing);
      expect(find.byKey(const ValueKey('live-report-partial')), findsNothing);
      expect(
        find.byKey(const ValueKey('live-report-outstanding')),
        findsNothing,
      );
      expect(text(tester, 'live-report-cash'), '—');
      expect(find.byKey(const ValueKey('live-report-unknown')), findsOneWidget);
    });
  });
}
