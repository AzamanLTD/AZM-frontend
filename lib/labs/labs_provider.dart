// =============================================================================
// AZAMAN — LABS: STATE, STORAGE AND THE SERVER HOOK
//
// Resolution order for a flag, first match wins:
//   1. a server override, when one has been supplied (not wired yet);
//   2. the member's saved choice on this phone;
//   3. the flag's default, which is always off.
//
// Until the saved choices have been read from the phone the state is
// "unknown": every flag reports off for feature code (so nothing unfinished
// can flash on) and Settings shows "—" instead of a made-up on or off.
//
// Stored locally in SharedPreferences as one JSON object of explicit choices
// under [kLabsKey]. Nothing here calls the network. A flag can never unlock a
// money action; see `lab_flags.dart`.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/labs/lab_flags.dart';

/// Preference key. `az_` prefix, like the other local preferences.
const String kLabsKey = 'az_labs_v1';

class LabsState {
  const LabsState({
    this.loaded = false,
    this.local = const {},
    this.server = const {},
  });

  /// False until the saved choices have been read from the phone.
  final bool loaded;

  /// The member's explicit choices on this phone, by flag id.
  final Map<String, bool> local;

  /// Server overrides by flag id. Empty until a server source is wired in.
  final Map<String, bool> server;

  /// True when the server, not the member, decides this flag.
  bool isServerControlled(String id) => server.containsKey(id);

  /// The state of [id] for the member, or null while it is still unknown.
  bool? resolved(String id) {
    if (!loaded) return null;
    final flag = labFlagById(id);
    if (flag == null) return null; // unregistered id is unknown, not "off"
    return server[id] ?? local[id] ?? flag.defaultEnabled;
  }

  /// What feature code should act on: unknown counts as off.
  bool isEnabled(String id) => resolved(id) ?? false;

  /// How many registered flags are on, or null while unknown.
  int? get enabledCount {
    if (!loaded) return null;
    return visibleLabFlags.where((f) => isEnabled(f.id)).length;
  }

  LabsState copyWith({
    bool? loaded,
    Map<String, bool>? local,
    Map<String, bool>? server,
  }) => LabsState(
    loaded: loaded ?? this.loaded,
    local: local ?? this.local,
    server: server ?? this.server,
  );
}

class LabsNotifier extends Notifier<LabsState> {
  /// Set once the member flips a switch, so a slow first read can never
  /// overwrite a choice made after it started.
  bool _chosen = false;

  @override
  LabsState build() {
    _load();
    return const LabsState();
  }

  Future<void> _load() async {
    Map<String, bool> stored = const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = _decode(prefs.getString(kLabsKey));
    } catch (_) {
      // Unreadable storage: fall back to defaults (all off), still "loaded"
      // so Settings does not show "—" forever.
    }
    if (_chosen) {
      state = state.copyWith(loaded: true);
      return;
    }
    state = state.copyWith(loaded: true, local: stored);
  }

  /// Only registered ids with real booleans survive; anything else is dropped.
  static Map<String, bool> _decode(String? raw) {
    if (raw == null) return const {};
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return const {};
      final out = <String, bool>{};
      for (final e in json.entries) {
        final id = e.key;
        final v = e.value;
        if (id is String && v is bool && labFlagById(id) != null) {
          out[id] = v;
        }
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Saves the member's choice for [id]. Ignored for unregistered ids and for
  /// flags the server currently controls.
  Future<void> setEnabled(String id, bool value) async {
    if (labFlagById(id) == null) return;
    if (state.isServerControlled(id)) return;
    _chosen = true;
    final next = {...state.local, id: value};
    state = state.copyWith(local: next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kLabsKey, jsonEncode(next));
    } catch (_) {
      // The choice still applies for this session; it just was not saved.
    }
  }

  /// Hook for a future server flag source. Pass the full map of overrides
  /// (an empty map clears them). Nothing calls this today and nothing here
  /// talks to the server: the caller owns fetching.
  void applyServerOverrides(Map<String, bool> overrides) {
    state = state.copyWith(
      server: {
        for (final e in overrides.entries)
          if (labFlagById(e.key) != null) e.key: e.value,
      },
    );
  }
}

final labsProvider = NotifierProvider<LabsNotifier, LabsState>(
  LabsNotifier.new,
);

/// Whether the lab flag [id] is on. Unknown counts as off.
final labEnabledProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(labsProvider.select((s) => s.isEnabled(id))),
);

/// Whether sign-up is the conversation. It follows the Labs flag
/// `conversation_onboarding`, which stays off in a real build until the
/// onboarding endpoints it calls are deployed, and the demo build forces it on
/// so the flow can be seen without a server. Off means the previous form.
final conversationSignUpProvider = Provider<bool>(
  (ref) =>
      AppConfig.demoMode ||
      ref.watch(labEnabledProvider(LabIds.conversationOnboarding)),
);
