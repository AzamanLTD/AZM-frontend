// lib/work/ride/ride_live_data.dart
// =============================================================================
// RIDE on a worker's phone, against the real server (Work mode).
//
// ride_data.dart holds the proposed contract that only the demo answers. This
// file holds what the backend really serves (routes/businessOSRoutes.js):
//
//   GET  /business-os/transit/counter/trips?date=     transit.counter.sell
//   GET  /business-os/transit/counter/trips/:id/seats transit.counter.sell
//   POST /business-os/transit/counter/sales           transit.counter.sell
//   GET  /business-os/transit/counter/sales/:id/ticket
//   GET  /business-os/transit/manifests/:id           transit.manifests.view
//   POST /business-os/transit/manifests/board-ticket  transit.manifests.manage
//   GET  /business-os/transit/trips/:id/report        transit.trips.view|manage
//   GET  /business-os/transit/fleet                   transit.fleet.view
//
// The day's trips and passengers come from providers/ride_crew_controller.dart,
// which already keeps an offline copy and the queue of taps.
//
// Cash only. The wallet hold route exists, but Phase 1 moves no wallet money,
// so it is never called from here. Cash is the operator's: Azaman records it.
//
// The sale route takes no idempotency key. The server refuses a seat that is
// already sold, so a repeat cannot sell a seat twice, but a request that got
// no answer may still have sold it. [RideCounterDesk] therefore keeps such a
// sale as "not known" until the server's records are checked.
// =============================================================================

import 'dart:convert';
import 'package:azaman/services/receipt_request.dart';
import 'package:azaman/business_ride/trip_data.dart' show TripMoney;
import 'package:azaman/business_kit/business_api.dart' show readCedis;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart'
    show readCounterTicket;
import 'package:azaman/marketplace/experiences/transit/ride_models.dart'
    show rideDayKey;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart'
    show rideWorkplaceProvider;
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/shop/shop_data.dart' show pesewasOf;

/// The most seats the server sells in one go.
const kRideMaxSeatsPerSale = 10;

int? _int(Object? v) => v is num ? v.toInt() : null;

String? _text(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

DateTime? _when(Object? v) => DateTime.tryParse('${v ?? ''}')?.toLocal();

/// "360.00" from pesewas, as the server reads an expected total.
String rideGhsWire(int pesewas) =>
    '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

/// A phone number the server accepts: 0XXXXXXXXX, 233XXXXXXXXX or +…
bool ridePhoneOk(String v) {
  final t = v.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  return RegExp(r'^(0\d{9}|233\d{9}|\+\d{9,15})$').hasMatch(t);
}

/// Whether [e] leaves the outcome of a change unknown: no answer, or a
/// failure inside the server after it may have saved.
bool rideOutcomeUnknown(Object e) =>
    e is! ApiException || e.statusCode >= 500 || e.statusCode == 408;

/// What went wrong with a read, in words. Never says anything was changed.
String rideLiveError(Object e, String what) {
  if (e is ApiException) {
    if (e.statusCode == 403) {
      return 'You do not have the right to see $what. Ask your manager.';
    }
    if (e.statusCode >= 500) {
      return 'The server could not load $what. Try again.';
    }
    final m = e.message.trim();
    if (m.isNotEmpty) return m;
  }
  return 'No connection. $what did not load.';
}

/// A departure still on sale at the counter.
class CounterTrip {
  const CounterTrip({
    required this.id,
    required this.origin,
    required this.destination,
    required this.status,
    required this.sellable,
    this.departureAt,
    this.fare,
    this.available,
    this.capacity,
    this.plate,
    this.vehicleType,
    this.vehicleId,
  });

  final String id, origin, destination, status;

  /// False when the trip has no cedi fare: the counter cannot sell it.
  final bool sellable;
  final DateTime? departureAt;
  final int? fare, available, capacity;
  final String? plate, vehicleType, vehicleId;

  factory CounterTrip.fromJson(Map<String, dynamic> j) {
    final v = j['vehicle'] is Map ? j['vehicle'] as Map : const {};
    return CounterTrip(
      id: '${j['id']}',
      origin: _text(j['origin']) ?? '—',
      destination: _text(j['destination']) ?? '—',
      status: '${j['status'] ?? ''}',
      sellable: j['sellable'] == true,
      departureAt: _when(j['departureAt']),
      fare: pesewasOf(j['fareGhs']?.toString()),
      available: _int(j['availableSeats']),
      capacity: _int(j['capacity']),
      plate: _text(v['licensePlate']),
      vehicleType: _text(v['type']),
      vehicleId: _text(v['id']),
    );
  }
}

/// One cell of the vehicle's own seat map.
class CounterSeat {
  const CounterSeat({
    required this.id,
    required this.status,
    this.row,
    this.col,
    this.fare,
  });

  final String id;

  /// AVAILABLE, OCCUPIED, HELD, BLOCKED or SPACE.
  final String status;
  final int? row, col;
  final int? fare;

  bool get free => status == 'AVAILABLE';
  bool get sold => status == 'OCCUPIED';
  bool get held => status == 'HELD';
  bool get space => status == 'SPACE';

  factory CounterSeat.fromJson(Map<String, dynamic> j) => CounterSeat(
    id: '${j['seatId'] ?? ''}',
    // A status this app does not know is never offered for sale.
    status: '${j['status'] ?? 'UNKNOWN'}'.toUpperCase(),
    row: _int(j['row']),
    col: _int(j['col']),
    fare: pesewasOf(j['fareGhs']?.toString()),
  );
}

class CounterSeatMap {
  const CounterSeatMap(this.seats);
  final List<CounterSeat> seats;

  CounterSeat? seat(String id) => seats.where((s) => s.id == id).firstOrNull;

  bool agreesWith(CounterSeatMap reviewed, Iterable<String> ids) =>
      ids.every((id) {
        final old = reviewed.seat(id);
        final now = seat(id);
        return old != null &&
            now != null &&
            old.free &&
            now.free &&
            now.row == old.row &&
            now.col == old.col &&
            now.fare == old.fare;
      });

  // Some older maps only contain seat labels. Never invent coordinates.
  List<Map<String, Object>>? quote(List<String> ids) {
    final result = <Map<String, Object>>[];
    for (final id in ids) {
      final cell = seat(id);
      if (cell == null ||
          cell.row == null ||
          cell.col == null ||
          cell.fare == null) {
        return null;
      }
      result.add({
        'seatId': id,
        'row': cell.row!,
        'col': cell.col!,
        'fareGhs': rideGhsWire(cell.fare!),
      });
    }
    return result;
  }

  /// The total for [ids], or null when any seat has no cedi fare.
  int? totalFor(Iterable<String> ids) {
    var sum = 0;
    for (final id in ids) {
      final fare = seat(id)?.fare;
      if (fare == null) return null;
      sum += fare;
    }
    return sum;
  }
}

/// The ticket the server issued. It exists only after a confirmed sale.
class CounterTicket {
  const CounterTicket({
    required this.bookingId,
    required this.bookingRef,
    required this.seats,
    required this.origin,
    required this.destination,
    this.code,
    this.qr,
    this.total,
    this.departureAt,
    this.buyerName,
  });

  final String bookingId, bookingRef, origin, destination;
  final String? code, buyerName;

  /// What the ticket's QR holds, exactly as the server issued it. Null unless
  /// the sale is confirmed and the QR names this ticket's own reference and
  /// code: the phone never makes one up.
  final String? qr;
  final List<String> seats;
  final int? total;
  final DateTime? departureAt;

  // A malformed success may still have committed. The desk must reconcile
  // it instead of printing a different ticket or permitting another sale.
  CounterTicket checkedAgainst(
    List<String> selected,
    String name,
    int amount,
    DateTime? leaves,
  ) {
    if (seats.length != selected.length ||
        seats.toSet().length != selected.length ||
        !seats.toSet().containsAll(selected) ||
        buyerName != name.trim() ||
        total != amount ||
        (leaves != null && departureAt?.isAtSameMomentAs(leaves) != true)) {
      throw const FormatException('The issued ticket differs from the sale.');
    }
    return this;
  }

  factory CounterTicket.fromJson(Map<String, dynamic> j) {
    final id = _text(j['bookingId']);
    final ref = _text(j['bookingRef']);
    if (id == null || ref == null) {
      throw const FormatException('The ticket is missing its reference.');
    }
    final code = _text(j['code']);
    final qr = _text(j['qr']);
    final read = qr == null ? null : readCounterTicket(qr);
    final qrOk =
        j['status'] == 'CONFIRMED' &&
        read != null &&
        read.bookingRef == ref &&
        read.code == code;
    return CounterTicket(
      bookingId: id,
      bookingRef: ref,
      code: code,
      qr: qrOk ? qr : null,
      origin: _text(j['origin']) ?? '—',
      destination: _text(j['destination']) ?? '—',
      buyerName: _text(j['buyerName']),
      total: pesewasOf(j['totalGhs']?.toString()),
      departureAt: _when(j['departureAt']),
      seats: [
        for (final s in (j['seats'] as List? ?? const []))
          if (s is Map) '${s['seatId']}',
      ],
    );
  }
}

/// The same validated cedi figures and trip identity as the operator's
/// departure review. Cancelled seats and absent bookings are different units.
class RideTripReport {
  const RideTripReport({
    required this.money,
    this.partialReceived,
    this.capacity,
    this.app,
    this.boarded,
    this.notBoarded,
    this.cancelled,
    this.noShows,
    this.departed,
    this.arrived,
  });

  final TripMoney money;
  final int? partialReceived;
  // Older reports returned the whole fare as toCollect, even after a partial
  // payment. Only present a net balance when the server counts those receipts.
  int? get remaining =>
      partialReceived == null ? null : pesewasOf(money.toCollect);
  final int? capacity, app, boarded, notBoarded, cancelled, noShows;
  final DateTime? departed, arrived;
  int get sold => money.sold;
  int get counter => money.counterSeats;
  int? get counterCash => pesewasOf(money.cash);
  int get amountUnknown => money.unknown;

  factory RideTripReport.fromJson(
    Map<String, dynamic> j, {
    required String tripId,
  }) {
    final money = TripMoney.fromJson(j, tripId: tripId);
    final direct = j['direct'] as Map;
    final partial = pesewasOf(readCedis(direct['partialReceived']));
    final seats = j['seats'] as Map;
    final trip = j['trip'] as Map;
    final bookings = j['bookings'] is Map ? j['bookings'] as Map : const {};
    int? count(Object? n) => n is int && n >= 0 ? n : null;
    final app = count(seats['app']);
    final boarded = count(seats['boarded']);
    final waiting = count(seats['notBoarded']);
    final noShows = count(bookings['noShow']);
    if ((app != null && app + money.counterSeats != money.sold) ||
        (boarded ?? 0) + (waiting ?? 0) > money.sold ||
        (boarded != null &&
            waiting != null &&
            boarded + waiting != money.sold) ||
        (noShows != null && noShows > (waiting ?? money.sold))) {
      throw const FormatException(
        'The departure totals disagree. Refresh this trip.',
      );
    }
    return RideTripReport(
      money: money,
      partialReceived: partial,
      capacity: count(seats['capacity']),
      app: app,
      boarded: boarded,
      notBoarded: waiting,
      cancelled: count(seats['cancelled']),
      noShows: noShows,
      departed: _when(trip['departedAt']),
      arrived: _when(trip['arrivedAt']),
    );
  }
}

class FleetVehicle {
  const FleetVehicle({
    required this.id,
    required this.name,
    required this.active,
    required this.needsMaintenance,
    this.plate,
    this.capacity,
    this.driver,
  });

  final String id, name;
  final bool? active, needsMaintenance;
  final String? plate, driver;
  final int? capacity;

  factory FleetVehicle.fromJson(Map<String, dynamic> j) => FleetVehicle(
    id: '${j['id']}',
    name:
        _text(
          [_text(j['make']), _text(j['model'])].whereType<String>().join(' '),
        ) ??
        _text(j['type']) ??
        'Vehicle',
    active: j['isActive'] is bool ? j['isActive'] as bool : null,
    needsMaintenance: j['needsMaintenance'] is bool
        ? j['needsMaintenance'] as bool
        : null,
    plate: _text(j['licensePlate']),
    capacity: _int(j['capacity']),
    driver: _text(j['driverName']),
  );
}

class RideLiveService {
  RideLiveService(this._api, {String? workplaceId}) : _workplace = workplaceId;

  final ApiClient _api;
  final String? _workplace;

  // The server acts for the workplace named here, so someone with two jobs
  // never sells or reads for the other employer.
  Map<String, String>? get _headers => workplaceHeaders(_workplace);

  Map<String, dynamic> _ok(String body) {
    final d = jsonDecode(body);
    if (d is! Map<String, dynamic> || d['success'] != true) {
      throw const FormatException('The server did not confirm this.');
    }
    return d;
  }

  Map<String, dynamic> _part(Map<String, dynamic> body, String key) {
    final v = body[key];
    if (v is! Map<String, dynamic>) throw FormatException('Missing $key.');
    return v;
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> body, String key) {
    final v = body[key];
    if (v is! List) throw FormatException('Missing $key.');
    return v.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> _get(String path) async =>
      _ok((await _api.get(path, headers: _headers)).body);

  String _id(String id) => Uri.encodeComponent(id);

  Future<List<CounterTrip>> counterTrips(DateTime day) async {
    final b = await _get(
      '/business-os/transit/counter/trips?date=${rideDayKey(day)}',
    );
    return _rows(b, 'trips').map(CounterTrip.fromJson).toList();
  }

  Future<CounterSeatMap> seats(String tripId) async {
    final b = await _get(
      '/business-os/transit/counter/trips/${_id(tripId)}/seats',
    );
    return CounterSeatMap(_rows(b, 'seats').map(CounterSeat.fromJson).toList());
  }

  /// Records a cash sale. [total] is what the buyer was told: the server
  /// refuses the sale when the fare has changed since.
  Future<CounterTicket> sellForCash({
    required String tripId,
    required List<String> seats,
    required String buyerName,
    required String buyerPhone,
    required int total,
    DateTime? departureAt,
    String? vehicleId,
    CounterSeatMap? reviewed,
  }) async {
    final res = await _api.post('/business-os/transit/counter/sales', {
      'tripId': tripId,
      'seatIds': seats,
      'buyerName': buyerName,
      if (buyerPhone.isNotEmpty) 'buyerPhone': buyerPhone,
      'expectedTotalGhs': rideGhsWire(total),
      if (departureAt != null)
        'expectedDepartureAt': departureAt.toUtc().toIso8601String(),
      if (vehicleId != null) 'expectedVehicleId': vehicleId,
      if (reviewed?.quote(seats) case final quote?) 'expectedSeats': quote,
    }, headers: _headers);
    final body = _ok(res.body);
    final issued = _confirmed(_part(body, 'ticket'));
    if (body.containsKey('booking')) {
      final booking = _part(body, 'booking');
      if (booking['id'] != issued.bookingId ||
          (booking.containsKey('bookingRef') &&
              booking['bookingRef'] != issued.bookingRef) ||
          (booking.containsKey('status') && booking['status'] != 'CONFIRMED')) {
        throw const FormatException('Check the booking before selling again.');
      }
    }
    return issued.checkedAgainst(seats, buyerName, total, departureAt);
  }

  Future<CounterTicket> ticket(String bookingId) async {
    final b = await _get(
      '/business-os/transit/counter/sales/${_id(bookingId)}/ticket',
    );
    final issued = _confirmed(_part(b, 'ticket'));
    if (issued.bookingId != bookingId) {
      throw const FormatException('The ticket belongs to a different booking.');
    }
    return issued;
  }

  CounterTicket _confirmed(Map<String, dynamic> ticket) {
    if (ticket['status'] != 'CONFIRMED' ||
        (ticket.containsKey('currency') && ticket['currency'] != 'GHS')) {
      throw const FormatException('The ticket has not been confirmed.');
    }
    return CounterTicket.fromJson(ticket);
  }

  /// The confirmed counter booking with exactly these seats and this buyer,
  /// from the trip's passenger list; null when there is none.
  Future<String?> findCounterSale({
    required String tripId,
    required List<String> seats,
    required String buyerName,
  }) async {
    final b = await _get('/business-os/transit/manifests/${_id(tripId)}');
    final want = seats.toSet();
    for (final p in _rows(_part(b, 'manifest'), 'passengers')) {
      final have = {
        for (final s in (p['seats'] as List? ?? const []))
          if (s is Map) '${s['seatId']}',
      };
      if (p['channel'] == 'COUNTER' &&
          p['status'] == 'CONFIRMED' &&
          _text(p['buyerName']) == buyerName &&
          setEquals(have, want)) {
        return _text(p['id']);
      }
    }
    return null;
  }

  /// Boards a paper ticket by its reference and code.
  Future<List<String>> boardTicket(String bookingRef, String code) async {
    final res = await _api.post('/business-os/transit/manifests/board-ticket', {
      'bookingRef': bookingRef,
      'code': code,
    }, headers: _headers);
    return [for (final s in _rows(_ok(res.body), 'seats')) '${s['seatId']}'];
  }

  Future<RideTripReport> report(String tripId) async {
    final b = await _get('/business-os/transit/trips/${_id(tripId)}/report');
    return RideTripReport.fromJson(_part(b, 'report'), tripId: tripId);
  }

  Future<void> reportMaintenance(String vehicleId, String reason) async {
    if (_workplace == null || reason.trim().isEmpty) {
      throw const FormatException();
    }
    final reply = await _api.post('/business-os/transit/fleet/maintenance', {
      'vehicleId': vehicleId,
      'description': reason.trim(),
      'type': 'UNSCHEDULED',
      'scheduledDate': DateTime.now().toUtc().toIso8601String(),
    }, headers: _headers);
    final record = _part(_ok(reply.body), 'record');
    if (record['id'] == null ||
        record['vehicleId'] != vehicleId ||
        record['businessProfileId'] != _workplace ||
        record['status'] != 'SCHEDULED') {
      throw const FormatException('Maintenance was not confirmed.');
    }
  }

  Future<List<Map<String, dynamic>>> repairs(String vehicle) async {
    if (_workplace == null) throw const FormatException();
    final data = await _get(
      '/business-os/transit/fleet/maintenance?vehicleId=${_id(vehicle)}',
    );
    return _rows(data, 'records')
        .where(
          (r) =>
              r['vehicleId'] == vehicle && r['businessProfileId'] == _workplace,
        )
        .toList();
  }

  Future<Map<String, dynamic>> journal(
    String id, [
    Map<String, dynamic>? command,
  ]) async {
    if (_workplace == null) throw const FormatException();
    final path = '/business-os/transit/fleet/maintenance/${_id(id)}/journal';
    final body = command == null
        ? await _get(path)
        : _ok((await _api.post(path, command, headers: _headers)).body);
    final result = _part(body, 'journal');
    if (result['recordId'] != id ||
        result['version'] is! int ||
        result['events'] is! List ||
        (command != null &&
            (result['version'] != command['version'] + 1 ||
                (result['events'] as List).last['action'] !=
                    command['action']))) {
      throw const FormatException('Refresh the service history.');
    }
    return result;
  }

  String _receiptPath(String id, int revision) {
    if (_workplace == null || id.isEmpty || revision <= 0) {
      throw const FormatException();
    }
    return '/business-os/transit/fleet/maintenance/${_id(id)}/journal/$revision/receipt';
  }

  Future<void> attachReceipt(String id, int revision, Uint8List bytes) async {
    final path = _receiptPath(id, revision);
    final subtype = receiptSubtype(bytes);
    if (subtype == null) throw const FormatException();
    final request =
        ReceiptRequest(Uri.parse('${ApiClient.baseUrl}$path'), bytes, subtype)
          ..headers.addAll(_headers!)
          ..headers['ngrok-skip-browser-warning'] = 'true';
    final data = _ok((await _api.multipart(path, request)).body);
    if (data['revision'] != revision || data['hasReceipt'] != true) {
      throw const FormatException();
    }
  }

  Future<void> correctReceipt(
    String id,
    int revision,
    Uint8List bytes, {
    required int expectedVersion,
    required String reason,
  }) async {
    final path = '${_receiptPath(id, revision)}/correction';
    final subtype = receiptSubtype(bytes);
    if (expectedVersion < 1 ||
        reason.trim().isEmpty ||
        reason.trim().length > 300 ||
        subtype == null) {
      throw const FormatException();
    }
    final request =
        ReceiptRequest(Uri.parse('${ApiClient.baseUrl}$path'), bytes, subtype)
          ..headers.addAll(_headers!)
          ..headers['ngrok-skip-browser-warning'] = 'true'
          ..fields.addAll({
            'expectedVersion': '$expectedVersion',
            'reason': reason.trim(),
          });
    final body = _ok((await _api.multipart(path, request)).body);
    if (body['revision'] != revision ||
        body['version'] != expectedVersion + 1 ||
        body['hasReceipt'] != true) {
      throw const FormatException();
    }
  }

  Future<({Uint8List bytes, int? version})> receipt(
    String id,
    int revision, {
    int? version,
  }) async {
    final path = _receiptPath(id, revision);
    final data = await _get(version == null ? path : '$path?version=$version');
    if (version != null && data['version'] != version) {
      throw const FormatException();
    }
    if (data['revision'] != revision || data['image'] is! String) {
      throw const FormatException();
    }
    final bytes = base64Decode(data['image'] as String);
    final subtype = receiptSubtype(bytes);
    if (subtype == null || data['mime'] != 'image/$subtype') {
      throw const FormatException();
    }
    return (bytes: bytes, version: data['version'] as int?);
  }

  Future<List<FleetVehicle>> fleet() async {
    final b = await _get('/business-os/transit/fleet');
    return _rows(b, 'fleet').map(FleetVehicle.fromJson).toList();
  }
}

/// A sale that was sent and got no clear answer.
typedef UnsureSale = ({
  String tripId,
  List<String> seats,
  String buyerName,
  int total,
  DateTime? departureAt,
});

/// The counter's sale in progress. It outlives the Seats view, so changing
/// tab never loses a ticket or a sale whose outcome is not known yet.
class RideCounterDesk extends ChangeNotifier {
  bool working = false;

  /// Why the server refused, or what a check found. Nothing was sold.
  String? problem;
  CounterTicket? ticket;
  UnsureSale? unsure;

  /// What the last check of [unsure] found; null before one.
  String? checkNote;

  /// The seats of [unsure] show sold: the worker may close it.
  bool unsureSold = false;
  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  Future<void> sell(
    RideLiveService svc, {
    required String tripId,
    required List<String> seats,
    required String buyerName,
    required String buyerPhone,
    required int total,
    DateTime? departureAt,
    String? vehicleId,
    CounterSeatMap? reviewed,
  }) async {
    if (_gone || working || unsure != null || ticket != null) return;
    working = true;
    problem = null;
    _tell();
    try {
      ticket = await svc.sellForCash(
        tripId: tripId,
        seats: seats,
        buyerName: buyerName,
        buyerPhone: buyerPhone,
        total: total,
        departureAt: departureAt,
        vehicleId: vehicleId,
        reviewed: reviewed,
      );
    } catch (e) {
      if (rideOutcomeUnknown(e)) {
        unsure = (
          tripId: tripId,
          seats: List.unmodifiable(seats),
          buyerName: buyerName,
          total: total,
          departureAt: departureAt,
        );
        unsureSold = false;
        checkNote = null;
      } else {
        problem = '${(e as ApiException).message} Nothing was sold.';
      }
    }
    working = false;
    _tell();
  }

  /// Asks the server what became of [unsure]. [canSeeManifest] is whether this
  /// worker may read the passenger list, which can return the ticket itself.
  Future<void> check(
    RideLiveService svc, {
    required bool canSeeManifest,
  }) async {
    final u = unsure;
    if (u == null || working) return;
    working = true;
    _tell();
    try {
      if (canSeeManifest) {
        final id = await svc.findCounterSale(
          tripId: u.tripId,
          seats: u.seats,
          buyerName: u.buyerName,
        );
        if (id != null) {
          ticket = (await svc.ticket(
            id,
          )).checkedAgainst(u.seats, u.buyerName, u.total, u.departureAt);
        }
      }
      if (ticket != null) {
        unsure = null;
        checkNote = null;
      } else {
        final map = await svc.seats(u.tripId);
        final sold = u.seats.any((id) => map.seat(id)?.sold ?? false);
        if (u.seats.any((id) {
          final seat = map.seat(id);
          return seat == null || (!seat.free && !seat.sold);
        })) {
          unsureSold = false;
          checkNote =
              'The server could not confirm every seat. Check again before taking more cash.';
        } else if (sold) {
          unsureSold = true;
          checkNote =
              'A seat in this sale now shows sold, but this phone has no ticket for it. Ask a manager to check the passenger list for ${u.buyerName} before you take any more cash.';
        } else {
          unsure = null;
          checkNote = null;
          problem =
              'The server shows no sale for seat ${u.seats.join(', ')}. You can sell again: a seat already sold is refused.';
        }
      }
    } catch (_) {
      checkNote = 'The check did not get through. Try again with a signal.';
    }
    working = false;
    _tell();
  }

  /// Ready for the next buyer. An unknown sale stays until it is checked.
  void next() {
    if (working || (unsure != null && !unsureSold)) return;
    ticket = null;
    unsure = null;
    unsureSold = false;
    checkNote = null;
    problem = null;
    _tell();
  }
}

final rideLiveServiceProvider = Provider<RideLiveService>((ref) {
  ref.watch(authProvider.select((session) => session.user?.id));
  return RideLiveService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(rideWorkplaceProvider),
  );
});

// An old station may still have listeners when the operator changes.
// Bind each read to the service that opened it, never the next operator.
final counterTripsProvider = FutureProvider.autoDispose
    .family<List<CounterTrip>, RideLiveService>(
      (ref, service) => service.counterTrips(DateTime.now()),
    );

final counterSeatsProvider = FutureProvider.autoDispose
    .family<CounterSeatMap, (RideLiveService, String)>(
      (ref, key) => key.$1.seats(key.$2),
    );

final rideReportProvider = FutureProvider.autoDispose
    .family<RideTripReport, String>(
      (ref, id) => ref.watch(rideLiveServiceProvider).report(id),
    );

final rideFleetProvider = FutureProvider.autoDispose<List<FleetVehicle>>(
  (ref) => ref.watch(rideLiveServiceProvider).fleet(),
);
