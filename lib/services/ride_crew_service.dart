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
//   GET  /business-os/transit/manifests/:tripId
//        one trip's passengers now; a trip of another workplace is not found
//   POST /business-os/transit/manifests/board-ticket  { bookingRef, code }
//        boards a ticket sold at the counter. Only ever sent while online.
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
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/workplace_headers.dart';

final rideWorkplaceProvider = Provider<String?>(
  (ref) =>
      ref.watch(activeWorkplaceProvider) ??
      ref.watch(currentWorkplaceProvider)?.id,
);

final rideCrewServiceProvider = Provider<RideCrewService>(
  (ref) => RideCrewService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(rideWorkplaceProvider),
  ),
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
  RideCrewService(this._client, {String? workplaceId})
    : _headers = workplaceHeaders(workplaceId);
  final Map<String, String>? _headers;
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
      headers: _headers,
    );
    final body = _decode(res.body);
    if (body['success'] != true || body['manifests'] is! List) {
      throw const RideCrewUnreachable('Missing passenger list');
    }
    return [
      for (final m in (body['manifests'] as List? ?? const []))
        if (m is Map<String, dynamic>) CrewTrip.fromManifest(m),
    ];
  });

  /// One trip as the server has it now. The server answers only for a trip of
  /// the workplace this service names.
  Future<CrewTrip> trip(String tripId) => _call(() async {
    final res = await _client.get(
      '/business-os/transit/manifests/${Uri.encodeComponent(tripId)}',
      headers: _headers,
    );
    final body = _decode(res.body);
    final manifest = body['manifest'];
    if (body['success'] != true ||
        manifest is! Map<String, dynamic> ||
        manifest['trip'] is! Map<String, dynamic> ||
        manifest['passengers'] is! List) {
      throw const RideCrewUnreachable('Missing passenger list');
    }
    final trip = CrewTrip.fromManifest(manifest);
    if (trip.id != tripId) {
      throw const RideCrewUnreachable('Passenger list for another trip');
    }
    return trip;
  });

  /// Boards a counter ticket. Returns only when the server says this booking
  /// on this trip is boarded; any other success is not an answer.
  Future<void> boardCounterTicket({
    required String bookingRef,
    required String code,
    required String bookingId,
    required String tripId,
  }) => _call(() async {
    final res = await _client.post(
      '/business-os/transit/manifests/board-ticket',
      {'bookingRef': bookingRef, 'code': code},
      headers: _headers,
    );
    final body = _decode(res.body);
    final booking = body['booking'];
    if (body['success'] != true ||
        booking is! Map ||
        booking['id'] != bookingId ||
        booking['tripId'] != tripId ||
        booking['status'] != 'IN_PROGRESS') {
      throw const RideCrewUnreachable('Unconfirmed boarding');
    }
  });

  /// Sends one tap. Returns how many passengers were told (0 on a replay).
  Future<int?> status(CrewTap tap) => _call(() async {
    final res = await _client
        .post('/business-os/transit/trips/${tap.tripId}/status', {
          'status': tap.status,
          'eventId': tap.eventId,
          'at': tap.at.toUtc().toIso8601String(),
          if (tap.minutes != null) 'minutes': tap.minutes,
          if (tap.reason != null) 'reason': tap.reason,
        }, headers: _headers);
    final body = _decode(res.body);
    if (body['success'] != true) {
      throw const RideCrewUnreachable('Unconfirmed trip update');
    }
    final told = body['passengersTold'];
    return told is int && told >= 0 ? told : null;
  });

  /// Boards by a signed pass, scanned at [scannedAt].
  Future<void> board(String token, DateTime scannedAt) => _call(() async {
    final res = await _client.post('/marketplace/transit/boarding', {
      'token': token,
      'scannedAt': scannedAt.toUtc().toIso8601String(),
    }, headers: _headers);
    final body = _decode(res.body);
    if (body['success'] != true) {
      throw RideCrewRefused(
        body['message']?.toString() ?? 'The pass was not accepted.',
        code: body['code']?.toString(),
      );
    }
  });
}
