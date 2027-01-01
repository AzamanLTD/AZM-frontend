// lib/providers/presence_session_controller.dart
// =============================================================================
// AZAMAN — PRESENCE SESSION CONTROLLER (the Home Presence button's flow)
//
//   status → consent → challenge → scan → resolve → session
//
//   1. STATUS   GET /presence/status. The server flag is the real switch;
//               the client build gate (AppConfig.presenceApiEnabled) is an
//               extra gate in front of it. Either off → [PresenceSessionOff]
//               and the button is not drawn. No other call is made.
//   2. CONSENT  GET /presence/preferences. Without discovery consent at the
//               server's current version → [PresenceSessionNeedsConsent];
//               the sheet asks, and [giveConsent] writes the preferences
//               (consentVersion 1, shareWithVenue as chosen, default off).
//   3. CHALLENGE POST /presence/challenge — a one-use nonce.
//   4. SCAN     The Android foreground scanner. Unsupported platforms
//               can still use venue signals and location.
//   5. RESOLVE  POST /presence/resolve with the nonce, whatever the scanner
//               heard (maybe nothing), an optional foreground GPS fix and
//               trigger MANUAL. The server matches beacons first, then venue
//               signals (open tab, stay check-in, shift), then GPS.
//   6. SESSION  The server's one session: a customer at a place
//               ([PresenceSessionPlaced]), staff at work
//               ([PresenceSessionWorking], and their store's tickets and
//               shifts are reloaded), or nothing ([PresenceSessionNotPlaced]).
//
// PRIVACY: foreground only, started by the member's own press, never on
// without consent, nothing drawn while presence is off or the app is locked.
// =============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/presence/presence_config.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_models.dart';
import 'package:azaman/services/presence/presence_scanner.dart';

// ── Visibility ──────────────────────────────────────────────────────────────

/// The server flag, read once and re-read when a call says presence is off.
/// Any failure reads as "off": presence never shows an error for being off.
final presenceStatusProvider = FutureProvider<PresenceStatus>((ref) async {
  if (!AppConfig.presenceApiEnabled) return PresenceStatus.off;
  final gateway = ref.watch(presenceApiGatewayProvider);
  if (!gateway.isAvailable) return PresenceStatus.off;
  try {
    return await gateway.fetchStatus();
  } catch (_) {
    return PresenceStatus.off;
  }
});

/// Whether anything presence-shaped may be drawn: build gate on, server flag
/// known to be on, and the app unlocked.
final presenceVisibleProvider = Provider<bool>((ref) {
  if (!AppConfig.presenceApiEnabled) return false;
  final status = ref.watch(presenceStatusProvider).valueOrNull;
  if (status == null || !status.enabled) return false;
  return !ref.watch(moneyAccessProvider).isLocked;
});

// ── State ───────────────────────────────────────────────────────────────────

sealed class PresenceSessionState {
  const PresenceSessionState();
}

/// Nothing checked yet in this app session.
final class PresenceSessionIdle extends PresenceSessionState {
  const PresenceSessionIdle();
}

/// Presence is switched off (server flag or build gate) or the app is
/// locked. The button is not drawn and no call is made.
final class PresenceSessionOff extends PresenceSessionState {
  const PresenceSessionOff();
}

/// The member has not agreed yet. [current] is what the server holds, so the
/// consent sheet can show the member's earlier choice.
final class PresenceSessionNeedsConsent extends PresenceSessionState {
  const PresenceSessionNeedsConsent({this.current});
  final ServerPresencePreferences? current;
}

/// A check is running.
final class PresenceSessionChecking extends PresenceSessionState {
  const PresenceSessionChecking();
}

/// A customer the server placed at a venue.
final class PresenceSessionPlaced extends PresenceSessionState {
  const PresenceSessionPlaced(this.session, {this.scannerSupported = false});
  final PresenceSession session;
  final bool scannerSupported;
}

/// Staff the server placed at their workplace. [refreshed] is true when this
/// check reloaded their store's tickets, orders and shifts.
final class PresenceSessionWorking extends PresenceSessionState {
  const PresenceSessionWorking(this.session, {this.refreshed = false});
  final PresenceSession session;
  final bool refreshed;
}

/// The check ran and nothing placed the member.
final class PresenceSessionNotPlaced extends PresenceSessionState {
  const PresenceSessionNotPlaced({this.scannerSupported = false});

  /// True when this check completed a Bluetooth scan.
  final bool scannerSupported;
}

/// The check could not run. [message] is written for the member.
final class PresenceSessionFailed extends PresenceSessionState {
  const PresenceSessionFailed(this.message);
  final String message;
}

/// The member pressed "Wrong place? Stop sharing" and the server ended the session.
final class PresenceSessionEnded extends PresenceSessionState {
  const PresenceSessionEnded();
}

// ── Controller ──────────────────────────────────────────────────────────────

class PresenceSessionController extends StateNotifier<PresenceSessionState> {
  PresenceSessionController(
    this._ref, {
    this.beaconOnly = false,
    PresenceApiGateway? gateway,
    PresenceScanner? scanner,
    PresenceLocationSource? location,
    PresenceTuning tuning = PresenceTuning.standard,
    DateTime Function()? clock,
  }) : _gatewayOverride = gateway,
       _scannerOverride = scanner,
       _locationOverride = location,
       _tuning = tuning,
       _clock = clock ?? DateTime.now,
       super(const PresenceSessionIdle());

  /// Table visits need a fresh Bluetooth observation. They must neither
  /// collect GPS nor fall back to an unrelated existing tab or staff shift.
  final bool beaconOnly;
  final Ref _ref;
  final PresenceApiGateway? _gatewayOverride;
  final PresenceScanner? _scannerOverride;
  final PresenceLocationSource? _locationOverride;
  final PresenceTuning _tuning;
  final DateTime Function() _clock;

  PresenceApiGateway get _gateway =>
      _gatewayOverride ?? _ref.read(presenceApiGatewayProvider);
  PresenceScanner get _scanner =>
      _scannerOverride ?? _ref.read(presenceScannerProvider);
  PresenceLocationSource get _location =>
      _locationOverride ?? _ref.read(presenceLocationSourceProvider);

  /// Bumped by every check and by [end]; a result from an older check is
  /// dropped on arrival.
  int _generation = 0;

  /// A venue can be resolved from GPS or a tab even when Bluetooth was
  /// unavailable. Explain why a requested till check could not finish.
  String? _bluetoothIssue;
  String? get bluetoothIssue => _bluetoothIssue;

  void _memberChanged() {
    _generation++;
    _bluetoothIssue = null;
    state = const PresenceSessionIdle();
  }

  /// The server's consent version from the latest status read.
  int _consentVersion = kPresenceConsentVersion;

  /// The session currently shown, if any.
  PresenceSession? get session => switch (state) {
    PresenceSessionPlaced(:final session) => session,
    PresenceSessionWorking(:final session) => session,
    _ => null,
  };

  bool get _gateOpen =>
      AppConfig.presenceApiEnabled && _gateway.isAvailable && !_locked;

  bool get _locked => _ref.read(moneyAccessProvider).isLocked;

  void _off() {
    if (!mounted) return;
    state = const PresenceSessionOff();
    // The server said off: re-read the flag so the button disappears.
    _ref.invalidate(presenceStatusProvider);
  }

  /// Reads the member's current session without scanning (GET /presence/me).
  /// Used when the Home button first appears, so it can show an open session.
  Future<void> loadCurrent() async {
    if (!_gateOpen) return;
    if (state is! PresenceSessionIdle) return;
    final generation = _generation;
    try {
      final me = await _gateway.fetchMe();
      if (!mounted || generation != _generation) return;
      if (state is! PresenceSessionIdle) return;
      final s = me.session;
      if (!me.enabled) {
        _off();
      } else if (s != null) {
        state = s.isStaff
            ? PresenceSessionWorking(s)
            : PresenceSessionPlaced(s);
      }
    } on PresenceDisabledException {
      if (_current(generation)) _off();
    } catch (_) {
      // A quiet read: on any failure the button simply stays as it is.
    }
  }

  // A short-lived gate can disappear while the platform returns a scan.
  PresenceSessionState get _snapshot =>
      mounted ? state : const PresenceSessionIdle();

  /// The Presence button's check. [justConsented] is true only when the
  /// member has just agreed in the consent sheet; only then may the OS
  /// GPS prompt appear. Only an explicit retry may set [requestBluetooth].
  Future<PresenceSessionState> rescan({
    bool justConsented = false,
    bool requestBluetooth = false,
  }) async {
    if (!mounted) return _snapshot;
    if (state is PresenceSessionChecking) return _snapshot; // one at a time
    if (!_gateOpen) {
      state = const PresenceSessionOff();
      return _snapshot;
    }
    final generation = ++_generation;
    _bluetoothIssue = null;
    state = const PresenceSessionChecking();

    try {
      // 1. The server flag.
      final status = await _gateway.fetchStatus();
      if (!_current(generation)) return _snapshot;
      if (!status.enabled) {
        _off();
        return _snapshot;
      }
      _consentVersion = status.consentVersion;

      // 2. Consent.
      final prefs = await _gateway.fetchPreferences();
      if (!_current(generation)) return _snapshot;
      if (!prefs.allowsDiscovery(status.consentVersion)) {
        state = PresenceSessionNeedsConsent(current: prefs);
        return _snapshot;
      }

      // 3–5. Challenge, scan, resolve. One retry if the challenge went stale.
      final result = await _challengeScanResolve(
        generation,
        justConsented,
        requestBluetooth,
      );
      if (result == null) return _snapshot;
      final (resolved, scannerSupported) = result;
      if (!_current(generation)) return _snapshot;

      // 6. The session.
      final s = resolved.session;
      if (s == null) {
        state = PresenceSessionNotPlaced(scannerSupported: scannerSupported);
      } else if (s.isStaff) {
        if (!beaconOnly) _refreshStaffSurfaces();
        state = PresenceSessionWorking(s, refreshed: !beaconOnly);
      } else {
        state = PresenceSessionPlaced(s, scannerSupported: scannerSupported);
      }
      return _snapshot;
    } on PresenceDisabledException {
      if (_current(generation)) _off();
      return _snapshot;
    } on PresenceRefusedException catch (e) {
      if (!_current(generation)) return _snapshot;
      if (e.isConsentRequired) {
        state = const PresenceSessionNeedsConsent();
      } else if (e.isRateLimited) {
        state = const PresenceSessionFailed(
          'You have checked a lot in the last few minutes. '
          'Try again a little later.',
        );
      } else {
        state = const PresenceSessionFailed(
          'We couldn’t check where you are. Try again.',
        );
      }
      return _snapshot;
    } on PresenceUnavailableException {
      if (_current(generation)) _off();
      return _snapshot;
    } catch (_) {
      if (!_current(generation)) return _snapshot;
      state = const PresenceSessionFailed(
        'We couldn’t check where you are. Check your connection and try again.',
      );
      return _snapshot;
    }
  }

  bool _current(int generation) => mounted && generation == _generation;

  Future<(PresenceResolveResult, bool)?> _challengeScanResolve(
    int generation,
    bool justConsented,
    bool requestBluetooth,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final challenge = await _gateway.requestChallenge();
      if (!_current(generation)) return null;

      if (!_gateOpen) {
        state = const PresenceSessionIdle();
        return null;
      }
      final outcome = await _safeScan(
        mayAsk: attempt == 0 && (justConsented || requestBluetooth),
      );
      if (!_current(generation)) return null;
      if (outcome == scanInterrupted || !_gateOpen) {
        state = const PresenceSessionIdle();
        return null;
      }
      final scannerSupported = outcome is ScanFound || outcome is ScanNone;
      _bluetoothIssue = switch (outcome) {
        ScanPermissionDenied() =>
          'Bluetooth access was denied. Allow it when you try again or show your shopping code.',
        ScanPermissionPermanentlyDenied() =>
          'Allow nearby device access for Azaman in Settings or show your shopping code.',
        ScanBluetoothOff() =>
          'Turn on Bluetooth and try again or show your shopping code.',
        ScanUnsupported() =>
          'This phone can’t check the till over Bluetooth. Show your shopping code instead.',
        ScanFailed() =>
          'The Bluetooth check failed. Try again or show your shopping code.',
        _ => null,
      };
      final observations = switch (outcome) {
        ScanFound(:final observations) =>
          observations
              .where((o) => o.sampleCount >= _tuning.minSamplesPerBeacon)
              .toList(growable: false),
        _ => const <BeaconObservation>[],
      };

      if (beaconOnly && observations.isEmpty) {
        state = switch (outcome) {
          ScanBluetoothOff() => const PresenceSessionFailed(
            'Turn on Bluetooth, then scan again.',
          ),
          ScanPermissionDenied() => const PresenceSessionFailed(
            'Allow nearby device access when you scan again.',
          ),
          ScanPermissionPermanentlyDenied() => const PresenceSessionFailed(
            'Allow nearby device access for Azaman in Settings.',
          ),
          ScanUnsupported() => const PresenceSessionFailed(
            'Bluetooth scanning is unavailable on this device.',
          ),
          ScanFailed() => const PresenceSessionFailed(
            'The Bluetooth scan failed. Please try again.',
          ),
          _ => const PresenceSessionNotPlaced(scannerSupported: true),
        };
        return null;
      }

      // On Android a location decision may already have been made in the
      // Bluetooth dialog. Do not prompt again after a refusal or retry.
      final gps = beaconOnly
          ? null
          : await _location.currentFix(
              mayAsk:
                  justConsented &&
                  attempt == 0 &&
                  outcome is! ScanPermissionDenied &&
                  outcome is! ScanPermissionPermanentlyDenied,
            );
      if (!_current(generation)) return null;
      if (!_gateOpen) {
        state = const PresenceSessionIdle();
        return null;
      }

      try {
        final result = await _gateway.resolve(
          challengeId: challenge.challengeId,
          nonce: challenge.nonce,
          observations: observations,
          gps: gps,
          trigger: PresenceTrigger.manual,
        );
        return (result, scannerSupported);
      } on PresenceRefusedException catch (e) {
        // The one-use challenge expired or was spent: ask for a new one once.
        if (_current(generation) && e.isChallengeInvalid && attempt == 0) {
          continue;
        }
        rethrow;
      }
    }
    return null;
  }

  Future<PresenceScanOutcome> _safeScan({required bool mayAsk}) async {
    try {
      return await _scanner.scan(
        purpose: PresenceScanPurpose.customerDiscovery,
        tuning: _tuning,
        mayAsk: mayAsk,
      );
    } catch (e) {
      // A scanner failure never blocks the check: the server still has venue
      // signals and GPS.
      return ScanFailed('$e');
    }
  }

  /// Staff at work: reload the screens that show their store's tickets,
  /// orders and shifts, so a stale store view catches up.
  void _refreshStaffSurfaces() {
    _ref.invalidate(staffAccessProvider);
    _ref.invalidate(workerDashboardProvider);
    _ref.invalidate(myEmployeeProvider);
    _ref.invalidate(myShiftsProvider);
  }

  /// The consent sheet's "Turn on". Writes discovery on at the current
  /// consent version with the member's venue-sharing choice, mirrors
  /// discovery locally, then runs the check. Returns false if saving failed.
  Future<bool> giveConsent({required bool shareWithVenue}) async {
    final generation = _generation;
    if (!_gateOpen) {
      state = const PresenceSessionOff();
      return false;
    }
    final version = _consentVersion < kPresenceConsentVersion
        ? kPresenceConsentVersion
        : _consentVersion;
    final previous = switch (state) {
      PresenceSessionNeedsConsent(:final current) => current,
      _ => null,
    };
    final next = (previous ?? ServerPresencePreferences.allOff).copyWith(
      nearbyDiscovery: true,
      shareWithVenue: shareWithVenue,
      consentVersion: version,
    );
    try {
      await _gateway.savePreferences(next);
      if (!_current(generation)) return false;
    } on PresenceDisabledException {
      if (_current(generation)) _off();
      return false;
    } catch (_) {
      if (_current(generation)) {
        state = const PresenceSessionFailed(
          'We couldn’t save that. Try again.',
        );
      }
      return false;
    }
    await _ref
        .read(presencePreferencesProvider.notifier)
        .setNearbyDiscovery(true);
    if (!_current(generation)) return false;
    // Release the consent state so the check can start.
    state = const PresenceSessionIdle();
    await rescan(justConsented: true);
    return true;
  }

  /// "Not now" in the consent sheet. Nothing is written.
  void declineConsent() {
    if (mounted && state is PresenceSessionNeedsConsent) {
      state = const PresenceSessionIdle();
    }
  }

  /// "Wrong place? Stop sharing": ends the member's presence at the server.
  Future<void> end() async {
    final generation = ++_generation;
    if (!_gateOpen) {
      if (mounted) state = const PresenceSessionOff();
      return;
    }
    try {
      await _gateway.endPresence();
      if (_current(generation)) state = const PresenceSessionEnded();
    } on PresenceDisabledException {
      if (_current(generation)) _off();
    } catch (_) {
      if (_current(generation)) {
        state = const PresenceSessionFailed(
          'We couldn’t stop it just now. Try again.',
        );
      }
    }
  }

  /// Records that the member opened a venue action (best effort; never
  /// blocks navigation).
  void recordActionOpened(PresenceSession session) {
    final batch = PresenceEventBatch([
      PresenceEvent(
        type: PresenceEventType.storefrontOpened,
        occurredAt: _clock(),
        locationId: session.locationId.isEmpty ? null : session.locationId,
      ),
    ]);
    unawaited(_gateway.submitEvents(batch).catchError((Object _) {}));
  }

  /// Turns discovery off at the server too (the Nearby settings switch). The
  /// server ends any open session when discovery goes off.
  Future<void> syncDiscoveryOff() async {
    final generation = ++_generation;
    if (!_gateOpen) return;
    try {
      final prefs = await _gateway.fetchPreferences();
      if (!_current(generation)) return;
      if (prefs.nearbyDiscovery) {
        await _gateway.savePreferences(prefs.copyWith(nearbyDiscovery: false));
      }
      if (_current(generation)) state = const PresenceSessionIdle();
    } catch (_) {
      // Best effort; the local switch is already off and the button asks
      // for consent again before any check.
    }
  }
}

final presenceSessionControllerProvider =
    StateNotifierProvider<PresenceSessionController, PresenceSessionState>((
      ref,
    ) {
      final controller = PresenceSessionController(ref);
      ref.listen(
        authProvider.select(
          (auth) =>
              (auth.user?.id, auth.isAuthenticated, auth.sessionUnconfirmed),
        ),
        (_, _) => controller._memberChanged(),
      );
      return controller;
    });
