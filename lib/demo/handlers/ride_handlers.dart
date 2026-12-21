// =============================================================================
// AZAMAN — DEMO: RIDE (COACH AND MINIBUS) DEPARTURES, SEATS, HOLDS, TICKETS
//
//   GET    /marketplace/transit/places | search | search/days
//   GET    /marketplace/transit/trips/:id/seats | quote
//   POST   /marketplace/transit/trips/:id/holds | book
//   DELETE /marketplace/transit/holds/:id
//   GET    /transit/bookings
//   DELETE /marketplace/transit/bookings/:id
//   GET    /marketplace/transit/bookings/:id/checkin-qr  (and /transit/...)
//   POST   /transit/bookings/:id/boarding/confirm | report
//
// Eight routes between Accra, Kumasi, Cape Coast, Ho and Tamale, every day for
// the next two weeks. Fares are cedis. A hold keeps seats for this passenger
// for eight minutes; booking uses the hold up, charges the wallet only when
// the booking call is answered, and the seat is then taken for everyone.
//
// The seat map is the ten-row, four-column layout the seat picker and the
// vehicle views draw; this file only decides which seats are free.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';

class DemoRideRoute {
  const DemoRideRoute(
    this.n,
    this.profile,
    this.from,
    this.to,
    this.name,
    this.baseGhs,
    this.mins,
    this.type,
    this.make,
    this.model,
    this.plate,
    this.driver,
    this.hour,
    this.soonHours,
  );
  final int n;
  final String profile;
  final String from;
  final String to;
  final String name;
  final int baseGhs;
  final int mins;
  final String type;
  final String make;
  final String model;
  final String plate;
  final String driver;
  final int hour;
  final int soonHours;

  /// Rows of four seats the vehicle really has. A Sprinter (5 rows, 20 seats)
  /// and a HiAce (3 rows, 12 seats) match the bodies the 3D seat view draws; a
  /// Urvan and a Yutong coach have no 3D body, so they show the top view only.
  int get rows => switch (model) {
    'Sprinter 450' => 5,
    'HiAce' => 3,
    'Urvan' => 6,
    _ => 10,
  };

  String get bizId => profile == 'transit-001'
      ? DemoMarketplaceSeed.transitBizId
      : DemoMarketplaceSeed.transit2BizId;
}

const List<DemoRideRoute> _routes = [
  DemoRideRoute(
    1,
    'transit-001',
    'Accra',
    'Kumasi',
    'Accra to Kumasi Express',
    120,
    270,
    'COACH',
    'Mercedes-Benz',
    'Sprinter 450',
    'GT 4521-24',
    'Kwabena Owusu',
    6,
    3,
  ),
  DemoRideRoute(
    2,
    'transit-001',
    'Accra',
    'Cape Coast',
    'Accra to Cape Coast Run',
    70,
    150,
    'MINIVAN',
    'Toyota',
    'HiAce',
    'GR 8892-25',
    'Yaw Mensah',
    8,
    5,
  ),
  DemoRideRoute(
    3,
    'transit-002',
    'Accra',
    'Ho',
    'Accra to Ho Scenic',
    85,
    180,
    'MINIBUS',
    'Nissan',
    'Urvan',
    'GR 3320-24',
    'Kofi Boateng',
    13,
    4,
  ),
  DemoRideRoute(
    4,
    'transit-002',
    'Kumasi',
    'Tamale',
    'Kumasi to Tamale Overnight',
    160,
    480,
    'COACH',
    'Yutong',
    'ZK6122',
    'AS 1109-23',
    'Fuseini Iddrisu',
    20,
    9,
  ),
  DemoRideRoute(
    5,
    'transit-001',
    'Kumasi',
    'Accra',
    'Kumasi to Accra Express',
    120,
    270,
    'COACH',
    'Mercedes-Benz',
    'Sprinter 450',
    'GT 4533-24',
    'Akwasi Frimpong',
    7,
    2,
  ),
  DemoRideRoute(
    6,
    'transit-001',
    'Cape Coast',
    'Accra',
    'Cape Coast to Accra Run',
    70,
    150,
    'MINIVAN',
    'Toyota',
    'HiAce',
    'GR 8901-25',
    'Kojo Appiah',
    15,
    6,
  ),
  DemoRideRoute(
    7,
    'transit-002',
    'Ho',
    'Accra',
    'Ho to Accra Scenic',
    85,
    180,
    'MINIBUS',
    'Nissan',
    'Urvan',
    'GR 3341-24',
    'Selorm Dzifa',
    9,
    7,
  ),
  DemoRideRoute(
    8,
    'transit-002',
    'Tamale',
    'Kumasi',
    'Tamale to Kumasi Overnight',
    160,
    480,
    'COACH',
    'Yutong',
    'ZK6122',
    'AS 1120-23',
    'Alhassan Yakubu',
    19,
    10,
  ),
];

/// One departure: a route on a day.
class DemoTrip {
  DemoTrip(this.route, this.id, this.departure);
  final DemoRideRoute route;
  final String id;
  final DateTime departure;

  DateTime get arrival => departure.add(Duration(minutes: route.mins));

  int get tripNumber => route.n;

  int fareFor(String tier) => switch (tier) {
    'VIP' => (route.baseGhs * 1.6).round(),
    'STANDARD' => (route.baseGhs * 1.2).round(),
    _ => route.baseGhs,
  };

  // Match the search service. Short vehicles may have no economy row.
  Set<String> get vehicleTiers => {
    for (var row = route.rows; row > 0; row--) tierOfRow(row),
  };
  int get startingFare =>
      vehicleTiers.map(fareFor).reduce((a, b) => a < b ? a : b);

  static String tierOfRow(int row) =>
      row <= 2 ? 'VIP' : (row <= 5 ? 'STANDARD' : 'ECONOMY');

  /// Seats nobody in this session booked but that are taken anyway.
  bool takenBeforeYou(int row, int col) =>
      (row * 7 + col * 3 + route.n * 5) % 6 == 0;
}

class DemoBooking {
  DemoBooking({
    required this.id,
    required this.ref,
    required this.trip,
    required this.seatIds,
    required this.fareGhs,
    required this.feeGhs,
    required this.paid,
  });
  final String id;
  final String ref;
  final DemoTrip trip;
  final List<String> seatIds;
  final int fareGhs;
  final int feeGhs;
  final bool paid;
  String status = 'CONFIRMED';
  String payment = 'HELD';
  DateTime? confirmedAt;

  Map<String, dynamic> toJson() {
    final now = DateTime.now();
    final journey = now.isAfter(trip.arrival)
        ? 'ARRIVED'
        : now.isAfter(trip.departure)
        ? 'DEPARTED'
        : trip.departure.difference(now) <= const Duration(minutes: 45)
        ? 'BOARDING'
        : 'SCHEDULED';
    final biz =
        DemoMarketplaceSeed.getBusinessByBizId(trip.route.bizId)['business']
            as Map<String, dynamic>;
    return {
      'id': id,
      'bookingRef': ref,
      'status': status,
      'pickupAddress': trip.route.from,
      'dropoffAddress': trip.route.to,
      'scheduledAt': trip.departure.toUtc().toIso8601String(),
      'amountUsdc': '0',
      'feeUsdc': '0',
      'currency': 'GHS',
      'amountGhs': '$fareGhs.00',
      'feeGhs': paid ? '$feeGhs.00' : null,
      'payment': paid ? payment : 'UNPAID',
      'businessProfile': {
        'businessName': biz['businessName'],
        'logoUrl': biz['logoUrl'],
      },
      'vehicle': {
        'type': trip.route.type,
        'make': trip.route.make,
        'model': trip.route.model,
        'licensePlate': trip.route.plate,
        'driverName': trip.route.driver,
      },
      'journey': {
        'status': journey,
        'departureAt': trip.departure.toUtc().toIso8601String(),
        'arrivalAt': trip.arrival.toUtc().toIso8601String(),
      },
      'metadata': {
        'seatIds': seatIds,
        if (confirmedAt != null)
          'boarding': {
            'method': 'ID_CHECK',
            'at': confirmedAt!.toUtc().toIso8601String(),
            'passengerConfirmedAt': confirmedAt!.toUtc().toIso8601String(),
          },
      },
    };
  }
}

class DemoHold {
  DemoHold(this.id, this.tripId, this.seatIds, this.expiresAt);
  final String id;
  final String tripId;
  final List<String> seatIds;
  final DateTime expiresAt;
  bool get live => DateTime.now().isBefore(expiresAt);
}

class DemoRides {
  DemoRides._();

  final List<DemoBooking> bookings = <DemoBooking>[];
  final Map<String, DemoHold> holds = <String, DemoHold>{};
  int _seq = 0;

  static DemoRides get current {
    final b = DemoState.instance.bucket('rides');
    return (b['rides'] ??= DemoRides._()) as DemoRides;
  }

  String nextHoldId() => 'hold-demo-${++_seq}';

  Set<String> bookedSeats(String tripId) => {
    for (final b in bookings)
      if (b.trip.id == tripId && b.status != 'CANCELLED') ...b.seatIds,
  };

  DemoHold? holdOf(String tripId) {
    final h = holds[tripId];
    if (h == null || !h.live) return null;
    return h;
  }

  DemoBooking? byId(String id) {
    for (final b in bookings) {
      if (b.id == id) return b;
    }
    return null;
  }
}

String _two(int n) => n.toString().padLeft(2, '0');
String _dayKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// Every trip the demo knows: the "leaving soon" ones (`trip-00N`) and the
/// next thirteen days at each route's usual hour (`trip-00N-dK`).
List<DemoTrip> demoTrips() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final out = <DemoTrip>[];
  for (final r in _routes) {
    out.add(
      DemoTrip(
        r,
        'trip-00${r.n}',
        now.add(Duration(hours: r.soonHours, minutes: 10 + r.n * 3)),
      ),
    );
    for (var k = 1; k <= 13; k++) {
      out.add(
        DemoTrip(
          r,
          'trip-00${r.n}-d$k',
          today.add(Duration(days: k, hours: r.hour)),
        ),
      );
    }
  }
  return out;
}

DemoTrip? _tripById(String id) {
  for (final t in demoTrips()) {
    if (t.id == id) return t;
  }
  return null;
}

Map<String, dynamic> _seatMap(DemoTrip trip) {
  final rides = DemoRides.current;
  final booked = rides.bookedSeats(trip.id);
  final hold = rides.holdOf(trip.id);
  final seats = <Map<String, dynamic>>[];
  for (var row = 1; row <= trip.route.rows; row++) {
    for (var col = 0; col < 4; col++) {
      final id = '$row${String.fromCharCode(65 + col)}';
      final tier = DemoTrip.tierOfRow(row);
      final mine = hold?.seatIds.contains(id) ?? false;
      final taken = booked.contains(id) || trip.takenBeforeYou(row, col + 1);
      seats.add({
        'seatId': id,
        'row': row,
        'col': col + 1,
        'type': col == 0 || col == 3 ? 'WINDOW' : 'AISLE',
        'status': taken ? 'OCCUPIED' : (mine ? 'HELD' : 'AVAILABLE'),
        'tier': tier,
        'fare': 0,
        'fareGhs': '${trip.fareFor(tier)}.00',
        if (mine) 'heldByYou': true,
        if (mine) 'holdExpiresAt': hold!.expiresAt.toUtc().toIso8601String(),
      });
    }
  }
  return {
    'success': true,
    'tripId': trip.id,
    'seats': seats,
    'availableCount': seats.where((s) => s['status'] != 'OCCUPIED').length,
    'totalSeats': seats.length,
    'tripStatus': 'SCHEDULED',
    'fareUsdc': 0,
    'currency': 'GHS',
    'fareGhs': '${trip.route.baseGhs}.00',
    'tierFares': {'VIP': 0, 'STANDARD': 0, 'ECONOMY': 0},
    'tierFaresGhs': {
      for (final t in ['VIP', 'STANDARD', 'ECONOMY'])
        t: '${trip.fareFor(t)}.00',
    },
  };
}

int _seatFare(DemoTrip trip, String seatId) {
  final row = int.tryParse(seatId.replaceAll(RegExp(r'[A-Z]'), '')) ?? 10;
  return trip.fareFor(DemoTrip.tierOfRow(row));
}

Map<String, dynamic> _departure(DemoTrip t) {
  final rides = DemoRides.current;
  final booked = rides.bookedSeats(t.id).length;
  var free = 0;
  for (var row = 1; row <= t.route.rows; row++) {
    for (var col = 1; col <= 4; col++) {
      if (!t.takenBeforeYou(row, col)) free++;
    }
  }
  free -= booked;
  final biz =
      DemoMarketplaceSeed.getBusinessByBizId(t.route.bizId)['business']
          as Map<String, dynamic>;
  return {
    'id': t.id,
    'businessProfileId': t.route.profile,
    'operator': {
      'name': biz['businessName'],
      'logoUrl': biz['logoUrl'],
      'accentColor': biz['brandAccentColor'] ?? biz['adAccentColor'],
    },
    'routeName': t.route.name,
    'origin': t.route.from,
    'destination': t.route.to,
    'departureAt': t.departure.toUtc().toIso8601String(),
    'arrivalAt': t.arrival.toUtc().toIso8601String(),
    'durationMins': t.route.mins,
    'status': 'SCHEDULED',
    'vehicle': {
      'type': t.route.type,
      'make': t.route.make,
      'model': t.route.model,
    },
    'seats': {
      'total': t.route.rows * 4,
      'left': free,
      'soldOut': free <= 0,
      'nearlyFull': free > 0 && free <= 6,
    },
    'fare': {
      'currency': 'GHS',
      'fromGhs': '${t.startingFare}.00',
      'tiers': [
        for (final tier in t.vehicleTiers)
          {'tier': tier, 'fareGhs': '${t.fareFor(tier)}.00'},
      ],
    },
    'bookable': free > 0,
    if (free <= 0) 'notBookableReason': 'SOLD_OUT',
  };
}

bool _matchTown(String? want, String have) =>
    want == null ||
    want.trim().isEmpty ||
    want.toLowerCase() == have.toLowerCase();

DemoReply? rideHandler(DemoCall call) {
  final path = call.path;
  final m = call.method;
  final rides = DemoRides.current;

  if (m == 'GET' && path == '/marketplace/transit/places') {
    final q = (call.query['q'] ?? '').toLowerCase();
    final counts = <String, int>{};
    for (final t in demoTrips()) {
      counts[t.route.from] = (counts[t.route.from] ?? 0) + 1;
      counts[t.route.to] = (counts[t.route.to] ?? 0) + 1;
    }
    return DemoReply.ok({
      'success': true,
      'places': [
        for (final e in counts.entries)
          if (q.isEmpty || e.key.toLowerCase().contains(q))
            {'name': e.key, 'departures': e.value},
      ],
    });
  }

  if (m == 'GET' && path == '/marketplace/transit/search') {
    final q = call.query;
    final day = q['date'];
    final trips = demoTrips().where((t) {
      return _matchTown(q['from'], t.route.from) &&
          _matchTown(q['to'], t.route.to) &&
          (q['businessProfileId'] == null ||
              q['businessProfileId']!.isEmpty ||
              q['businessProfileId'] == t.route.profile) &&
          (day == null || _dayKey(t.departure) == day) &&
          t.departure.isAfter(DateTime.now());
    }).toList()..sort((a, b) => a.departure.compareTo(b.departure));
    return DemoReply.ok({
      'success': true,
      'departures': [for (final t in trips) _departure(t)],
    });
  }

  if (m == 'GET' && path == '/marketplace/transit/search/days') {
    final q = call.query;
    final start = DateTime.tryParse(q['start'] ?? '') ?? DateTime.now();
    final n = int.tryParse(q['days'] ?? '14') ?? 14;
    final trips = demoTrips().where(
      (t) =>
          _matchTown(q['from'], t.route.from) &&
          _matchTown(q['to'], t.route.to) &&
          (q['businessProfileId'] == null ||
              q['businessProfileId']!.isEmpty ||
              q['businessProfileId'] == t.route.profile),
    );
    final days = <Map<String, dynamic>>[];
    for (var i = 0; i < n; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      final key = _dayKey(d);
      final on = trips.where((t) => _dayKey(t.departure) == key).toList();
      days.add({
        'date': key,
        'departures': on.length,
        'withSeats': on.length,
        if (on.isNotEmpty)
          'fromGhs':
              '${on.map((t) => t.startingFare).reduce((a, b) => a < b ? a : b)}.00',
      });
    }
    return DemoReply.ok({'success': true, 'days': days});
  }

  final detail = RegExp(
    r'^/marketplace/transit/trips/([^/]+)$',
  ).firstMatch(path);
  if (m == 'GET' && detail != null) {
    final trip = _tripById(detail.group(1)!);
    if (trip == null) return null;
    final departure = _departure(trip);
    return DemoReply.ok({
      'success': true,
      'trip': {
        ...departure,
        'availableSeats': (departure['seats'] as Map)['left'],
        'fareGhs': '${trip.route.baseGhs}.00',
      },
    });
  }

  final tripMatch = RegExp(
    r'^/marketplace/transit/trips/([^/]+)/(seats|quote|holds|book)$',
  ).firstMatch(path);
  if (tripMatch != null) {
    final trip = _tripById(tripMatch.group(1)!);
    if (trip == null) return null;
    final what = tripMatch.group(2);

    if (m == 'GET' && what == 'seats') return DemoReply.ok(_seatMap(trip));

    List<String> seatsFrom(Object? raw) => raw is List
        ? [for (final s in raw) '$s']
        : (raw is String && raw.isNotEmpty ? raw.split(',') : <String>[]);

    if (m == 'GET' && what == 'quote') {
      final seats = seatsFrom(call.query['seats']);
      final fare = seats.fold<int>(0, (a, s) => a + _seatFare(trip, s));
      final fee = (fare / 100).round();
      final w = DemoWallet.current;
      final have = w.balance * DemoWallet.rate;
      return DemoReply.ok({
        'success': true,
        'seatIds': seats,
        'fareUsdc': 0,
        'feeUsdc': 0,
        'feePct': 1,
        'totalUsdc': 0,
        'availableUsdc': 0,
        'canPay': have >= fare + fee,
        'currency': 'GHS',
        'fareGhs': '$fare.00',
        'feeGhs': '$fee.00',
        'totalGhs': '${fare + fee}.00',
        'availableGhs': have.toStringAsFixed(2),
        'cediPayEnabled': true,
      });
    }

    if (m == 'POST' && what == 'holds') {
      final seats = seatsFrom(call.body['seatIds']);
      if (seats.isEmpty) {
        return DemoReply.error(400, 'Pick a seat first.', code: 'NO_SEATS');
      }
      final gone = [
        for (final s in seats)
          if (rides.bookedSeats(trip.id).contains(s) ||
              trip.takenBeforeYou(
                int.tryParse(s.replaceAll(RegExp(r'[A-Z]'), '')) ?? 0,
                s.codeUnitAt(s.length - 1) - 64,
              ))
            s,
      ];
      if (gone.isNotEmpty) {
        return DemoReply.error(
          409,
          'Someone just took that seat. Pick another.',
          code: 'SEATS_TAKEN',
          extra: {'seats': gone},
        );
      }
      final hold = DemoHold(
        rides.nextHoldId(),
        trip.id,
        seats,
        DateTime.now().add(const Duration(minutes: 8)),
      );
      rides.holds[trip.id] = hold;
      return DemoReply.created({
        'success': true,
        'hold': {
          'id': hold.id,
          'tripId': trip.id,
          'seatIds': seats,
          'expiresAt': hold.expiresAt.toUtc().toIso8601String(),
          'minutes': 8,
        },
      });
    }

    if (m == 'POST' && what == 'book') {
      // A booking not paid from the wallet keeps the original stateless demo
      // answer (the booking-identity tests rely on it).
      if (call.body['payWith'] != 'WALLET') return null;
      final seats = seatsFrom(call.body['seatIds']);
      if (seats.isEmpty) {
        return DemoReply.error(400, 'Pick a seat first.', code: 'NO_SEATS');
      }
      final taken = rides.bookedSeats(trip.id);
      if (seats.any(taken.contains) ||
          seats.any(
            (s) => trip.takenBeforeYou(
              int.tryParse(s.replaceAll(RegExp(r'[A-Z]'), '')) ?? 0,
              s.codeUnitAt(s.length - 1) - 64,
            ),
          )) {
        return DemoReply.error(
          409,
          'Someone just took that seat. Pick another.',
          code: 'SEATS_TAKEN',
        );
      }
      final fare = seats.fold<int>(0, (a, s) => a + _seatFare(trip, s));
      final fee = (fare / 100).round();
      final wallet = call.body['payWith'] == 'WALLET';
      if (wallet) {
        final expected = '${call.body['expectedTotalGhs']}';
        if (expected != '${fare + fee}.00') {
          return DemoReply.error(
            409,
            'The fare changed. Check the new total.',
            code: 'PRICE_CHANGED',
          );
        }
        final w = DemoWallet.current;
        final cost = double.parse(
          ((fare + fee) / DemoWallet.rate).toStringAsFixed(2),
        );
        if (cost > w.balance) {
          return DemoReply.error(
            400,
            'Not enough in your wallet for these seats.',
            code: 'INSUFFICIENT_BALANCE',
          );
        }
        w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
        w.add({
          'id': w.nextId('ride'),
          'type': 'TRANSIT_PAYMENT',
          'amount': fare + fee,
          'currency': 'GHS',
          'status': 'COMPLETED',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'description': 'Ticket ${trip.route.from} to ${trip.route.to} (held)',
        });
      }
      final n = rides.bookings.length + 1;
      final b = DemoBooking(
        id: 'bk-demo-$n',
        ref: 'AZM-RIDE-${2000 + n}',
        trip: trip,
        seatIds: seats,
        fareGhs: fare,
        feeGhs: wallet ? fee : 0,
        paid: wallet,
      );
      rides.bookings.insert(0, b);
      rides.holds.remove(trip.id);
      DemoState.instance.poke();
      return DemoReply.created({
        'success': true,
        'booking': {
          'id': b.id,
          'bookingRef': b.ref,
          'status': wallet ? 'CONFIRMED' : 'PENDING',
        },
        'seatIds': seats,
        'totalFare': fare,
        if (wallet)
          'payment': {
            'currency': 'GHS',
            'totalGhs': '${fare + fee}.00',
            'feeGhs': '$fee.00',
          },
      });
    }
  }

  if (m == 'DELETE' && path.startsWith('/marketplace/transit/holds/')) {
    final id = path.split('/').last;
    rides.holds.removeWhere((_, h) => h.id == id);
    return const DemoReply.ok({'success': true});
  }

  if (m == 'GET' && path == '/transit/bookings') {
    return DemoReply.ok({
      'success': true,
      'bookings': [for (final b in rides.bookings) b.toJson()],
    });
  }

  final bk = RegExp(
    r'^/marketplace/transit/bookings/([^/]+)$',
  ).firstMatch(path);
  if (m == 'DELETE' && bk != null) {
    final b = rides.byId(bk.group(1)!);
    if (b == null) return null;
    if (b.status == 'CANCELLED') {
      return DemoReply.error(
        409,
        'This ticket is already cancelled.',
        code: 'ALREADY_CANCELLED',
      );
    }
    b.status = 'CANCELLED';
    if (b.paid) {
      final soon =
          b.trip.departure.difference(DateTime.now()) <
          const Duration(hours: 2);
      final back = soon ? (b.fareGhs * 0.5).round() : b.fareGhs;
      final w = DemoWallet.current;
      w.balance = double.parse(
        (w.balance + back / DemoWallet.rate).toStringAsFixed(2),
      );
      w.add({
        'id': w.nextId('ref'),
        'type': 'REFUND',
        'amount': back,
        'currency': 'GHS',
        'status': 'COMPLETED',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'description': 'Ticket cancelled: refund',
      });
      b.payment = 'REFUNDED';
    }
    DemoState.instance.poke();
    return const DemoReply.ok({'success': true});
  }

  final qr = RegExp(
    r'^(?:/marketplace)?/transit/bookings/([^/]+)/checkin-qr$',
  ).firstMatch(path);
  if (m == 'GET' && qr != null) {
    final b = rides.byId(qr.group(1)!);
    if (b == null) return null;
    final now = DateTime.now();
    return DemoReply.ok({
      'success': true,
      'qrPayload':
          'azaman:board:${b.ref}:${now.millisecondsSinceEpoch ~/ 30000}',
      'validFrom': now
          .subtract(const Duration(hours: 1))
          .toUtc()
          .toIso8601String(),
      'validUntil': b.trip.arrival.toUtc().toIso8601String(),
      'expiresAt': now
          .add(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
    });
  }

  final board = RegExp(
    r'^/transit/bookings/([^/]+)/boarding/(confirm|report)$',
  ).firstMatch(path);
  if (m == 'POST' && board != null) {
    final b = rides.byId(board.group(1)!);
    if (b == null) return null;
    if (board.group(2) == 'confirm') {
      b.confirmedAt = DateTime.now();
      b.payment = 'PAID_OUT';
      DemoState.instance.poke();
      return const DemoReply.ok({'success': true});
    }
    return const DemoReply.ok({'success': true, 'alreadyReported': false});
  }

  return null;
}
