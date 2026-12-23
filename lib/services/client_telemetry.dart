// =============================================================================
// CLIENT TELEMETRY: SIX COUNTERS, AND NOTHING ELSE
//
// Tells the server how often frames are slow and whether the assistant helps.
// The whole vocabulary is [TelemetryCount]; [ClientTelemetry.record] takes no
// text, so a screen, a query, a name or an id cannot be passed in by mistake.
//
//   * Off unless the binary is built with --dart-define=CLIENT_TELEMETRY=true.
//     When off nothing is constructed: no frame callback, listener or timer.
//   * Counts live in memory only and are sent at most once a minute.
//   * A batch is sent once. A failed batch is lost, never kept or sent again.
//   * Counts belong to one signed-in session and are thrown away when it
//     ends or changes. Nothing is counted while signed out or in demo mode.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

/// Every value that can leave the device. The names are the wire keys.
enum TelemetryCount {
  /// Frames drawn.
  frames,

  /// Frames whose build or raster work alone took longer than
  /// [ClientTelemetry.slowFrame].
  slowFrames,

  /// The assistant sheet was shown.
  assistantOpened,

  /// A typed request was answered with a match found on this device or on the
  /// open menu. The default list on an untouched sheet is not counted.
  assistantSuggested,

  /// A destination chosen in the assistant was opened. This includes the
  /// default list, so it can be higher than [assistantSuggested].
  assistantAccepted,

  /// A typed request had no match, a lookup failed, or the page changed before
  /// the chosen destination could be opened.
  assistantFailed,
}

class ClientTelemetry {
  /// [session] is only compared on this device. It is never sent.
  ClientTelemetry({
    required String? Function() session,
    required Future<void> Function(
      Map<String, dynamic> body,
      bool Function() stillCurrent,
    )
    send,
  }) : _readSession = session,
       _send = send;

  static const interval = Duration(minutes: 1);
  static const maxCount = 100000;

  /// One frame at 60 Hz. Fixed, so that counts from different phones can be
  /// added together without sending the display's refresh rate.
  static const slowFrame = Duration(microseconds: 16667);

  final String? Function() _readSession;
  final Future<void> Function(Map<String, dynamic>, bool Function()) _send;

  final _counts = List<int>.filled(TelemetryCount.values.length, 0);
  Timer? _timer;
  String? _session;
  int _epoch = 0;
  bool _sending = false;
  bool _disposed = false;
  bool _mixedFrames = true;

  void record(TelemetryCount count, [int by = 1]) {
    if (by <= 0 || !_active()) return;
    _counts[count.index] = math.min(maxCount, _counts[count.index] + by);
    // Armed by activity, so an idle app has no timer. Every timer runs a full
    // interval, which also keeps two sends at least that far apart.
    _timer ??= Timer(interval, _flush);
  }

  void recordFrames(List<FrameTiming> timings) {
    if (!_active() || timings.isEmpty) return;
    // The engine reports frames in groups. The first group after a session
    // starts may hold frames from before it.
    if (_mixedFrames) {
      _mixedFrames = false;
      return;
    }
    record(TelemetryCount.frames, timings.length);
    record(
      TelemetryCount.slowFrames,
      timings
          .where(
            (t) => t.buildDuration > slowFrame || t.rasterDuration > slowFrame,
          )
          .length,
    );
  }

  /// Ends the current session: drops its counts and any batch not yet on the
  /// wire.
  void discard() {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _counts.fillRange(0, _counts.length, 0);
    _session = null;
    _mixedFrames = true;
  }

  void dispose() {
    _disposed = true;
    discard();
  }

  /// Compares with the live session on every use, because an account switch
  /// changes the user before it notifies listeners.
  bool _active() {
    final now = _disposed ? null : _readSession();
    if (now != _session) {
      discard();
      _session = now;
    }
    return now != null;
  }

  Future<void> _flush() async {
    _timer = null;
    // Empty when this check is what noticed that the session changed.
    if (!_active() || _counts.every((n) => n == 0)) return;
    final body = <String, dynamic>{
      'counts': {
        for (final c in TelemetryCount.values) c.name: _counts[c.index],
      },
    };
    _counts.fillRange(0, _counts.length, 0);
    if (_sending) return;
    _sending = true;
    final epoch = _epoch;
    try {
      await _send(body, () => _active() && epoch == _epoch);
    } catch (_) {
      // Best effort: the batch is lost.
    } finally {
      _sending = false;
    }
  }
}

/// A seam so that tests can switch the feature on.
final clientTelemetryEnabledProvider = Provider<bool>(
  (_) => AppConfig.clientTelemetryEnabled,
);

/// Null when the build does not include telemetry.
final clientTelemetryProvider = Provider<ClientTelemetry?>((ref) {
  if (!ref.watch(clientTelemetryEnabledProvider)) return null;
  final telemetry = ClientTelemetry(
    session: () => AppConfig.demoMode ? null : ref.read(authProvider).user?.id,
    send: (body, stillCurrent) => ref
        .read(apiClientProvider)
        .postOnce('/telemetry/client', body, stillWanted: stillCurrent),
  );
  // Catches a sign-out followed by a sign-in to the same account.
  ref.listen(
    authProvider.select((a) => a.user?.id),
    (_, _) => telemetry.discard(),
  );
  final scheduler = SchedulerBinding.instance;
  scheduler.addTimingsCallback(telemetry.recordFrames);
  ref.onDispose(() {
    scheduler.removeTimingsCallback(telemetry.recordFrames);
    telemetry.dispose();
  });
  return telemetry;
});
