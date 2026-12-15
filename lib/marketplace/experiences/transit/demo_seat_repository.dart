// =============================================================================
// AZAMAN — DEMO SEAT REPOSITORY
//
// Seat maps for the demo build, so the Ride 3D seat picker can be shown with no
// server: a four-seater saloon, a seven-seater people carrier and a 14-seat
// minibus, each with a few seats already taken. They are shaped exactly like
// the server's `/marketplace/transit/trips/{id}/seats` answer, so the screen
// reads them through the same code as a real trip.
//
// Wire it in the demo interceptor by answering that route with
// [DemoSeatRepository.seatsJson], or in a provider scope with
// [DemoSeatRepository.overrideFor]. Nothing here is used outside the demo.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';

enum DemoSeatVehicle { fourSeater, sevenSeater, minibus }

class DemoSeatRepository {
  const DemoSeatRepository();

  /// The vehicle the demo trip with this id stands for, by its id
  /// ("demo-trip-4", "demo-trip-7", "demo-trip-14"); anything else is the
  /// seven-seater.
  static DemoSeatVehicle vehicleForTrip(String tripId) {
    if (tripId.endsWith('-4')) return DemoSeatVehicle.fourSeater;
    if (tripId.endsWith('-14')) return DemoSeatVehicle.minibus;
    return DemoSeatVehicle.sevenSeater;
  }

  /// The make and model the demo shows for a vehicle.
  static ({String make, String model, String type}) vehicleName(
    DemoSeatVehicle v,
  ) => switch (v) {
    DemoSeatVehicle.fourSeater => (
      make: 'Toyota',
      model: 'Corolla',
      type: 'SALOON',
    ),
    DemoSeatVehicle.sevenSeater => (make: 'Toyota', model: 'Voxy', type: 'MPV'),
    DemoSeatVehicle.minibus => (
      make: 'Toyota',
      model: 'HiAce',
      type: 'MINIBUS',
    ),
  };

  /// Cells as (row, column, seat id or null for a walkway/empty cell).
  static List<(int, int, String?)> _cells(DemoSeatVehicle v) => switch (v) {
    // Front passenger beside the driver, three on the back bench.
    DemoSeatVehicle.fourSeater => [
      (1, 1, null),
      (1, 2, null),
      (1, 3, '1C'),
      (2, 1, '2A'),
      (2, 2, '2B'),
      (2, 3, '2C'),
    ],
    DemoSeatVehicle.sevenSeater => [
      (1, 1, null),
      (1, 2, null),
      (1, 3, '1C'),
      for (final r in [2, 3])
        for (var c = 1; c <= 3; c++) (r, c, '$r${String.fromCharCode(64 + c)}'),
    ],
    DemoSeatVehicle.minibus => [
      for (final r in [1, 2, 3, 4])
        for (var c = 1; c <= 5; c++)
          (
            r,
            c,
            c == 3 || (r == 4 && c > 2)
                ? null
                : '$r${String.fromCharCode(64 + (c > 3 ? c - 1 : c))}',
          ),
    ],
  };

  static const _taken = {'2B', '3C', '1B', '3D', '4A'};

  /// The seat map as the server sends it.
  Map<String, dynamic> seatsJson(
    String tripId, {
    Set<String> taken = _taken,
    String fareGhs = '120.00',
  }) {
    final v = vehicleForTrip(tripId);
    final seats = <Map<String, dynamic>>[];
    for (final (row, col, id) in _cells(v)) {
      if (id == null) {
        seats.add({
          'seatId': 'x$row-$col',
          'row': row,
          'col': col,
          'type': 'NONE',
          'status': 'AVAILABLE',
        });
        continue;
      }
      final vip = id == '1C' && v == DemoSeatVehicle.sevenSeater;
      seats.add({
        'seatId': id,
        'row': row,
        'col': col,
        'type': col == 1 || col == 3 ? 'WINDOW' : 'AISLE',
        'status': taken.contains(id) ? 'OCCUPIED' : 'AVAILABLE',
        'tier': vip ? 'VIP' : 'STANDARD',
        'fareGhs': vip ? '150.00' : fareGhs,
      });
    }
    final real = seats.where((s) => s['type'] != 'NONE').toList();
    final free = real.where((s) => s['status'] == 'AVAILABLE').length;
    return {
      'tripId': tripId,
      'seats': seats,
      'availableCount': free,
      'totalSeats': real.length,
      'tripStatus': 'SCHEDULED',
      'fareUsdc': 0,
      'currency': 'GHS',
      'fareGhs': fareGhs,
      'tierFaresGhs': {'STANDARD': fareGhs, 'VIP': '150.00'},
    };
  }

  SeatAvailability availability(String tripId, {Set<String> taken = _taken}) =>
      SeatAvailability.fromJson(seatsJson(tripId, taken: taken));

  /// Provider overrides that answer the seat map from here, for a demo
  /// scope: `ProviderScope(overrides: DemoSeatRepository().overrideFor(id))`.
  List<Override> overrideFor(String tripId) => [
    seatAvailabilityProvider(
      tripId,
    ).overrideWith((ref) async => availability(tripId)),
  ];
}
