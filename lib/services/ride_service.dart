// =============================================================================
// RIDE SERVICE: the departure board and the seat hold.
//
//   GET    /marketplace/transit/search?from=&to=&date=[&businessProfileId=]
//   GET    /marketplace/transit/search/days?from=&to=&start=&days=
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
