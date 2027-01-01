// The daily work of a transport business: the trips of a day, routes, seats
// nobody paid yet, the counter and the crew. Who is told and what is owed is
// said before the tap, a refusal stays on the page in words, a tap sends once,
// and nothing is offered without the right to it.

import 'dart:async';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/passengers_screen.dart';
import 'package:azaman/business_ride/trip_data.dart'
    show Trip, TripApi, rideNowProvider;
import 'package:azaman/business_ride/trips_screen.dart';
import 'package:azaman/business_ride/unpaid_seats_screen.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/work/ride/my_journeys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/ride_business_server.dart';

const _trips = TripsScreen(businessId: 'b1');
const _tripPage = TripsScreen(businessId: 'b1', openTrip: 't1');

/// Two taps before the server can answer.
Future<void> _tapTwice(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key).last);
  await tester.pump();
  await tester.tap(byKey(key).last);
  await tester.tap(byKey(key).last, warnIfMissed: false);
  await settle(tester);
}

class _ManifestServer extends RideServer {
  _ManifestServer({super.owner, super.rights});

  int reads = 0;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path.startsWith('/transit/manifests/')) {
      reads++;
      return RideServer.yes({
        'manifest': {
          'trip': {'id': 'a-different-trip'},
          'passengers': [],
        },
      });
    }
    return super.read(path, query);
  }
}

class _MissingReport extends RideServer {
  @override
  Answer read(String path, Map<String, String> query) =>
      path.endsWith('/report') ? RideServer.yes({}) : super.read(path, query);
}

class _WrongPaidReceipt extends RideServer {
  @override
  Answer act(String method, String path, Json body) {
    if (path.endsWith('/confirm')) {
      return RideServer.yes({
        'payment': 'PAID_DIRECT',
        'paymentRecorded': true,
        'booking': {
          'tripId': 'another',
          'id': 'u1',
          'bookingRef': 'RIDE-u1',
          'status': 'CONFIRMED',
        },
      });
    }
    return super.act(method, path, body);
  }
}

class _UnchangedSeats extends RideServer {
  @override
  Answer act(String method, String path, Json body) {
    final answer = super.act(method, path, body);
    if (path.endsWith('/release')) {
      answer.$2['released'] = false;
    } else if (path.endsWith('/confirm')) {
      answer.$2['confirmed'] = false;
    }
    return answer;
  }
}

class _CounterMember extends AuthProvider {
  static User _seller(String id) => User.fromJson({
    'id': id,
    'username': 'Seller$id',
    'email': 'seller$id@example.test',
    'role': 'USER',
  });

  @override
  User? user = _seller('55');

  void changeSeller() {
    user = _seller('56');
    notifyListeners();
  }
}

class _CounterServer extends RideServer {
  String fare = '120.00';
  String status = 'AVAILABLE';
  int row = 0;
  int reads = 0;

  @override
  Answer read(String path, Map<String, String> query) {
    final answer = super.read(path, query);
    if (path == '/transit/counter/trips/t1/seats') {
      reads++;
      final seat = (answer.$2['seats'] as List).first as Json;
      seat['status'] = status;
      seat['fareGhs'] = fare;
      seat['row'] = row;
    }
    return answer;
  }
}

Future<void> _reviewCash(WidgetTester tester) async {
  await tapKey(tester, 'trip-sell');
  await tapKey(tester, 'live-seat-1A');
  await tapKey(tester, 'sell-buyer');
  await typeIn(tester, 'sell-name', 'Yaw');
  await typeIn(tester, 'sell-phone', '0244000009');
  await tapKey(tester, 'sell-cash');
  expect(byKey('cash-yes'), findsOneWidget);
}

Future<void> _reviewCancellation(WidgetTester tester) async {
  await tapKey(tester, 'trip-cancel');
  await tapKey(tester, 'why-The vehicle broke down');
  await tapKey(tester, 'cancel-next');
}

void main() {
  testWidgets('a boarding right alone cannot fetch passenger names', (
    tester,
  ) async {
    final server = _ManifestServer(
      owner: false,
      rights: const ['transit.manifests.manage'],
    );
    await showRide(
      tester,
      server,
      PassengersScreen(businessId: 'b1', trip: Trip.fromJson(rideTrip('t1'))),
    );
    expect(server.reads, 0);
    expect(
      find.text('You need permission to see the passenger list.'),
      findsOneWidget,
    );
    expect(byKey('riders-board'), findsNothing);
  });

  testWidgets('a manifest for another trip cannot populate this one', (
    tester,
  ) async {
    final server = _ManifestServer();
    await showRide(tester, server, _trips);
    await expectLater(
      TripApi(server.client, 'b1').riders('t1'),
      throwsFormatException,
    );
    expect(server.reads, 1);
  });

  group('the trips of a day', () {
    testWidgets('unpaid seats first, then every trip with what matters', (
      tester,
    ) async {
      final server = RideServer()
        ..unpaid = [
          unpaidSeat('late', minutes: 90, until: '2027-01-04T09:30:00.000Z'),
          unpaidSeat('soon'),
        ]
        ..trips = [
          rideTrip('t1', crew: [crewOf('a1', 'Kojo')]),
          rideTrip('t0', at: '2027-01-04T09:00:00.000Z'),
          rideTrip('gone', status: 'CANCELLED'),
        ];
      await showRide(tester, server, _trips);

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('2 seats not paid yet'), findsOneWidget);
      expect(find.text('Back on sale at 08:20, in 20 min'), findsOneWidget);
      expect(find.text('10:00  Accra to Ho'), findsNWidgets(2));
      expect(find.text('3 of 14 sold · 1 not paid'), findsNWidgets(3));
      expect(find.textContaining('Kojo'), findsOneWidget);
      expect(find.text('Nobody drives it yet'), findsOneWidget);
      // The soonest one to leave stands first, the cancelled one last.
      double top(String id) => tester.getTopLeft(byKey('trip-$id')).dy;
      expect(top('t0'), lessThan(top('t1')));
      expect(top('t1'), lessThan(top('gone')));
    });

    testWidgets('another day is read when it is shown', (tester) async {
      final server = RideServer();
      await showRide(tester, server, _trips);
      await tapKey(tester, 'day-next');
      expect(server.days.last, '2027-01-05');
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.textContaining('No trips on this day'), findsOneWidget);
    });

    testWidgets('one trip from a route: only what is not known is asked', (
      tester,
    ) async {
      final server = RideServer();
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trip-plan');
      await tapKey(tester, 'from-route-r1');
      await tapKey(tester, 'often-1');
      await tapKey(tester, 'day-Tomorrow');
      await tapKey(tester, 'plan-next');
      // Two usual times: one trip leaves at one of them.
      await tapKey(tester, 'time-06:00');
      await tapKey(tester, 'plan-next');
      expect(find.text('Is this right?'), findsOneWidget);
      expect(find.text('GH₵\u00A0120.00'), findsOneWidget);
      await _tapTwice(tester, 'plan-make');

      expect(server.said, hasLength(1));
      expect(server.last.path, '/marketplace/business/trips');
      expect(server.last.body, {
        'vehicleId': 'v1',
        'routeName': 'Accra to Ho',
        'origin': 'Accra',
        'destination': 'Ho',
        'departureAt': '2027-01-05T06:00:00.000Z',
        'arrivalAt': '2027-01-05T08:30:00.000Z',
        'fareGhs': '120.00',
      });
      expect(find.text('The trip is on sale.'), findsOneWidget);
      expect(server.days.last, '2027-01-05');
    });

    testWidgets('a week: what is missing is kept on the route first', (
      tester,
    ) async {
      final server = RideServer()..routes = [rideRoute('r1', fare: null)];
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trip-plan');
      await tapKey(tester, 'from-route-r1');
      await tapKey(tester, 'often-7');
      await tapKey(tester, 'plan-next');
      // No vehicle off the road is offered.
      expect(byKey('ride-vehicle-v4'), findsNothing);
      await tapKey(tester, 'ride-vehicle-v2');
      await typeIn(tester, 'plan-price', '95.5');
      await tapKey(tester, 'plan-next');
      expect(find.text('Make 14 trips?'), findsOneWidget);
      expect(find.textContaining('also kept on the route'), findsOneWidget);
      await tapKey(tester, 'plan-make');

      expect(server.said.first.body, {
        'vehicleId': 'v2',
        'typicalFareGhs': '95.50',
        'defaultDepartureTimes': ['06:00', '10:00'],
      });
      expect(server.last.path, '/transit/routes/generate-trips');
      expect(server.last.body, {
        'templateId': 'r1',
        'startDate': '2027-01-04',
        'daysAhead': 7,
      });
      expect(
        find.text('13 trips are on sale. 1 left out: the time had passed.'),
        findsOneWidget,
      );
    });

    testWidgets('a refusal stays on the page with everything chosen', (
      tester,
    ) async {
      final server = RideServer()
        ..refuse = (409, 'VEHICLE_BUSY', 'This vehicle is on another trip.');
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trip-plan');
      await tapKey(tester, 'from-route-r1');
      await tapKey(tester, 'often-1');
      await tapKey(tester, 'plan-next');
      await tapKey(tester, 'time-10:00');
      await tapKey(tester, 'plan-next');
      await tapKey(tester, 'plan-make');
      expect(find.text('This vehicle is on another trip.'), findsOneWidget);
      expect(find.text('Is this right?'), findsOneWidget);
    });

    testWidgets('without the rights there is nothing to change', (
      tester,
    ) async {
      final server =
          RideServer(owner: false, rights: const ['transit.trips.view'])
            ..trips = [
              rideTrip('t1', crew: [crewOf('a1', 'Kojo')]),
            ];
      await showRide(tester, server, _trips);
      expect(byKey('trip-plan'), findsNothing);
      expect(byKey('trips-parcels'), findsNothing);
      await tapKey(tester, 'trip-t1');
      for (final door in [
        'trip-riders',
        'trip-sell',
        'trip-boarding',
        'trip-parcels',
        'trip-cancel',
        'crew-add-conductor',
      ]) {
        expect(byKey(door), findsNothing, reason: door);
      }
      // The time is there to read, and is no button.
      await tapKey(tester, 'trip-time');
      expect(find.text('When does it leave?'), findsNothing);
    });

    testWidgets('a list that did not come can be read again', (tester) async {
      final server = _DownOnce();
      await showRide(tester, server, _trips);
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(byKey('trip-t1'), findsOneWidget);
    });
  });

  group('changing a trip', () {
    testWidgets('a new time: who is told, then how many were', (tester) async {
      final server = RideServer()
        ..trips = [
          rideTrip('t1', crew: [crewOf('a1', 'Kojo')]),
        ];
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-time');
      expect(byKey('move-hears'), findsNothing);
      await tapKey(tester, 'day-Tomorrow');
      expect(
        find.textContaining('4 people with a ticket and the crew are told'),
        findsOneWidget,
      );
      await _tapTwice(tester, 'move-save');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/marketplace/business/trips/t1');
      expect(server.last.body, {'departureAt': '2027-01-05T10:00:00.000Z'});
      expect(
        find.text(
          'Now Tue 5 Jan, 10:00. 3 passengers were told. 1 could not be '
          'reached: call them. The crew was told.',
        ),
        findsOneWidget,
      );
      // The page follows the trip to its new day.
      expect(find.text('Tue 5 Jan, 10:00'), findsOneWidget);
    });

    testWidgets('another vehicle needs room, and the page follows the trip', (
      tester,
    ) async {
      final server = RideServer();
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-vehicle');
      expect(byKey('ride-vehicle-v1'), findsNothing);
      expect(byKey('ride-vehicle-v3'), findsNothing);
      expect(byKey('ride-vehicle-v4'), findsNothing);
      await tapKey(tester, 'ride-vehicle-v2');
      await tapKey(tester, 'swap-save');
      expect(server.last.path, '/transit/irops/reassign');
      expect(server.last.body, {'sourceTripId': 't1', 'targetVehicleId': 'v2'});
      expect(
        find.textContaining('1 passenger has another seat.'),
        findsOneWidget,
      );
      expect(byKey('trip-time'), findsOneWidget);
    });

    testWidgets('a trip link still opens when totals are unavailable', (
      tester,
    ) async {
      final server = RideServer();
      server.money.remove('money');
      await showRide(tester, server, _tripPage);
      expect(byKey('trip-time'), findsOneWidget);
      expect(byKey('owed-nothing'), findsNothing);
    });

    testWidgets('a trip link rejects the wrong trip before using its date', (
      tester,
    ) async {
      final server = RideServer();
      (server.money['trip'] as Json)['id'] = 'another-trip';
      await showRide(tester, server, _tripPage);
      expect(byKey('trip-time'), findsNothing);
      expect(find.textContaining('report does not match'), findsOneWidget);
    });

    testWidgets('a missing report cannot promise there is nothing to repay', (
      tester,
    ) async {
      final server = _MissingReport();
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trip-t1');
      await _reviewCancellation(tester);
      expect(find.textContaining('report did not come'), findsOneWidget);
      expect(byKey('owed-nothing'), findsNothing);
      expect(byKey('cancel-do'), findsNothing);
      expect(server.said, isEmpty);
    });

    testWidgets(
      'a report must identify the trip and account for every figure',
      (tester) async {
        final server = RideServer();
        await showRide(tester, server, _trips);
        final api = TripApi(server.client, 'b1');
        for (final (section, field, bad) in [
          ('trip', 'id', 't2'),
          ('trip', 'status', null),
          ('trip', 'departureAt', 'not a date'),
          ('seats', 'sold', 1.5),
          ('seats', 'counter', -1),
          ('money', 'amountUnknown', null),
          ('money', 'counterCash', '-1.00'),
          ('money', 'currency', 'USD'),
          ('direct', 'currency', null),
          ('direct', 'paid', null),
          ('direct', 'toCollect', 'bad'),
        ]) {
          final fields = server.money[section] as Json;
          final saved = fields[field];
          fields[field] = bad;
          await expectLater(
            api.money('t1'),
            throwsFormatException,
            reason: field,
          );
          fields[field] = saved;
        }
      },
    );

    for (final (section, field, value) in [
      ('trip', 'status', 'DEPARTED'),
      ('trip', 'departureAt', '2027-01-04T11:00:00.000Z'),
      ('seats', 'sold', 4),
    ]) {
      testWidgets('a changed $field stops cancellation after proof', (
        tester,
      ) async {
        final server = RideServer();
        final phone = await showRide(tester, server, _tripPage);
        await _reviewCancellation(tester);
        server.money[section][field] = value;
        await tapKey(tester, 'cancel-do');
        expect(phone.asked, 1);
        expect(server.said, isEmpty);
        expect(find.textContaining('The trip changed'), findsOneWidget);
        expect(byKey('cancel-do'), findsNothing);
      });
    }

    testWidgets('an incomplete refresh removes the earlier refund and action', (
      tester,
    ) async {
      final server = RideServer();
      await showRide(tester, server, _tripPage);
      await _reviewCancellation(tester);
      expect(byKey('owed-cash'), findsOneWidget);
      server.money['money'].remove('amountUnknown');
      await tapKey(tester, 'cancel-do');
      expect(find.textContaining('report is incomplete'), findsOneWidget);
      expect(byKey('owed-cash'), findsNothing);
      expect(byKey('owed-nothing'), findsNothing);
      expect(byKey('cancel-do'), findsNothing);
      expect(server.said, isEmpty);
    });

    testWidgets(
      'a new booking with identical totals needs fresh proof and the new review',
      (tester) async {
        final server = RideServer();
        server.money['cancellationReview'] = 'a' * 64;
        final phone = await showRide(tester, server, _tripPage);
        await _reviewCancellation(tester);
        server.money['cancellationReview'] = 'b' * 64;
        await tapKey(tester, 'cancel-do');
        expect(server.said, isEmpty);
        expect(find.textContaining('The figures changed'), findsOneWidget);
        await tapKey(tester, 'cancel-do');
        expect(phone.asked, 2);
        expect(server.last.body, {
          'reason': 'The vehicle broke down',
          'cancellationReview': 'b' * 64,
        });
      },
    );

    testWidgets('a review cannot disappear during cancellation or on retry', (
      tester,
    ) async {
      final server = RideServer();
      server.money['cancellationReview'] = 'a' * 64;
      await showRide(tester, server, _tripPage);
      await _reviewCancellation(tester);
      server.money.remove('cancellationReview');
      for (var i = 0; i < 2; i++) {
        await tapKey(tester, 'cancel-do');
        expect(server.said, isEmpty);
        expect(find.textContaining('review is unavailable'), findsOneWidget);
      }
    });

    testWidgets('a malformed review cannot authorize cancellation', (
      tester,
    ) async {
      final server = RideServer();
      server.money['cancellationReview'] = 'malformed';
      await showRide(tester, server, _tripPage);
      await _reviewCancellation(tester);
      expect(find.textContaining('report is incomplete'), findsOneWidget);
      expect(byKey('cancel-do'), findsNothing);
    });

    testWidgets('a revised refund needs another review and fresh proof', (
      tester,
    ) async {
      final server = RideServer();
      final phone = await showRide(tester, server, _tripPage);
      await _reviewCancellation(tester);
      server.money['direct']['paid'] = '200.00';
      server.money['money']['sold'] = '320.00';
      await tapKey(tester, 'cancel-do');
      expect(server.said, isEmpty);
      expect(find.textContaining('The figures changed'), findsOneWidget);
      expect(find.text('GH₵\u00A0200.00'), findsOneWidget);
      await tapKey(tester, 'cancel-do');
      expect(phone.asked, 2);
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/trips/t1/cancel');
    });

    testWidgets('an explicitly unpriced ticket warns and still needs proof', (
      tester,
    ) async {
      final server = RideServer();
      server.money['money']['amountUnknown'] = 1;
      server.money['money']['counterCash'] = null;
      server.money['money']['sold'] = null;
      final phone = await showRide(tester, server, _tripPage, proves: false);
      await _reviewCancellation(tester);
      expect(find.text('1 ticket has no amount'), findsOneWidget);
      expect(byKey('owed-nothing'), findsNothing);
      await tapKey(tester, 'cancel-do');
      await tapKey(tester, 'unlock-close');
      expect(phone.asked, 1);
      expect(server.said, isEmpty);
    });

    testWidgets('cancelling says what is owed, asks who it is, and then lists '
        'whom to pay back', (tester) async {
      final server = RideServer();
      final phone = await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-cancel');
      await tapKey(tester, 'why-The vehicle broke down');
      await tapKey(tester, 'cancel-next');
      expect(find.text('Cash to give back'), findsOneWidget);
      expect(find.text('GH₵\u00A0120.00'), findsOneWidget);
      expect(find.text('GH₵\u00A0240.00'), findsOneWidget);
      expect(find.textContaining('4 people with a ticket are'), findsOneWidget);
      await tapKey(tester, 'cancel-do');
      expect(phone.asked, 1);
      expect(server.last.path, '/transit/trips/t1/cancel');
      expect(server.last.body, {'reason': 'The vehicle broke down'});
      expect(find.textContaining('3 passengers were told'), findsOneWidget);
      expect(find.text('Yaw'), findsOneWidget);
      expect(find.text('0244000009'), findsOneWidget);
      expect(find.text('1 parcel still to travel'), findsOneWidget);
    });

    testWidgets('nothing is cancelled when it was not proved', (tester) async {
      final server = RideServer();
      await showRide(tester, server, _tripPage, proves: false);
      await tapKey(tester, 'trip-cancel');
      await typeIn(tester, 'why-own', 'Flood at Sogakope');
      await tapKey(tester, 'cancel-next');
      await tapKey(tester, 'cancel-do');
      await tapKey(tester, 'unlock-close');
      expect(server.said, isEmpty);
      expect(find.text('Cancel this trip?'), findsOneWidget);
    });

    testWidgets('the owner can drive, and somebody can be taken off', (
      tester,
    ) async {
      final server = RideServer()
        ..people = [
          {'id': 'e1', 'role': 'DRIVER', 'status': 'ACTIVE', 'user': {}},
          {'id': 'e2', 'role': 'CASHIER', 'status': 'ACTIVE', 'user': {}},
        ];
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'crew-add-driver');
      // A cashier does not drive.
      expect(byKey('crew-to-e2'), findsNothing);
      await _tapTwice(tester, 'crew-owner');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/drivers/assign');
      expect(server.last.body, {
        'tripId': 't1',
        'asOwner': true,
        'role': 'DRIVER',
      });

      server.trips = [
        rideTrip('t1', crew: [crewOf('a7', 'Kojo')]),
      ];
      await tapKey(tester, 'crew-add-conductor');
      await tapKey(tester, 'crew-to-e2');
      expect(server.last.body, {
        'tripId': 't1',
        'employeeId': 'e2',
        'role': 'CONDUCTOR',
      });
      await tapKey(tester, 'crew-a7');
      await tapKey(tester, 'crew-off-yes');
      expect(server.last.method, 'DELETE');
      expect(server.last.path, '/transit/drivers/a7');
    });

    Json duty(String status) => {
      'id': 'a1',
      'businessProfileId': 'b1',
      'status': status,
      'role': 'DRIVER',
      'assignmentDate': '2027-01-04T00:00:00.000Z',
      'trip': {
        'id': 't1',
        'routeName': 'Accra to Ho',
        'departureAt': '2027-01-04T10:00:00.000Z',
        'arrivalAt': null,
        'status': 'SCHEDULED',
      },
      'vehicle': {'licensePlate': 'GR 1-22'},
    };

    testWidgets('an owner who drives sees their own journey and says so', (
      tester,
    ) async {
      final server = RideServer()..journeys = [duty('ASSIGNED')];
      await showRide(tester, server, _trips);
      expect(find.text('You drive'), findsOneWidget);
      await _tapTwice(tester, 'journey-here-a1');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/drivers/my-schedule/a1/check-in');
    });

    testWidgets('then the next tap opens the crew page of that trip', (
      tester,
    ) async {
      final server = RideServer()..journeys = [duty('CHECKED_IN')];
      await showRide(tester, server, _trips);
      expect(find.text('Next: Start boarding'), findsOneWidget);
      await tapKey(tester, 'journey-next-a1');
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('crew-step-BOARDING')));
      await settle(tester);
      final sure = find.byKey(const Key('crew-step-yes'));
      if (sure.evaluate().isNotEmpty) {
        await tester.tap(sure);
        await settle(tester);
      }
      expect(server.last.path, '/transit/trips/t1/status');
      expect(server.last.body['status'], 'BOARDING');
    });

    testWidgets('a driver sees the same in Work', (tester) async {
      final server = RideServer(
        owner: false,
        rights: const ['transit.manifests.view', 'transit.manifests.manage'],
      )..journeys = [duty('ASSIGNED')];
      await showRide(
        tester,
        server,
        const Scaffold(
          body: SingleChildScrollView(
            child: MyJourneys(job: (businessId: 'b1', employeeId: 'e1')),
          ),
        ),
      );
      await tapKey(tester, 'journey-here-a1');
      expect(server.last.path, '/transit/drivers/my-schedule/a1/check-in');
    });
  });

  group('routes', () {
    testWidgets('a new one needs only the two places', (tester) async {
      final server = RideServer()..routes = [];
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trips-routes');
      expect(find.textContaining('No routes yet'), findsOneWidget);
      await tapKey(tester, 'route-add');
      await typeIn(tester, 'route-from', 'Accra');
      await typeIn(tester, 'route-to', 'Kumasi');
      await tapKey(tester, 'route-next');
      await typeIn(tester, 'route-hours', '5');
      await typeIn(tester, 'route-minutes', '30');
      await tapKey(tester, 'route-next');
      await tapKey(tester, 'time-07:00');
      await tapKey(tester, 'route-next');
      expect(find.text('Not now'), findsOneWidget);
      await tapKey(tester, 'route-next');
      await _tapTwice(tester, 'route-next');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/routes');
      expect(server.last.body, {
        'origin': 'Accra',
        'destination': 'Kumasi',
        'name': 'Accra to Kumasi',
        'typicalDurationMins': 330,
        'defaultDepartureTimes': ['07:00'],
      });
    });

    testWidgets('one thing is corrected, and a route is put away', (
      tester,
    ) async {
      final server = RideServer();
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trips-routes');
      await tapKey(tester, 'route-r1');
      await tapKey(tester, 'route-fare');
      await typeIn(tester, 'route-price', '130');
      server.refuse = (400, 'FARE_INVALID', 'That price is not allowed.');
      await tapKey(tester, 'route-next');
      expect(find.text('That price is not allowed.'), findsOneWidget);
      await tapKey(tester, 'route-next');
      expect(server.last.method, 'PATCH');
      expect(server.last.path, '/transit/routes/r1');
      expect(server.last.body, {'typicalFareGhs': '130.00'});
      await tapKey(tester, 'route-use');
      expect(server.last.body, {'isActive': false});
    });

    testWidgets('who only looks cannot change one', (tester) async {
      final server = RideServer(
        owner: false,
        rights: const ['transit.trips.view'],
      );
      await showRide(tester, server, _trips);
      await tapKey(tester, 'trips-routes');
      expect(byKey('route-add'), findsNothing);
      await tapKey(tester, 'route-r1');
      expect(byKey('route-use'), findsNothing);
      await tapKey(tester, 'route-fare');
      expect(find.text('What does a seat cost?'), findsNothing);
    });
  });

  group('seats not paid yet', () {
    const page = UnpaidSeatsScreen(businessId: 'b1');

    for (final balance in ['80.00', null, '0.00', '999.00']) {
      testWidgets(
        'a different or unknown balance ($balance) cannot record the full fare or release the seat',
        (tester) async {
          final server = RideServer()
            ..unpaid = [
              {...unpaidSeat('u1'), 'owedGhs': balance},
            ];
          await showRide(tester, server, page);
          expect(byKey('reconcile-u1'), findsOneWidget);
          expect(byKey('paid-u1'), findsNothing);
          expect(byKey('let-go-u1'), findsNothing);
          if (balance == '80.00') {
            expect(find.textContaining('80.00'), findsOneWidget);
          }
          expect(find.textContaining('120.00'), findsNothing);
          expect(server.said, isEmpty);
        },
      );
    }

    testWidgets('paid here asks how, then who is asking, and sends once', (
      tester,
    ) async {
      final server = RideServer()..unpaid = [unpaidSeat('u1')];
      final phone = await showRide(tester, server, page);
      expect(find.text('Seat 2A'), findsOneWidget);
      await tapKey(tester, 'paid-u1');
      expect(find.text('How did they pay GH₵\u00A0120.00?'), findsOneWidget);
      await tapKey(tester, 'way-MOMO');
      await _tapTwice(tester, 'paid-confirm');
      expect(phone.asked, 1);
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/reservations/u1/confirm');
      expect(server.last.body, {'paid': true, 'method': 'MOMO'});
    });

    for (final change in <String, List<Json>>{
      'cancelled': [],
      'repriced': [
        {...unpaidSeat('u1'), 'amountGhs': '140.00', 'owedGhs': '140.00'},
      ],
      'partial payment': [
        {...unpaidSeat('u1'), 'owedGhs': '80.00'},
      ],
      'new proof': [unpaidSeat('u1', toCheck: true)],
      'unknown proof state': [unpaidSeat('u1')..remove('paymentToCheck')],
      'already paid': [
        {...unpaidSeat('u1'), 'payment': 'PAID_DIRECT'},
      ],
      'different seat': [
        {
          ...unpaidSeat('u1'),
          'seats': [
            {'seatId': '3C'},
          ],
        },
      ],
      'expired': [
        {...unpaidSeat('u1'), 'overdue': true},
      ],
      'rights removed': [unpaidSeat('u1')],
    }.entries) {
      testWidgets('paid here checks again after unlock for ${change.key}', (
        tester,
      ) async {
        final rights = ['transit.counter.sell', 'transit.manifests.view'];
        final server = RideServer(owner: false, rights: rights)
          ..unpaid = [unpaidSeat('u1')];
        final phone = await showRide(tester, server, page);
        await tapKey(tester, 'paid-u1');
        await tapKey(tester, 'way-MOMO');
        final pending = Completer<bool>();
        phone.sheet = pending;
        await tapKey(tester, 'paid-confirm');
        expect(phone.asked, 1);
        server.unpaid = change.value;
        if (change.key == 'rights removed') {
          rights.remove('transit.counter.sell');
        }
        pending.complete(true);
        await settle(tester);
        expect(server.said, isEmpty);
        expect(byKey('paid-error'), findsOneWidget);
      });
    }

    testWidgets('paid here stays unrecorded on cancelled device approval', (
      tester,
    ) async {
      final server = RideServer()..unpaid = [unpaidSeat('u1')];
      final phone = await showRide(tester, server, page, proves: false);
      await tapKey(tester, 'paid-u1');
      await tapKey(tester, 'way-CASH');
      await tapKey(tester, 'paid-confirm');
      expect(phone.asked, 1);
      expect(server.said, isEmpty);
    });

    testWidgets('a new seller cannot confirm from the previous review', (
      tester,
    ) async {
      final account = _CounterMember();
      final server = RideServer()..unpaid = [unpaidSeat('u1')];
      await showPage(
        tester,
        server,
        page,
        more: [authProvider.overrideWith((_) => account)],
      );
      await tapKey(tester, 'paid-u1');
      await tapKey(tester, 'way-CASH');
      account.changeSeller();
      await settle(tester);
      expect(
        find.textContaining('Your account or workplace changed'),
        findsOneWidget,
      );
      expect(byKey('paid-confirm'), findsNothing);
      expect(server.said, isEmpty);
    });

    testWidgets(
      'a payment receipt for another departure never confirms this one',
      (tester) async {
        final server = _WrongPaidReceipt()..unpaid = [unpaidSeat('u1')];
        await showRide(tester, server, page);
        await tapKey(tester, 'paid-u1');
        await tapKey(tester, 'way-CASH');
        await tapKey(tester, 'paid-confirm');
        expect(server.said, hasLength(1));
        expect(byKey('paid-error'), findsOneWidget);
        expect(find.text('Payment recorded.'), findsNothing);
      },
    );

    for (final keep in [true, false]) {
      testWidgets(
        '${keep ? 'Keep' : 'Let go'} refuses a new payment proof during confirmation',
        (tester) async {
          final server = RideServer()..unpaid = [unpaidSeat('u1')];
          await showRide(tester, server, page);
          if (keep) {
            await tapKey(tester, 'paid-u1');
            await tapKey(tester, 'way-LATER');
          } else {
            await tapKey(tester, 'let-go-u1');
          }
          server.unpaid = [unpaidSeat('u1', toCheck: true)];
          await tapKey(tester, keep ? 'paid-confirm' : 'let-go-yes');
          expect(server.said, isEmpty);
          expect(byKey(keep ? 'paid-error' : 'check-u1'), findsOneWidget);
        },
      );
    }

    testWidgets('Let go stops after the operator changes with the sheet open', (
      tester,
    ) async {
      final account = _CounterMember();
      final server = RideServer()..unpaid = [unpaidSeat('u1')];
      await showPage(
        tester,
        server,
        page,
        more: [authProvider.overrideWith((_) => account)],
      );
      await tapKey(tester, 'let-go-u1');
      account.changeSeller();
      await settle(tester);
      await tapKey(tester, 'let-go-yes');
      expect(server.said, isEmpty);
      expect(byKey('let-go-u1'), findsNothing);
    });

    testWidgets(
      'boarded passengers can have a payment recorded but cannot lose their seat',
      (tester) async {
        final server = RideServer()
          ..unpaid = [
            {
              ...unpaidSeat('u1', state: 'KEPT'),
              'status': 'IN_PROGRESS',
              'heldUntil': null,
            },
          ];
        await showRide(tester, server, page);
        expect(byKey('let-go-u1'), findsNothing);
        await tapKey(tester, 'paid-u1');
        expect(byKey('way-LATER'), findsNothing);
        await tapKey(tester, 'way-CASH');
        await tapKey(tester, 'paid-confirm');
        expect(server.said, hasLength(1));
        expect(byKey('paid-confirm'), findsNothing);
      },
    );

    for (final keep in [true, false]) {
      testWidgets(
        '${keep ? 'Keep' : 'Let go'} needs a confirmed change from the server',
        (tester) async {
          final server = _UnchangedSeats()..unpaid = [unpaidSeat('u1')];
          await showRide(tester, server, page);
          if (keep) {
            await tapKey(tester, 'paid-u1');
            await tapKey(tester, 'way-LATER');
          } else {
            await tapKey(tester, 'let-go-u1');
          }
          await tapKey(tester, keep ? 'paid-confirm' : 'let-go-yes');
          expect(server.said, hasLength(1));
          expect(
            find.textContaining(
              keep
                  ? 'Check whether the seats were kept'
                  : 'Check whether the seats were released',
            ),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('kept until later, or let go after a question', (tester) async {
      final server = RideServer()..unpaid = [unpaidSeat('u1')];
      await showRide(tester, server, page);
      await tapKey(tester, 'paid-u1');
      await tapKey(tester, 'way-LATER');
      await tapKey(tester, 'paid-confirm');
      expect(server.last.body, {'paid': false});
      await tapKey(tester, 'let-go-u1');
      expect(server.said, hasLength(1));
      await tapKey(tester, 'let-go-yes');
      expect(server.last.path, '/transit/reservations/u1/release');
    });

    testWidgets('a refusal is said on the page', (tester) async {
      final server = RideServer()
        ..unpaid = [unpaidSeat('u1')]
        ..refuse = (409, 'EXPIRED', 'The seat was already sold again.');
      await showRide(tester, server, page);
      await tapKey(tester, 'paid-u1');
      await tapKey(tester, 'way-CASH');
      await tapKey(tester, 'paid-confirm');
      expect(find.text('The seat was already sold again.'), findsOneWidget);
    });

    testWidgets('no buttons on their own seats, on a payment to check, or '
        'without the right', (tester) async {
      final server = RideServer()
        ..unpaid = [
          unpaidSeat('mine', yours: true),
          unpaidSeat('proof', toCheck: true),
        ];
      await showRide(tester, server, page);
      expect(byKey('paid-mine'), findsNothing);
      expect(find.textContaining('somebody else confirms it'), findsOneWidget);
      expect(byKey('paid-proof'), findsNothing);
      expect(byKey('check-proof'), findsOneWidget);

      final looks = RideServer(
        owner: false,
        rights: const ['transit.manifests.view'],
      )..unpaid = [unpaidSeat('u1')];
      await tester.pumpWidget(const SizedBox());
      await showRide(tester, looks, page);
      expect(find.text('Esi'), findsOneWidget);
      expect(byKey('paid-u1'), findsNothing);
      expect(byKey('let-go-u1'), findsNothing);
    });
  });

  group('the counter', () {
    testWidgets('losing the right to sell closes the buyer details', (
      tester,
    ) async {
      final rights = ['transit.trips.view', 'transit.counter.sell'];
      final server = RideServer(owner: false, rights: rights);
      await showRide(tester, server, _tripPage);
      await _reviewCash(tester);
      final scope = ProviderScope.containerOf(
        tester.element(byKey('cash-yes')),
        listen: false,
      );
      rights.remove('transit.counter.sell');
      scope.invalidate(handsProvider('b1'));
      await settle(tester);
      await tapKey(tester, 'cash-yes');
      expect(server.said, isEmpty);
      expect(byKey('sell-name'), findsNothing);
      expect(byKey('sell-phone'), findsNothing);
      expect(byKey('sell-cash'), findsNothing);
    });

    testWidgets('another seller cannot confirm the previous account’s cash', (
      tester,
    ) async {
      final account = _CounterMember();
      final server = RideServer(
        owner: false,
        rights: const ['transit.trips.view', 'transit.counter.sell'],
      );
      await showPage(
        tester,
        server,
        _tripPage,
        more: [
          authProvider.overrideWith((_) => account),
          rideNowProvider.overrideWithValue(() => rideNow),
        ],
      );
      await _reviewCash(tester);
      account.changeSeller();
      await settle(tester);
      await tapKey(tester, 'cash-yes');
      expect(server.said, isEmpty);
      expect(find.text('Sold'), findsNothing);
      expect(byKey('sell-name'), findsNothing);
      expect(byKey('sell-phone'), findsNothing);
      expect(byKey('sell-cash'), findsNothing);
    });

    for (final change in ['new fare', 'blocked seat', 'moved seat']) {
      testWidgets('a $change requires review and keeps the buyer', (
        tester,
      ) async {
        final server = _CounterServer();
        await showRide(tester, server, _tripPage);
        await _reviewCash(tester);
        // Only the server knows about the change until the clerk confirms.
        final reads = server.reads;
        if (change == 'new fare') {
          server.fare = '130.00';
        } else if (change == 'blocked seat') {
          server.status = 'BLOCKED';
        } else {
          server.row = 1;
        }
        await tapKey(tester, 'cash-yes');
        expect(server.reads, greaterThan(reads));
        expect(server.said, isEmpty);
        expect(find.text('Sold'), findsNothing);
        expect(byKey('sell-error'), findsOneWidget);
        expect(find.text('Yaw'), findsOneWidget);
        expect(find.text('0244000009'), findsOneWidget);
      });
    }

    for (final change in ['vehicle', 'departure']) {
      testWidgets('a different $change cannot use the same cash approval', (
        tester,
      ) async {
        final server = RideServer();
        await showRide(tester, server, _tripPage);
        await _reviewCash(tester);
        server.trips = [
          if (change == 'vehicle')
            {...rideTrip('t1'), 'vehicle': rideVehicle('v2', 'Coaster')}
          else
            rideTrip('t1', at: '2027-01-04T11:00:00.000Z'),
        ];
        await tapKey(tester, 'cash-yes');
        expect(server.said, isEmpty);
        expect(find.text('Sold'), findsNothing);
        expect(find.textContaining('Reopen the trip'), findsOneWidget);
      });
    }

    testWidgets('the owner sells a seat for cash and shows the ticket', (
      tester,
    ) async {
      final server = RideServer()..sms = true;
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-sell');
      // A sold seat cannot be picked.
      await tester.tap(byKey('live-seat-1B'));
      await tester.pump();
      expect(byKey('sell-total'), findsNothing);
      await tapKey(tester, 'live-seat-1A');
      expect(find.text('1 seat: GH₵\u00A0120.00'), findsOneWidget);
      await tapKey(tester, 'sell-buyer');
      await typeIn(tester, 'sell-name', 'Yaw');
      await typeIn(tester, 'sell-phone', '0244000009');
      await tapKey(tester, 'sell-cash');
      expect(server.said, isEmpty);
      await tapKey(tester, 'cash-yes');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/counter/sales');
      expect(server.last.body, {
        'tripId': 't1',
        'seatIds': ['1A'],
        'buyerName': 'Yaw',
        'buyerPhone': '0244000009',
        'expectedTotalGhs': '120.00',
        'expectedDepartureAt': '2027-01-04T10:00:00.000Z',
        'expectedVehicleId': 'v1',
        'expectedSeats': [
          {'seatId': '1A', 'row': 0, 'col': 0, 'fareGhs': '120.00'},
        ],
      });
      expect(find.text('Sold'), findsOneWidget);
      expect(find.text('RIDE-B9'), findsOneWidget);
      await _tapTwice(tester, 'ticket-sms');
      expect(server.said, hasLength(2));
      expect(find.text('Sent by SMS'), findsOneWidget);
      await tapKey(tester, 'sell-next');
      expect(find.text('Which seats?'), findsOneWidget);
    });

    testWidgets('a refused sale says that nothing was sold', (tester) async {
      final server = RideServer()
        ..refuse = (409, 'SEATS_TAKEN', 'Seat 1A was just sold.');
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-sell');
      await tapKey(tester, 'live-seat-1A');
      await tapKey(tester, 'sell-buyer');
      await typeIn(tester, 'sell-name', 'Yaw');
      await tapKey(tester, 'sell-cash');
      await tapKey(tester, 'cash-yes');
      expect(
        find.text('Seat 1A was just sold. Nothing was sold.'),
        findsOneWidget,
      );
    });

    testWidgets('a sale without an answer has to be checked first', (
      tester,
    ) async {
      final server = RideServer()..refuse = (500, 'X', 'x');
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-sell');
      await tapKey(tester, 'live-seat-1A');
      await tapKey(tester, 'sell-buyer');
      await typeIn(tester, 'sell-name', 'Yaw');
      await tapKey(tester, 'sell-cash');
      await tapKey(tester, 'cash-yes');
      expect(byKey('sell-unsure'), findsOneWidget);
      server.passengers = [
        {
          'id': 'b9',
          'channel': 'COUNTER',
          'status': 'CONFIRMED',
          'buyerName': 'Yaw',
          'seats': [
            {'seatId': '1A'},
          ],
        },
      ];
      await tapKey(tester, 'sell-check');
      expect(find.text('Sold'), findsOneWidget);
    });

    testWidgets('the passengers: who is on board and who still pays', (
      tester,
    ) async {
      final server = RideServer()
        ..passengers = [
          {
            'id': 'b1',
            'status': 'IN_PROGRESS',
            'channel': 'APP',
            'paid': true,
            'passenger': {'displayName': 'Esi'},
            'seats': [
              {'seatId': '2A'},
              {'seatId': '2B'},
            ],
          },
          {
            'id': 'b9',
            'status': 'CONFIRMED',
            'channel': 'COUNTER',
            'paid': false,
            'buyerName': 'Yaw',
            'seats': [
              {'seatId': '1A'},
            ],
          },
        ];
      await showRide(tester, server, _tripPage);
      await tapKey(tester, 'trip-riders');
      expect(find.text('2 of 3 on board'), findsOneWidget);
      expect(
        find.text('Seat 1A · ticket from the counter · not paid yet'),
        findsOneWidget,
      );
      await tapKey(tester, 'rider-b9');
      expect(find.text('RIDE-B9'), findsOneWidget);
    });
  });

  testWidgets('everything fits a small phone with large text', (tester) async {
    Future<void> show(Widget page, RideServer server) async {
      await tester.pumpWidget(const SizedBox());
      await showRide(
        tester,
        server,
        page,
        text: 1.6,
        size: const Size(320, 640),
      );
    }

    RideServer full() => RideServer()
      ..unpaid = [unpaidSeat('u1')]
      ..trips = [
        rideTrip('t1', crew: [crewOf('a1', 'Kojo Antwi Boasiako')]),
      ];
    await show(_trips, full());
    await tapKey(tester, 'trip-t1');
    for (final key in ['trip-time', 'trip-price', 'trip-cancel']) {
      await tapKey(tester, key);
      expect(tester.takeException(), isNull, reason: key);
      Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
      await settle(tester);
    }
    await tapKey(tester, 'trip-sell');
    await tapKey(tester, 'live-seat-1A');
    await tapKey(tester, 'sell-buyer');
    expect(tester.takeException(), isNull);

    await show(_trips, full());
    await tapKey(tester, 'trip-plan');
    await tapKey(tester, 'from-route-r1');
    await tapKey(tester, 'often-7');
    await tapKey(tester, 'plan-next');
    expect(find.text('Make 14 trips?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await show(const UnpaidSeatsScreen(businessId: 'b1'), full());
    await tapKey(tester, 'paid-u1');
    expect(tester.takeException(), isNull);
  });
}

class _DownOnce extends RideServer {
  bool _down = true;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/transit/trips' && _down) {
      _down = false;
      return (500, {'success': false});
    }
    return super.read(path, query);
  }
}
