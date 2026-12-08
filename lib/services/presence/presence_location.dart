// lib/services/presence/presence_location.dart
// =============================================================================
// AZAMAN — PRESENCE GPS INPUT (optional, foreground, never a prompt by surprise)
//
// The server can place a member near a branch from GPS (within 75 m, accuracy
// 100 m or better) when no beacon matched and no venue signal applies. This
// file supplies that one optional fix.
//
// Rules:
//   * Foreground only: one fix, taken while the member is looking at the app
//     after pressing the Presence button. No stream, no background updates.
//   * Never a surprise prompt: the OS location prompt is shown only when the
//     member has JUST agreed to presence in the consent sheet ([mayAsk]).
//     Otherwise a fix is read only if permission is already granted.
//   * Optional: any failure (services off, denied, timeout) returns null and
//     the check carries on with beacons and venue signals.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'presence_gateway.dart';

abstract class PresenceLocationSource {
  const PresenceLocationSource();

  /// One foreground fix, or null. [mayAsk] allows the OS permission prompt;
  /// it is true only right after the member agreed in the consent sheet.
  Future<PresenceGpsCorroboration?> currentFix({required bool mayAsk});
}

/// The real source, on the geolocator package the app already uses.
class GeolocatorPresenceLocationSource extends PresenceLocationSource {
  const GeolocatorPresenceLocationSource({
    this.timeLimit = const Duration(seconds: 6),
  });

  final Duration timeLimit;

  @override
  Future<PresenceGpsCorroboration?> currentFix({required bool mayAsk}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && mayAsk) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      );
      return PresenceGpsCorroboration(
        lat: position.latitude,
        lng: position.longitude,
        accuracyM: position.accuracy,
      );
    } catch (_) {
      // Optional input: no fix is a normal outcome, not an error.
      return null;
    }
  }
}

/// Test source: returns [fix] and records whether a prompt was allowed.
class FakePresenceLocationSource extends PresenceLocationSource {
  FakePresenceLocationSource({this.fix});

  PresenceGpsCorroboration? fix;
  final List<bool> calls = <bool>[];

  @override
  Future<PresenceGpsCorroboration?> currentFix({required bool mayAsk}) async {
    calls.add(mayAsk);
    return fix;
  }
}

final presenceLocationSourceProvider = Provider<PresenceLocationSource>(
  (ref) => const GeolocatorPresenceLocationSource(),
);
