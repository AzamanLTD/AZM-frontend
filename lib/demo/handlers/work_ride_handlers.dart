// =============================================================================
// AZAMAN — DEMO: RIDE (trip hub, vehicle assignment, seat sales, the counter)
//
// One demo trip (Accra to Kumasi, 07:30, GH₵ 180.00 a seat) keeps ONE set of
// seats for the session, so the three screens agree: a seat sold at the counter
// turns Sold on the map, moves the free count, and adds to the counter's day.
//
// Existing server routes: GET /business-os/transit/manifests (passengers and
// boarding, answered by work_handlers.dart) and POST /marketplace/transit/
// boarding. EVERYTHING BELOW IS PROPOSED, demo only: the backend has a counter
// sale service but no phone route, no staff seat map and no reassign endpoint
// (the mocks' README lists all three as missing).
//
//   GET  /business-os/transit/crew/trip                  the next trip, its
//                                                        vehicle, driver, seats
//   GET  /business-os/transit/trips/:id/seat-map         seats: FREE, SOLD
//                                                        (online / counter), HELD
//   POST /business-os/transit/trips/:id/counter-sales    {seats, passenger{name,
//                                                        phone}, method CASH|MOMO,
//                                                        idempotencyKey}
//   GET  /business-os/transit/counter-sales/:id          WAITING, PAID, CANCELLED
//   POST /business-os/transit/counter-sales/:id/cancel
//   GET  /business-os/transit/trips/:id/counter-summary  the day, MoMo vs cash,
//                                                        unknown amounts
//   POST /business-os/transit/trips/:id/counter/close
//   GET  /business-os/transit/vehicles                   status pills, driver
//   POST /business-os/transit/trips/:id/vehicle          {vehicleId}: moves the
//                                                        seat holds, then 200
//
// Cash is the operator's money: it is recorded and reported, never settled by
// Azaman. A ticket with no price is counted as unknown, never as 0.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

/// How long the demo passenger takes to approve a MoMo prompt.
Duration demoRideApproveAfter = const Duration(seconds: 7);

const _fare = 18000; // pesewas

class _Veh {
  _Veh(this.id, this.name, this.plate, this.seats, this.status);
  final String id, name, plate;
  final int seats;
  String status; // ASSIGNED, FREE, SERVICE_DUE, ON_TRIP
}

class _Sale {
  _Sale(this.id, this.seats, this.method, this.name, this.phone)
    : createdAt = DateTime.now();
  final String id;
  final List<String> seats;
  final String method;
  final String name, phone;
  final DateTime createdAt;
  String status = 'WAITING';
}

class _Ride {
  final seats = <String, String>{}; // seatId -> FREE | ONLINE | COUNTER | HELD
  DateTime? heldUntil;
  String vehicleId = 'v1';
  bool closed = false;
  int cashPesewas = 90000;
  int momoPesewas = 126000;
  int unknownTickets = 1;
  int tickets = 12;
  final recent = <Map<String, dynamic>>[
    {'seat': '3D', 'dest': 'Kumasi', 'amount': '180.00', 'method': 'CASH'},
    {'seat': '4B', 'dest': 'Kumasi', 'amount': '180.00', 'method': 'MOMO'},
    {'seat': '7A', 'dest': 'Takoradi', 'amount': null, 'method': 'CASH'},
  ];
  final sales = <_Sale>[];
  final keys = <String, _Sale>{};
  int seq = 0;
  final vehicles = [
    _Veh('v1', 'Toyota Coaster 33-seater', 'GR 4521-21', 33, 'ASSIGNED'),
    _Veh('v2', 'Toyota Hiace 15-seater', 'GR 1180-22', 15, 'FREE'),
    _Veh('v3', 'Yutong 55-seater', 'GW 7702-20', 55, 'SERVICE_DUE'),
    _Veh('v4', 'Toyota Coaster 33-seater', 'GT 3310-19', 33, 'ON_TRIP'),
  ];
}

List<String> _allSeats() => [
  for (var r = 1; r <= 8; r++)
    for (final c in 'ABCD'.split('')) '$r$c',
  '9A',
];

_Ride _model(DemoState s) {
  final b = s.bucket('ride-work');
  final e = b['model'];
  if (e is _Ride) return e;
  final m = _Ride();
  const free = {'2B', '2C', '3B', '4A', '4C', '5B', '5C'};
  const counter = {'3D', '4B', '4D', '5A'};
  for (final id in _allSeats()) {
    m.seats[id] = id == '2D'
        ? 'HELD'
        : free.contains(id)
        ? 'FREE'
        : counter.contains(id)
        ? 'COUNTER'
        : 'ONLINE';
  }
  m.heldUntil = DateTime.now().add(const Duration(minutes: 8));
  b['model'] = m;
  return m;
}

/// A hold lapses on its own: the seat is free again once it has expired.
void _expire(_Ride m) {
  final u = m.heldUntil;
  if (u != null && DateTime.now().isAfter(u)) {
    m.seats.updateAll((k, v) => v == 'HELD' ? 'FREE' : v);
    m.heldUntil = null;
  }
}

String _ghs(int p) => '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';

_Veh _veh(_Ride m) => m.vehicles.firstWhere((v) => v.id == m.vehicleId);

void _settle(_Ride m, _Sale s) {
  if (s.status != 'WAITING') return;
  if (DateTime.now().difference(s.createdAt) < demoRideApproveAfter) return;
  _book(m, s);
}

void _book(_Ride m, _Sale s) {
  s.status = 'PAID';
  for (final id in s.seats) {
    m.seats[id] = 'COUNTER';
    m.recent.insert(0, {
      'seat': id,
      'dest': 'Kumasi',
      'amount': _ghs(_fare),
      'method': s.method,
    });
  }
  m.tickets += s.seats.length;
  if (s.method == 'CASH') {
    m.cashPesewas += _fare * s.seats.length;
  } else {
    m.momoPesewas += _fare * s.seats.length;
  }
}

int _count(_Ride m, String v) => m.seats.values.where((x) => x == v).length;

Map<String, dynamic> _saleJson(_Sale s) => {
  'id': s.id,
  'status': s.status,
  'method': s.method,
  'seats': s.seats,
  'amount': _ghs(_fare * s.seats.length),
  'passenger': {'name': s.name, 'phone': s.phone},
};

/// End-of-shift items for the conductor, derived from the live counter.
List<String> workRideOpenItems(DemoState s) {
  final m = _model(s);
  final out = <String>['Accra to Kumasi 18:30: 3 passengers not boarded'];
  if (!m.closed) {
    out.add('Counter not closed: GH₵ ${_ghs(m.cashPesewas)} cash to hand in');
  }
  final waiting = m.sales.where((x) => x.status == 'WAITING').length;
  if (waiting > 0) {
    out.add(
      '$waiting Mobile Money sale${waiting == 1 ? '' : 's'} still waiting',
    );
  }
  return out;
}

DemoReply? workRideHandler(DemoCall call) {
  final path = call.path;
  if (!path.startsWith('/business-os/transit/')) return null;
  if (path.startsWith('/business-os/transit/manifests') ||
      RegExp(r'^/business-os/transit/trips/[^/]+/status$').hasMatch(path)) {
    return null;
  }
  final s = DemoState.instance;
  if (!s.workMode) return null;
  final m = _model(s);
  _expire(m);

  if (call.method == 'GET' && path == '/business-os/transit/crew/trip') {
    final v = _veh(m);
    return DemoReply.ok({
      'success': true,
      'trip': {
        'id': 'trip-a',
        'routeName': 'Accra to Kumasi',
        'departureAt': (DateTime.now().add(
          const Duration(minutes: 25),
        )).toUtc().toIso8601String(),
        'status': 'BOARDING',
        'fare': _ghs(_fare),
        'vehicle': {
          'id': v.id,
          'name': v.name,
          'plate': v.plate,
          'seats': v.seats,
        },
        'driver': {'name': 'Kofi A.', 'restedHours': 9},
        'seats': {
          'total': m.seats.length,
          'soldOnline': _count(m, 'ONLINE'),
          'soldCounter': _count(m, 'COUNTER'),
          'free': _count(m, 'FREE') + _count(m, 'HELD'),
          'boarded': 17,
        },
        'counterClosed': m.closed,
      },
    });
  }

  if (call.method == 'GET' &&
      path == '/business-os/transit/trips/trip-a/seat-map') {
    return DemoReply.ok({
      'success': true,
      'fare': _ghs(_fare),
      'seats': [
        for (final id in _allSeats())
          {
            'seatId': id,
            'status': switch (m.seats[id]) {
              'FREE' => 'FREE',
              'HELD' => 'HELD',
              _ => 'SOLD',
            },
            if (m.seats[id] == 'ONLINE') 'soldVia': 'ONLINE',
            if (m.seats[id] == 'COUNTER') 'soldVia': 'COUNTER',
          },
      ],
    });
  }

  if (call.method == 'POST' &&
      path == '/business-os/transit/trips/trip-a/counter-sales') {
    if (m.closed) {
      return DemoReply.error(
        409,
        'The counter is closed for this trip.',
        code: 'COUNTER_CLOSED',
      );
    }
    final key = '${call.body['idempotencyKey'] ?? ''}';
    final dup = m.keys[key];
    if (key.isNotEmpty && dup != null) {
      _settle(m, dup);
      return DemoReply.ok({'success': true, 'sale': _saleJson(dup)});
    }
    final seats = [
      for (final x in (call.body['seats'] as List? ?? const [])) '$x',
    ];
    if (seats.isEmpty || seats.length > 8) {
      return DemoReply.error(
        400,
        'Pick one to eight seats.',
        code: 'BAD_SEATS',
      );
    }
    final p = call.body['passenger'] is Map
        ? Map<String, dynamic>.from(call.body['passenger'] as Map)
        : <String, dynamic>{};
    final name = '${p['name'] ?? ''}'.trim();
    final phone = '${p['phone'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
    if (name.length < 2 && !RegExp(r'^0\d{9}$').hasMatch(phone)) {
      return DemoReply.error(
        400,
        'Add the passenger’s name or phone number.',
        code: 'PASSENGER_REQUIRED',
      );
    }
    final method = '${call.body['method']}'.toUpperCase();
    if (method != 'CASH' && method != 'MOMO') {
      return DemoReply.error(400, 'Choose Cash or MoMo.', code: 'BAD_METHOD');
    }
    if (method == 'MOMO' && !RegExp(r'^0\d{9}$').hasMatch(phone)) {
      return DemoReply.error(
        400,
        'Mobile Money needs the passenger’s ten-digit number.',
        code: 'BAD_PHONE',
      );
    }
    for (final id in seats) {
      if (m.seats[id] != 'FREE') {
        return DemoReply.error(
          409,
          'Seat $id was just taken. Pick another.',
          code: 'SEAT_TAKEN',
        );
      }
    }
    final sale = _Sale('cs-${++m.seq}', seats, method, name, phone);
    m.sales.add(sale);
    if (key.isNotEmpty) m.keys[key] = sale;
    if (method == 'CASH') {
      _book(m, sale);
    } else {
      for (final id in seats) {
        m.seats[id] = 'HELD';
      }
      m.heldUntil = DateTime.now().add(const Duration(minutes: 5));
    }
    s.poke();
    return DemoReply.created({'success': true, 'sale': _saleJson(sale)});
  }

  final one = RegExp(
    r'^/business-os/transit/counter-sales/([^/]+)(?:/(cancel))?$',
  ).firstMatch(path);
  if (one != null) {
    final sale = m.sales.where((x) => x.id == one.group(1)).firstOrNull;
    if (sale == null) {
      return DemoReply.error(
        404,
        'We could not find that sale.',
        code: 'NOT_FOUND',
      );
    }
    _settle(m, sale);
    if (call.method == 'GET' && one.group(2) == null) {
      return DemoReply.ok({'success': true, 'sale': _saleJson(sale)});
    }
    if (call.method == 'POST' && one.group(2) == 'cancel') {
      if (sale.status == 'PAID') {
        return DemoReply.error(
          409,
          'The passenger already paid.',
          code: 'ALREADY_PAID',
        );
      }
      sale.status = 'CANCELLED';
      for (final id in sale.seats) {
        if (m.seats[id] == 'HELD') m.seats[id] = 'FREE';
      }
      return DemoReply.ok({'success': true, 'sale': _saleJson(sale)});
    }
  }

  if (call.method == 'GET' &&
      path == '/business-os/transit/trips/trip-a/counter-summary') {
    for (final x in m.sales) {
      _settle(m, x);
    }
    return DemoReply.ok({
      'success': true,
      'summary': {
        'momo': _ghs(m.momoPesewas),
        'cash': _ghs(m.cashPesewas),
        'unknownTickets': m.unknownTickets,
        'tickets': m.tickets,
        'trips': 3,
        'closed': m.closed,
        'recent': m.recent.take(5).toList(),
      },
    });
  }

  if (call.method == 'POST' &&
      path == '/business-os/transit/trips/trip-a/counter/close') {
    if (m.sales.any((x) => x.status == 'WAITING')) {
      return DemoReply.error(
        409,
        'A Mobile Money sale is still waiting. Wait or cancel it first.',
        code: 'SALE_WAITING',
      );
    }
    m.closed = true;
    s.poke();
    return DemoReply.ok({'success': true});
  }

  if (call.method == 'GET' && path == '/business-os/transit/vehicles') {
    return DemoReply.ok({
      'success': true,
      'vehicles': [
        for (final v in m.vehicles)
          {
            'id': v.id,
            'name': v.name,
            'plate': v.plate,
            'seats': v.seats,
            'status': v.id == m.vehicleId
                ? 'ASSIGNED'
                : (v.status == 'ASSIGNED' ? 'FREE' : v.status),
          },
      ],
      'driver': {'name': 'Kofi A.', 'licenceValid': true, 'restedHours': 9},
    });
  }

  if (call.method == 'POST' &&
      path == '/business-os/transit/trips/trip-a/vehicle') {
    final v = m.vehicles
        .where((x) => x.id == '${call.body['vehicleId']}')
        .firstOrNull;
    if (v == null) {
      return DemoReply.error(
        404,
        'That vehicle is not on the list.',
        code: 'NOT_FOUND',
      );
    }
    if (v.status == 'ON_TRIP') {
      return DemoReply.error(
        409,
        '${v.name} is on another trip.',
        code: 'VEHICLE_BUSY',
      );
    }
    final sold = _count(m, 'ONLINE') + _count(m, 'COUNTER');
    if (v.seats < sold) {
      return DemoReply.error(
        409,
        'Only ${v.seats} seats; $sold are sold. Pick a bigger vehicle.',
        code: 'TOO_SMALL',
      );
    }
    m.vehicleId = v.id;
    s.poke();
    return DemoReply.ok({
      'success': true,
      'seatHoldsMoved': sold,
      'vehicle': {'id': v.id, 'name': v.name},
    });
  }
  return null;
}
