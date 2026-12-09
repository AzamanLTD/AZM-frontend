// =============================================================================
// RIDE CREW: what the conductor's phone asks the server.
//
//   GET  /business-os/transit/manifests?date=YYYY-MM-DD
//        today's trips, each with every passenger by seat (Manage boarding)
//   POST /business-os/transit/trips/:id/status
//        { status: BOARDING | DELAYED | DEPARTED | ARRIVED, minutes, reason,
//          eventId, at }: every passenger is told; a repeated eventId is a
//        replay and tells nobody again
//   POST /marketplace/transit/boarding  { token, scannedAt }
//        boards by the passenger's signed pass; a pass scanned offline is
//        judged at the time it was scanned (up to 12 hours before it is sent)
//
// A request that never reached the server (no signal, a timeout, a 5xx) is a
// [RideCrewUnreachable]: the queue keeps it and sends it again later. An
// answer from the server is final: [RideCrewRefused] with its code.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/experiences/transit/ride_crew_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/services/api_client.dart';

final rideCrewServiceProvider = Provider<RideCrewService>(
  (ref) => RideCrewService(ref.watch(apiClientProvider)),
);

/// The request did not reach the server (or the server could not answer):
/// keep it and try again.
class RideCrewUnreachable implements Exception {
  final Object cause;
  const RideCrewUnreachable(this.cause);
  @override
  String toString() => 'No connection';
}

/// The server answered no. [code] is its reason (STATUS_NOT_ALLOWED,
/// QR_TOKEN_ALREADY_USED, QR_TOKEN_EXPIRED …).
class RideCrewRefused implements Exception {
  final String message;
  final String? code;
  final int statusCode;
  const RideCrewRefused(this.message, {this.code, this.statusCode = 400});
  @override
  String toString() => message;
}

class RideCrewService {
  RideCrewService(this._client);
  final ApiClient _client;

  Future<T> _call<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ApiException catch (e) {
      if (e.statusCode >= 500 || e.statusCode == 429) {
        throw RideCrewUnreachable(e);
      }
      throw RideCrewRefused(e.message, code: e.code, statusCode: e.statusCode);
    } on RideCrewRefused {
      rethrow;
    } catch (e) {
      // SocketException, ClientException, TimeoutException: never reached.
      throw RideCrewUnreachable(e);
    }
  }

  Map<String, dynamic> _decode(String body) {
    final parsed = jsonDecode(body);
    return parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
  }

  /// Every trip of [day] with its passengers.
  Future<List<CrewTrip>> today(DateTime day) => _call(() async {
    final res = await _client.get(
      '/business-os/transit/manifests?date=${rideDayKey(day)}',
    );
    final body = _decode(res.body);
    return [
      for (final m in (body['manifests'] as List? ?? const []))
        if (m is Map<String, dynamic>) CrewTrip.fromManifest(m),
    ];
  });

  /// Sends one tap. Returns how many passengers were told (0 on a replay).
  Future<int> status(CrewTap tap) => _call(() async {
    final res = await _client
        .post('/business-os/transit/trips/${tap.tripId}/status', {
          'status': tap.status,
          'eventId': tap.eventId,
          'at': tap.at.toUtc().toIso8601String(),
          if (tap.minutes != null) 'minutes': tap.minutes,
          if (tap.reason != null) 'reason': tap.reason,
        });
    final body = _decode(res.body);
    final told = body['passengersTold'];
    return told is num ? told.toInt() : 0;
  });

  /// Boards by a signed pass, scanned at [scannedAt].
  Future<void> board(String token, DateTime scannedAt) => _call(() async {
    final res = await _client.post('/marketplace/transit/boarding', {
      'token': token,
      'scannedAt': scannedAt.toUtc().toIso8601String(),
    });
    final body = _decode(res.body);
    if (body['success'] != true) {
      throw RideCrewRefused(
        body['message']?.toString() ?? 'The pass was not accepted.',
        code: body['code']?.toString(),
      );
    }
  });
}
