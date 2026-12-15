// =============================================================================
// AZAMAN — EARLY-ACCESS SIGN-UP
//
// The "Notify me" action behind the breakable glass. One rule: the app never
// says a member is on the list until the server has said so.
//
//   idle    -> "Notify me"
//   saving  -> "Saving…"          (the request is in flight)
//   joined  -> "You're on the list" (only after the server confirmed)
//   failed  -> "Could not save. Try again."
//
// The wire is behind [EarlyAccessRepository]. Today it posts to
// `POST /early-access` with `{ feature }`. If the route is absent or the call
// fails for any reason the state is `failed`: nothing is kept on the phone as a
// stand-in, because that would be a promise nobody holds. (See
// AZM-Planning/design-notes/2026-12-14_waitlist-backend-needs.md.)
//
// Only server-confirmed ids are remembered on the phone, so a member who
// already joined sees "You're on the list" next time instead of being asked
// again. Nothing unconfirmed is ever stored.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/services/api_client.dart';

/// Preference key for the ids the SERVER has confirmed.
const String kEarlyAccessConfirmedKey = 'az_early_access_confirmed_v1';

/// The words, in one place so every surface says the same thing.
abstract final class EarlyAccessCopy {
  static const String notifyMe = 'Notify me';
  static const String saving = 'Saving…';
  static const String onTheList = "You're on the list";
  static const String failed = 'Could not save. Try again.';
}

/// Sends the sign-up. Completes only when the server confirmed; throws
/// otherwise. A fake in tests, [ApiEarlyAccessRepository] in the app.
abstract class EarlyAccessRepository {
  Future<void> join(LaunchFeature feature);
}

class ApiEarlyAccessRepository implements EarlyAccessRepository {
  const ApiEarlyAccessRepository(this._api);

  final ApiClient _api;

  @override
  Future<void> join(LaunchFeature feature) async {
    // The client throws on a non-2xx answer (including 404 while the route is
    // absent). A 2xx is the server saying the row is stored.
    final res = await _api.post('/early-access', {'feature': feature.id});
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('early-access answered ${res.statusCode}');
    }
  }
}

final earlyAccessRepositoryProvider = Provider<EarlyAccessRepository>(
  (ref) => ApiEarlyAccessRepository(ref.watch(apiClientProvider)),
);

enum SignupPhase { idle, saving, joined, failed }

class EarlyAccessSignupState {
  const EarlyAccessSignupState({this.phases = const {}});

  final Map<String, SignupPhase> phases;

  SignupPhase phaseOf(LaunchFeature f) => phases[f.id] ?? SignupPhase.idle;
}

class EarlyAccessSignup extends Notifier<EarlyAccessSignupState> {
  bool _touched = false;
  bool _disposed = false;

  @override
  EarlyAccessSignupState build() {
    ref.onDispose(() => _disposed = true);
    _load();
    return const EarlyAccessSignupState();
  }

  Future<void> _load() async {
    var confirmed = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      confirmed = _decode(prefs.getString(kEarlyAccessConfirmedKey));
    } catch (_) {
      // Unreadable storage: nobody is shown as joined.
    }
    if (_disposed) return;
    final next = Map<String, SignupPhase>.of(state.phases);
    for (final id in confirmed) {
      // Never overwrite something the member is doing right now.
      next.putIfAbsent(id, () => SignupPhase.joined);
    }
    if (_touched && next.length == state.phases.length) return;
    state = EarlyAccessSignupState(phases: next);
  }

  static Set<String> _decode(String? raw) {
    if (raw == null) return <String>{};
    try {
      final json = jsonDecode(raw);
      if (json is! List) return <String>{};
      return {
        for (final v in json)
          if (v is String && LaunchFeature.byId(v) != null) v,
      };
    } catch (_) {
      return <String>{};
    }
  }

  void _set(LaunchFeature f, SignupPhase p) {
    state = EarlyAccessSignupState(phases: {...state.phases, f.id: p});
  }

  /// Asks the server to add the member to [feature]'s list. Safe to call
  /// again after a failure; ignored while saving or once joined.
  Future<void> join(LaunchFeature feature) async {
    final now = state.phaseOf(feature);
    if (now == SignupPhase.saving || now == SignupPhase.joined) return;
    _touched = true;
    _set(feature, SignupPhase.saving);
    try {
      await ref.read(earlyAccessRepositoryProvider).join(feature);
    } catch (_) {
      if (!_disposed) _set(feature, SignupPhase.failed);
      return;
    }
    if (_disposed) return;
    _set(feature, SignupPhase.joined);
    await _remember(feature);
  }

  Future<void> _remember(LaunchFeature feature) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = _decode(prefs.getString(kEarlyAccessConfirmedKey))
        ..add(feature.id);
      await prefs.setString(
        kEarlyAccessConfirmedKey,
        jsonEncode(ids.toList()..sort()),
      );
    } catch (_) {
      // The server has it; only the local memory is lost.
    }
  }
}

final earlyAccessSignupProvider =
    NotifierProvider<EarlyAccessSignup, EarlyAccessSignupState>(
      EarlyAccessSignup.new,
    );
