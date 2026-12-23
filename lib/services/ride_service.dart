// =============================================================================
// RIDE SERVICE: the departure board and the seat hold.
//
//   GET    /marketplace/transit/search?from=&to=&date=[&businessProfileId=]
//   GET    /marketplace/transit/search/days?from=&to=&start=&days=
//          (the next departure with seats reads the days, then that day)
//   GET    /marketplace/transit/places?q=
//   POST   /marketplace/transit/trips/:id/holds      { seatIds }
//   DELETE /marketplace/transit/holds/:holdId
//
// The hold is real: the server keeps the seats for this passenger until the
// hold expires, and nobody else can hold or book them meanwhile, in the app
// or at the station counter (one row per seat, unique per trip and seat).
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/services/api_client.dart';

final rideServiceProvider = Provider<RideService>(
  (ref) => RideService(ref.watch(apiClientProvider)),
);

/// A seat hold the server granted.
class RideHold {
  final String id;
  final String tripId;
  final List<String> seatIds;
  final DateTime expiresAt;
  final int minutes;

  const RideHold({
    required this.id,
    required this.tripId,
    required this.seatIds,
    required this.expiresAt,
    required this.minutes,
  });

  Duration get window => Duration(minutes: minutes);

  factory RideHold.fromJson(Map<String, dynamic> json) => RideHold(
    id: '${json['id'] ?? ''}',
    tripId: '${json['tripId'] ?? ''}',
    seatIds: [for (final s in (json['seatIds'] as List? ?? const [])) '$s'],
    expiresAt:
        DateTime.tryParse('${json['expiresAt']}')?.toLocal() ?? DateTime.now(),
    minutes: json['minutes'] is num ? (json['minutes'] as num).toInt() : 8,
  );
}

/// The server refused a hold. [seats] are the seats it named (taken or held
/// by someone else); [code] is its reason (SEATS_HELD, SEATS_TAKEN,
/// TRIP_DEPARTED, TRIP_CLOSED …).
class RideHoldRefused implements Exception {
  final String message;
  final String? code;
  final List<String> seats;
  const RideHoldRefused(this.message, {this.code, this.seats = const []});

  /// Another passenger has (or just took) one of these seats: pick again.
  bool get seatGone => code == 'SEATS_HELD' || code == 'SEATS_TAKEN';

  @override
  String toString() => message;
}

/// The days and the departures kept disagreeing (a trip moved, left or filled
/// up between the two reads), so no departure can be named as the next one.
class RideNextChanged implements Exception {
  const RideNextChanged();
}

class RideService {
  RideService(this._client);
  final ApiClient _client;

  Map<String, dynamic> _decode(String body) {
    final parsed = jsonDecode(body);
    return parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
  }

  String _query(Map<String, String?> params) {
    final entries = params.entries
        .where((e) => e.value != null && e.value!.trim().isNotEmpty)
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value!.trim())}')
        .toList();
    return entries.isEmpty ? '' : '?${entries.join('&')}';
  }

  /// The departures of [query]'s day, soonest first; past ones never come.
  Future<List<RideDeparture>> search(RideQuery query) async {
    final res = await _client.get(
      '/marketplace/transit/search${_query({'from': query.from, 'to': query.to, 'date': rideDayKey(query.day), 'businessProfileId': query.businessProfileId})}',
    );
    final body = _decode(res.body);
    return [
      for (final d in (body['departures'] as List? ?? const []))
        if (d is Map<String, dynamic>) RideDeparture.fromJson(d),
    ];
  }

  /// The date strip from [start] for [days] days.
  Future<List<RideDay>> days(
    RideQuery query, {
    required DateTime start,
    int days = 14,
  }) async {
    final res = await _client.get(
      '/marketplace/transit/search/days${_query({'from': query.from, 'to': query.to, 'start': rideDayKey(start), 'days': '$days', 'businessProfileId': query.businessProfileId})}',
    );
    final body = _decode(res.body);
    return [
      for (final d in (body['days'] as List? ?? const []))
        if (d is Map<String, dynamic>) RideDay.fromJson(d),
    ];
  }

  /// The most days one /search/days answer covers (the server's own limit).
  static const nextSearchDays = 21;

  /// The soonest departure with seats on [route] (its day is ignored), from
  /// now to the last day the server can look ahead.
  ///
  /// The server picks the first day, so the phone's clock and time zone do not
  /// matter. The day counts only say where to look: the departure itself comes
  /// from that day's search. When the two disagree the days are read once more,
  /// then [RideNextChanged] is thrown rather than naming a later trip as next.
  Future<RideNext> nextDeparture(RideQuery route) async {
    for (var read = 0; read < 2; read++) {
      final next = await _findNext(route);
      if (next != null) return next;
    }
    throw const RideNextChanged();
  }

  Future<RideNext?> _findNext(RideQuery route) async {
    final res = await _client.get(
      '/marketplace/transit/search/days${_query({'from': route.from, 'to': route.to, 'days': '$nextSearchDays', 'businessProfileId': route.businessProfileId})}',
    );
    final raw = _decode(res.body)['days'];
    if (raw is! List || raw.isEmpty || raw.length > nextSearchDays) {
      throw const FormatException('The search window could not be verified.');
    }
    final days = <RideDay>[];
    for (final row in raw) {
      if (row is! Map<String, dynamic> ||
          row['date'] is! String ||
          row['departures'] is! int ||
          row['withSeats'] is! int) {
        throw const FormatException('Incomplete departure counts.');
      }
      final day = RideDay.fromJson(row);
      if (rideDayKey(day.date) != row['date'] ||
          day.withSeats < 0 ||
          day.withSeats > day.departures ||
          (days.isNotEmpty && !day.date.isAfter(days.last.date))) {
        throw const FormatException('Invalid departure counts or date.');
      }
      days.add(day);
    }
    for (final day in days.where((d) => d.withSeats > 0)) {
      final key = rideDayKey(day.date);
      final open = (await search(route.copyWith(day: day.date)))
          .where(
            (d) =>
                d.seats.left > 0 &&
                !d.seats.soldOut &&
                rideDayKey(d.departureAt.toUtc()) == key,
          )
          .toList();
      if (open.isEmpty) return null;
      open.sort((a, b) => a.departureAt.compareTo(b.departureAt));
      for (final d in open) {
        if (ridePlaceIsIn(d.origin, route.from) &&
            ridePlaceIsIn(d.destination, route.to)) {
          return RideNext(departure: d, searchedTo: days.last.date);
        }
      }
    }
    return RideNext(searchedTo: days.last.date);
  }

  /// Towns with departures, matching [q].
  Future<List<RidePlace>> places({String? q}) async {
    final res = await _client.get(
      '/marketplace/transit/places${_query({'q': q})}',
    );
    final body = _decode(res.body);
    return [
      for (final p in (body['places'] as List? ?? const []))
        if (p is Map<String, dynamic>) RidePlace.fromJson(p),
    ];
  }

  /// Holds [seatIds] on [tripId] for this passenger (replacing their earlier
  /// hold on the trip). Throws [RideHoldRefused] when the server says no.
  Future<RideHold> hold({
    required String tripId,
    required List<String> seatIds,
  }) async {
    try {
      final res = await _client.post(
        '/marketplace/transit/trips/$tripId/holds',
        {'seatIds': seatIds},
      );
      final body = _decode(res.body);
      final hold = body['hold'];
      if (body['success'] != true || hold is! Map<String, dynamic>) {
        throw const RideHoldRefused('We could not hold these seats.');
      }
      return RideHold.fromJson(hold);
    } on ApiException catch (e) {
      final seats = e.body?['seats'];
      throw RideHoldRefused(
        e.message,
        code: e.code,
        seats: seats is List ? [for (final s in seats) '$s'] : const [],
      );
    }
  }

  /// Lets the hold go (the passenger changed seats or left). Best effort: an
  /// unreleased hold simply expires on the server.
  Future<void> release(String holdId) async {
    try {
      await _client.delete('/marketplace/transit/holds/$holdId');
    } catch (_) {
      // Expires on its own.
    }
  }
}
