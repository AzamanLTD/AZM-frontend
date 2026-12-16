// lib/work/ride/ride_data.dart
// =============================================================================
// RIDE on a conductor's, dispatcher's or counter clerk's phone (Work mode).
//
// What exists on the real server: the manifests (passengers and boarding) and
// boarding by scan, used by the existing Trips screen. PROPOSED and demo only:
// the crew trip summary, the staff seat map, counter sales (cash or MoMo), the
// counter summary and closing, the vehicle list and reassigning a vehicle. The
// contract is written at the top of lib/demo/handlers/work_ride_handlers.dart.
// Against a real server those calls answer 404 and every screen says plainly
// that the operator's server does not do it yet; nothing is invented.
//
// Rules kept here: a seat is "sold" only after the server says so (one
// idempotency key per basket of seats, so a double tap never sells twice); an
// amount the server did not give is "—", never 0; cash is the operator's money
// and is reported, never settled by Azaman.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/shop_data.dart' show pesewasOf, ghsText;

String rideErrorText(Object e, {String fallback = 'That did not work.'}) {
  if (e is ApiException) {
    if (e.statusCode == 404 && (e.code == null || e.code == 'NOT_FOUND')) {
      return 'This operator’s server does not do that yet. Nothing was sold.';
    }
    final m = e.message.trim();
    return m.isEmpty ? fallback : m;
  }
  return 'Not reachable. Nothing was sold.';
}

int? _n(Object? x) => x is num ? x.toInt() : null;

class RideTrip {
  const RideTrip({
    required this.id,
    required this.route,
    required this.status,
    required this.fare,
    required this.vehicleName,
    required this.plate,
    required this.driver,
    required this.total,
    required this.soldOnline,
    required this.soldCounter,
    required this.free,
    required this.boarded,
    required this.counterClosed,
    this.departureAt,
  });

  final String id, route, status;
  final int? fare; // pesewas per seat
  final String? vehicleName, plate, driver;
  final int? total, soldOnline, soldCounter, free, boarded;
  final bool counterClosed;
  final DateTime? departureAt;

  int? get sold => (soldOnline == null || soldCounter == null)
      ? null
      : soldOnline! + soldCounter!;

  factory RideTrip.fromJson(Map<String, dynamic> j) {
    final v = j['vehicle'] is Map ? j['vehicle'] as Map : const {};
    final d = j['driver'] is Map ? j['driver'] as Map : const {};
    final s = j['seats'] is Map ? j['seats'] as Map : const {};
    return RideTrip(
      id: '${j['id']}',
      route: '${j['routeName'] ?? '—'}',
      status: '${j['status'] ?? ''}',
      fare: pesewasOf(j['fare']?.toString()),
      vehicleName: v['name']?.toString(),
      plate: v['plate']?.toString(),
      driver: d['name']?.toString(),
      total: _n(s['total']),
      soldOnline: _n(s['soldOnline']),
      soldCounter: _n(s['soldCounter']),
      free: _n(s['free']),
      boarded: _n(s['boarded']),
      counterClosed: j['counterClosed'] == true,
      departureAt: DateTime.tryParse('${j['departureAt']}')?.toLocal(),
    );
  }
}

class SeatCell {
  const SeatCell(this.id, this.status, this.soldVia);
  final String id;

  /// FREE, HELD or SOLD.
  final String status;
  final String? soldVia;
}

class SeatMap {
  const SeatMap(this.seats, this.fare);
  final List<SeatCell> seats;
  final int? fare;
}

class CounterSale {
  const CounterSale({
    required this.id,
    required this.status,
    required this.method,
    required this.seats,
    required this.amount,
  });
  final String id, status, method;
  final List<String> seats;
  final int? amount;

  bool get waiting => status == 'WAITING';
  bool get paid => status == 'PAID';

  factory CounterSale.fromJson(Map<String, dynamic> j) => CounterSale(
    id: '${j['id']}',
    status: '${j['status']}',
    method: '${j['method']}',
    seats: [for (final s in (j['seats'] as List? ?? const [])) '$s'],
    amount: pesewasOf(j['amount']?.toString()),
  );
}

class CounterSummary {
  const CounterSummary({
    required this.momo,
    required this.cash,
    required this.unknownTickets,
    required this.tickets,
    required this.trips,
    required this.closed,
    required this.recent,
  });
  final int? momo, cash, tickets, trips, unknownTickets;
  final bool closed;
  final List<({String seat, String dest, int? amount, String method})> recent;

  int? get total => (momo == null || cash == null) ? null : momo! + cash!;

  factory CounterSummary.fromJson(Map<String, dynamic> j) => CounterSummary(
    momo: pesewasOf(j['momo']?.toString()),
    cash: pesewasOf(j['cash']?.toString()),
    unknownTickets: _n(j['unknownTickets']),
    tickets: _n(j['tickets']),
    trips: _n(j['trips']),
    closed: j['closed'] == true,
    recent: [
      for (final r in (j['recent'] as List? ?? const []))
        if (r is Map)
          (
            seat: '${r['seat']}',
            dest: '${r['dest'] ?? ''}',
            amount: pesewasOf(r['amount']?.toString()),
            method: '${r['method']}',
          ),
    ],
  );
}

class RideVehicle {
  const RideVehicle(this.id, this.name, this.plate, this.seats, this.status);
  final String id, name, plate, status;
  final int seats;
}

class VehicleList {
  const VehicleList(this.vehicles, this.driver, this.driverOk, this.rested);
  final List<RideVehicle> vehicles;
  final String? driver;
  final bool driverOk;
  final int? rested;
}

String ghsOrDash(int? p) => ghsText(p);

class RideService {
  RideService(this._api);
  final ApiClient _api;

  Map<String, dynamic> _map(String body) {
    final d = jsonDecode(body);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  Future<RideTrip> trip() async {
    final b = _map((await _api.get('/business-os/transit/crew/trip')).body);
    return RideTrip.fromJson(Map<String, dynamic>.from(b['trip'] as Map));
  }

  Future<SeatMap> seatMap(String tripId) async {
    final b = _map(
      (await _api.get('/business-os/transit/trips/$tripId/seat-map')).body,
    );
    return SeatMap([
      for (final s in (b['seats'] as List? ?? const []))
        if (s is Map)
          SeatCell(
            '${s['seatId']}',
            '${s['status']}',
            s['soldVia']?.toString(),
          ),
    ], pesewasOf(b['fare']?.toString()));
  }

  Future<CounterSale> sell(
    String tripId, {
    required List<String> seats,
    required String name,
    required String phone,
    required String method,
    required String key,
  }) async {
    final res = await _api.post(
      '/business-os/transit/trips/$tripId/counter-sales',
      {
        'seats': seats,
        'passenger': {'name': name, 'phone': phone},
        'method': method,
        'idempotencyKey': key,
      },
    );
    return CounterSale.fromJson(
      Map<String, dynamic>.from(_map(res.body)['sale'] as Map),
    );
  }

  Future<CounterSale> sale(String id) async {
    final res = await _api.get('/business-os/transit/counter-sales/$id');
    return CounterSale.fromJson(
      Map<String, dynamic>.from(_map(res.body)['sale'] as Map),
    );
  }

  Future<void> cancel(String id) async {
    await _api.post('/business-os/transit/counter-sales/$id/cancel', {});
  }

  Future<CounterSummary> summary(String tripId) async {
    final res = await _api.get(
      '/business-os/transit/trips/$tripId/counter-summary',
    );
    return CounterSummary.fromJson(
      Map<String, dynamic>.from(_map(res.body)['summary'] as Map),
    );
  }

  Future<void> closeCounter(String tripId) async {
    await _api.post('/business-os/transit/trips/$tripId/counter/close', {});
  }

  Future<VehicleList> vehicles() async {
    final b = _map((await _api.get('/business-os/transit/vehicles')).body);
    final d = b['driver'] is Map ? b['driver'] as Map : const {};
    return VehicleList(
      [
        for (final v in (b['vehicles'] as List? ?? const []))
          if (v is Map)
            RideVehicle(
              '${v['id']}',
              '${v['name']}',
              '${v['plate']}',
              _n(v['seats']) ?? 0,
              '${v['status']}',
            ),
      ],
      d['name']?.toString(),
      d['licenceValid'] == true,
      _n(d['restedHours']),
    );
  }

  /// Returns how many seat holds the server moved.
  Future<int?> assign(String tripId, String vehicleId) async {
    final res = await _api.post('/business-os/transit/trips/$tripId/vehicle', {
      'vehicleId': vehicleId,
    });
    return _n(_map(res.body)['seatHoldsMoved']);
  }
}

final rideServiceProvider = Provider<RideService>(
  (ref) => RideService(ref.watch(apiClientProvider)),
);

final rideTripProvider = FutureProvider.autoDispose<RideTrip>(
  (ref) => ref.watch(rideServiceProvider).trip(),
);

final seatMapProvider = FutureProvider.autoDispose.family<SeatMap, String>(
  (ref, id) => ref.watch(rideServiceProvider).seatMap(id),
);

final counterSummaryProvider = FutureProvider.autoDispose
    .family<CounterSummary, String>(
      (ref, id) => ref.watch(rideServiceProvider).summary(id),
    );

final rideVehiclesProvider = FutureProvider.autoDispose<VehicleList>(
  (ref) => ref.watch(rideServiceProvider).vehicles(),
);
