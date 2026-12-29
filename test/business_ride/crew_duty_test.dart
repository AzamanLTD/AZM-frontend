import 'package:azaman/business_ride/trip_data.dart'
    show DutyStep, Trip, TripApi;
import 'package:azaman/business_ride/trip_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/ride_business_server.dart';

final _page = TripScreen(businessId: 'b1', tripId: 't1', day: rideNow);

Json _trip(
  String duty, {
  String status = 'SCHEDULED',
  String at = '2027-01-04T10:00:00.000Z',
}) => rideTrip(
  't1',
  status: status,
  at: at,
  crew: [
    if (duty != 'COMPLETED')
      {
        ...crewOf('a1', 'Kojo', role: 'CONDUCTOR'),
        'status': duty,
        if (duty == 'CHECKED_IN' || duty == 'ON_DUTY')
          'checkedInAt': '2027-01-04T07:55:00.000Z',
      },
  ],
);

class _DutyServer extends RideServer {
  _DutyServer({super.owner, super.rights}) {
    trips = [_trip('ASSIGNED')];
  }

  Json? wrong;

  @override
  Answer act(String method, String path, Json body) {
    if (path != '/transit/drivers/a1/status') {
      return super.act(method, path, body);
    }
    final next = body['status'] as String;
    if (wrong == null) {
      trips = [_trip(next, status: trips.single['status'] as String)];
    }
    return RideServer.yes({
      'assignment': {
        'businessProfileId': 'b1',
        'tripId': 't1',
        'id': 'a1',
        'status': next,
        ...?wrong,
      },
    });
  }
}

void main() {
  testWidgets('a roster manager confirms each duty change once', (
    tester,
  ) async {
    final server = _DutyServer(
      owner: false,
      rights: const ['transit.trips.view', 'transit.drivers.manage'],
    );
    await showRide(tester, server, _page);
    await tapKey(tester, 'crew-duty-a1');
    expect(find.text('Check in Kojo?'), findsOneWidget);
    expect(server.said, isEmpty);
    await tapKey(tester, 'crew-duty-no');
    expect(server.said, isEmpty);

    await tapKey(tester, 'crew-duty-a1');
    await tester.tap(byKey('crew-duty-yes'));
    await tester.tap(byKey('crew-duty-yes'), warnIfMissed: false);
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.method, 'PATCH');
    expect(server.last.path, '/transit/drivers/a1/status');
    expect(server.last.body, {'expectedTripId': 't1', 'status': 'CHECKED_IN'});
    expect(find.text('Conductor · checked in'), findsOneWidget);

    await tapKey(tester, 'crew-duty-a1');
    await tapKey(tester, 'crew-duty-yes');
    expect(server.last.body, {'expectedTripId': 't1', 'status': 'ON_DUTY'});
    expect(find.text('Conductor · on duty'), findsOneWidget);
    expect(byKey('crew-duty-a1'), findsNothing);
  });

  testWidgets('duty can finish after arrival without removing the person', (
    tester,
  ) async {
    final server = _DutyServer()..trips = [_trip('ON_DUTY', status: 'ARRIVED')];
    await showRide(tester, server, _page);
    expect(find.text('Take off'), findsNothing);
    await tapKey(tester, 'crew-duty-a1');
    await tapKey(tester, 'crew-duty-yes');
    expect(server.last.method, 'PATCH');
    expect(server.last.body, {'expectedTripId': 't1', 'status': 'COMPLETED'});
    expect(byKey('crew-duty-a1'), findsNothing);
    expect(find.text('No active crew'), findsOneWidget);
    expect(find.text('Kojo is now off duty.'), findsOneWidget);
  });

  testWidgets('trip management alone cannot change a duty', (tester) async {
    final server = _DutyServer(
      owner: false,
      rights: const ['transit.trips.view', 'transit.trips.manage'],
    );
    await showRide(tester, server, _page);
    expect(byKey('crew-a1'), findsOneWidget);
    expect(byKey('crew-duty-a1'), findsNothing);
    expect(find.text('Take off'), findsNothing);
  });

  testWidgets(
    'a concurrent check-in refreshes the roster without another write',
    (tester) async {
      final server = _DutyServer();
      await showRide(tester, server, _page);
      await tapKey(tester, 'crew-duty-a1');
      server.trips = [_trip('CHECKED_IN')];
      await tapKey(tester, 'crew-duty-yes');
      expect(server.said, isEmpty);
      expect(find.text('Start duty for Kojo'), findsOneWidget);
      expect(
        find.text('The trip or crew changed. Check the latest details.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a declined write keeps the current step', (tester) async {
    final server = _DutyServer()
      ..refuse = (403, 'NO_RIGHT', 'Only roster managers can do this.');
    await showRide(tester, server, _page);
    await tapKey(tester, 'crew-duty-a1');
    await tapKey(tester, 'crew-duty-yes');
    expect(find.text('Check in Kojo'), findsOneWidget);
    expect(find.text('Kojo is now checked in.'), findsNothing);
    expect(server.said, hasLength(1));
  });

  testWidgets('a successful envelope alone never proves a duty change', (
    tester,
  ) async {
    final server = _DutyServer();
    await showRide(tester, server, _page);
    for (final field in ['id', 'tripId', 'businessProfileId', 'status']) {
      server.wrong = {field: 'other'};
      await expectLater(
        TripApi(server.client, 'b1').changeDuty('t1', 'a1', DutyStep.checkIn),
        throwsFormatException,
      );
    }
  });

  testWidgets('an assistant leaves both driver and conductor slots open', (
    tester,
  ) async {
    final server = _DutyServer()
      ..trips = [
        rideTrip('t1', crew: [crewOf('a1', 'Kojo', role: 'ASSISTANT')]),
      ];
    await showRide(tester, server, _page);
    expect(find.text('Assistant'), findsOneWidget);
    expect(byKey('crew-add-driver'), findsOneWidget);
    expect(find.text('Add a conductor'), findsOneWidget);
  });

  test('only known, timely assignments advance and arrival releases crew', () {
    DutyStep? next(Json row) {
      final trip = Trip.fromJson(row);
      return trip.crew.single.nextDuty(trip, rideNow);
    }

    expect(next(_trip('ASSIGNED')), DutyStep.checkIn);
    expect(next(_trip('ASSIGNED', at: '2027-01-04T20:01:00Z')), isNull);
    expect(next(_trip('ASSIGNED', at: '2027-01-04T01:59:00Z')), isNull);
    expect(next(_trip('ASSIGNED', status: 'CANCELLED')), isNull);
    expect(next(_trip('ASSIGNED', status: 'ARRIVED')), isNull);
    expect(next(_trip('ASSIGNED', status: 'UNKNOWN')), isNull);
    expect(next(_trip('UNKNOWN')), isNull);
    expect(next(_trip('CHECKED_IN', status: 'BOARDING')), DutyStep.start);
    expect(next(_trip('ON_DUTY', status: 'DEPARTED')), isNull);
    expect(next(_trip('ON_DUTY', status: 'COMPLETED')), DutyStep.finish);
    expect(next(_trip('ON_DUTY', status: 'CANCELLED')), isNull);
  });
}
