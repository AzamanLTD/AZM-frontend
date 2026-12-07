// lib/services/presence/presence_scanner.dart
// =============================================================================
// AZAMAN — PRESENCE SCANNER SEAM (the beacon scanner)
//
// Mirrors the existing NearbyLocationResolver pattern: an abstract seam, one
// production implementation, one scripted fake.
//
// THE PRODUCTION SCANNER IS A PLACEHOLDER. Azaman Presence is built for
// Bluetooth beacons at each branch, and every step around the scan is real:
// consent, the server challenge, resolve, the session, the Home button and
// its sheet. Only the radio step waits for the hardware. Until then
// [PlatformPresenceScanner] reports [ScanUnsupported] and the server places
// the member from venue signals (open tab, stay check-in, shift) and GPS.
//
// HONESTY NOTE (non-negotiable): no BLE package is in the build. A fake scan
// proves the CLIENT flow — state machine, privacy gates, throttle, UI — and
// proves NOTHING about real beacon compatibility, range, or which frame
// family a given venue broadcasts.
//
// ── WHERE THE HARDWARE STEP PLUGS IN ────────────────────────────────────────
// When the beacons arrive, the work left is:
//   1. Add the chosen BLE plugin and its platform permissions (Android
//      BLUETOOTH_SCAN is already declared; iOS NSBluetoothAlwaysUsageDescription
//      is already in Info.plist).
//   2. Write `class BlePresenceScanner implements BeaconScanner` whose
//      [PresenceScanner.scan] listens for `tuning.scanWindow`, in the
//      FOREGROUND only, and returns:
//        * [ScanFound] with one [BeaconObservation] per beacon heard, its
//          `beaconKey` built ONLY through `beaconKeyForIBeacon` /
//          `beaconKeyForEddystoneUid` in beacon_key.dart (the server
//          canonicalises keys the same way, so the ids printed on the beacon
//          are the ids registered in the business portal), `rssi` smoothed
//          over `tuning.smoothingWindow` samples, `proximity` from
//          `tuning.bucketFor(rssi)`, and `sampleCount` = samples heard;
//        * [ScanNone] when nothing was heard;
//        * [ScanBluetoothOff] / [ScanPermissionDenied] /
//          [ScanPermissionPermanentlyDenied] / [ScanUnsupported] for those
//          conditions — outcomes, never exceptions.
//   3. Return it from [presenceScannerProvider] below instead of
//      [PlatformPresenceScanner].
// Nothing else changes: the session controller already sends whatever the
// scanner reports to POST /presence/resolve with the challenge, and the
// server already matches registered beacon keys first.
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'beacon_key.dart';
import 'presence_config.dart';
import 'presence_models.dart';

/// The scanning seam. Implementations own platform interaction only; the
/// controller owns state, throttling and eligibility.
abstract class PresenceScanner {
  const PresenceScanner();

  /// Runs ONE scan window and settles to a terminal outcome.
  ///
  /// Implementations must not throw for expected conditions (Bluetooth off,
  /// permission states, unsupported hardware) — those are outcomes, not
  /// errors. [timeout] bounds the listen window.
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
  });

  /// Releases any platform resources. Safe to call repeatedly.
  Future<void> dispose();
}

/// The beacon scanner seam under its product name. Same interface as
/// [PresenceScanner]; the hardware step implements this.
typedef BeaconScanner = PresenceScanner;

/// The production scanner for now: a PLACEHOLDER that always reports
/// [ScanUnsupported] and observes nothing. See the file header for the
/// hardware step that replaces it.
class PlatformPresenceScanner implements BeaconScanner {
  const PlatformPresenceScanner();

  /// False until a real radio scanner replaces this placeholder.
  static const bool scansBeacons = false;

  @override
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
  }) async => const ScanUnsupported();

  @override
  Future<void> dispose() async {}
}

/// Deterministic scripted scenarios. No delays, no Bluetooth, no clocks.
enum FakePresenceScenario {
  foundOne,
  foundMany,
  none,
  bluetoothOff,
  permissionDenied,
  permissionPermanentlyDenied,
  unsupported,
  failed,

  /// A scan that never settles by itself — the test completes it later,
  /// which is how the stale-result race is driven.
  manual,
}

/// Test double. Switch [scenario] freely; each scan resolves immediately
/// except [FakePresenceScenario.manual].
class FakePresenceScanner implements PresenceScanner {
  FakePresenceScanner({
    this.scenario = FakePresenceScenario.foundOne,
    this.observations,
  });

  FakePresenceScenario scenario;
  List<BeaconObservation>? observations;

  /// Number of scan() calls, for throttle assertions.
  int scanCount = 0;

  /// Purposes seen, in order — proves a worker test never scanned as customer.
  final List<PresenceScanPurpose> scannedPurposes = <PresenceScanPurpose>[];

  final List<Completer<PresenceScanOutcome>> _pending =
      <Completer<PresenceScanOutcome>>[];

  bool _disposed = false;

  /// How many manual scans are currently awaiting completion.
  int get pendingCount => _pending.where((c) => !c.isCompleted).length;

  @override
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
  }) {
    scanCount += 1;
    scannedPurposes.add(purpose);
    if (_disposed) {
      return Future<PresenceScanOutcome>.value(
        const ScanFailed('scanner disposed'),
      );
    }

    switch (scenario) {
      case FakePresenceScenario.foundOne:
        return Future<PresenceScanOutcome>.value(
          ScanFound(observations ?? defaultFoundOne(tuning)),
        );
      case FakePresenceScenario.foundMany:
        return Future<PresenceScanOutcome>.value(
          ScanFound(observations ?? defaultFoundMany(tuning)),
        );
      case FakePresenceScenario.none:
        return Future<PresenceScanOutcome>.value(const ScanNone());
      case FakePresenceScenario.bluetoothOff:
        return Future<PresenceScanOutcome>.value(const ScanBluetoothOff());
      case FakePresenceScenario.permissionDenied:
        return Future<PresenceScanOutcome>.value(const ScanPermissionDenied());
      case FakePresenceScenario.permissionPermanentlyDenied:
        return Future<PresenceScanOutcome>.value(
          const ScanPermissionPermanentlyDenied(),
        );
      case FakePresenceScenario.unsupported:
        return Future<PresenceScanOutcome>.value(const ScanUnsupported());
      case FakePresenceScenario.failed:
        return Future<PresenceScanOutcome>.value(
          const ScanFailed('simulated radio failure'),
        );
      case FakePresenceScenario.manual:
        final completer = Completer<PresenceScanOutcome>();
        _pending.add(completer);
        return completer.future;
    }
  }

  /// Completes the [index]-th manual scan (0-based, in start order).
  void completeManual(int index, PresenceScanOutcome outcome) {
    final completer = _pending[index];
    if (!completer.isCompleted) completer.complete(outcome);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    for (final c in _pending) {
      if (!c.isCompleted) c.complete(const ScanFailed('scanner disposed'));
    }
  }

  // ── Canonical fixtures ──────────────────────────────────────────────────
  //
  // Built through the ONE key builder, so a fixture can never encode a key
  // shape the parser would reject.

  static BeaconObservation observation({
    required String beaconKey,
    required int rssi,
    BeaconFrameType? frameType,
    int sampleCount = 3,
    DateTime? at,
    PresenceTuning tuning = PresenceTuning.standard,
  }) => BeaconObservation(
    beaconKey: canonicalBeaconKey(beaconKey) ?? beaconKey,
    frameType:
        frameType ?? beaconFrameTypeOf(beaconKey) ?? BeaconFrameType.ibeacon,
    rssi: rssi,
    proximity: tuning.bucketFor(rssi),
    sampleCount: sampleCount,
    observedAt: at ?? DateTime.utc(2026, 1, 1, 12),
  );

  static String keyIBeacon(String uuid, int major, int minor) =>
      beaconKeyForIBeacon(uuid: uuid, major: major, minor: minor);

  static List<BeaconObservation> defaultFoundOne(PresenceTuning tuning) => [
    observation(
      beaconKey: keyIBeacon('f7826da64fa24e988024bc5b71e0893e', 1, 101),
      rssi: -58,
      tuning: tuning,
    ),
  ];

  static List<BeaconObservation> defaultFoundMany(PresenceTuning tuning) => [
    observation(
      beaconKey: keyIBeacon('f7826da64fa24e988024bc5b71e0893e', 1, 101),
      rssi: -57,
      tuning: tuning,
    ),
    observation(
      beaconKey: keyIBeacon('f7826da64fa24e988024bc5b71e0893e', 1, 102),
      rssi: -72,
      tuning: tuning,
    ),
    observation(
      beaconKey: keyIBeacon('f7826da64fa24e988024bc5b71e0893e', 2, 205),
      rssi: -86,
      tuning: tuning,
    ),
  ];
}

/// Overridable so tests and the demo can inject a fake without touching the
/// production build. Defaults to the honest placeholder; the hardware step
/// returns its real scanner here.
final presenceScannerProvider = Provider<BeaconScanner>((ref) {
  return const PlatformPresenceScanner();
});
