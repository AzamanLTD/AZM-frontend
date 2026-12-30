// Foreground beacon discovery. The Android bridge returns only matching
// manufacturer or service data, signal strength and the time of reception.
// The operating system handles permissions. No device address is used.
// =============================================================================

import 'dart:async';
import 'dart:io' show Platform;

import 'package:azaman/config.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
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
  /// errors. Only a deliberate action may set [mayAsk].
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
    bool mayAsk = false,
  });

  /// Releases any platform resources. Safe to call repeatedly.
  Future<void> dispose();
}

/// The beacon scanner seam under its product name.
typedef BeaconScanner = PresenceScanner;

const scanInterrupted = ScanFailed('The nearby check was interrupted.');

class PlatformPresenceScanner implements BeaconScanner {
  const PlatformPresenceScanner() : _testChannel = null;

  @visibleForTesting
  const PlatformPresenceScanner.withChannel(this._testChannel);

  final MethodChannel? _testChannel;
  static bool get scansBeacons => !kIsWeb && Platform.isAndroid;
  MethodChannel get _radio =>
      _testChannel ?? const MethodChannel('azaman/presence');

  @override
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
    bool mayAsk = false,
  }) async {
    if (!AppConfig.presenceApiEnabled ||
        (_testChannel == null && !scansBeacons)) {
      return const ScanUnsupported();
    }
    final window = tuning.scanWindow.inMilliseconds.clamp(1, 10000);
    try {
      final result = await _radio
          .invokeMapMethod<String, dynamic>('scan', {
            'windowMs': window,
            'mayAsk': mayAsk,
          })
          .timeout(Duration(milliseconds: window + (mayAsk ? 62000 : 2000)));
      return switch (result?['status']) {
        'complete' => _observations(result?['samples'], tuning),
        'unsupported' => const ScanUnsupported(),
        'off' => const ScanBluetoothOff(),
        'denied' => const ScanPermissionDenied(),
        'blocked' => const ScanPermissionPermanentlyDenied(),
        'interrupted' || 'unavailable' => scanInterrupted,
        _ => const ScanFailed('Bluetooth could not check nearby devices.'),
      };
    } on MissingPluginException {
      return const ScanUnsupported();
    } on TimeoutException {
      unawaited(dispose());
      return scanInterrupted;
    } catch (_) {
      return const ScanFailed('Bluetooth could not check nearby devices.');
    }
  }

  @override
  Future<void> dispose() async {
    if (_testChannel == null && !scansBeacons) return;
    try {
      await _radio.invokeMethod<void>('stop');
    } catch (_) {
      // The activity may already have stopped and detached.
    }
  }
}

String _hex(Uint8List data, int from, int to) => data
    .getRange(from, to)
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

String? _identity(Uint8List b) {
  // Apple manufacturer data after the company ID. Major and minor are
  // unsigned big-endian words. The last byte is calibrated transmit power.
  if (b.length == 23 && b[0] == 2 && b[1] == 21) {
    final words = ByteData.sublistView(b);
    return beaconKeyForIBeacon(
      uuid: _hex(b, 2, 18),
      major: words.getUint16(18),
      minor: words.getUint16(20),
    );
  }
  // FEAA UID after the service UUID. The two reserved zeroes may be absent.
  if ((b.length == 18 || (b.length == 20 && b[18] == 0 && b[19] == 0)) &&
      b[0] == 0) {
    return beaconKeyForEddystoneUid(
      namespace: _hex(b, 2, 12),
      instance: _hex(b, 12, 18),
    );
  }
  return null;
}

PresenceScanOutcome _observations(Object? samples, PresenceTuning tuning) {
  if (samples is! List) return const ScanFailed('Could not read the scan.');
  final groups = <String, List<({int at, int rssi})>>{};
  for (final sample in samples.take(512)) {
    if (sample is! Map) continue;
    final bytes = sample['frame'];
    final rssi = sample['rssi'];
    final at = sample['at'];
    if (bytes is! Uint8List ||
        rssi is! int ||
        rssi < -127 ||
        rssi >= 0 ||
        at is! int ||
        at <= 0 ||
        at > 8640000000000000) {
      continue;
    }
    final key = _identity(bytes);
    if (key != null) (groups[key] ??= []).add((at: at, rssi: rssi));
  }
  if (groups.isEmpty) return const ScanNone();
  final found = <BeaconObservation>[];
  for (final entry in groups.entries) {
    final all = entry.value..sort((a, b) => a.at.compareTo(b.at));
    final n = tuning.smoothingWindow.clamp(1, all.length);
    final sum = all.reversed.take(n).fold<int>(0, (s, v) => s + v.rssi);
    final average = (sum / n).round();
    found.add(
      BeaconObservation(
        beaconKey: entry.key,
        frameType: beaconFrameTypeOf(entry.key)!,
        rssi: average,
        proximity: tuning.bucketFor(average),
        sampleCount: all.length,
        observedAt: DateTime.fromMillisecondsSinceEpoch(
          all.last.at,
          isUtc: true,
        ),
      ),
    );
  }
  // Keep eligible beacons ahead of single packets within the API's limit.
  found.sort((a, b) {
    final first = a.sampleCount >= tuning.minSamplesPerBeacon;
    final second = b.sampleCount >= tuning.minSamplesPerBeacon;
    if (first != second) return first ? -1 : 1;
    return b.rssi.compareTo(a.rssi);
  });
  return ScanFound(found.take(20).toList(growable: false));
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
  final List<bool> permissionRequests = [];

  final List<Completer<PresenceScanOutcome>> _pending =
      <Completer<PresenceScanOutcome>>[];

  bool _disposed = false;

  /// How many manual scans are currently awaiting completion.
  int get pendingCount => _pending.where((c) => !c.isCompleted).length;

  @override
  Future<PresenceScanOutcome> scan({
    required PresenceScanPurpose purpose,
    required PresenceTuning tuning,
    bool mayAsk = false,
  }) {
    scanCount += 1;
    permissionRequests.add(mayAsk);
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
/// production build.
final presenceScannerProvider = Provider<BeaconScanner>((ref) {
  const scanner = PlatformPresenceScanner();
  ref.onDispose(() => unawaited(scanner.dispose()));
  return scanner;
});
