// lib/business_ride/vehicle_data.dart
// =============================================================================
// THE VEHICLES OF A TRANSPORT BUSINESS, for its owner and fleet managers.
//
//   GET    /business-os/transit/fleet                       the vehicles
//   GET    /business-os/transit/vehicles/:id                one, for its page
//   POST   /business-os/transit/fleet                       add
//   PATCH  /business-os/transit/vehicles/:id                correct
//   PATCH  /business-os/transit/vehicles/:id/status         on or off the road
//   POST   /business-os/transit/vehicles/:id/papers         a paper
//   PATCH | DELETE  …/papers/:paperId                       renew, take away
//   POST   /business-os/transit/trips/:id/cancel            cancel a trip
//   POST   /business/upload/image?folder=vehicles           a picture
//
// A save carries the mark of what was read (`updatedAt`): over somebody else's
// newer save it is refused, and the page starts again from theirs.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:azaman/business_ride/seat_plan.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/workplace_headers.dart';

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

String? _text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

int? _int(Object? v) => (v as num?)?.toInt();

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) make) => [
  for (final row in v as List? ?? const [])
    if (row is Map) make(row.cast<String, dynamic>()),
];

/// The kinds a person can choose, with the word the server keeps.
const vehicleKinds = <(String, String)>[
  ('COACH', 'Coach'),
  ('MINIBUS', 'Minibus'),
  ('MPV', 'People carrier'),
  ('CAR', 'Car'),
];

/// Something that needs somebody, in the server's words.
@immutable
class Attention {
  const Attention({required this.kind, required this.text, this.paperId});

  final String kind;
  final String text;
  final String? paperId;

  factory Attention.fromJson(Map<String, dynamic> j) => Attention(
    kind: _text(j['kind']) ?? '',
    text: _text(j['text']) ?? '',
    paperId: _text(j['paperId']),
  );
}

@immutable
class Vehicle {
  const Vehicle({
    required this.id,
    required this.type,
    this.make,
    this.model,
    this.year,
    this.color,
    this.plate,
    this.seats,
    this.onRoad,
    this.driverName,
    this.driverPhone,
    this.pictures = const [],
    this.readAt,
    this.attention = const [],
  });

  final String id;
  final String type;
  final String? make;
  final String? model;
  final int? year;
  final String? color;
  final String? plate;
  final int? seats;
  final bool? onRoad;
  final String? driverName;
  final String? driverPhone;
  final List<String> pictures;

  /// The mark a save sends back.
  final String? readAt;
  final List<Attention> attention;

  /// "Toyota Voxy", else the kind of vehicle.
  String get name {
    final said = [?make, ?model].join(' ');
    return said.isEmpty ? kindLabel : said;
  }

  String get kindLabel {
    for (final (key, label) in vehicleKinds) {
      if (key == type) return label;
    }
    return switch (type) {
      'BUS' => 'Coach',
      'VAN' => 'Minibus',
      'SEDAN' || 'SALOON' => 'Car',
      _ => 'Vehicle',
    };
  }

  bool get isOffRoad => onRoad == false;

  String get plateAndSeats => [
    plate ?? 'No plate yet',
    seats == null
        ? 'Seats —'
        : seats == 1
        ? '1 seat'
        : '$seats seats',
  ].join(' · ');

  factory Vehicle.fromJson(Map<String, dynamic> j) => Vehicle(
    id: _text(j['id']) ?? '',
    type: (_text(j['type']) ?? '').toUpperCase(),
    make: _text(j['make']),
    model: _text(j['model']),
    year: _int(j['year']),
    color: _text(j['color']),
    plate: _text(j['licensePlate']),
    seats: _int(j['capacity']),
    onRoad: j['isActive'] is bool ? j['isActive'] as bool : null,
    driverName: _text(j['driverName']),
    driverPhone: _text(j['driverPhone']),
    pictures: [
      for (final url in j['imageUrls'] as List? ?? const []) ?_text(url),
    ],
    readAt: _text(j['updatedAt']),
    attention: _list(j['attention'], Attention.fromJson),
  );
}

/// A trip that has not left, for the pages that move or cancel it.
@immutable
class ComingTrip {
  const ComingTrip({
    required this.id,
    required this.from,
    required this.to,
    required this.leaves,
    required this.passengers,
  });

  final String id;
  final String from;
  final String to;
  final DateTime? leaves;

  /// Seats sold and reserved.
  final int passengers;

  factory ComingTrip.fromJson(Map<String, dynamic> j) => ComingTrip(
    id: _text(j['id']) ?? '',
    from: _text(j['origin']) ?? '—',
    to: _text(j['destination']) ?? '—',
    leaves: DateTime.tryParse('${j['departureAt']}')?.toUtc(),
    passengers: (_int(j['seatsSold']) ?? 0) + (_int(j['seatsReserved']) ?? 0),
  );
}

enum PaperState { good, soon, ended }

@immutable
class Paper {
  const Paper({
    required this.id,
    required this.kind,
    required this.name,
    required this.ends,
    required this.state,
  });

  final String id;
  final String kind;
  final String name;
  final DateTime? ends;
  final PaperState state;

  factory Paper.fromJson(Map<String, dynamic> j) => Paper(
    id: _text(j['id']) ?? '',
    kind: _text(j['kind']) ?? '',
    name: _text(j['name']) ?? 'Paper',
    ends: DateTime.tryParse('${j['endsOn']}'),
    state: switch (j['state']) {
      'ENDED' => PaperState.ended,
      'SOON' => PaperState.soon,
      _ => PaperState.good,
    },
  );
}

const paperKinds = <(String, String)>[
  ('INSURANCE', 'Insurance'),
  ('ROADWORTHY', 'Roadworthy'),
  ('PERMIT', 'Permit'),
  ('DRIVER_LICENCE', 'Driver’s licence'),
  ('OTHER', 'Another paper'),
];

/// Everything one vehicle's page shows, in one answer.
@immutable
class VehiclePage {
  const VehiclePage({
    required this.vehicle,
    required this.seatMapDecides,
    this.plan,
    required this.trips,
    required this.papers,
    required this.openRepairs,
  });

  final Vehicle vehicle;

  /// The drawn seats say how many there are; the number is not typed then.
  final bool seatMapDecides;
  final SeatPlan? plan;
  final List<ComingTrip> trips;
  final List<Paper> papers;
  final int openRepairs;

  factory VehiclePage.fromJson(Map<String, dynamic> j) {
    final seats = _map(j['seats']);
    return VehiclePage(
      vehicle: Vehicle.fromJson({
        ..._map(j['vehicle']),
        if (seats['total'] != null) 'capacity': seats['total'],
        'attention': j['attention'],
      }),
      seatMapDecides: seats['decidedByMap'] == true || seats['map'] != null,
      plan: seats['decidedByMap'] == false && seats['map'] == null
          ? SeatPlan.start(_int(seats['total']))
          : SeatPlan.parse(seats['map']),
      trips: _list(j['comingTrips'], ComingTrip.fromJson),
      papers: _list(j['papers'], Paper.fromJson),
      openRepairs: (j['repairs'] as List? ?? const []).length,
    );
  }
}

/// What taking a vehicle off the road leaves behind.
typedef LeftBehind = ({List<ComingTrip> withPassengers, int empty});

class VehicleApi {
  VehicleApi(this._client, this.businessId, {BusinessService? upload})
    : _headers = workplaceHeaders(businessId),
      _upload = upload;

  final ApiClient _client;
  final String businessId;
  final Map<String, String>? _headers;
  final BusinessService? _upload;

  static const _root = '/business-os/transit';
  String _one(String id, [String more = '']) =>
      '$_root/vehicles/${Uri.encodeComponent(id)}$more';

  Map<String, dynamic> _body(dynamic res) {
    final body = _map(jsonDecode(res.body));
    if (body['success'] != true) {
      throw const FormatException('The server did not confirm this.');
    }
    return body;
  }

  Future<List<Vehicle>> vehicles() async {
    final body = _body(await _client.get('$_root/fleet', headers: _headers));
    if (body['fleet'] is! List) {
      throw const FormatException('The vehicles did not come.');
    }
    return _list(body['fleet'], Vehicle.fromJson);
  }

  Future<VehiclePage> page(String id) async => VehiclePage.fromJson(
    _body(await _client.get(_one(id), headers: _headers)),
  );

  Future<void> savePlan(String id, SeatPlan plan) async {
    final reply = _body(
      await _client.put(_one(id, '/seat-map'), plan.request, headers: _headers),
    );
    final map = _map(reply['seatMap']);
    final saved = SeatPlan.parse(map);
    if (saved == null ||
        map['vehicleId'] != id ||
        (plan.version != null &&
            saved.version!.compareTo(plan.version!) <= 0) ||
        saved.slots.length != plan.rows * plan.cols ||
        saved.rows != plan.rows ||
        saved.cols != plan.cols ||
        saved.layout.length != plan.layout.length) {
      throw const FormatException(
        'Reopen the vehicle to check the saved seats.',
      );
    }
    final reviewed = plan.layout;
    final confirmed = saved.layout;
    for (var i = 0; i < reviewed.length; i++) {
      if (!mapEquals(reviewed[i], confirmed[i])) {
        throw const FormatException(
          'The returned seats differ. Reopen the vehicle to check them.',
        );
      }
    }
  }

  Future<Vehicle> add(Map<String, dynamic> fields) async => Vehicle.fromJson(
    _map(
      _body(
        await _client.post('$_root/fleet', fields, headers: _headers),
      )['vehicle'],
    ),
  );

  Future<Vehicle> correct(Vehicle v, Map<String, dynamic> fields) async =>
      Vehicle.fromJson(
        _map(
          _body(
            await _client.patch(
              _one(v.id),
              body: {...fields, 'expectedUpdatedAt': v.readAt},
              headers: _headers,
            ),
          )['vehicle'],
        ),
      );

  Future<LeftBehind> setOnRoad(String id, {required bool onRoad}) async {
    final body = _body(
      await _client.patch(
        _one(id, '/status'),
        body: {'status': onRoad ? 'ACTIVE' : 'INACTIVE'},
        headers: _headers,
      ),
    );
    final vehicle = _map(body['vehicle']);
    if (vehicle['id'] != id ||
        vehicle['isActive'] != onRoad ||
        body['comingTrips'] is! List) {
      throw const FormatException(
        'Check the fleet before trying again. The vehicle status was not confirmed.',
      );
    }
    return (
      withPassengers: _list(body['comingTrips'], ComingTrip.fromJson),
      empty: _int(body['emptyTrips']) ?? 0,
    );
  }

  /// The server's own sentence, with the cash to give back.
  Future<String?> cancelTrip(String tripId) async => _text(
    _body(
      await _client.post(
        '$_root/trips/${Uri.encodeComponent(tripId)}/cancel',
        const <String, dynamic>{},
        headers: _headers,
      ),
    )['message'],
  );

  /// [endsOn] is the day as "2027-01-31".
  Future<void> addPaper(
    String id, {
    required String kind,
    required String endsOn,
    String? label,
  }) async => _body(
    await _client.post(_one(id, '/papers'), {
      'kind': kind,
      'endsOn': endsOn,
      'label': ?label,
    }, headers: _headers),
  );

  Future<void> renewPaper(String id, String paperId, String endsOn) async =>
      _body(
        await _client.patch(
          _one(id, '/papers/${Uri.encodeComponent(paperId)}'),
          body: {'endsOn': endsOn},
          headers: _headers,
        ),
      );

  Future<void> removePaper(String id, String paperId) => _client.delete(
    _one(id, '/papers/${Uri.encodeComponent(paperId)}'),
    headers: _headers,
  );

  Future<String> upload(File picture) => (_upload ?? BusinessService())
      .uploadBusinessImage(picture, folder: 'vehicles', headers: _headers);
}

final vehicleApiProvider = Provider.autoDispose.family<VehicleApi, String>(
  (ref, businessId) => VehicleApi(
    ref.watch(apiClientProvider),
    businessId,
    upload: ref.watch(businessServiceProvider),
  ),
);

final vehiclesProvider = FutureProvider.autoDispose
    .family<List<Vehicle>, String>(
      (ref, id) => ref.watch(vehicleApiProvider(id)).vehicles(),
    );

final vehiclePageProvider = FutureProvider.autoDispose
    .family<VehiclePage, (String, String)>(
      (ref, key) => ref.watch(vehicleApiProvider(key.$1)).page(key.$2),
    );
