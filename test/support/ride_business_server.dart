// A transport business on the server, as routes/businessOSRoutes.js and
// services/businessOS/cargoService.js answer. The clock stands still at eight
// in the morning of Monday 4 January 2027.

import 'package:azaman/business_ride/trip_data.dart' show rideNowProvider;
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'business_page_harness.dart';
import 'unlock_test_support.dart';

final rideNow = DateTime.utc(2027, 1, 4, 8);

Json rideVehicle(
  String id,
  String model, {
  int seats = 14,
  bool onRoad = true,
}) => {
  'id': id,
  'type': 'MINIBUS',
  'make': 'Toyota',
  'model': model,
  'licensePlate': 'GR $id-22',
  'capacity': seats,
  'isActive': onRoad,
};

Json rideTrip(
  String id, {
  String at = '2027-01-04T10:00:00.000Z',
  String status = 'SCHEDULED',
  int sold = 3,
  int reserved = 1,
  int toTell = 4,
  List<Json> crew = const [],
}) => {
  'id': id,
  'routeName': 'Accra to Ho',
  'origin': 'Accra',
  'destination': 'Ho',
  'departureAt': at,
  'arrivalAt': null,
  'status': status,
  'delayReason': null,
  'fareGhs': '120.00',
  'seatsTotal': 14,
  'seatsSold': sold,
  'seatsReserved': reserved,
  'seatsLeft': 14 - sold - reserved,
  'peopleToTell': toTell,
  'vehicle': rideVehicle('v1', 'HiAce'),
  'crew': crew,
};

Json crewOf(
  String id,
  String name, {
  String role = 'DRIVER',
  bool owner = false,
}) => {
  'assignmentId': id,
  'name': name,
  'role': role,
  'status': 'ASSIGNED',
  'checkedInAt': null,
  'owner': owner,
};

Json rideRoute(
  String id, {
  String to = 'Ho',
  Object? fare = 120,
  List<String> times = const ['06:00', '10:00'],
  Json? vehicle,
  bool active = true,
}) => {
  'id': id,
  'name': 'Accra to $to',
  'origin': 'Accra',
  'destination': to,
  'isActive': active,
  'typicalFareGhs': fare,
  'typicalDurationMins': 150,
  'defaultDepartureTimes': times,
  'vehicle': vehicle,
};

Json unpaidSeat(
  String id, {
  String trip = 't1',
  String who = 'Esi',
  String until = '2027-01-04T08:20:00.000Z',
  int? minutes = 20,
  String state = 'RESERVED',
  bool toCheck = false,
  bool yours = false,
}) => {
  'id': id,
  'bookingRef': 'RIDE-$id',
  'status': 'PENDING',
  'payment': 'UNPAID',
  'trip': {
    'id': trip,
    'origin': 'Accra',
    'destination': 'Ho',
    'departureAt': '2027-01-04T10:00:00.000Z',
  },
  'seats': [
    {'seatId': '2A'},
  ],
  'passenger': {'name': who},
  'customerNote': null,
  'amountGhs': '120.00',
  'owedGhs': '120.00',
  'heldUntil': until,
  'minutesLeft': minutes,
  'overdue': false,
  'state': state,
  'paymentToCheck': toCheck,
  'yours': yours,
};

Json rideParcel(
  String id, {
  String status = 'PENDING',
  List<String> next = const ['LOADED', 'RETURNED', 'LOST'],
  bool hasCode = true,
  bool needsTrip = false,
}) => {
  'id': id,
  'waybillNumber': 'W-7KQ2M$id',
  'businessProfileId': 'b1',
  'updatedAt': '2027-01-04T07:00:00.000Z',
  'transitTripId': 't1',
  'description': 'A bag of clothes',
  'senderName': 'Esi',
  'senderPhone': '0244000001',
  'receiverName': 'Kwame',
  'receiverPhone': '0244000002',
  'weightKg': 4,
  'priceGhs': '25.00',
  'fragile': false,
  'status': status,
  'nextSteps': next,
  'hasCode': hasCode,
  'codeBlocked': false,
  'needsTrip': needsTrip,
  'transitTrip': {
    'id': 't1',
    'origin': 'Accra',
    'destination': 'Ho',
    'departureAt': '2027-01-04T10:00:00.000Z',
  },
};

class RideServer extends BusinessServer {
  RideServer({super.rights, super.owner});

  @override
  String get kind => 'LOGISTICS';

  List<Json> trips = [rideTrip('t1')];

  /// The days asked for.
  final days = <String?>[];
  List<Json> routes = [rideRoute('r1', vehicle: rideVehicle('v1', 'HiAce'))];
  List<Json> unpaid = [];
  List<Json> journeys = [];
  List<Json> parcels = [];
  List<Json> parcelRequests = [];
  final requestTrips = <String?>[];
  List<Json> passengers = [];
  List<Json> people = [];
  bool sms = false;
  Json money = {
    'trip': <String, dynamic>{
      'id': 't1',
      'status': 'SCHEDULED',
      'departureAt': '2027-01-04T10:00:00.000Z',
    },
    'seats': <String, dynamic>{'sold': 3, 'counter': 1},
    'money': <String, dynamic>{
      'currency': 'GHS',
      'sold': '360.00',
      'held': '0.00',
      'released': '0.00',
      'counterCash': '120.00',
      'amountUnknown': 0,
    },
    'direct': <String, dynamic>{
      'currency': 'GHS',
      'paid': '240.00',
      'toCollect': '0.00',
    },
  };

  static Answer yes(Json body, [int status = 200]) =>
      (status, {'success': true, ...body});

  static const ticket = {
    'bookingId': 'b9',
    'bookingRef': 'RIDE-B9',
    'status': 'CONFIRMED',
    'code': '123456',
    'qr': null,
    'origin': 'Accra',
    'destination': 'Ho',
    'buyerName': 'Yaw',
    'totalGhs': '120.00',
    'departureAt': '2027-01-04T10:00:00.000Z',
    'seats': [
      {'seatId': '1A'},
    ],
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/transit/trips') {
      days.add(query['date']);
      return yes({
        'trips': [
          for (final t in trips)
            if ('${t['departureAt']}'.startsWith('${query['date']}')) t,
        ],
      });
    }
    if (path.endsWith('/report')) return yes({'report': money});
    // Today's trips as the crew's own page reads them.
    if (path == '/transit/manifests') {
      return yes({
        'manifests': [
          for (final t in trips) {'trip': t, 'passengers': passengers},
        ],
      });
    }
    if (path.startsWith('/transit/manifests/')) {
      return yes({
        'manifest': {'passengers': passengers},
      });
    }
    if (path == '/transit/routes') return yes({'templates': routes});
    if (path == '/transit/reservations') return yes({'reservations': unpaid});
    if (path == '/transit/fleet') {
      return yes({
        'fleet': [
          rideVehicle('v1', 'HiAce'),
          rideVehicle('v2', 'Coaster', seats: 30),
          rideVehicle('v3', 'Voxy', seats: 2),
          rideVehicle('v4', 'Sprinter', onRoad: false),
        ],
      });
    }
    if (path.startsWith('/transit/drivers/my-schedule')) {
      return yes({'schedule': journeys});
    }
    if (path == '/employees') return yes({'employees': people});
    if (path == '/transit/counter/setup') {
      return yes({
        'sms': {'available': sms},
      });
    }
    if (path.endsWith('/seats')) {
      return yes({
        'seats': [
          for (final (id, col, status) in [
            ('1A', 0, 'AVAILABLE'),
            ('1B', 1, 'OCCUPIED'),
            ('1C', 2, 'AVAILABLE'),
          ])
            {
              'seatId': id,
              'row': 0,
              'col': col,
              'status': status,
              'fareGhs': '120.00',
            },
        ],
      });
    }
    if (path.endsWith('/ticket')) return yes({'ticket': ticket});
    if (path == '/transit/parcel-requests') {
      requestTrips.add(query['tripId']);
      return yes({'requests': parcelRequests});
    }
    if (path == '/transit/cargo') {
      return yes({
        'parcels': [
          for (final p in parcels)
            if (query['waybill'] == null ||
                p['waybillNumber'] == query['waybill'])
              p,
        ],
      });
    }
    if (path.startsWith('/transit/cargo/')) {
      return yes({
        'parcel': parcels.firstWhere((p) => path.endsWith('/${p['id']}')),
        'history': [
          {
            'step': 'CREATED',
            'status': 'PENDING',
            'by': 'ama',
            'at': '2027-01-04T07:00:00.000Z',
          },
        ],
      });
    }
    throw StateError('Nobody answers $path');
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/marketplace/business/trips') {
      return yes({'trip': rideTrip('new')}, 201);
    }
    if (path.startsWith('/marketplace/business/trips/')) {
      final id = path.split('/').last;
      if (body['departureAt'] case final String at) {
        trips = [
          for (final t in trips) t['id'] == id ? {...t, 'departureAt': at} : t,
        ];
        return yes({
          'trip': <String, dynamic>{},
          'moved': {
            'passengersTold': 3,
            'passengersToldBySms': 0,
            'passengersNotReached': 1,
            'crewTold': 1,
          },
        });
      }
      return yes({'trip': <String, dynamic>{}, 'moved': null});
    }
    if (path == '/transit/irops/reassign') {
      trips = [rideTrip('t2')];
      // The replacement has its own trip report after reassignment.
      (money['trip'] as Json)['id'] = trips.single['id'];
      return yes({
        'newTripId': 't2',
        'passengersTold': 4,
        'seatChanges': [<String, dynamic>{}],
      });
    }
    if (path.endsWith('/cancel')) {
      return yes({
        'message': 'The trip is cancelled and 3 passengers were told.',
        'counterCash': {
          'tickets': 1,
          'amountGhs': '120.00',
          'list': [
            {'name': 'Yaw', 'phone': '0244000009', 'amountGhs': '120.00'},
          ],
        },
        'counterBuyersTold': {'bySms': 0, 'notReached': 1},
        'parcels': [
          {'id': '1'},
        ],
      });
    }
    if (path == '/transit/routes/generate-trips') {
      return yes({
        'count': 13,
        'left': [
          {'because': 'PASSED'},
        ],
      }, 201);
    }
    if (path.startsWith('/transit/routes')) {
      return yes({
        'template': {...rideRoute('r9'), ...body, 'id': 'r9'},
      }, 201);
    }
    if (path == '/transit/cargo') {
      return yes({
        'parcel': {
          ...rideParcel('9'),
          ...body,
          'senderPhone': body['senderPhone'],
        },
        'handoverCode': '482915',
      });
    }
    if (method == 'PATCH' && RegExp(r'^/transit/cargo/[^/]+$').hasMatch(path)) {
      final parcel = parcels.singleWhere((p) => p['id'] == path.split('/')[3]);
      parcel.addAll({
        'priceGhs': body['priceGhs'],
        'updatedAt': '2027-01-04T07:01:00.000Z',
      });
      return yes({'parcel': parcel});
    }
    if (path.startsWith('/transit/cargo/') &&
        (path.endsWith('/status') || path.endsWith('/handover'))) {
      final parcel = parcels.singleWhere((p) => p['id'] == path.split('/')[3]);
      final to = path.endsWith('/handover') ? 'DELIVERED' : body['status'];
      parcel.addAll({
        'status': to,
        'nextSteps': to == 'LOADED' ? ['PENDING', 'RETURNED', 'LOST'] : [],
        'updatedAt': '2027-01-04T07:00:01.000Z',
      });
      return yes({'parcel': parcel, 'changed': true});
    }
    if (path.endsWith('/status') && path.startsWith('/transit/trips/')) {
      return yes({'passengersTold': 3});
    }
    if (path.startsWith('/transit/cargo/') && path.endsWith('/code')) {
      final parcel = parcels.singleWhere((p) => p['id'] == path.split('/')[3]);
      parcel.addAll({
        'updatedAt': '2027-01-04T07:02:00.000Z',
        'hasCode': true,
        'codeBlocked': false,
      });
      return yes({'changed': true, 'parcel': parcel, 'handoverCode': '777111'});
    }
    if (path == '/transit/cargo/move') {
      final trip = trips.singleWhere((t) => t['id'] == body['tripId']);
      final moved = <Json>[];
      for (final parcel in parcels) {
        if (!(body['parcelIds'] as List).contains(parcel['id']) ||
            parcel['transitTripId'] == trip['id']) {
          continue;
        }
        parcel.addAll({
          'transitTripId': trip['id'],
          'transitTrip': trip,
          'status': 'PENDING',
          'updatedAt': '2027-01-04T07:03:00.000Z',
          'needsTrip': false,
        });
        moved.add(parcel);
      }
      return yes({'trip': trip, 'parcels': moved, 'moved': moved.length});
    }
    if (path.startsWith('/transit/reservations/') &&
        (path.endsWith('/confirm') || path.endsWith('/release'))) {
      final release = path.endsWith('/release');
      final paid = body['paid'] == true;
      final booking = unpaid.singleWhere(
        (entry) => entry['id'] == path.split('/')[3],
      );
      return yes({
        'booking': {
          'id': booking['id'],
          'bookingRef': booking['bookingRef'],
          'tripId': booking['trip']['id'],
          'status': release
              ? 'CANCELLED'
              : booking['status'] == 'PENDING'
              ? 'CONFIRMED'
              : booking['status'],
        },
        if (release)
          'released': true
        else ...{
          'confirmed': booking['status'] == 'PENDING',
          'payment': paid ? 'PAID_DIRECT' : 'UNPAID',
          'paymentRecorded': paid,
        },
      });
    }
    if (path == '/transit/counter/sales') return yes({'ticket': ticket}, 201);
    if (path.endsWith('/ticket/sms')) {
      return yes({
        'ticket': ticket,
        'sms': {'status': 'QUEUED'},
      });
    }
    return yes({});
  }
}

/// Shows [page] with the clock standing still and a phone that proves, or
/// does not prove, who is holding it.
Future<FakePhone> showRide(
  WidgetTester tester,
  RideServer server,
  Widget page, {
  bool proves = true,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  final phone = FakePhone(answer: proves);
  await showPage(
    tester,
    server,
    page,
    text: text,
    size: size,
    more: [
      rideNowProvider.overrideWithValue(() => rideNow),
      phoneLockProvider.overrideWithValue(phone),
      appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
    ],
  );
  return phone;
}
